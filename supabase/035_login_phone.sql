-- 035: رقم الجوال كاملاً في إشعار الدخول الخاطئ وسجله وجرسه، ليتصل صاحب النظام بصاحب المشكلة. يُشغَّل بعد 034.
-- بقرار صاحب النظام (24-12-2026) بدل آخر 4 أرقام، مع أن الإشعار يظهر على الشاشة المقفلة. لصاحب النظام وحده، ويبقى بلا اسم ولا بريد ولا كلمة سر.
-- لا يغيّر الدخول ولا القفل ولا حدوده، ولا تُنشر أي دالة. ويمكن إعادة تشغيله بلا ضرر. ولا يُعاد تشغيل 033 أو 034 بعده.

-- chr(8206) علامة اتجاه مخفية تُبقي + على يسار الرقم داخل النص العربي
create or replace function private.push_sec_who(p_ident text, p_known boolean) returns text language sql immutable set search_path = '' as $$
  select case when p_ident ~ '^\d{8,}$' then 'رقم ' || case when p_known then '' else 'غير مسجّل ' end || chr(8206) || '+' || p_ident || chr(8206)
    else case when p_known then 'دخول بالبريد' else 'بريد غير مسجّل' end end $$;

-- كما في 033، والمثال بالشكل الجديد
create or replace function public.sa_login_alert_test() returns boolean
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if not exists (select 1 from private.push_sec_to() u where u.user_id = me) then raise exception 'فعّل الإشعارات على هذا الجهاز أولاً'; end if;
  insert into public.push_queue(user_id, kind, title, body, ref) values (me, 'sec', 'تجربة: قُفل الدخول بعد ' || private.push_sec_n(10), private.push_sec_who('96500000000', true) || ' · هذا مثال وليس محاولة حقيقية', 'sec:test:' || to_char(now(), 'YYYYMMDDHH24MI'))
  on conflict do nothing;
  if not found then raise exception 'أُرسل إشعار تجريبي قبل قليل. انتظر دقيقة ثم حاول'; end if;
  begin perform private.push_wake(); exception when others then raise warning 'push_wake: %', sqlerrm; end;
  return not private.push_quiet(me);
end $$;

-- كما في 034 ومعه phone. ويبقى last4 حتى تعمل نسخة الموقع السابقة المفتوحة على أي جهاز
drop function if exists public.sa_login_fails(int);
create function public.sa_login_fails(p_limit int default 300)
returns table(id bigint, at timestamptz, grp text, last4 text, known boolean, ua text, lock boolean, phone text)
language plpgsql stable security definer set search_path = '' as $$
declare prod boolean := coalesce((select c.v #>> '{}' from public.app_config c where c.k = 'security_mode'), '') = 'prod';
  fid int := case when prod then 5 else 10 end; fip int := case when prod then 25 else 60 end; win interval := case when prod then interval '15 minutes' else interval '5 minutes' end;
  salt text := coalesce((select c.v from public.push_config c where c.k = 'secret'), '');
begin
  if not exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_super_admin) then raise exception 'هذا لصاحب النظام فقط' using errcode = '42501'; end if;
  return query
  select a.id, a.at, left(encode(extensions.hmac(a.ident, salt, 'sha256'), 'hex'), 16), case when a.ident ~ '^\d{8,}$' then right(a.ident, 4) end, a.user_id is not null, a.ua,
    n.pair >= fid or n.ident >= fid * 5 or coalesce(i.c, 0) >= fip,
    case when a.ident ~ '^\d{8,}$' then a.ident end
  from (select x.* from public.login_attempts x where not x.ok and x.at > now() - interval '90 days' order by x.at desc, x.id desc limit least(greatest(coalesce(p_limit, 300), 1), 1000)) a
  cross join lateral (select count(*) filter (where case when a.device is not null then b.device = a.device when a.ip is not null then b.ip = a.ip else true end) pair, count(*) ident
    from public.login_attempts b where b.ident = a.ident and not b.ok and b.at > a.at - win and (b.at, b.id) <= (a.at, a.id)) n
  left join lateral (select count(*) c from public.login_attempts b where b.ip = a.ip and not b.ok and b.at > a.at - win and (b.at, b.id) <= (a.at, a.id)) i on a.ip is not null
  order by a.at desc, a.id desc;
end $$;
revoke all on function public.sa_login_fails(int) from public, anon;
grant execute on function public.sa_login_fails(int) to authenticated;
notify pgrst, 'reload schema';
