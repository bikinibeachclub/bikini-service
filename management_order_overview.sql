-- Read-only, bounded management queue. Customer credentials and pickup tokens are never returned.
CREATE OR REPLACE FUNCTION public.bikini_management_orders(p_status text DEFAULT NULL,p_limit integer DEFAULT 50,p_offset integer DEFAULT 0)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE result jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.staff_profiles WHERE id=auth.uid() AND active AND role IN ('owner','manager')) THEN
  RAISE EXCEPTION 'Management access required' USING ERRCODE='42501';
 END IF;
 IF p_limit IS NULL OR p_limit<1 OR p_limit>100 OR p_offset IS NULL OR p_offset<0 OR p_offset>10000 THEN
  RAISE EXCEPTION 'Invalid page';
 END IF;
 IF p_status IS NOT NULL AND p_status NOT IN ('pending','accepted','preparing','awaiting_bohio','ready','completed','cancelled') THEN
  RAISE EXCEPTION 'Invalid status';
 END IF;
 WITH page AS (
  SELECT o.id,o.order_number,o.channel,o.status,o.total,o.created_at,o.is_training,o.delivery_location
  FROM public.orders o WHERE p_status IS NULL OR o.status=p_status
  ORDER BY o.created_at DESC,o.id DESC LIMIT p_limit+1 OFFSET p_offset
 ), visible AS (
  SELECT * FROM page ORDER BY created_at DESC,id DESC LIMIT p_limit
 )
 SELECT jsonb_build_object('orders',COALESCE((SELECT jsonb_agg(to_jsonb(v)||jsonb_build_object('items',COALESCE((SELECT jsonb_agg(jsonb_build_object('product_name',i.product_name,'quantity',i.quantity,'station',i.station,'status',i.status) ORDER BY i.id) FROM public.order_items i WHERE i.order_id=v.id),'[]'::jsonb)) ORDER BY v.created_at DESC,v.id DESC) FROM visible v),'[]'::jsonb),'has_more',(SELECT count(*)>p_limit FROM page)) INTO result;
 RETURN result;
END;
$$;
REVOKE ALL ON FUNCTION public.bikini_management_orders(text,integer,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.bikini_management_orders(text,integer,integer) TO authenticated;
COMMENT ON FUNCTION public.bikini_management_orders(text,integer,integer) IS 'Read-only manager/owner order overview; no customer identity, pickup token or credentials.';
