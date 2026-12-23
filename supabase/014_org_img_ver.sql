-- 0.14.4 (23-12-2026): بصمة صور المنشأة (الشعار والترويسة)، حتى لا تُنزَّل الصور مع كل دخول بل عند تغيّرها فقط.
-- دالة محسوبة تظهر كعمود img_ver في organizations، وتخضع لنفس صلاحيات قراءة المنشأة.
create or replace function public.img_ver(o public.organizations) returns text
language sql stable set search_path = '' as $$
  select md5(coalesce(o.logo_url, '') || '|' || coalesce(o.letterhead, '') || '|' || coalesce(o.letterhead_a5, ''))
$$;
revoke execute on function public.img_ver(public.organizations) from public, anon;
grant execute on function public.img_ver(public.organizations) to authenticated;
notify pgrst, 'reload schema';
