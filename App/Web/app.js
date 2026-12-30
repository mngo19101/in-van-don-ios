'use strict';
const $ = id => document.getElementById(id);
const set = (id,t) => { $(id).textContent=t; };
const node = (tag,cl='',value='') => {
  const el=document.createElement(tag);
  el.className=cl;
  el.textContent=value;
  return el;
};
function icon(name) {
  const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');
  const use=document.createElementNS(svg.namespaceURI,'use');
  use.setAttribute('href','#i-'+name);
  svg.setAttribute('aria-hidden','true');
  svg.append(use);
  return svg;
}
let items=[], selected=new Set(), device={}, busy=false, user=null, timer, scanTimer, stale=false, computers=false;
const prefs=()=>({mode:$('mode').value,label:$('label').value,size:$('size').value,dpi:$('dpi').value,days:$('days').value,prepare:$('prepare').value});
const pdf=()=>$('mode').value==='pdf';
let warmTimer;
const onscreen=new Set();
function scheduleWarm(){
  clearTimeout(warmTimer);
  warmTimer=setTimeout(()=>{
    const p=prefs();
    if(!user||busy||document.hidden||$('orders').hidden||$('setup').open||
       p.mode!=='bt'||p.label!=='official'||p.prepare==='off')return;
    const ids=new Set(items.filter(d=>selected.has(d.id)).map(d=>d.id));
    if(p.prepare==='visible') for(const row of onscreen)if(row.isConnected)ids.add(row.dataset.order);
    native('prepareLinks',{ids:Array.from(ids).slice(0,24)}).catch(()=>{});
  },85);
}
const observer=new IntersectionObserver(entries=>{
  for(const entry of entries){
    if(entry.isIntersecting && entry.target.isConnected)onscreen.add(entry.target);
    else onscreen.delete(entry.target);
  }
  scheduleWarm();
},{root:$('scroll')});
document.addEventListener('visibilitychange',scheduleWarm);
const fold=t=>t.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g,'').replaceAll('đ','d').trim();
const visible=()=>items.filter(d=>fold(d.name).includes(fold($('search').value)));
function page(id){
  document.activeElement?.blur();
  document.querySelectorAll('main .page').forEach(n=>{n.hidden=n.id!==id});
  $('tabs').hidden=!user||!['orders','stickers','account'].includes(id);
  $('toLogin').hidden=!!user;
  for(const tab of $('tabs').children){
    if(tab.dataset.page===id)tab.setAttribute('aria-current','page');
    else tab.removeAttribute('aria-current');
  }
  $(id).scrollTop=0;
  $('toast').hidden=true;
  scheduleWarm();
}
function note(text) {
  const toast=$('toast');
  (document.querySelector('dialog[open]')||document.body).append(toast);
  toast.textContent=text;
  toast.hidden=false;
  clearTimeout(timer);
  timer=setTimeout(()=>{toast.hidden=true},5500);
}
function clearLogin() {
  $('password').type='password';
  $('password').value='';
  $('eye').setAttribute('aria-pressed','false');
  $('code').value='';
}
function clearSession() {
  document.querySelectorAll('dialog[open]').forEach(n=>n.close());
  user=null; items=[]; selected.clear(); device={}; stale=false;
  $('phone').value=$('search').value='';
  for (const key of ['shop','number','active','outcomes','notice','summary','devices']) set(key,'');
  clearLogin(); render(); updatePrinter({}); page('login');
}
function native(action,params={}) {
  return window.webkit.messageHandlers.ios.postMessage({action,...prefs(),...params});
}
async function request(action,params={}) {
  if(busy) return;
  busy=true;
  try {
    const answer=await native(action,params);
    if(answer.signedOut && user) {
      clearSession();
      note(answer.error||answer.notice||'Đăng nhập lại để tiếp tục.');
      return;
    }
    if(answer.error) { note(answer.error); return; }
    return answer;
  } catch {
    note('Không thực hiện được. Vui lòng thử lại trên ứng dụng iPhone.');
  } finally {busy=false;}
}
function fillTools(){
  const matches=visible(), all=matches.length>0&&matches.every(d=>selected.has(d.id));
  const filtering=fold($('search').value)!=='';
  set('toggleAll',filtering?(all?'Bỏ chọn kết quả':'Chọn kết quả'):(all?'Bỏ chọn tất cả':'Chọn tất cả'));
  $('toggleAll').disabled=!matches.length;
  set('count','Đã chọn '+selected.size+'/'+items.length);
  $('batch').disabled=!selected.size;
  $('batch').replaceChildren();
  if(selected.size) $('batch').append(icon('printer'),(pdf()?'Xuất PDF ':'In ')+selected.size+' đơn');
  else set('batch','Chọn đơn để in');
}
function paintStatus(badge,printed) {
  badge.textContent=printed?'Đã in':'Chưa in';
  badge.classList.toggle('done',!!printed);
}
function render(empty) {
  const matches=visible(), frag=document.createDocumentFragment();
  observer.disconnect();onscreen.clear();
  for(const d of matches) {
    const row=node('div','row'), pick=node('button','pick'),box=node('span','check'),single=node('button','icon single');
    box.append(icon('check'));
    const badge=node('span','print-state');
    paintStatus(badge,d.printed);
    pick.append(box,node('span','recipient',d.name),badge);
    const paint=()=>{
      row.classList.toggle('picked',selected.has(d.id));
      pick.setAttribute('aria-pressed',String(selected.has(d.id)));
    };
    pick.onclick=()=>{
      if(busy) return;
      if(selected.has(d.id)) selected.delete(d.id); else selected.add(d.id);
      paint(); fillTools(); scheduleWarm();
    };
    paint();
    single.setAttribute('aria-label','In đơn của '+d.name);
    single.append(icon('printer'));
    single.onclick=()=>print([d]);
    row.dataset.order=d.id;
    row.append(pick,single); frag.append(row);
    observer.observe(row);
  }
  $('list').replaceChildren(frag);
  $('empty').hidden=!!matches.length;
  set('empty',empty || (items.length?'Không có tên phù hợp.':'Không có đơn nháp trong '+prefs().days+' ngày gần nhất.'));
  fillTools();
}
async function refresh(){
  if(busy||!user) return;
  stale=false;
  const prior=new Map(items.map(d=>[d.id,d.name]));
  items=[];
  $('reload').disabled=true;
  render('Đang tải đơn nháp…');
  const r=await request('drafts');
  $('reload').disabled=false;
  if(!r){ selected.clear();render('Chưa tải được đơn. Chạm nút tải lại để thử lại.');return; }
  items=r.items;
  selected=new Set(items.filter(d=>selected.has(d.id)&&prior.get(d.id)===d.name).map(d=>d.id));
  render();
}
function signedIn(profile){
  clearLogin();
  if($('otp').open)$('otp').close();
  user=profile;
  set('shop',profile.name);set('number',profile.phone);
  page('orders');
  return refresh();
}
$('eye').onclick=()=>{
  const show=$('password').type==='password';
  $('password').type=show?'text':'password';
  $('eye').setAttribute('aria-pressed',String(show));
};
$('signin').onsubmit=async e=>{
  e.preventDefault();
  if(busy) return;
  document.activeElement.blur();
  $('sign').disabled=true;set('sign','Đang đăng nhập…');
  const r=await request('login',{user:$('phone').value.trim(),password:$('password').value});
  $('sign').disabled=false;set('sign','Đăng nhập');
  clearLogin();
  if(!r) return;
  if(!r.otp) return signedIn(r);
  $('email').hidden=!r.email;
  $('verify').disabled=true;
  set('otpHint','Chọn cách nhận mã từ Viettel Post.');
  $('otp').showModal();
};
for(const [id,channel] of [['sms','PHONE'],['email','EMAIL']]){
  $(id).onclick=async()=>{
    if(busy) return;
    if(await request('sendOTP',{channel})){
      set('otpHint','Nhập mã vừa gửi qua '+(id==='sms'?'SMS.':'email.'));
      $('verify').disabled=false;$('code').focus();
    }
  };
}
$('otpForm').onsubmit=async e=>{
  e.preventDefault();
  if(busy||$('verify').disabled)return;
  const r=await request('verify',{code:$('code').value.trim()});
  $('code').value='';
  if(r) signedIn(r);
};
$('search').oninput=()=>{$('scroll').scrollTop=0;render()};
$('reload').onclick=refresh;
$('toggleAll').onclick=()=>{
  if(busy)return;
  const rows=visible(),remove=rows.every(d=>selected.has(d.id));
  rows.forEach(d=>remove?selected.delete(d.id):selected.add(d.id));render();
};
$('batch').onclick=()=>print(items.filter(d=>selected.has(d.id)));
for(const tab of $('tabs').children)tab.onclick=()=>{
  if(busy||!user)return;
  page(tab.dataset.page);
  if(tab.dataset.page==='orders'&&stale)refresh();
};
$('openStickers').onclick=()=>{if(!busy)page('stickers')};
$('toLogin').onclick=()=>{if(!busy)page('login')};
$('exit').onclick=()=>{if(!busy)$('logout').showModal()};
$('confirm').onclick=async()=>{if(await request('logout'))clearSession()};
$('days').onchange=async()=>{stale=true;await request('preferences')};
for(const btn of document.querySelectorAll('.back')){
  btn.onclick=()=>{if(!busy){page('orders');if(stale)refresh()}};
}
function updatePrinter(info){
  device=info;
  const connected=!!info.connected, live=connected||pdf();
  const status=pdf()?'Chia sẻ PDF':connected?'Đã kết nối':'Chạm để kết nối';
  const name=pdf()?'PDF · FlashLabel':info.name||'FlashLabel A318BT';
  const official=$('label').value==='official';
  const stickers=!$('stickers').hidden;
  set('stickerMachine',name);set('stickerState',status+' · '+prefs().size.replace('x',' × ')+' mm');
  $('stickerDot').classList.toggle('on',live);
  $('waybillType').hidden=$('labelHelp').hidden=stickers;
  set('pdfHelp',stickers?'Mỗi tem một trang. Mở PDF bằng FlashLabel để in.':'Mỗi đơn một trang A7. Lưu PDF hoặc mở bằng ứng dụng FlashLabel để in.');
  set('machine',name);set('state',status+(official?' · Khổ A7':' · Mã nội bộ A7'));
  set('labelHelp',official?'Lấy phiếu A7 trực tiếp từ Viettel Post và giữ nguyên đơn nháp.':'Tem gồm tên và mã vạch của đơn nháp, dùng để phân loại hàng.');
  set('accountName',name);set('connection',status);
  set('dimensions','A7 · '+prefs().size.replace('x',' × ')+' mm');
  $('connection').classList.toggle('on',live);$('dot').classList.toggle('on',live);
  $('ble').hidden=$('resolution').hidden=pdf();$('pdfHelp').hidden=!pdf();
  $('prefetchRow').hidden=stickers||pdf()||!official;
  $('scan').hidden=connected;$('scanPC').hidden=connected||!!info.scanning;
  $('forget').hidden=$('test').hidden=!connected;
  set('scan',info.scanning?'Dừng tìm':'Tìm máy in');
  set('hint',connected?'Đã nối '+name+'. In thử trước khi in nhiều đơn.':info.scanning?'Đang tìm máy in gần đây…':'Bật Bluetooth và máy in. Nếu máy không hỗ trợ BLE hoặc TSPL, hãy chọn Chia sẻ PDF.');
  if(!connected && computers) set('hint','Chọn Máy in ảo A7 hoặc tên PC đang mở máy in ảo. Chỉ kết nối với dịch vụ in A7.');
  if(connected && info.virtual) set('hint',info.fast?'Đã nối máy in ảo tốc độ cao. Tem sẽ hiện trên PC.':'Đã nối máy in ảo bản cũ. Mở bản Nhanh trên PC để gửi nhanh hơn.');
  if(official){
    set('labelHelp',pdf()?'Khi bạn xuất PDF, Viettel Post có thể đánh dấu Đã in ngay cả khi bạn hủy chia sẻ.':
      $('prepare').value==='off'?'Chỉ lấy liên kết và tải tem A7 khi bạn bấm In.':
      'App chỉ chuẩn bị liên kết. Khi bạn bấm In, app mới tải tem A7 và Viettel Post có thể ghi nhận Đã in.');
  }
  scheduleWarm();
  $('devices').replaceChildren();
  if(!connected)for(const d of info.devices||[]){
    const btn=node('button','',d.name+' · '+d.id.slice(-4));
    btn.onclick=async()=>{
      if(busy)return;
      clearTimeout(scanTimer);set('hint','Đang kết nối…');
      const r=await request('connect',{id:d.id});
      updatePrinter(r||device);
    };
    $('devices').append(btn);
  }
  fillTools();
  if($('quantity').open)paintQuantity();
}
async function stopScan(){
  clearTimeout(scanTimer);
  if(device.scanning) {
    const r=await request('stop');
    if(r)updatePrinter(r);
  }
}
for(const id of ['choose','paper','accountPrinter','stickerPrinter'])$(id).onclick=()=>{
  if(!busy){updatePrinter(device);$('setup').showModal()}
};
async function startScan(pc){
  if(busy)return;
  if(device.scanning)return stopScan();
  computers=pc;
  const info=await request('scan',{computers:pc});
  if(info){updatePrinter(info);scanTimer=setTimeout(stopScan,15000)}
}
$('scan').onclick=()=>startScan(false);
$('scanPC').onclick=()=>startScan(true);
$('tryPrinter').onclick=()=>{
  if(busy)return;
  document.activeElement.blur();
  $('mode').value='bt';
  updatePrinter(device);
  $('setup').showModal();
  if(!device.connected)startScan(false);
};
$('forget').onclick=async()=>{const r=await request('disconnect');if(r)updatePrinter(r)};
$('test').onclick=async()=>{
  if(busy)return;
  $('test').disabled=true;set('test','Đang gửi…');
  if(await request('test'))note(device.virtual?'Đã gửi tem thử. Xem trên màn hình PC.':'Đã gửi tem thử. Kiểm tra khổ giấy và chiều in.');
  $('test').disabled=false;set('test','In thử 1 tem');
};
$('mode').onchange=()=>{updatePrinter(device);if(pdf())stopScan()};
$('size').onchange=()=>updatePrinter(device);
$('label').onchange=()=>updatePrinter(device);
$('prepare').onchange=()=>updatePrinter(device);
async function dismiss(d){
  if(busy||d.id==='progress')return;
  if(d.id==='setup'){await stopScan();await request('preferences')}
  if(d.id==='otp'){await request('cancelOTP');clearLogin()}
  d.close();
  scheduleWarm();
}
for(const btn of document.querySelectorAll('.close'))btn.onclick=()=>dismiss(btn.closest('dialog'));
for(const d of document.querySelectorAll('dialog'))d.oncancel=e=>{e.preventDefault();dismiss(d)};
$('cancel').onclick=async()=>{
  $('cancel').disabled=true;set('cancel','Đang dừng…');
  try { await native('cancel'); } catch { note('Không dừng được. Hãy kiểm tra máy in.') }
};
async function print(list){
  if(!list.length||busy)return;
  if(!pdf()&&!device.connected){$('choose').click();return}
  const viaPDF=pdf();
  $('cancel').hidden=false;
  set('process',viaPDF?'Đang tạo PDF':'Đang gửi lệnh in');
  $('cancel').disabled=false;set('cancel',viaPDF?'Dừng tạo PDF':'Dừng sau tem này');
  set('active',$('label').value==='official'?'Đang tải tem A7…':'Đang tạo tem mã nháp…');
  $('progressBar').max=list.length;$('progressBar').value=0;
  $('progress').showModal();
  const begin=performance.now();
  const reply=await request('print',{ids:list.map(d=>d.id)});
  const seconds=((performance.now()-begin)/1000).toFixed(1).replace('.',',');
  $('progress').close();
  if(!reply||!user)return;
  const sent=new Set(reply.sent);
  if(!viaPDF) for(const draft of list)if(sent.has(draft.id))draft.printed=true;
  sent.forEach(id=>selected.delete(id));
  if(reply.uncertain)selected.delete(reply.uncertain);
  render();
  const all=sent.size===list.length;
  set('title',all?(viaPDF?'Đã chia sẻ PDF':'Đã gửi lệnh in'):(sent.size?'Đã gửi '+sent.size+'/'+list.length+' đơn':'Chưa hoàn tất'));
  $('sentImage').hidden=!all;
  set('summary',all?list.length+' đơn · '+(viaPDF?'PDF':device.name)+' · A7'+(viaPDF?'':' · '+seconds+' s'):'Kiểm tra các đơn bên dưới');
  set('notice',(reply.notice||'')+(reply.uncertain?' Kiểm tra tem đang gửi trước khi in lại.':''));
  $('outcomes').replaceChildren(...list.map(d=>{
    const li=node('li','',d.name);
    li.append(node('span','',sent.has(d.id)?(viaPDF?'Đã chia sẻ':'Đã in'):d.id===reply.uncertain?'Cần kiểm tra':'Chưa gửi'));
    return li;
  }));
  $('outcomes').parentElement.scrollTop=0;
  page('result');
}
window.eventFromApp=(key,value)=>{
  if(key==='bluetooth') updatePrinter(value);
  if(key==='stickerProgress'){
    $('progressBar').value=value.count;
    set('active',value.count+'/'+value.total+' tem');
  }
  if(key==='printed'){
    const draft=items.find(d=>d.id===value.id);
    if(draft)draft.printed=true;
    const row=Array.from($('list').children).find(el=>el.dataset.order===value.id);
    if(row)paintStatus(row.querySelector('.print-state'),true);
  }
  if(key==='progress'){
    if(!pdf())set('process',value.sending?'Đang gửi qua Bluetooth':$('label').value==='official'?'Đang tải tem A7':'Đang tạo tem nội bộ');
    set('active',value.index+'/'+value.total+' · '+value.name);
    $('progressBar').value=value.index;
  }
};
(async()=>{
  const r=await request('boot');
  renderStickers(r?.stickers||[]);
  for(const [field,value] of Object.entries(r?.preferences||{})){
    if(Object.hasOwn(prefs(),field)&&Array.from($(field).options).some(o=>o.value===value))$(field).value=value;
  }
  updatePrinter(r?.printer||{});
  if(r?.user)await signedIn(r.user);
})();

// Local stickers use bundled artwork. They never read the selected draft IDs.
let activeSticker;
function renderStickers(catalog){
  $('noStickers').hidden=catalog.length>0;
  $('stickerList').replaceChildren(...catalog.map(entry=>{
    const btn=node('button','sticker');
    const surface=node('span','proof');
    const img=node('img');
    img.src='tem/'+entry.id+'.png';img.alt='';
    surface.append(img);
    const label=node('span','caption',entry.name);
    label.append(icon('back'));
    btn.append(surface,label);
    btn.onclick=()=>{
      if(busy)return;
      activeSticker=entry;
      set('stickerName',entry.name);
      $('stickerPreview').src=img.src;
      $('stickerPreview').alt=entry.name;
      $('copies').value='1';paintQuantity();
      $('quantity').showModal();
      $('quantity').scrollTop=0;
    };
    return btn;
  }));
}
function paintQuantity(){
  const n=Number($('copies').value);
  const valid=Number.isInteger(n)&&n>=1&&n<=99;
  $('less').disabled=n<=1;
  $('more').disabled=n>=99;
  for(const btn of $('preset').children)btn.setAttribute('aria-pressed',Number(btn.textContent)===n);
  $('sendSticker').disabled=!valid;
  $('sendSticker').replaceChildren(icon('printer'),!valid?'Chọn từ 1 đến 99 tem':
    pdf()?'Xuất PDF '+n+' tem':'In '+n+' tem');
}
function setCopies(n){
  $('copies').value=String(Math.max(1,Math.min(99,n)));
  paintQuantity();
}
$('less').onclick=()=>setCopies(Number($('copies').value)-1);
$('more').onclick=()=>setCopies(Number($('copies').value)+1);
for(const btn of $('preset').children)btn.onclick=()=>setCopies(Number(btn.textContent));
$('copies').onclick=()=>$('copies').select();
$('copies').oninput=()=>{
  $('copies').value=$('copies').value.replace(/[^0-9]/g,'');
  paintQuantity();
};
$('copies').onkeydown=e=>{if(e.key==='Enter'){e.preventDefault();$('copies').blur()}};
$('stickerForm').onsubmit=async e=>{
  e.preventDefault();
  const n=Number($('copies').value), item=activeSticker, viaPDF=pdf();
  if(busy||!item||!Number.isInteger(n)||n<1||n>99)return;
  if(!viaPDF&&!device.connected){$('stickerPrinter').click();return}
  $('quantity').close();
  const multiple=!viaPDF&&device.virtual&&n>1;
  set('process',viaPDF?'Đang tạo PDF':'Đang gửi lệnh in');
  set('active',item.name+' · '+n+' tem');
  $('cancel').hidden=!multiple;
  $('cancel').disabled=false;
  set('cancel','Dừng sau tem này');
  $('progressBar').max=n;
  if(multiple)$('progressBar').value=0;else $('progressBar').removeAttribute('value');
  $('progress').showModal();
  const reply=await request('printSticker',{sticker:item.id,copies:n});
  $('progress').close();
  // Errors from request() can be inside the progress sheet while it is open.
  if(!reply){
    if(!$('toast').hidden)note($('toast').textContent);
    return;
  }
  if(reply.notice)note((reply.sent?'Đã gửi '+reply.sent+'/'+n+' tem. ':'')+reply.notice);
  else if(reply.sent===n)note((viaPDF?'Đã chia sẻ PDF · ':'Đã gửi lệnh in · ')+n+' tem '+item.name);
  else note(viaPDF?'Đã hủy chia sẻ PDF.':'Đã dừng · Đã gửi '+reply.sent+'/'+n+' tem.');
};
