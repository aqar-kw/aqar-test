-- 036: «وصف النظام»: السطر الذي تحت اسم النظام في الشريط العلوي وشاشة الدخول، يغيّره صاحب النظام من لوحته ويسري على الجميع. يُشغَّل بعد 004.
-- يُحفظ في app_config بالمفتاح brand_sub. بلا قيمة = الوصف المكتوب في config.js (brandSub). إضافة فقط، ويمكن إعادة تشغيله بلا ضرر، ولا تُنشر أي دالة.

-- يُقرأ قبل الدخول، فهو متاح للجميع. يعيد هذا النص وحده ولا يقرأ أي إعداد آخر
create or replace function public.app_sub() returns text
language sql stable security definer set search_path = '' as $$
  select c.v #>> '{}' from public.app_config c where c.k = 'brand_sub' $$;

-- الحفظ لصاحب النظام وحده. نص فارغ = الرجوع إلى الوصف الافتراضي
create or replace function public.sa_app_sub(p_text text) returns text
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); t text := btrim(regexp_replace(coalesce(p_text, ''), '\s+', ' ', 'g'));
begin
  if not exists (select 1 from public.profiles p where p.id = me and p.is_super_admin) then raise exception 'هذا لصاحب النظام فقط' using errcode = '42501'; end if;
  if length(t) > 40 then raise exception 'الوصف 40 حرفاً على الأكثر'; end if;
  if t = '' then delete from public.app_config where k = 'brand_sub';
  else insert into public.app_config(k, v, updated_at) values ('brand_sub', to_jsonb(t), now()) on conflict (k) do update set v = excluded.v, updated_at = excluded.updated_at; end if;
  insert into public.audit_log(org_id, user_id, action, table_name, after) values (null, me, 'set_app_sub', 'app_config', jsonb_build_object('text', t));
  return nullif(t, '');
end $$;

revoke all on function public.app_sub(), public.sa_app_sub(text) from public, anon, authenticated;
grant execute on function public.app_sub() to anon, authenticated;
grant execute on function public.sa_app_sub(text) to authenticated;
