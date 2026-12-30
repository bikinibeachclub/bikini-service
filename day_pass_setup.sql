-- Stage 1: management-only draft pricing and checkout quotations. No paid tickets or public sale endpoints.
CREATE TABLE public.bikini_day_pass_config (
 id boolean PRIMARY KEY DEFAULT true CHECK(id),
 regular_price_cents integer CHECK(regular_price_cents BETWEEN 0 AND 10000000),
 weekdays integer[] NOT NULL DEFAULT ARRAY[0,6],
 includes_es text NOT NULL DEFAULT '' CHECK(length(includes_es)<=3000),
 includes_en text NOT NULL DEFAULT '' CHECK(length(includes_en)<=3000),
 terms_es text NOT NULL DEFAULT '' CHECK(length(terms_es)<=3000),
 terms_en text NOT NULL DEFAULT '' CHECK(length(terms_en)<=3000),
 version integer NOT NULL DEFAULT 1,
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 updated_by uuid
);
INSERT INTO public.bikini_day_pass_config(id) VALUES(true);
CREATE TABLE public.bikini_day_pass_dates (
 visit_date date PRIMARY KEY,
 title_es text NOT NULL DEFAULT '' CHECK(length(title_es)<=150),
 title_en text NOT NULL DEFAULT '' CHECK(length(title_en)<=150),
 price_cents integer CHECK(price_cents BETWEEN 0 AND 10000000),
 is_closed boolean NOT NULL DEFAULT false,
 includes_es text NOT NULL DEFAULT '' CHECK(length(includes_es)<=3000),
 includes_en text NOT NULL DEFAULT '' CHECK(length(includes_en)<=3000),
 version integer NOT NULL DEFAULT 1,
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 updated_by uuid
);
ALTER TABLE public.bikini_day_pass_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bikini_day_pass_dates ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.bikini_day_pass_config,public.bikini_day_pass_dates FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.bikini_day_pass_admin_catalog() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.staff_profiles WHERE id=auth.uid() AND active AND role IN ('owner','manager')) THEN RAISE EXCEPTION 'Management access required' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('name','Bikini Day Pass','sales_enabled',false,'stage','draft','today',(now() AT TIME ZONE 'America/Panama')::date,'config',(SELECT to_jsonb(c)-'updated_by' FROM public.bikini_day_pass_config c),'dates',COALESCE((SELECT jsonb_agg(to_jsonb(d)-'updated_by' ORDER BY visit_date) FROM public.bikini_day_pass_dates d WHERE visit_date>=(now() AT TIME ZONE 'America/Panama')::date),'[]'::jsonb));
END;$$;
CREATE FUNCTION public.bikini_day_pass_admin_save_settings(p_settings jsonb,p_expected_version integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE price numeric;days integer[];c public.bikini_day_pass_config;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.staff_profiles WHERE id=auth.uid() AND active AND role IN ('owner','manager')) THEN RAISE EXCEPTION 'Management access required' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(p_settings) IS DISTINCT FROM 'object' OR NOT(p_settings ?& ARRAY['regular_price_cents','weekdays','includes_es','includes_en','terms_es','terms_en']) THEN RAISE EXCEPTION 'Invalid settings'; END IF;
 IF p_settings->'regular_price_cents'<>'null'::jsonb THEN
  IF jsonb_typeof(p_settings->'regular_price_cents')<>'number' THEN RAISE EXCEPTION 'Invalid price'; END IF;
  price=(p_settings->>'regular_price_cents')::numeric;
  IF price<0 OR price>10000000 OR price<>trunc(price) THEN RAISE EXCEPTION 'Invalid price'; END IF;
 END IF;
 IF jsonb_typeof(p_settings->'weekdays') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Invalid weekdays'; END IF;
 IF jsonb_array_length(p_settings->'weekdays')>7 OR EXISTS(SELECT 1 FROM jsonb_array_elements(p_settings->'weekdays') v WHERE jsonb_typeof(v)<>'number' OR v::text!~'^[0-6]$') THEN RAISE EXCEPTION 'Invalid weekdays'; END IF;
 SELECT COALESCE(array_agg(DISTINCT value::text::integer ORDER BY value::text::integer),'{}'::integer[]) INTO days FROM jsonb_array_elements(p_settings->'weekdays');
 IF EXISTS(SELECT 1 FROM unnest(ARRAY['includes_es','includes_en','terms_es','terms_en']) k WHERE jsonb_typeof(p_settings->k) IS DISTINCT FROM 'string' OR length(p_settings->>k)>3000) THEN RAISE EXCEPTION 'Invalid description'; END IF;
 UPDATE public.bikini_day_pass_config SET regular_price_cents=price::integer,weekdays=days,includes_es=p_settings->>'includes_es',includes_en=p_settings->>'includes_en',terms_es=p_settings->>'terms_es',terms_en=p_settings->>'terms_en',version=version+1,updated_at=clock_timestamp(),updated_by=auth.uid() WHERE id=true AND version=p_expected_version RETURNING * INTO c;
 IF NOT FOUND THEN RAISE EXCEPTION 'Settings changed. Reload and try again.' USING ERRCODE='40001'; END IF;
 RETURN to_jsonb(c)-'updated_by';
END;$$;
CREATE FUNCTION public.bikini_day_pass_admin_save_date(p_visit_date date,p_date jsonb,p_expected_version integer DEFAULT NULL) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE price numeric;d public.bikini_day_pass_dates;existing public.bikini_day_pass_dates;today date=(now() AT TIME ZONE 'America/Panama')::date;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.staff_profiles WHERE id=auth.uid() AND active AND role IN ('owner','manager')) THEN RAISE EXCEPTION 'Management access required' USING ERRCODE='42501'; END IF;
 IF p_visit_date IS NULL OR p_visit_date<today OR p_visit_date>today+730 THEN RAISE EXCEPTION 'Invalid visit date'; END IF;
 IF jsonb_typeof(p_date) IS DISTINCT FROM 'object' OR NOT(p_date ?& ARRAY['price_cents','title_es','title_en','is_closed','includes_es','includes_en']) OR jsonb_typeof(p_date->'is_closed') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'Invalid date settings'; END IF;
 IF p_date->'price_cents'<>'null'::jsonb THEN
  IF jsonb_typeof(p_date->'price_cents')<>'number' THEN RAISE EXCEPTION 'Invalid price'; END IF;
  price=(p_date->>'price_cents')::numeric;
  IF price<0 OR price>10000000 OR price<>trunc(price) THEN RAISE EXCEPTION 'Invalid price'; END IF;
 END IF;
 IF EXISTS(SELECT 1 FROM unnest(ARRAY['title_es','title_en','includes_es','includes_en']) k WHERE jsonb_typeof(p_date->k) IS DISTINCT FROM 'string' OR length(p_date->>k)>CASE WHEN k LIKE 'title%' THEN 150 ELSE 3000 END) THEN RAISE EXCEPTION 'Invalid description'; END IF;
 SELECT * INTO existing FROM public.bikini_day_pass_dates WHERE visit_date=p_visit_date FOR UPDATE;
 IF FOUND THEN
  IF p_expected_version IS DISTINCT FROM existing.version THEN RAISE EXCEPTION 'Date changed. Reload and try again.' USING ERRCODE='40001'; END IF;
  UPDATE public.bikini_day_pass_dates SET title_es=p_date->>'title_es',title_en=p_date->>'title_en',price_cents=price::integer,is_closed=(p_date->>'is_closed')::boolean,includes_es=p_date->>'includes_es',includes_en=p_date->>'includes_en',version=version+1,updated_at=clock_timestamp(),updated_by=auth.uid() WHERE visit_date=p_visit_date RETURNING * INTO d;
 ELSE
  IF p_expected_version IS NOT NULL THEN RAISE EXCEPTION 'Date changed. Reload and try again.' USING ERRCODE='40001'; END IF;
  BEGIN
   INSERT INTO public.bikini_day_pass_dates(visit_date,title_es,title_en,price_cents,is_closed,includes_es,includes_en,updated_by) VALUES(p_visit_date,p_date->>'title_es',p_date->>'title_en',price::integer,(p_date->>'is_closed')::boolean,p_date->>'includes_es',p_date->>'includes_en',auth.uid()) RETURNING * INTO d;
  EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'Date changed. Reload and try again.' USING ERRCODE='40001'; END;
 END IF;
 RETURN to_jsonb(d)-'updated_by';
END;$$;
CREATE FUNCTION public.bikini_day_pass_admin_quote(p_visit_date date,p_quantity integer) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE c public.bikini_day_pass_config;d public.bikini_day_pass_dates;price integer;has_date boolean;today date=(now() AT TIME ZONE 'America/Panama')::date;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.staff_profiles WHERE id=auth.uid() AND active AND role IN ('owner','manager')) THEN RAISE EXCEPTION 'Management access required' USING ERRCODE='42501'; END IF;
 IF p_visit_date IS NULL OR p_visit_date<today OR p_visit_date>today+730 OR p_quantity IS NULL OR p_quantity<1 OR p_quantity>20 THEN RAISE EXCEPTION 'Invalid date or quantity'; END IF;
 SELECT * INTO c FROM public.bikini_day_pass_config;
 SELECT * INTO d FROM public.bikini_day_pass_dates WHERE visit_date=p_visit_date;has_date=FOUND;
 IF has_date AND d.is_closed OR NOT has_date AND NOT(extract(dow FROM p_visit_date)::integer=ANY(c.weekdays)) THEN RAISE EXCEPTION 'This date is closed'; END IF;
 price=COALESCE(d.price_cents,c.regular_price_cents);
 IF price IS NULL THEN RAISE EXCEPTION 'Set a price for this date first'; END IF;
 RETURN jsonb_build_object('mode','preview','purchasable',false,'visit_date',p_visit_date,'quantity',p_quantity,'unit_price_cents',price,'total_cents',price*p_quantity,'title_es',COALESCE(NULLIF(d.title_es,''),'Bikini Day Pass'),'title_en',COALESCE(NULLIF(d.title_en,''),'Bikini Day Pass'),'includes_es',COALESCE(NULLIF(d.includes_es,''),c.includes_es),'includes_en',COALESCE(NULLIF(d.includes_en,''),c.includes_en),'terms_es',c.terms_es,'terms_en',c.terms_en,'special_date',has_date,'config_version',c.version,'date_version',d.version);
END;$$;
REVOKE ALL ON FUNCTION public.bikini_day_pass_admin_catalog(),public.bikini_day_pass_admin_save_settings(jsonb,integer),public.bikini_day_pass_admin_save_date(date,jsonb,integer),public.bikini_day_pass_admin_quote(date,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.bikini_day_pass_admin_catalog(),public.bikini_day_pass_admin_save_settings(jsonb,integer),public.bikini_day_pass_admin_save_date(date,jsonb,integer),public.bikini_day_pass_admin_quote(date,integer) TO authenticated;
