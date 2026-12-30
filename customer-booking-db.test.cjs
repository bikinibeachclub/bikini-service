const fs=require('fs'),path=require('path'),assert=require('node:assert/strict'),{randomUUID}=require('node:crypto'),{PGlite}=require('@electric-sql/pglite');
(async()=>{const db=new PGlite();await db.exec(`CREATE ROLE anon;CREATE ROLE authenticated;CREATE SCHEMA auth;CREATE SCHEMA bikini_private;CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql AS $$SELECT NULLIF(current_setting('test.uid',true),'')::uuid$$;CREATE TABLE public.staff_profiles(id uuid,active boolean,role text);INSERT INTO staff_profiles VALUES('00000000-0000-0000-0000-000000000001',true,'owner'),('00000000-0000-0000-0000-000000000002',true,'bar'),('00000000-0000-0000-0000-000000000003',false,'manager');CREATE TABLE public.vip_beds(id integer PRIMARY KEY,code text,name text,active boolean);INSERT INTO public.vip_beds SELECT n,CASE WHEN n>6 THEN 'BBC-PTY-' ELSE 'BBC-VIP-' END||n,CASE WHEN n>6 THEN 'Party Cama ' ELSE 'Cama VIP ' END||n,true FROM generate_series(1,13) n;CREATE TABLE public.vip_sessions(id uuid DEFAULT gen_random_uuid(),bed_id integer,active boolean NOT NULL,opened_at timestamptz NOT NULL DEFAULT now(),expires_at timestamptz,service_date date NOT NULL,is_training boolean NOT NULL DEFAULT false);CREATE TABLE public.activity_logs(staff_id uuid,action text,entity_type text,entity_id text,details jsonb);`);

 await db.exec(fs.readFileSync(path.join(__dirname,'bed_sales_setup.sql'),'utf8'));
 await db.exec(fs.readFileSync(path.join(__dirname,'day_pass_setup.sql'),'utf8'));
 await db.exec(fs.readFileSync(path.join(__dirname,'customer_booking_setup.sql'),'utf8'));
 const rpc=async(name,args=[])=>{const values=args.map((_,i)=>'$'+(i+1)).join(',');return(await db.query('SELECT public.bikini_booking_'+name+'('+values+') r',args)).rows[0].r;};
 const uid=async n=>db.query("SELECT set_config('test.uid',$1,false)",['00000000-0000-0000-0000-'+String(n).padStart(12,'0')]);
 await uid(1);const day=(await db.query("SELECT (now() AT TIME ZONE 'America/Panama')::date::text d")).rows[0].d;
 let offers=(await db.query('SELECT * FROM public.bikini_bed_offers WHERE is_package')).rows;
 for(const o of offers)await db.query('UPDATE public.bikini_bed_offers SET price_cents=$1,included_admissions=$2,weekdays=ARRAY[]::integer[] WHERE id=$3',[o.kind==='vip'?17500:9500,o.kind==='vip'?4:2,o.id]);
 const vip=offers.find(o=>o.kind==='vip').id,party=offers.find(o=>o.kind==='party').id;
 const second=(await db.query("INSERT INTO public.bikini_bed_offers(kind,is_package,name_es,name_en,price_cents,included_admissions,weekdays) VALUES('vip',true,'Ultimate','Ultimate',25000,4,'{}') RETURNING id")).rows[0].id;
 let c=await rpc('catalog',[day]);assert.equal(c.sales_enabled,false);assert.equal(c.payments_connected,false);assert.equal(c.packages.length,3);assert.equal(c.day_pass.price_cents,null);
 await assert.rejects(rpc('preview',[null,day,1]),/price has not/);await db.exec('UPDATE public.bikini_day_pass_config SET regular_price_cents=1500');
 const pass=await rpc('preview',[null,day,3]);assert.equal(pass.total_cents,4500);assert.equal(pass.admissions,3);assert.equal(pass.purchasable,false);
 const q=await rpc('preview',[vip,day,1]);assert.equal(q.admissions,4);assert.equal(q.available_beds,5);assert(!('allocation_bed_id' in q));assert.equal(q.schedule_configured,false,'Unscheduled draft is visibly a test simulation');assert.equal(q.guest_limit_configured,false,'Included admissions never invent physical capacity');
 await assert.rejects(rpc('preview',[vip,day,2]),/one bed package/);
 const reserve=(id,offer,versions)=>rpc('test_reserve',[id,offer,day,1,versions]);
 const req=randomUUID(),first=await reserve(req,vip,q.versions);assert.equal(first.snapshot.charged_cents,0);assert.equal(first.snapshot.source,'customer_booking');assert.equal(first.snapshot.allocation_bed_id,1);assert.deepEqual(await reserve(req,vip,q.versions),first);await assert.rejects(reserve(req,party,q.versions),/another test booking/);
 for(let i=1;i<5;i++){const id=i%2?vip:second,p=await rpc('preview',[id,day,1]);await reserve(randomUUID(),id,p.versions);}
 await assert.rejects(rpc('preview',[second,day,1]),/No beds available/);assert.equal((await db.query("SELECT count(*)::int n FROM public.bikini_bed_test_bookings WHERE bed_id=6")).rows[0].n,0,'Playa is never allocated, even if its sales inventory flag is enabled');
 await assert.rejects(db.query('SELECT public.bikini_bed_sales_admin_cancel_test($1,1)',[first.bed_booking_id]),/Customer booking/);
 const cancelled=await rpc('test_cancel',[req,1]);assert.equal(cancelled.status,'cancelled');assert.equal((await reserve(req,vip,q.versions)).status,'cancelled');assert.equal((await rpc('preview',[vip,day,1])).available_beds,1);
 const pq=await rpc('preview',[party,day,1]);assert.equal(pq.available_beds,7);assert.equal(pq.admissions,2);
 const d=(await db.query("INSERT INTO public.bikini_bed_offer_dates(offer_id,visit_date,price_cents,title_es) VALUES($1,$2,30000,'Event') RETURNING version",[vip,day])).rows[0];assert.equal((await rpc('preview',[vip,day,1])).total_cents,30000);
 await assert.rejects(reserve(randomUUID(),vip,q.versions),/Price or settings/);
 await db.query('UPDATE public.bikini_bed_offer_dates SET is_closed=true WHERE offer_id=$1',[vip]);await assert.rejects(rpc('preview',[vip,day,1]),/closed/);
 const badDate='2000-01-01';await assert.rejects(rpc('catalog',[badDate]),/Invalid visit/);
 for(const n of [2,3,99]){await uid(n);await assert.rejects(rpc('test_list'),/Management access/);await assert.rejects(rpc('test_receipt',[req]),/Management access/);await assert.rejects(rpc('test_cancel',[req,2]),/Management access/);}
 const permissions=(await db.query("SELECT has_table_privilege('authenticated','public.bikini_booking_test_requests','insert') w,has_function_privilege('anon','public.bikini_booking_test_reserve(uuid,uuid,date,integer,jsonb)','execute') a,has_function_privilege('anon','bikini_private.booking_preview(uuid,date,integer)','execute') p,has_function_privilege('anon','public.bikini_booking_preview(uuid,date,integer)','execute') read_only")).rows[0];assert.equal(permissions.w,false);assert.equal(permissions.a,false);assert.equal(permissions.p,false);assert.equal(permissions.read_only,true);
 assert.equal((await db.query('SELECT count(*)::int n FROM public.vip_sessions')).rows[0].n,0);
 await db.close();console.log('PASS customer booking DB: public read-only preview, event pricing/closures, draft simulation labels, fixed included admissions, combined five-bed VIP stock, Playa exclusion, Party inventory, version checks, request recovery/cancellation, coordinated-cancel guard, unchanged operational sessions and role/grant checks.');
})().catch(e=>{console.error(e.message,e.stack);process.exitCode=1;});
