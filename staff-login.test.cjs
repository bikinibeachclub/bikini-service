const fs=require('node:fs'),assert=require('node:assert/strict'),vm=require('node:vm'),{JSDOM}=require('jsdom');
const html=fs.readFileSync('index.html','utf8'),script=html.match(/<script>([\s\S]*?)<\/script>/)[1];
new vm.Script(script);
assert.equal(html,fs.readFileSync('Bikini_Service_V28_Launch_Edition.html','utf8'));
function app(url='https://service.bikinibeachpty.com/'){
 const dom=new JSDOM(html.replace(/<script>[\s\S]*?<\/script>/,''),{url,runScripts:'outside-only',pretendToBeVisual:true}),w=dom.window;
 w.HTMLDialogElement.prototype.showModal=function(){this.open=true;};w.HTMLDialogElement.prototype.close=function(){this.open=false;};w.scrollTo=()=>{};w.HTMLElement.prototype.scrollIntoView=()=>{};
 w.eval(script.slice(0,script.indexOf('const linkToken='))+`window.testLogin={paint,state:()=>({kind,role:profile?.role,token}),setRequest(fn){req=fn;},setEnglish(){en=true;},restoreStaff:readState};})();`);
 w.testLogin.paint();return {dom,w,q:s=>w.document.querySelector(s)};
}
const settle=()=>new Promise(r=>setTimeout(r,30));
(async()=>{
 const a=app();a.w.testLogin.setEnglish();a.w.testLogin.paint();
 assert(a.q('#a14staff'));assert(a.q('#staffDepartment').required);
 assert.deepEqual([...a.q('#staffDepartment').options].map(x=>x.value),['','bar','kitchen','cashier','waiter','supervisor']);
 for(const selector of ['#a14manager','#a15guest','#v27express','[data-booking-open]','a[href*="management"]'])assert(!a.q(selector),selector);
 assert(!a.q('#a14body').textContent.includes('Management'));
 let calls=[];a.w.testLogin.setRequest(async(path,body,bearer,staff)=>{calls.push({path,body,bearer,staff});return body.action==='login'?{token:'a'.repeat(64),profile:{id:'staff',role:'bar',full_name:'Bar staff'}}:{ok:true};});
 a.q('#staffDepartment').value='kitchen';a.q('#staffDepartment').dispatchEvent(new a.w.Event('change'));a.q('#a14user').value='staff';a.q('#a14pin').value='1234';a.q('#a14staff').dispatchEvent(new a.w.Event('submit',{cancelable:true}));await settle();
 assert.equal(a.w.testLogin.state().kind,'');assert.equal(calls.length,2);assert.equal(calls[1].body.action,'logout');assert.equal(calls[1].staff,'a'.repeat(64));assert(a.q('#a14msg').textContent.includes('another department'));assert.equal(a.q('#staffDepartment').value,'kitchen');assert(!a.w.localStorage.getItem('bikini.v28.staff.device'));
 a.q('#staffDepartment').value='bar';a.q('#a14user').value='staff';a.q('#a14pin').value='1234';a.q('#a14staff').dispatchEvent(new a.w.Event('submit',{cancelable:true}));await settle();
 assert.equal(a.w.testLogin.state().kind,'staff');assert.equal(a.w.testLogin.state().role,'bar');assert(!a.q('#a14manager'));assert(!a.q('.manager-shell'));assert.equal(JSON.parse(a.w.localStorage.getItem('bikini.v28.staff.device')).token,'a'.repeat(64));a.dom.window.close();
 const m=app('https://service.bikinibeachpty.com/?management=1');assert(m.q('#a14manager'));assert(!m.q('#a14staff'));assert(!m.q('#staffDepartment'));assert(!m.q('#a15guest'));m.dom.window.close();
 // A remembered management session never opens management from the staff URL.
 const root=new JSDOM(html,{url:'https://service.bikinibeachpty.com/',runScripts:'outside-only',pretendToBeVisual:true});let requests=0;
 root.window.sessionStorage.setItem('bikini.management.v1',JSON.stringify({sessionId:'old-manager',access_token:'stored',refresh_token:'stored'}));root.window.fetch=async()=>{requests++;throw Error('Unexpected request');};root.window.scrollTo=()=>{};root.window.eval(script);await settle();
 assert(root.window.document.querySelector('#a14staff'));assert(!root.window.document.querySelector('#a14manager'));assert.equal(requests,0);root.window.close();
 console.log('PASS: staff-only department login, role mismatch and token revocation, valid staff persistence, separate management form, remembered manager isolation, synchronized HTML.');
})().catch(e=>{console.error(e);process.exit(1);});
