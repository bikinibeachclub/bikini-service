const {JSDOM}=require('jsdom'),fs=require('node:fs'),assert=require('node:assert/strict');
const dom=new JSDOM('<main></main>',{url:'https://bikinibeachclub.github.io/bikini-service/',runScripts:'outside-only'}),w=dom.window;
w.structuredClone=structuredClone;w.en=true;w.profile={id:'manager',role:'owner'};w.managerAuth={sessionId:'session-one'};w.dayPassAllowed=()=>w.profile?.role==='owner';w.managerAccess=async()=> 'verified-manager-session';w.$=id=>w.document.getElementById(id);w.t=(es,en)=>en;w.escapeHTML=value=>String(value??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));w.confirm=()=>true;w.HTMLDialogElement.prototype.showModal=function(){this.open=true};w.HTMLDialogElement.prototype.close=function(){this.open=false};
const event={id:'sample-event',title_es:'Evento',title_en:'Event',description_es:'Description',description_en:'English',flyer_url:'https://bikinibeachpty.com/assets/events/ladies-rule.webp',dates:['2027-01-16'],status:'published',day_pass_price_cents:null,bed_prices:{},date_prices:{},highlights_es:[],highlights_en:[],promotions:[],version:0};let events=[structuredClone(event)],writes=[];
const offer='bf8ee0b6-048a-4b76-bc43-eb4879efa0a6';
w.fetch=async(url,options={})=>{
 if(url.includes('/api/booking/catalog'))return {ok:true,json:async()=>({packages:[{selection:offer,title_es:'VIP',title_en:'VIP',admissions:4,max_guests:6}]})};
 if(url.endsWith('/flyers'))return {ok:true,json:async()=>({url:'https://entry.bikinibeachpty.com/api/website-events/flyers/12345678-1234-1234-1234-123456789012.webp'})};
 if(!options.body)return {ok:true,json:async()=>({events:structuredClone(events),sales_enabled:false,payments_connected:false})};
 const body=JSON.parse(options.body);writes.push(body);let result;if(body.action==='status'){result=events.find(e=>e.id===body.id);result.status=body.status;result.version++;}else{result={...body.event,version:body.expected_version+1};events=events.filter(e=>e.id!==result.id);events.push(result);}return {ok:true,json:async()=>({event:structuredClone(result),sales_enabled:false,payments_connected:false})};
};
w.eval(fs.readFileSync('website-events-ui.js','utf8'));
const settle=()=>new Promise(resolve=>setTimeout(resolve,0)),click=s=>w.document.querySelector(s).click(),set=(name,value)=>{const f=w.document.querySelector('[data-we-form]'),el=f.elements.namedItem(name);el.value=value;el.dispatchEvent(new w.Event('input',{bubbles:true}));};
(async()=>{
 await w.openWebsiteEventEditor();click('[data-we-edit="sample-event"]');await settle();
 set('day_pass_price_cents','37.50');set('bed:'+offer,'193.47');set('admissions:'+offer,'0');set('dateadmissions:2027-01-16:'+offer,'2');
 w.document.querySelector('[data-we-form]').dispatchEvent(new w.Event('submit',{bubbles:true,cancelable:true}));await settle();
 assert.equal(writes[0].event.day_pass_price_cents,3750,'Save must read values even while inputs are disabled');assert.equal(writes[0].event.bed_prices[offer],19347);assert.equal(writes[0].event.title_es,'Evento');assert.equal(writes[0].event.bed_admissions[offer],0);assert.equal(writes[0].event.date_prices['2027-01-16'].bed_admissions[offer],2);
 click('[data-we-add-promo]');const promo=w.document.querySelector('[data-we-promo]');assert(promo);promo.querySelector('[data-promo-field="title_es"]').value='Mujeres gratis';promo.querySelector('[data-promo-field="value"]').value='100';promo.querySelector('[data-promo-field="conditions_es"]').value='Verificar en la entrada';
 w.document.querySelector('[data-we-form]').dispatchEvent(new w.Event('submit',{bubbles:true,cancelable:true}));await settle();assert.equal(writes.at(-1).event.promotions[0].requires_verification,true);assert.equal(writes.at(-1).event.promotions[0].value,100);
 const file=w.document.querySelector('[data-we-file]');Object.defineProperty(file,'files',{value:[new w.File(['image'],'flyer.webp',{type:'image/webp'})]});file.dispatchEvent(new w.Event('change',{bubbles:true}));await settle();
 assert.match(w.document.querySelector('[name="flyer_url"]').value,/api\/website-events\/flyers/);
 assert.equal(w.document.querySelector('[name="day_pass_price_cents"]').value,'37.50');
 click('[data-we-delete]');await settle();assert.equal(events[0].status,'archived');assert.equal(w.document.querySelector('[data-we-edit="sample-event"]'),null);
 click('[data-we-archived]');click('[data-we-edit="sample-event"]');await settle();set('status','published');w.document.querySelector('[data-we-form]').dispatchEvent(new w.Event('submit',{bubbles:true,cancelable:true}));await settle();assert.equal(events[0].status,'published');
 click('[data-we-new]');await settle();set('title_es','Mi nuevo evento');assert.equal(w.document.querySelector('[name="id"]').value,'mi-nuevo-evento');
 click('[data-we-close]');w.profile=null;assert.equal(w.websiteEventsHTML(),'');await w.openWebsiteEventEditor();assert.equal(w.document.querySelector('#websiteEventsDialog'),null);
 console.log('PASS event management UI: protected access, loading/editing, prices preserved while saving, promotion conditions, flyer upload, archive/restore, generated event link and staff isolation.');w.close();
})().catch(error=>{console.error(error);w.close();process.exitCode=1});
