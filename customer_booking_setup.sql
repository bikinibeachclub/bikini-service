-- Customer-shaped booking previews and management-only TEST confirmation.
-- Real payments, public reservations and live admission issuance remain unavailable.
CREATE TABLE public.bikini_booking_test_requests (
 request_id uuid PRIMARY KEY, actor uuid NOT NULL, offer_id uuid REFERENCES public.bikini_bed_offers(id),
 bed_booking_id uuid REFERENCES public.bikini_bed_test_bookings(id),
 visit_date date NOT NULL, quantity integer NOT NULL CHECK(quantity BETWEEN 1 AND 20),
 status text NOT NULL DEFAULT 'reserved' CHECK(status IN ('reserved','cancelled')),
 snapshot jsonb NOT NULL, version integer NOT NULL DEFAULT 1,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),cancelled_at timestamptz
);
CREATE INDEX bikini_booking_test_offer ON public.bikini_booking_test_requests(offer_id);
CREATE INDEX bikini_booking_test_bed ON public.bikini_booking_test_requests(bed_booking_id);
CREATE INDEX bikini_booking_test_date ON public.bikini_booking_test_requests(visit_date,created_at DESC);
ALTER TABLE public.bikini_booking_test_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.bikini_booking_test_requests FROM PUBLIC,anon,authenticated;

CREATE FUNCTION bikini_private.booking_preview(p_offer_id uuid,p_visit_date date,p_quantity integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE o public.bikini_bed_offers;d public.bikini_bed_offer_dates;c public.bikini_day_pass_config;dd public.bikini_day_pass_dates;
 price integer;admissions integer;reserved_capacity integer;available integer;chosen integer;scheduled boolean;inventory jsonb;
 today date=(now() AT TIME ZONE 'America/Panama')::date;
BEGIN
 IF p_visit_date IS NULL OR p_visit_date<today OR p_visit_date>today+730 OR p_quantity IS NULL OR p_quantity<1 OR p_quantity>20 THEN RAISE EXCEPTION 'Invalid visit date or quantity';END IF;
 IF p_offer_id IS NULL THEN
  SELECT * INTO c FROM public.bikini_day_pass_config;SELECT * INTO dd FROM public.bikini_day_pass_dates WHERE visit_date=p_visit_date;
  IF dd.is_closed THEN RAISE EXCEPTION 'This date is closed';END IF;
  price=COALESCE(dd.price_cents,c.regular_price_cents);IF price IS NULL THEN RAISE EXCEPTION 'Day Pass price has not been configured';END IF;
  scheduled=dd.visit_date IS NOT NULL OR extract(dow FROM p_visit_date)::integer=ANY(c.weekdays);
  RETURN jsonb_build_object('mode','preview','sales_enabled',false,'purchasable',false,'selection','day_pass','offer_id',NULL,'kind','day_pass','visit_date',p_visit_date,'quantity',p_quantity,'admissions',p_quantity,'unit_price_cents',price,'total_cents',price*p_quantity,'title_es',COALESCE(NULLIF(dd.title_es,''),'Bikini Day Pass'),'title_en',COALESCE(NULLIF(dd.title_en,''),'Bikini Day Pass'),'includes_es',COALESCE(NULLIF(dd.includes_es,''),c.includes_es),'includes_en',COALESCE(NULLIF(dd.includes_en,''),c.includes_en),'terms_es',c.terms_es,'terms_en',c.terms_en,'schedule_configured',scheduled,'versions',jsonb_build_object('config',c.version,'date',dd.version));
 END IF;
 IF p_quantity<>1 THEN RAISE EXCEPTION 'Choose one bed package per reservation';END IF;
 SELECT * INTO o FROM public.bikini_bed_offers WHERE id=p_offer_id;IF NOT FOUND THEN RAISE EXCEPTION 'Package not found';END IF;
 SELECT * INTO d FROM public.bikini_bed_offer_dates WHERE offer_id=p_offer_id AND visit_date=p_visit_date;
 IF d.is_closed THEN RAISE EXCEPTION 'This package is closed on this date';END IF;
 price=COALESCE(d.price_cents,o.price_cents);admissions=o.included_admissions;
 IF price IS NULL THEN RAISE EXCEPTION 'Package price has not been configured';END IF;
 IF admissions IS NULL OR admissions<0 OR admissions>20 OR o.max_guests IS NOT NULL AND admissions>o.max_guests THEN RAISE EXCEPTION 'Configure included admissions and guest limits first';END IF;
 -- Bed capacity and admission entitlement are separate. Drafts with no capacity
 -- still reserve a physical bed, and never invent an included entry.
 reserved_capacity=COALESCE(o.max_guests,GREATEST(1,admissions));
 scheduled=d.visit_date IS NOT NULL OR extract(dow FROM p_visit_date)::integer=ANY(o.weekdays);
 SELECT count(*)::integer,min(i.bed_id) INTO available,chosen FROM public.bikini_bed_inventory i JOIN public.vip_beds b ON b.id=i.bed_id
 WHERE i.kind=o.kind AND i.enabled AND b.active AND (o.kind<>'vip' OR i.bed_id BETWEEN 1 AND 5)
 AND (i.capacity IS NULL OR i.capacity>=reserved_capacity)
 AND NOT EXISTS(SELECT 1 FROM public.bikini_bed_blocks x WHERE x.bed_id=i.bed_id AND x.visit_date=p_visit_date AND x.blocked)
 AND NOT EXISTS(SELECT 1 FROM public.bikini_bed_test_bookings r WHERE r.bed_id=i.bed_id AND r.visit_date=p_visit_date AND r.status='reserved')
 AND NOT EXISTS(SELECT 1 FROM public.vip_sessions s WHERE s.bed_id=i.bed_id AND s.active AND NOT s.is_training AND (s.expires_at IS NULL OR s.expires_at>clock_timestamp()) AND (s.service_date=p_visit_date OR s.opened_at<((p_visit_date+1)::timestamp AT TIME ZONE 'America/Panama') AND COALESCE(s.expires_at,'infinity'::timestamptz)>(p_visit_date::timestamp AT TIME ZONE 'America/Panama')));
 IF available=0 THEN RAISE EXCEPTION 'No beds available on this date in the test inventory';END IF;
 SELECT jsonb_agg(jsonb_build_array(bed_id,version) ORDER BY bed_id) INTO inventory FROM public.bikini_bed_inventory WHERE kind=o.kind AND (o.kind<>'vip' OR bed_id BETWEEN 1 AND 5);
 RETURN jsonb_build_object('mode','preview','sales_enabled',false,'purchasable',false,'selection',o.id::text,'offer_id',o.id,'kind',o.kind,'visit_date',p_visit_date,'quantity',1,'admissions',admissions,'reserved_capacity',reserved_capacity,'max_guests',o.max_guests,'unit_price_cents',price,'total_cents',price,'title_es',o.name_es,'title_en',o.name_en,'includes_es',o.includes_es,'includes_en',o.includes_en,'terms_es',o.terms_es,'terms_en',o.terms_en,'schedule_configured',scheduled,'offer_enabled',o.enabled,'guest_limit_configured',o.max_guests IS NOT NULL,'available_beds',available,'allocation_bed_id',chosen,'versions',jsonb_build_object('offer',o.version,'date',d.version,'inventory',inventory));
END;$$;
REVOKE ALL ON FUNCTION bikini_private.booking_preview(uuid,date,integer) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.bikini_booking_preview(p_offer_id uuid,p_visit_date date,p_quantity integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN RETURN bikini_private.booking_preview(p_offer_id,p_visit_date,p_quantity)-'allocation_bed_id';END;$$;
REVOKE ALL ON FUNCTION public.bikini_booking_preview(uuid,date,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.bikini_booking_preview(uuid,date,integer) TO anon,authenticated;

CREATE FUNCTION public.bikini_booking_catalog(p_visit_date date) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE today date=(now() AT TIME ZONE 'America/Panama')::date;
BEGIN
 IF p_visit_date IS NULL OR p_visit_date<today OR p_visit_date>today+730 THEN RAISE EXCEPTION 'Invalid visit date';END IF;
 RETURN jsonb_build_object('today',today,'visit_date',p_visit_date,'mode','testing','sales_enabled',false,'payments_connected',false,'day_pass',
 (SELECT jsonb_build_object('selection','day_pass','title_es','Bikini Day Pass','title_en','Bikini Day Pass','price_cents',COALESCE(d.price_cents,c.regular_price_cents),'booked_quantity',(SELECT COALESCE(sum(r.quantity),0)::integer FROM public.bikini_booking_test_requests r WHERE r.offer_id IS NULL AND r.visit_date=p_visit_date AND r.status='reserved'),'stock_remaining',NULL,'closed',COALESCE(d.is_closed,false),'includes_es',COALESCE(NULLIF(d.includes_es,''),c.includes_es),'includes_en',COALESCE(NULLIF(d.includes_en,''),c.includes_en)) FROM public.bikini_day_pass_config c LEFT JOIN public.bikini_day_pass_dates d ON d.visit_date=p_visit_date),
 'packages',COALESCE((SELECT jsonb_agg(jsonb_build_object('selection',o.id,'kind',o.kind,'is_package',o.is_package,'booked_quantity',(SELECT count(*)::integer FROM public.bikini_bed_test_bookings r WHERE r.offer_id=o.id AND r.visit_date=p_visit_date AND r.status='reserved'),'stock_remaining',(SELECT count(*)::integer FROM public.bikini_bed_inventory i JOIN public.vip_beds b ON b.id=i.bed_id
 WHERE i.kind=o.kind AND i.enabled AND b.active AND (o.kind<>'vip' OR i.bed_id BETWEEN 1 AND 5)
 AND (i.capacity IS NULL OR i.capacity>=COALESCE(o.max_guests,GREATEST(1,o.included_admissions)))
 AND NOT EXISTS(SELECT 1 FROM public.bikini_bed_blocks x WHERE x.bed_id=i.bed_id AND x.visit_date=p_visit_date AND x.blocked)
 AND NOT EXISTS(SELECT 1 FROM public.bikini_bed_test_bookings r WHERE r.bed_id=i.bed_id AND r.visit_date=p_visit_date AND r.status='reserved')
 AND NOT EXISTS(SELECT 1 FROM public.vip_sessions v WHERE v.bed_id=i.bed_id AND v.active AND NOT v.is_training AND (v.expires_at IS NULL OR v.expires_at>clock_timestamp()) AND (v.service_date=p_visit_date OR v.opened_at<((p_visit_date+1)::timestamp AT TIME ZONE 'America/Panama') AND COALESCE(v.expires_at,'infinity'::timestamptz)>(p_visit_date::timestamp AT TIME ZONE 'America/Panama')))),'title_es',o.name_es,'title_en',o.name_en,'price_cents',COALESCE(d.price_cents,o.price_cents),'admissions',o.included_admissions,'max_guests',o.max_guests,'includes_es',o.includes_es,'includes_en',o.includes_en,'terms_es',o.terms_es,'terms_en',o.terms_en,'closed',COALESCE(d.is_closed,false),'offer_enabled',o.enabled) ORDER BY o.kind,o.price_cents DESC NULLS LAST,o.id) FROM public.bikini_bed_offers o LEFT JOIN public.bikini_bed_offer_dates d ON d.offer_id=o.id AND d.visit_date=p_visit_date),'[]'::jsonb));
END;$$;
REVOKE ALL ON FUNCTION public.bikini_booking_catalog(date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.bikini_booking_catalog(date) TO anon,authenticated;

CREATE FUNCTION public.bikini_booking_test_receipt(p_request_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE r public.bikini_booking_test_requests;
BEGIN PERFORM bikini_private.bed_sales_manager();SELECT * INTO r FROM public.bikini_booking_test_requests WHERE request_id=p_request_id;IF NOT FOUND THEN RAISE EXCEPTION 'Test booking not found';END IF;RETURN to_jsonb(r);END;$$;

CREATE FUNCTION public.bikini_booking_test_reserve(p_request_id uuid,p_offer_id uuid,p_visit_date date,p_quantity integer,p_expected jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor_id uuid=bikini_private.bed_sales_manager();r public.bikini_booking_test_requests;q jsonb;b public.bikini_bed_test_bookings;k text;
BEGIN
 IF p_request_id IS NULL THEN RAISE EXCEPTION 'Request reference required';END IF;
 -- One request lock covers Day Pass and beds, including simultaneous retries.
 PERFORM pg_advisory_xact_lock(hashtextextended(p_request_id::text,0));
 SELECT * INTO r FROM public.bikini_booking_test_requests WHERE request_id=p_request_id;
 IF FOUND THEN
  IF r.actor<>actor_id OR r.offer_id IS DISTINCT FROM p_offer_id OR r.visit_date IS DISTINCT FROM p_visit_date OR r.quantity IS DISTINCT FROM p_quantity THEN RAISE EXCEPTION 'Request already belongs to another test booking';END IF;
  RETURN to_jsonb(r);
 END IF;
 IF p_offer_id IS NOT NULL THEN
  SELECT kind INTO k FROM public.bikini_bed_offers WHERE id=p_offer_id;
  -- Stable pool lock order also coordinates with the original bed-test workflow.
  PERFORM v.id FROM public.vip_beds v JOIN public.bikini_bed_inventory i ON i.bed_id=v.id WHERE i.kind=k AND (k<>'vip' OR v.id BETWEEN 1 AND 5) ORDER BY v.id FOR UPDATE OF v;
  PERFORM 1 FROM public.bikini_bed_offers WHERE id=p_offer_id FOR SHARE;
  PERFORM 1 FROM public.bikini_bed_inventory WHERE kind=k ORDER BY bed_id FOR SHARE;
  PERFORM 1 FROM public.bikini_bed_offer_dates WHERE offer_id=p_offer_id AND visit_date=p_visit_date FOR SHARE;
 ELSE
  PERFORM 1 FROM public.bikini_day_pass_config FOR SHARE;
  PERFORM 1 FROM public.bikini_day_pass_dates WHERE visit_date=p_visit_date FOR SHARE;
 END IF;
 q=bikini_private.booking_preview(p_offer_id,p_visit_date,p_quantity);
 IF p_expected IS DISTINCT FROM q->'versions' THEN RAISE EXCEPTION 'Price or settings changed. Preview again.' USING ERRCODE='40001';END IF;
 q=q||jsonb_build_object('source','customer_booking','request_id',p_request_id,'charged_cents',0);
 IF p_offer_id IS NOT NULL THEN
  INSERT INTO public.bikini_bed_test_bookings(request_id,actor,bed_id,offer_id,visit_date,guests,snapshot)
  VALUES(p_request_id,actor_id,(q->>'allocation_bed_id')::integer,p_offer_id,p_visit_date,(q->>'reserved_capacity')::integer,q||jsonb_build_object('bed_name',CASE WHEN k='vip' THEN 'VIP · Camas 1–5' ELSE 'Party Bed' END,'name_es',q->>'title_es','name_en',q->>'title_en')) RETURNING * INTO b;
 END IF;
 INSERT INTO public.bikini_booking_test_requests(request_id,actor,offer_id,bed_booking_id,visit_date,quantity,snapshot) VALUES(p_request_id,actor_id,p_offer_id,b.id,p_visit_date,p_quantity,q) RETURNING * INTO r;
 INSERT INTO public.activity_logs(staff_id,action,entity_type,entity_id,details) VALUES(actor_id,'customer_booking_test_reserved','booking_test',r.request_id::text,jsonb_build_object('is_test',true,'visit_date',p_visit_date));
 RETURN to_jsonb(r);
END;$$;

CREATE FUNCTION public.bikini_booking_test_cancel(p_request_id uuid,p_expected_version integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor_id uuid=bikini_private.bed_sales_manager();r public.bikini_booking_test_requests;
BEGIN
 SELECT * INTO r FROM public.bikini_booking_test_requests WHERE request_id=p_request_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Test booking not found';END IF;
 IF r.status='cancelled' THEN RETURN to_jsonb(r);END IF;
 IF r.version IS DISTINCT FROM p_expected_version THEN RAISE EXCEPTION 'Booking changed. Reload.' USING ERRCODE='40001';END IF;
 UPDATE public.bikini_bed_test_bookings SET status='cancelled',version=version+1,cancelled_at=clock_timestamp(),cancelled_by=actor_id WHERE id=r.bed_booking_id AND status='reserved';
 UPDATE public.bikini_booking_test_requests SET status='cancelled',version=version+1,cancelled_at=clock_timestamp() WHERE request_id=p_request_id RETURNING * INTO r;
 INSERT INTO public.activity_logs(staff_id,action,entity_type,entity_id,details) VALUES(actor_id,'customer_booking_test_cancelled','booking_test',r.request_id::text,'{"is_test":true}'::jsonb);
 RETURN to_jsonb(r);
END;$$;

CREATE FUNCTION public.bikini_booking_test_list() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN PERFORM bikini_private.bed_sales_manager();RETURN COALESCE((SELECT jsonb_agg(to_jsonb(r)-'actor' ORDER BY created_at DESC) FROM (SELECT * FROM public.bikini_booking_test_requests ORDER BY created_at DESC LIMIT 100) r),'[]'::jsonb);END;$$;
REVOKE ALL ON FUNCTION public.bikini_booking_test_reserve(uuid,uuid,date,integer,jsonb),public.bikini_booking_test_receipt(uuid),public.bikini_booking_test_cancel(uuid,integer),public.bikini_booking_test_list() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.bikini_booking_test_reserve(uuid,uuid,date,integer,jsonb),public.bikini_booking_test_receipt(uuid),public.bikini_booking_test_cancel(uuid,integer),public.bikini_booking_test_list() TO authenticated;

-- Package admission cancellation must use the coordinated entry API.
CREATE OR REPLACE FUNCTION public.bikini_bed_sales_admin_cancel_test(p_booking_id uuid,p_expected_version integer) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_actor uuid=bikini_private.bed_sales_manager();r public.bikini_bed_test_bookings;
BEGIN
 SELECT * INTO r FROM public.bikini_bed_test_bookings WHERE id=p_booking_id FOR UPDATE;IF NOT FOUND THEN RAISE EXCEPTION 'Test booking not found';END IF;
 IF r.snapshot->>'source'='customer_booking' THEN RAISE EXCEPTION 'Cancel this test in Customer booking so its admission QRs are revoked first';END IF;
 IF r.status='cancelled' THEN RETURN to_jsonb(r)-ARRAY['actor','request_id','cancelled_by'];END IF;
 IF r.version IS DISTINCT FROM p_expected_version THEN RAISE EXCEPTION 'Booking changed. Reload.' USING ERRCODE='40001';END IF;
 UPDATE public.bikini_bed_test_bookings SET status='cancelled',version=version+1,cancelled_at=clock_timestamp(),cancelled_by=v_actor WHERE id=p_booking_id RETURNING * INTO r;
 INSERT INTO public.activity_logs(staff_id,action,entity_type,entity_id,details) VALUES(v_actor,'bed_test_cancelled','bed_test_booking',r.id::text,'{"is_test":true}'::jsonb);
 RETURN to_jsonb(r)-ARRAY['actor','request_id','cancelled_by'];
END;$$;

-- Event prices/inclusions can be configured independently of regular defaults.
-- This read-only endpoint exposes stock/terms, never allocation IDs or writes.
CREATE OR REPLACE FUNCTION public.bikini_booking_bed_availability(p_offer_id uuid,p_visit_date date) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE o public.bikini_bed_offers;d public.bikini_bed_offer_dates;
 price integer;admissions integer;reserved_capacity integer;available integer;chosen integer;scheduled boolean;inventory jsonb;
 today date=(now() AT TIME ZONE 'America/Panama')::date;
BEGIN
 IF p_visit_date IS NULL OR p_visit_date<today OR p_visit_date>today+730 THEN RAISE EXCEPTION 'Invalid visit date or quantity';END IF;
 IF p_offer_id IS NULL THEN RAISE EXCEPTION 'Choose a bed package';END IF;
 SELECT * INTO o FROM public.bikini_bed_offers WHERE id=p_offer_id;IF NOT FOUND THEN RAISE EXCEPTION 'Package not found';END IF;
 SELECT * INTO d FROM public.bikini_bed_offer_dates WHERE offer_id=p_offer_id AND visit_date=p_visit_date;
 IF d.is_closed THEN RAISE EXCEPTION 'This package is closed on this date';END IF;
 price=COALESCE(d.price_cents,o.price_cents);admissions=o.included_admissions;
 -- Bed capacity and admission entitlement are separate. Drafts with no capacity
 -- still reserve a physical bed, and never invent an included entry.
 reserved_capacity=COALESCE(o.max_guests,GREATEST(1,admissions));
 scheduled=d.visit_date IS NOT NULL OR extract(dow FROM p_visit_date)::integer=ANY(o.weekdays);
 SELECT count(*)::integer,min(i.bed_id) INTO available,chosen FROM public.bikini_bed_inventory i JOIN public.vip_beds b ON b.id=i.bed_id
 WHERE i.kind=o.kind AND i.enabled AND b.active AND (o.kind<>'vip' OR i.bed_id BETWEEN 1 AND 5)
 AND (i.capacity IS NULL OR i.capacity>=reserved_capacity)
 AND NOT EXISTS(SELECT 1 FROM public.bikini_bed_blocks x WHERE x.bed_id=i.bed_id AND x.visit_date=p_visit_date AND x.blocked)
 AND NOT EXISTS(SELECT 1 FROM public.bikini_bed_test_bookings r WHERE r.bed_id=i.bed_id AND r.visit_date=p_visit_date AND r.status='reserved')
 AND NOT EXISTS(SELECT 1 FROM public.vip_sessions s WHERE s.bed_id=i.bed_id AND s.active AND NOT s.is_training AND (s.expires_at IS NULL OR s.expires_at>clock_timestamp()) AND (s.service_date=p_visit_date OR s.opened_at<((p_visit_date+1)::timestamp AT TIME ZONE 'America/Panama') AND COALESCE(s.expires_at,'infinity'::timestamptz)>(p_visit_date::timestamp AT TIME ZONE 'America/Panama')));
 IF available=0 THEN RAISE EXCEPTION 'No beds available on this date in the test inventory';END IF;
 SELECT jsonb_agg(jsonb_build_array(bed_id,version) ORDER BY bed_id) INTO inventory FROM public.bikini_bed_inventory WHERE kind=o.kind AND (o.kind<>'vip' OR bed_id BETWEEN 1 AND 5);
 RETURN jsonb_build_object('mode','preview','sales_enabled',false,'purchasable',false,'selection',o.id::text,'offer_id',o.id,'kind',o.kind,'visit_date',p_visit_date,'quantity',1,'admissions',admissions,'reserved_capacity',reserved_capacity,'max_guests',o.max_guests,'unit_price_cents',price,'total_cents',price,'title_es',o.name_es,'title_en',o.name_en,'includes_es',o.includes_es,'includes_en',o.includes_en,'terms_es',o.terms_es,'terms_en',o.terms_en,'schedule_configured',scheduled,'offer_enabled',o.enabled,'guest_limit_configured',o.max_guests IS NOT NULL,'available_beds',available,'versions',jsonb_build_object('offer',o.version,'date',d.version,'inventory',inventory));
END;$$;
REVOKE ALL ON FUNCTION public.bikini_booking_bed_availability(uuid,date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.bikini_booking_bed_availability(uuid,date) TO anon,authenticated;
