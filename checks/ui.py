from playwright.sync_api import sync_playwright
from pathlib import Path
import http.server,threading,functools,sys,json
class Quiet(http.server.SimpleHTTPRequestHandler):
 def log_message(self,*a): pass
root=Path("App/Web")
handler=functools.partial(Quiet,directory=str(root))
server=http.server.ThreadingHTTPServer(("127.0.0.1",0),handler)
threading.Thread(target=server.serve_forever,daemon=True).start()
mock="""
window.names=['Nguyễn Thị Mai','Trần Minh Anh','Lê Thanh Hà','Phạm Ngọc Linh','Hoàng Gia Hân','Võ Thu Trang','Đỗ Quỳnh Chi'];
window.bluetooth={name:'FlashLabel A318BT',connected:true};
window.calls=[];
window.printed=new Set();
window.webkit={messageHandlers:{ios:{async postMessage(x){
 const a=x.action;
 calls.push(a);
 if (a==='boot')return {printer:bluetooth,stickers:window.stickersForTests};
 if (a==='printSticker'){
  window.stickerJob=x;
  return {sent:x.copies};
 }
 if(a==='login')return {otp:true,email:true};
 if(a==='verify')return {phone:'0900 000 000',name:'Shop mẫu'};
 if(a==='drafts')return {items:names.map((name,i)=>({id:String(i),name,printed:printed.has(String(i))}))};
 if(a==='prepareLinks')window.warmed=x.ids;
 if(a==='print'){
  window.lastLabel=x.label;
  window.lastPrint=x.ids;
  window.eventFromApp('progress',{name:'Đơn một',index:1,total:x.ids.length});
  await new Promise(r=>setTimeout(r,130));
  if(window.cancelled)return {notice:'Đã dừng',sent:[]};
  if(x.mode==='bt')for(const id of (window.fail?x.ids.slice(0,1):x.ids)){
   printed.add(id);window.eventFromApp('printed',{id});
  }
  if(window.fail)return {notice:'Mất kết nối',sent:x.ids.slice(0,1),uncertain:x.ids[1]};
  return {sent:x.ids,shared:x.mode==='pdf'};
 }
 if(a==='disconnect')return {connected:false,devices:[]};
 if(a==='scan')return {connected:false,scanning:true,devices:[{name:'A318BT',id:'ABCD1234'}]};
 if(a==='connect')return bluetooth;
 return {};
}}}};
"""
webkit='--webkit' in sys.argv
out=Path('.work/check')
out.mkdir(parents=True,exist_ok=True)
with sync_playwright() as pw:
 b=(pw.webkit if webkit else pw.chromium).launch()
 p=b.new_page(viewport={"width":390,"height":844},is_mobile=True,has_touch=True)
 p.set_default_timeout(4200)
 errors=[]
 p.on('pageerror',lambda e:errors.append(str(e)))
 p.on('console',lambda m:errors.append(m.text) if m.type=='error' and '404' not in m.text else None)
 p.add_init_script('window.stickersForTests='+json.dumps(json.loads((root/'tem/catalog.json').read_text('utf8')))+';'+mock)
 p.goto('http://127.0.0.1:%s/' % server.server_port)
 p.evaluate('document.fonts.ready')
 def snap(n):
  p.wait_for_timeout(100)
  # WebKit injects an inline style for screenshots, blocked by the app's CSP.
  if not webkit:p.screenshot(path=out/(n+'.png'))
 def click(sel): p.locator(sel).first.click()
 def fill(i,t):p.locator('#'+i).fill(t)
 def check(i,s): assert s in p.locator('#'+i).inner_text(),(i,s,p.locator('#'+i).inner_text())
 def wait(i):p.locator('#'+i).wait_for(state='visible')
 def dims():
  slide=p.evaluate("""()=>{let e=document.querySelector('.page:not([hidden])');return [e.id,e.clientWidth,e.scrollWidth,e.clientHeight,e.scrollHeight]}""")
  assert slide[2]<=slide[1]+1,slide
  print(slide)
 snap('login');dims()
 click('#openStickers');wait('stickers')
 assert not p.locator('#tabs').is_visible()
 assert p.locator('.sticker').count()>=6
 click('.sticker');wait('quantity');check('stickerName','Máy ảnh')
 click('#more');check('sendSticker','In 2 tem');click('#sendSticker')
 assert p.evaluate("stickerJob.copies===2 && stickerJob.sticker==='camera' && !calls.includes('drafts') && !calls.includes('print')")
 click('#toLogin')
 click('#tryPrinter');wait('setup');click('#test')
 assert p.evaluate("calls.includes('test') && !calls.includes('login')")
 click('#setup .close')
 fill('phone','0900000000');fill('password','test')
 click('#eye');assert p.locator('#password').get_attribute('type')=='text'
 click('#sign');wait('otp');click('#sms');fill('code','000000');click('#verify')
 wait('orders');assert p.locator('.row').count()==7
 p.wait_for_timeout(360);assert p.evaluate("window.warmed?.length>0")
 def done(): return p.locator('.print-state.done').count()
 assert done()==0 and p.locator('.print-state').all_text_contents()==['Chưa in']*7
 assert p.locator('#batch').is_disabled()
 assert p.evaluate("!calls.includes('print') && !calls.includes('prepare')")
 click('.pick');click('#tabStickers');snap('tem');dims()
 assert p.evaluate("Array.from(document.querySelectorAll('.sticker img')).every(i=>i.naturalWidth===1050)")
 click('#stickerPrinter');assert not p.locator('#waybillType').is_visible();click('#setup .close')
 click('.sticker');wait('quantity')
 assert p.locator('#quantity input').count()==1
 assert p.locator('#less').is_disabled()
 fill('copies','0');assert p.locator('#sendSticker').is_disabled()
 fill('copies','99');assert p.locator('#more').is_disabled()
 p.locator('#preset button').nth(2).click()
 check('sendSticker','In 10 tem');snap('quantity')
 click('#sendSticker')
 assert p.evaluate("stickerJob.copies===10 && stickerJob.sticker==='camera' && !calls.includes('print')")
 click('#tabOrders');check('batch','In 1 đơn');assert done()==0
 click('.pick')
 click('#choose');check('labelHelp','chỉ chuẩn bị liên kết');p.select_option('#prepare','off');click('#setup .close')
 p.evaluate('window.warmed=null');click('.pick')
 p.wait_for_timeout(320);assert p.evaluate('window.warmed') is None
 click('#choose');p.select_option('#prepare','picked');click('#setup .close')
 p.wait_for_timeout(320);assert p.evaluate('window.warmed')==['0'] and done()==0
 click('.pick');click('#choose');p.select_option('#prepare','visible');click('#setup .close')
 click('.pick');fill('search','le thanh ha');click('.pick');fill('search','HAN');click('#toggleAll');fill('search','')
 check('count','3/7');check('batch','In 3 đơn')
 assert p.evaluate("!calls.includes('print')")
 p.locator('#search').blur();snap('orders');dims()
 click('#batch');wait('result')
 assert p.evaluate('window.lastPrint')==['0','2','4']
 assert p.evaluate('window.lastLabel')=='official'
 check('summary','3 đơn');check('title','Đã gửi lệnh in')
 snap('result');dims()
 click('#result .back')
 assert done()==3 and p.locator('.print-state').all_text_contents()==['Đã in','Chưa in','Đã in','Chưa in','Đã in','Chưa in','Chưa in']
 snap('statuses')
 click('#reload');p.locator('.print-state.done').first.wait_for();assert done()==3
 click('#toggleAll');check('batch','In 7')
 click('.single');wait('result');assert p.evaluate('window.lastPrint')==['0']
 click('#result .back');check('count','6/7')
 p.evaluate('window.fail=true')
 click('#batch');wait('result');check('title','1/6');check('outcomes','Cần kiểm tra')
 click('#result .back');check('count','4/7')
 assert done()==4 and p.locator('.print-state').nth(3).inner_text()=='Chưa in'
 p.evaluate('window.cancelled=true')
 click('#batch');wait('result');click('#result .back');assert done()==4
 p.evaluate('window.cancelled=false')
 click('#settings');snap('account');dims()
 click('#exit');snap('logout');click('#logout .close')
 click('#accountPrinter');snap('setup');click('#forget');click('#scan');click('#devices button');click('#setup .close')
 click('#account .back');click('#choose');p.select_option('#mode','pdf');click('#setup .close')
 p.evaluate('window.fail=false');check('batch','Xuất PDF 4')
 click('#tabStickers');p.locator('.sticker').nth(1).click()
 check('sendSticker','Xuất PDF 1 tem')
 click('#sendSticker')
 assert p.evaluate("stickerJob.mode==='pdf' && stickerJob.sticker==='thanks' && stickerJob.copies===1")
 click('#tabOrders');check('batch','Xuất PDF 4')
 click('#batch');wait('result');check('title','Đã chia sẻ PDF')
 click('#result .back')
 assert done()==4
 p.evaluate("""window.printed.clear();window.names=['Trần Ái','Trần Ái','Đặng Nguyễn Trường Giang Minh Siêu Dài Không Vừa Một Dòng','<b>Test</b>']""")
 click('#reload');fill('search','tran ai');click('#toggleAll');check('count','2/4')
 assert done()==0
 fill('search','sieu dai')
 p.evaluate("window.eventFromApp('printed',{id:'1'})")
 fill('search','');assert p.locator('.row b').count()==0
 assert p.locator('.print-state').all_text_contents()==['Chưa in','Đã in','Chưa in','Chưa in']
 for w,h in [(320,568),(375,667),(393,852),(430,932)]:
  p.set_viewport_size(dict(width=w,height=h));dims()
  assert p.evaluate("[...document.querySelectorAll('.row')].every(r=>r.scrollWidth<=r.clientWidth+1)")
  click('#tabStickers');dims()
  p.locator('.sticker').last.click();wait('quantity')
  assert p.evaluate("document.getElementById('quantity').scrollWidth<=document.getElementById('quantity').clientWidth+1")
  click('#quantity .close');click('#tabOrders')
 click('#settings');click('#exit');click('#confirm');wait('login');assert p.locator('.row').count()==0
 assert p.input_value('#password')==''
 print('Errors',errors)
 assert not errors
 print("PASS: login, OTP, selection across filters, label preparation, Bluetooth history, reload, batch, partial disconnect, cancel, PDF, duplicate names, escaping, logout.")
 b.close()
server.shutdown()
