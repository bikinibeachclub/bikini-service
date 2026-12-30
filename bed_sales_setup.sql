-- Management-only bed offers and isolated test reservations. Public sales remain OFF.
CREATE TABLE public.bikini_bed_inventory (
 bed_id integer PRIMARY KEY REFERENCES public.vip_beds(id),
 kind text NOT NULL CHECK(kind IN ('vip','party')),
 enabled boolean NOT NULL DEFAULT true,
 capacity integer CHECK(capacity BETWEEN 1 AND 100),
 version integer NOT NULL DEFAULT 1,
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),updated_by uuid
);
INSERT INTO public.bikini_bed_inventory(bed_id,kind) SELECT id,CASE WHEN code LIKE 'BBC-PTY-%' THEN 'party' ELSE 'vip' END FROM public.vip_beds;
CREATE TABLE public.bikini_bed_offers (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),template_key text UNIQUE,
 kind text NOT NULL CHECK(kind IN ('vip','party')),is_package boolean NOT NULL,
 name_es text NOT NULL CHECK(length(name_es)<=150),name_en text NOT NULL CHECK(length(name_en)<=150),
 price_cents integer CHECK(price_cents BETWEEN 0 AND 10000000),
 max_guests integer CHECK(max_guests BETWEEN 1 AND 100),included_admissions integer CHECK(included_admissions BETWEEN 0 AND 100),
 includes_es text NOT NULL DEFAULT '' CHECK(length(includes_es)<=3000),includes_en text NOT NULL DEFAULT '' CHECK(length(includes_en)<=3000),
 terms_es text NOT NULL DEFAULT '' CHECK(length(terms_es)<=3000),terms_en text NOT NULL DEFAULT '' CHECK(length(terms_en)<=3000),
 weekdays integer[] NOT NULL DEFAULT ARRAY[0,6],enabled boolean NOT NULL DEFAULT false,
 version integer NOT NULL DEFAULT 1,updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),updated_by uuid
);
INSERT INTO public.bikini_bed_offers(template_key,kind,is_package,name_es,name_en) VALUES
 ('vip-bed','vip',false,'Cama VIP','VIP Bed'),('party-bed','party',false,'Party Bed','Party Bed'),
 ('experience-vip','vip',true,'Bikini Experience · VIP','Bikini Experience · VIP'),('experience-party','party',true,'Bikini Experience · Party','Bikini Experience · Party');
CREATE TABLE public.bikini_bed_offer_dates (
 offer_id uuid NOT NULL REFERENCES public.bikini_bed_offers(id),visit_date date NOT NULL,
 price_cents integer CHECK(price_cents BETWEEN 0 AND 10000000),is_closed boolean NOT NULL DEFAULT false,
 title_es text NOT NULL DEFAULT '' CHECK(length(title_es)<=150),title_en text NOT NULL DEFAULT '' CHECK(length(title_en)<=150),
 version integer NOT NULL DEFAULT 1,updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),updated_by uuid,
 PRIMARY KEY(offer_id,visit_date)
);
CREATE TABLE public.bikini_bed_blocks (
 bed_id integer NOT NULL REFERENCES public.vip_beds(id),visit_date date NOT NULL,blocked boolean NOT NULL,
 reason text NOT NULL DEFAULT '' CHECK(length(reason)<=300),version integer NOT NULL DEFAULT 1,
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),updated_by uuid,PRIMARY KEY(bed_id,visit_date)
);
CREATE TABLE public.bikini_bed_test_bookings (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),request_id uuid NOT NULL UNIQUE,actor uuid NOT NULL,
 bed_id integer NOT NULL REFERENCES public.vip_beds(id),offer_id uuid NOT NULL REFERENCES public.bikini_bed_offers(id),
 visit_date date NOT NULL,guests integer NOT NULL CHECK(guests BETWEEN 1 AND 100),
 status text NOT NULL DEFAULT 'reserved' CHECK(status IN ('reserved','cancelled')),
 snapshot jsonb NOT NULL,version integer NOT NULL DEFAULT 1,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),cancelled_at timestamptz,cancelled_by uuid
);
CREATE UNIQUE INDEX bikini_bed_test_one_per_date ON public.bikini_bed_test_bookings(bed_id,visit_date) WHERE status='reserved';
CREATE INDEX bikini_bed_test_bed_id ON public.bikini_bed_test_bookings(bed_id);
CREATE INDEX bikini_bed_test_offer_id ON public.bikini_bed_test_bookings(offer_id);
CREATE INDEX bikini_bed_test_visit_date ON public.bikini_bed_test_bookings(visit_date);
ALTER TABLE public.bikini_bed_inventory ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bikini_bed_offers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bikini_bed_offer_dates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bikini_bed_blocks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bikini_bed_test_bookings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.bikini_bed_inventory,public.bikini_bed_offers,public.bikini_bed_offer_dates,public.bikini_bed_blocks,public.bikini_bed_test_bookings FROM PUBLIC,anon,authenticated;

CREATE FUNCTION bikini_private.bed_sales_manager() RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.staff_profiles WHERE id=auth.uid() AND active AND role IN ('owner','manager')) THEN RAISE EXCEPTION 'Management access required' USING ERRCODE='42501';END IF;
 RETURN auth.uid();
END;$$;
REVOKE ALL ON FUNCTION bikini_private.bed_sales_manager() FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.bikini_bed_sales_admin_catalog() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 PERFORM bikini_private.bed_sales_manager();
 RETURN jsonb_build_object('sales_enabled',false,'mode','testing','today',(now() AT TIME ZONE 'America/Panama')::date,
  'beds',COALESCE((SELECT jsonb_agg((to_jsonb(i)-'updated_by')||jsonb_build_object('name',b.name,'active',b.active) ORDER BY i.bed_id) FROM public.bikini_bed_inventory i JOIN public.vip_beds b ON b.id=i.bed_id),'[]'::jsonb),
  'offers',COALESCE((SELECT jsonb_agg(to_jsonb(o)-'updated_by' ORDER BY kind,is_package,name_es) FROM public.bikini_bed_offers o),'[]'::jsonb),
  'dates',COALESCE((SELECT jsonb_agg(to_jsonb(d)-'updated_by' ORDER BY visit_date) FROM public.bikini_bed_offer_dates d WHERE visit_date>=(now() AT TIME ZONE 'America/Panama')::date),'[]'::jsonb),
  'blocks',COALESCE((SELECT jsonb_agg(to_jsonb(b)-'updated_by' ORDER BY visit_date,bed_id) FROM public.bikini_bed_blocks b WHERE visit_date>=(now() AT TIME ZONE 'America/Panama')::date),'[]'::jsonb),
  'bookings',COALESCE((SELECT jsonb_agg(to_jsonb(b)-ARRAY['actor','request_id','cancelled_by'] ORDER BY created_at DESC) FROM public.bikini_bed_test_bookings b WHERE visit_date>=(now() AT TIME ZONE 'America/Panama')::date),'[]'::jsonb));
END;$$;

CREATE FUNCTION public.bikini_bed_sales_admin_save_offer(p_id uuid,p_offer jsonb,p_expected_version integer) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_actor uuid=bikini_private.bed_sales_manager();o public.bikini_bed_offers;price numeric;maximum integer;admissions integer;days integer[];k text;
BEGIN
 IF jsonb_typeof(p_offer) IS DISTINCT FROM 'object' OR NOT(p_offer ?& ARRAY['kind','is_package','name_es','name_en','price_cents','max_guests','included_admissions','includes_es','includes_en','terms_es','terms_en','weekdays','enabled']) OR p_offer->>'kind' NOT IN ('vip','party') OR jsonb_typeof(p_offer->'enabled') IS DISTINCT FROM 'boolean' OR jsonb_typeof(p_offer->'is_package') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'Invalid offer';END IF;
 FOREACH k IN ARRAY ARRAY['name_es','name_en','includes_es','includes_en','terms_es','terms_en'] LOOP
  IF jsonb_typeof(p_offer->k) IS DISTINCT FROM 'string' OR length(p_offer->>k)>(CASE WHEN k LIKE 'name%' THEN 150 ELSE 3000 END) THEN RAISE EXCEPTION 'Invalid description';END IF;
 END LOOP;
 IF btrim(p_offer->>'name_es')='' AND btrim(p_offer->>'name_en')='' THEN RAISE EXCEPTION 'Offer name required';END IF;
 IF p_offer->'price_cents'<>'null'::jsonb THEN
  IF jsonb_typeof(p_offer->'price_cents')<>'number' THEN RAISE EXCEPTION 'Invalid price';END IF;
  price=(p_offer->>'price_cents')::numeric;IF price<>trunc(price) OR price<0 OR price>10000000 THEN RAISE EXCEPTION 'Invalid price';END IF;
 END IF;
 IF p_offer->'max_guests'<>'null'::jsonb THEN
  IF jsonb_typeof(p_offer->'max_guests')<>'number' OR p_offer->>'max_guests'!~'^[0-9]+$' THEN RAISE EXCEPTION 'Invalid guest limit';END IF;
  maximum=(p_offer->>'max_guests')::integer;IF maximum<1 OR maximum>100 THEN RAISE EXCEPTION 'Invalid guest limit';END IF;
 END IF;
 IF p_offer->'included_admissions'<>'null'::jsonb THEN
  IF jsonb_typeof(p_offer->'included_admissions')<>'number' OR p_offer->>'included_admissions'!~'^[0-9]+$' THEN RAISE EXCEPTION 'Invalid admissions';END IF;
  admissions=(p_offer->>'included_admissions')::integer;IF admissions<0 OR admissions>100 OR admissions>maximum THEN RAISE EXCEPTION 'Invalid admissions';END IF;
 END IF;
 IF jsonb_typeof(p_offer->'weekdays') IS DISTINCT FROM 'array' OR jsonb_array_length(p_offer->'weekdays')>7 THEN RAISE EXCEPTION 'Invalid weekdays';END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(p_offer->'weekdays') x WHERE jsonb_typeof(x)<>'number' OR x::text!~'^[0-6]$') THEN RAISE EXCEPTION 'Invalid weekdays';END IF;
 SELECT COALESCE(array_agg(DISTINCT value::text::integer ORDER BY value::text::integer),'{}'::integer[]) INTO days FROM jsonb_array_elements(p_offer->'weekdays');
 IF p_id IS NULL THEN
  IF p_expected_version IS NOT NULL THEN RAISE EXCEPTION 'Reload offers';END IF;
  INSERT INTO public.bikini_bed_offers(kind,is_package,name_es,name_en,price_cents,max_guests,included_admissions,includes_es,includes_en,terms_es,terms_en,weekdays,enabled,updated_by)
  VALUES(p_offer->>'kind',(p_offer->>'is_package')::boolean,p_offer->>'name_es',p_offer->>'name_en',price::integer,maximum,admissions,p_offer->>'includes_es',p_offer->>'includes_en',p_offer->>'terms_es',p_offer->>'terms_en',days,(p_offer->>'enabled')::boolean,v_actor) RETURNING * INTO o;
 ELSE
  UPDATE public.bikini_bed_offers SET kind=p_offer->>'kind',is_package=(p_offer->>'is_package')::boolean,name_es=p_offer->>'name_es',name_en=p_offer->>'name_en',price_cents=price::integer,max_guests=maximum,included_admissions=admissions,includes_es=p_offer->>'includes_es',includes_en=p_offer->>'includes_en',terms_es=p_offer->>'terms_es',terms_en=p_offer->>'terms_en',weekdays=days,enabled=(p_offer->>'enabled')::boolean,version=version+1,updated_at=clock_timestamp(),updated_by=v_actor WHERE id=p_id AND version=p_expected_version RETURNING * INTO o;
  IF NOT FOUND THEN RAISE EXCEPTION 'Offer changed. Reload and try again.' USING ERRCODE='40001';END IF;
 END IF;
 RETURN to_jsonb(o)-'updated_by';
END;$$;

CREATE FUNCTION public.bikini_bed_sales_admin_save_bed(p_bed_id integer,p_enabled boolean,p_capacity integer,p_expected_version integer) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_actor uuid=bikini_private.bed_sales_manager();b public.bikini_bed_inventory;
BEGIN
 IF p_enabled IS NULL OR p_capacity IS NOT NULL AND(p_capacity<1 OR p_capacity>100) THEN RAISE EXCEPTION 'Invalid bed settings';END IF;
 UPDATE public.bikini_bed_inventory SET enabled=p_enabled,capacity=p_capacity,version=version+1,updated_at=clock_timestamp(),updated_by=v_actor WHERE bed_id=p_bed_id AND version=p_expected_version RETURNING * INTO b;
 IF NOT FOUND THEN RAISE EXCEPTION 'Bed changed. Reload and try again.' USING ERRCODE='40001';END IF;RETURN to_jsonb(b)-'updated_by';
END;$$;

CREATE FUNCTION public.bikini_bed_sales_admin_save_date(p_offer_id uuid,p_visit_date date,p_rate jsonb,p_expected_version integer) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_actor uuid=bikini_private.bed_sales_manager();price numeric;d public.bikini_bed_offer_dates;k text;
BEGIN
 IF p_visit_date IS NULL OR p_visit_date<(now() AT TIME ZONE 'America/Panama')::date OR p_visit_date>(now() AT TIME ZONE 'America/Panama')::date+730 OR jsonb_typeof(p_rate) IS DISTINCT FROM 'object' OR NOT(p_rate ?& ARRAY['price_cents','is_closed','title_es','title_en']) OR jsonb_typeof(p_rate->'is_closed') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'Invalid event date';END IF;
 FOREACH k IN ARRAY ARRAY['title_es','title_en'] LOOP IF jsonb_typeof(p_rate->k) IS DISTINCT FROM 'string' OR length(p_rate->>k)>150 THEN RAISE EXCEPTION 'Invalid event name';END IF;END LOOP;
 IF p_rate->'price_cents'<>'null'::jsonb THEN IF jsonb_typeof(p_rate->'price_cents')<>'number' THEN RAISE EXCEPTION 'Invalid price';END IF;price=(p_rate->>'price_cents')::numeric;IF price<>trunc(price) OR price<0 OR price>10000000 THEN RAISE EXCEPTION 'Invalid price';END IF;END IF;
 PERFORM 1 FROM public.bikini_bed_offers WHERE id=p_offer_id FOR UPDATE;
 SELECT * INTO d FROM public.bikini_bed_offer_dates WHERE offer_id=p_offer_id AND visit_date=p_visit_date FOR UPDATE;
 IF FOUND THEN
  IF d.version IS DISTINCT FROM p_expected_version THEN RAISE EXCEPTION 'Event price changed. Reload.' USING ERRCODE='40001';END IF;
  UPDATE public.bikini_bed_offer_dates SET price_cents=price::integer,is_closed=(p_rate->>'is_closed')::boolean,title_es=p_rate->>'title_es',title_en=p_rate->>'title_en',version=version+1,updated_at=clock_timestamp(),updated_by=v_actor WHERE offer_id=p_offer_id AND visit_date=p_visit_date RETURNING * INTO d;
 ELSE
  IF p_expected_version IS NOT NULL THEN RAISE EXCEPTION 'Event price changed. Reload.' USING ERRCODE='40001';END IF;
  BEGIN INSERT INTO public.bikini_bed_offer_dates(offer_id,visit_date,price_cents,is_closed,title_es,title_en,updated_by) VALUES(p_offer_id,p_visit_date,price::integer,(p_rate->>'is_closed')::boolean,p_rate->>'title_es',p_rate->>'title_en',v_actor) RETURNING * INTO d;
  EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'Event price changed. Reload.' USING ERRCODE='40001';END;
 END IF;RETURN to_jsonb(d)-'updated_by';
END;$$;

CREATE FUNCTION public.bikini_bed_sales_admin_block(p_bed_id integer,p_visit_date date,p_blocked boolean,p_reason text,p_expected_version integer) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_actor uuid=bikini_private.bed_sales_manager();b public.bikini_bed_blocks;
BEGIN
 IF p_visit_date IS NULL OR p_visit_date<(now() AT TIME ZONE 'America/Panama')::date OR p_visit_date>(now() AT TIME ZONE 'America/Panama')::date+730 OR p_blocked IS NULL OR p_reason IS NULL OR length(p_reason)>300 THEN RAISE EXCEPTION 'Invalid block';END IF;
 PERFORM 1 FROM public.vip_beds WHERE id=p_bed_id FOR UPDATE;
 SELECT * INTO b FROM public.bikini_bed_blocks WHERE bed_id=p_bed_id AND visit_date=p_visit_date FOR UPDATE;
 IF FOUND THEN
  IF b.version IS DISTINCT FROM p_expected_version THEN RAISE EXCEPTION 'Block changed. Reload.' USING ERRCODE='40001';END IF;
  UPDATE public.bikini_bed_blocks SET blocked=p_blocked,reason=p_reason,version=version+1,updated_at=clock_timestamp(),updated_by=v_actor WHERE bed_id=p_bed_id AND visit_date=p_visit_date RETURNING * INTO b;
 ELSE
  IF p_expected_version IS NOT NULL THEN RAISE EXCEPTION 'Block changed. Reload.' USING ERRCODE='40001';END IF;
  BEGIN INSERT INTO public.bikini_bed_blocks(bed_id,visit_date,blocked,reason,updated_by) VALUES(p_bed_id,p_visit_date,p_blocked,p_reason,v_actor) RETURNING * INTO b;
  EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'Block changed. Reload.' USING ERRCODE='40001';END;
 END IF;RETURN to_jsonb(b)-'updated_by';
END;$$;

CREATE FUNCTION bikini_private.bed_sales_quote(p_offer_id uuid,p_bed_id integer,p_visit_date date,p_guests integer) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE o public.bikini_bed_offers;b public.bikini_bed_inventory;d public.bikini_bed_offer_dates;bed_name text;price integer;capacity integer;has_date boolean;today date=(now() AT TIME ZONE 'America/Panama')::date;
BEGIN
 PERFORM bikini_private.bed_sales_manager();
 IF p_visit_date IS NULL OR p_visit_date<today OR p_visit_date>today+730 OR p_guests IS NULL OR p_guests<1 OR p_guests>100 THEN RAISE EXCEPTION 'Invalid date or guests';END IF;
 SELECT * INTO o FROM public.bikini_bed_offers WHERE id=p_offer_id;IF NOT FOUND OR NOT o.enabled THEN RAISE EXCEPTION 'Offer is disabled';END IF;
 SELECT i.* INTO b FROM public.bikini_bed_inventory i JOIN public.vip_beds v ON v.id=i.bed_id WHERE i.bed_id=p_bed_id AND i.enabled AND v.active;
 IF NOT FOUND OR b.kind<>o.kind THEN RAISE EXCEPTION 'Choose an available bed of the matching type';END IF;
 SELECT name INTO bed_name FROM public.vip_beds WHERE id=p_bed_id;
 capacity=LEAST(COALESCE(o.max_guests,b.capacity),COALESCE(b.capacity,o.max_guests));
 IF capacity IS NULL OR o.included_admissions IS NULL THEN RAISE EXCEPTION 'Configure guest capacity and included admissions first';END IF;
 IF p_guests>capacity OR o.included_admissions>capacity THEN RAISE EXCEPTION 'Guest count exceeds this bed or package limit';END IF;
 SELECT * INTO d FROM public.bikini_bed_offer_dates WHERE offer_id=p_offer_id AND visit_date=p_visit_date;has_date=FOUND;
 IF has_date AND d.is_closed OR NOT has_date AND NOT(extract(dow FROM p_visit_date)::integer=ANY(o.weekdays)) THEN RAISE EXCEPTION 'Offer unavailable on this date';END IF;
 price=COALESCE(d.price_cents,o.price_cents);IF price IS NULL THEN RAISE EXCEPTION 'Configure a price for this date first';END IF;
 IF EXISTS(SELECT 1 FROM public.bikini_bed_blocks WHERE bed_id=p_bed_id AND visit_date=p_visit_date AND blocked) OR EXISTS(SELECT 1 FROM public.bikini_bed_test_bookings WHERE bed_id=p_bed_id AND visit_date=p_visit_date AND status='reserved') THEN RAISE EXCEPTION 'Bed unavailable on this date';END IF;
 IF EXISTS(SELECT 1 FROM public.vip_sessions WHERE bed_id=p_bed_id AND active AND NOT is_training AND (expires_at IS NULL OR expires_at>clock_timestamp()) AND (service_date=p_visit_date OR opened_at<((p_visit_date+1)::timestamp AT TIME ZONE 'America/Panama') AND COALESCE(expires_at,'infinity'::timestamptz)>(p_visit_date::timestamp AT TIME ZONE 'America/Panama'))) THEN RAISE EXCEPTION 'Bed has an active VIP service session';END IF;
 RETURN jsonb_build_object('mode','preview','sales_enabled',false,'purchasable',false,'offer_id',o.id,'bed_id',b.bed_id,'bed_name',bed_name,'kind',o.kind,'is_package',o.is_package,'name_es',o.name_es,'name_en',o.name_en,'visit_date',p_visit_date,'guests',p_guests,'max_guests',capacity,'included_admissions',o.included_admissions,'total_cents',price,'includes_es',o.includes_es,'includes_en',o.includes_en,'terms_es',o.terms_es,'terms_en',o.terms_en,'event_es',d.title_es,'event_en',d.title_en,'versions',jsonb_build_object('offer',o.version,'bed',b.version,'date',d.version));
END;$$;
REVOKE ALL ON FUNCTION bikini_private.bed_sales_quote(uuid,integer,date,integer) FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.bikini_bed_sales_admin_quote(p_offer_id uuid,p_bed_id integer,p_visit_date date,p_guests integer) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN RETURN bikini_private.bed_sales_quote(p_offer_id,p_bed_id,p_visit_date,p_guests);END;$$;

CREATE FUNCTION public.bikini_bed_sales_admin_test_reserve(p_request_id uuid,p_offer_id uuid,p_bed_id integer,p_visit_date date,p_guests integer,p_expected jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_actor uuid=bikini_private.bed_sales_manager();r public.bikini_bed_test_bookings;q jsonb;
BEGIN
 IF p_request_id IS NULL THEN RAISE EXCEPTION 'Request reference required';END IF;
 PERFORM 1 FROM public.vip_beds WHERE id=p_bed_id FOR UPDATE;
 SELECT * INTO r FROM public.bikini_bed_test_bookings WHERE request_id=p_request_id;
 IF FOUND THEN
  IF r.actor<>v_actor OR r.offer_id IS DISTINCT FROM p_offer_id OR r.bed_id IS DISTINCT FROM p_bed_id OR r.visit_date IS DISTINCT FROM p_visit_date OR r.guests IS DISTINCT FROM p_guests THEN RAISE EXCEPTION 'Request belongs to another test booking';END IF;
  RETURN jsonb_build_object('mode','test','sales_enabled',false,'charged_cents',0,'booking',to_jsonb(r)-ARRAY['actor','request_id','cancelled_by']);
 END IF;
 PERFORM 1 FROM public.bikini_bed_offers WHERE id=p_offer_id FOR SHARE;
 PERFORM 1 FROM public.bikini_bed_inventory WHERE bed_id=p_bed_id FOR SHARE;
 PERFORM 1 FROM public.bikini_bed_offer_dates WHERE offer_id=p_offer_id AND visit_date=p_visit_date FOR SHARE;
 q=bikini_private.bed_sales_quote(p_offer_id,p_bed_id,p_visit_date,p_guests);
 IF p_expected IS DISTINCT FROM q->'versions' THEN RAISE EXCEPTION 'Price or settings changed. Preview again before reserving.' USING ERRCODE='40001';END IF;
 INSERT INTO public.bikini_bed_test_bookings(request_id,actor,bed_id,offer_id,visit_date,guests,snapshot) VALUES(p_request_id,v_actor,p_bed_id,p_offer_id,p_visit_date,p_guests,q) RETURNING * INTO r;
 INSERT INTO public.activity_logs(staff_id,action,entity_type,entity_id,details) VALUES(v_actor,'bed_test_reserved','bed_test_booking',r.id::text,jsonb_build_object('bed_id',p_bed_id,'visit_date',p_visit_date,'is_test',true));
 RETURN jsonb_build_object('mode','test','sales_enabled',false,'charged_cents',0,'booking',to_jsonb(r)-ARRAY['actor','request_id','cancelled_by']);
END;$$;

CREATE FUNCTION public.bikini_bed_sales_admin_cancel_test(p_booking_id uuid,p_expected_version integer) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_actor uuid=bikini_private.bed_sales_manager();r public.bikini_bed_test_bookings;
BEGIN
 SELECT * INTO r FROM public.bikini_bed_test_bookings WHERE id=p_booking_id FOR UPDATE;IF NOT FOUND THEN RAISE EXCEPTION 'Test booking not found';END IF;
 IF r.status='cancelled' THEN RETURN to_jsonb(r)-ARRAY['actor','request_id','cancelled_by'];END IF;
 IF r.version IS DISTINCT FROM p_expected_version THEN RAISE EXCEPTION 'Booking changed. Reload.' USING ERRCODE='40001';END IF;
 UPDATE public.bikini_bed_test_bookings SET status='cancelled',version=version+1,cancelled_at=clock_timestamp(),cancelled_by=v_actor WHERE id=p_booking_id RETURNING * INTO r;
 INSERT INTO public.activity_logs(staff_id,action,entity_type,entity_id,details) VALUES(v_actor,'bed_test_cancelled','bed_test_booking',r.id::text,'{"is_test":true}'::jsonb);
 RETURN to_jsonb(r)-ARRAY['actor','request_id','cancelled_by'];
END;$$;

REVOKE ALL ON FUNCTION public.bikini_bed_sales_admin_catalog(),public.bikini_bed_sales_admin_save_offer(uuid,jsonb,integer),public.bikini_bed_sales_admin_save_bed(integer,boolean,integer,integer),public.bikini_bed_sales_admin_save_date(uuid,date,jsonb,integer),public.bikini_bed_sales_admin_block(integer,date,boolean,text,integer),public.bikini_bed_sales_admin_quote(uuid,integer,date,integer),public.bikini_bed_sales_admin_test_reserve(uuid,uuid,integer,date,integer,jsonb),public.bikini_bed_sales_admin_cancel_test(uuid,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.bikini_bed_sales_admin_catalog(),public.bikini_bed_sales_admin_save_offer(uuid,jsonb,integer),public.bikini_bed_sales_admin_save_bed(integer,boolean,integer,integer),public.bikini_bed_sales_admin_save_date(uuid,date,jsonb,integer),public.bikini_bed_sales_admin_block(integer,date,boolean,text,integer),public.bikini_bed_sales_admin_quote(uuid,integer,date,integer),public.bikini_bed_sales_admin_test_reserve(uuid,uuid,integer,date,integer,jsonb),public.bikini_bed_sales_admin_cancel_test(uuid,integer) TO authenticated;
