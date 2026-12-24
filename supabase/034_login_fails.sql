-- 034: سجل محاولات الدخول الخاطئة في لوحة صاحب النظام وجرسه. يُشغَّل بعد 033.
-- قراءة فقط، لصاحب النظام وحده، وبلا رقم كامل ولا بريد ولا اسم: آخر 4 أرقام من الجوال. ويمكن إعادة تشغيله بلا ضرر.
-- أحدث المحاولات من آخر 90 يوماً (ما قبلها يُحذف في دالة accounts).
--   grp    يجمع محاولات الحساب الواحد في الجرس، وهو بصمة لا يُعرف منها الرقم
--   lock   هل بلغت المحاولة حد القفل؟ بحدود وضع الأمان الحالي (نفس الأعداد في push_login_fail وفي دالة accounts)
create or replace function public.sa_login_fails(p_limit int default 300)
returns table(id bigint, at timestamptz, grp text, last4 text, known boolean, ua text, lock boolean)
language plpgsql stable security definer set search_path = '' as $$
declare prod boolean := coalesce((select c.v #>> '{}' from public.app_config c where c.k = 'security_mode'), '') = 'prod';
  fid int := case when prod then 5 else 10 end; fip int := case when prod then 25 else 60 end; win interval := case when prod then interval '15 minutes' else interval '5 minutes' end;
  salt text := coalesce((select c.v from public.push_config c where c.k = 'secret'), '');
begin
  if not exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_super_admin) then raise exception 'هذا لصاحب النظام فقط' using errcode = '42501'; end if;
  return query
  select a.id, a.at, left(encode(extensions.hmac(a.ident, salt, 'sha256'), 'hex'), 16), case when a.ident ~ '^\d{8,}$' then right(a.ident, 4) end, a.user_id is not null, a.ua,
    n.pair >= fid or n.ident >= fid * 5 or coalesce(i.c, 0) >= fip
  from (select x.* from public.login_attempts x where not x.ok and x.at > now() - interval '90 days' order by x.at desc, x.id desc limit least(greatest(coalesce(p_limit, 300), 1), 1000)) a
  cross join lateral (select count(*) filter (where case when a.device is not null then b.device = a.device when a.ip is not null then b.ip = a.ip else true end) pair, count(*) ident
    from public.login_attempts b where b.ident = a.ident and not b.ok and b.at > a.at - win and (b.at, b.id) <= (a.at, a.id)) n
  left join lateral (select count(*) c from public.login_attempts b where b.ip = a.ip and not b.ok and b.at > a.at - win and (b.at, b.id) <= (a.at, a.id)) i on a.ip is not null
  order by a.at desc, a.id desc;
end $$;
revoke all on function public.sa_login_fails(int) from public, anon;
grant execute on function public.sa_login_fails(int) to authenticated;
notify pgrst, 'reload schema';
