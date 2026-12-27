from playwright.sync_api import sync_playwright
from pathlib import Path
import http.server,threading,functools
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
window.webkit={messageHandlers:{ios:{async postMessage(x){
 const a=x.action;
 calls.push(a);
 if (a==='boot')return {printer:bluetooth};
 if(a==='login')return {otp:true,email:true};
 if(a==='verify')return {phone:'0900 000 000',name:'Shop mẫu'};
 if(a==='drafts')return {items:names.map((name,i)=>({id:String(i),name}))};
 if(a==='print'){
  window.lastLabel=x.label;
  window.lastPrint=x.ids;
  window.eventFromApp('progress',{name:'Đơn một',index:1,total:x.ids.length});
  await new Promise(r=>setTimeout(r,130));
  if(window.fail)return {notice:'Mất kết nối',sent:x.ids.slice(0,1),uncertain:x.ids[1]};
  return {sent:x.ids,shared:x.mode==='pdf'};
 }
 if(a==='disconnect')return {connected:false,devices:[]};
 if(a==='scan')return {connected:false,scanning:true,devices:[{name:'A318BT',id:'ABCD1234'}]};
 if(a==='connect')return bluetooth;
 return {};
}}}};
"""
out=Path('.work/check')
out.mkdir(parents=True,exist_ok=True)
with sync_playwright() as pw:
 b=pw.chromium.launch()
 p=b.new_page(viewport={"width":390,"height":844},is_mobile=True,has_touch=True)
 p.set_default_timeout(4200)
 errors=[]
 p.on('pageerror',lambda e:errors.append(str(e)))
 p.on('console',lambda m:errors.append(m.text) if m.type=='error' and '404' not in m.text else None)
 p.add_init_script(mock)
 p.goto('http://127.0.0.1:%s/' % server.server_port)
 p.evaluate('document.fonts.ready')
 def snap(n):
  p.wait_for_timeout(100)
  p.screenshot(path=out/(n+'.png'))
 def click(sel): p.locator(sel).first.click()
 def fill(i,t):p.locator('#'+i).fill(t)
 def check(i,s): assert s in p.locator('#'+i).inner_text(),(i,s,p.locator('#'+i).inner_text())
 def wait(i):p.locator('#'+i).wait_for(state='visible')
 def dims():
  slide=p.evaluate("""()=>{let e=document.querySelector('.page:not([hidden])');return [e.id,e.clientWidth,e.scrollWidth,e.clientHeight,e.scrollHeight]}""")
  assert slide[2]<=slide[1]+1,slide
  print(slide)
 snap('login');dims()
 click('#tryPrinter');wait('setup');click('#test')
 assert p.evaluate("calls.includes('test') && !calls.includes('login')")
 click('#setup .close')
 fill('phone','0900000000');fill('password','test')
 click('#eye');assert p.locator('#password').get_attribute('type')=='text'
 click('#sign');wait('otp');click('#sms');fill('code','000000');click('#verify')
 wait('orders');assert p.locator('.row').count()==7
 assert p.locator('#batch').is_disabled()
 click('.pick');fill('search','le thanh ha');click('.pick');fill('search','HAN');click('#toggleAll');fill('search','')
 check('count','3/7');check('batch','In 3 đơn')
 p.locator('#search').blur();snap('orders');dims()
 click('#batch');wait('result')
 assert p.evaluate('window.lastPrint')==['0','2','4']
 assert p.evaluate('window.lastLabel')=='official'
 check('summary','3 đơn');check('title','Đã gửi lệnh in')
 snap('result');dims()
 click('#result .back');click('#toggleAll');check('batch','In 7')
 click('.single');wait('result');assert p.evaluate('window.lastPrint')==['0']
 click('#result .back');check('count','6/7')
 p.evaluate('window.fail=true')
 click('#batch');wait('result');check('title','1/6');check('outcomes','Cần kiểm tra')
 click('#result .back');check('count','4/7')
 click('#settings');snap('account');dims()
 click('#exit');snap('logout');click('#logout .close')
 click('#accountPrinter');snap('setup');click('#forget');click('#scan');click('#devices button');click('#setup .close')
 click('#account .back');click('#choose');p.select_option('#mode','pdf');click('#setup .close')
 p.evaluate('window.fail=false');check('batch','Xuất PDF 4')
 click('#batch');wait('result');check('title','Đã chia sẻ PDF')
 click('#result .back')
 p.evaluate("""window.names=['Trần Ái','Trần Ái','Đặng Nguyễn Trường Giang Minh Siêu Dài Không Vừa Một Dòng','<b>Test</b>']""")
 click('#reload');fill('search','tran ai');click('#toggleAll');check('count','2/4')
 fill('search','');assert p.locator('.row b').count()==0
 for w,h in [(320,568),(375,667),(393,852),(430,932)]:
  p.set_viewport_size(dict(width=w,height=h));dims()
 click('#settings');click('#exit');click('#confirm');wait('login');assert p.locator('.row').count()==0
 assert p.input_value('#password')==''
 print('Errors',errors)
 assert not errors
 print("PASS: login, OTP, search, selection across filters, BLE setup, print, batch, partial disconnect, PDF, duplicate names, escaping, logout.")
 b.close()
server.shutdown()
