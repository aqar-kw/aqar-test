-- 033: إشعار صاحب النظام على جهازه بمحاولات الدخول الخاطئة. يختار من لوحته: كل محاولة، عند القفل فقط (الافتراضي)، ملخص يومي، إيقاف.
-- يحتاج 031 (الطابور والمجدول) ودالة push المنشورة كما هي. بلا رسوم، ولا يغيّر الدخول نفسه ولا القفل.
-- يمكن إعادة تشغيله بلا ضرر.
-- النص بلا اسم ولا كلمة سر ولا رقم كامل: آخر 4 أرقام فقط، لأنه يظهر على شاشة الجهاز المقفلة.

-- إيقاظ دالة الإرسال إن وُجد ما يُرسل (كانت آخر push_run، وصارت وحدها ليُرسل الفوري بلا انتظار المجدول)
create or replace function private.push_wake() returns void language plpgsql security definer set search_path = '' as $$
declare url text; sec text;
begin
  if not exists (select 1 from public.push_queue q where q.sent_at is null and not private.push_quiet(q.user_id)) then return; end if;
  select c.v into url from public.push_config c where c.k = 'url'; select c.v into sec from public.push_config c where c.k = 'secret';
  if url is null then return; end if;
  execute 'select net.http_post(url := $1, headers := $2, body := $3)' using url, jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', sec), '{"action":"send"}'::jsonb;
end $$;

create or replace function private.push_sec_mode() returns text language sql stable set search_path = '' as $$
  select coalesce((select c.v #>> '{}' from public.app_config c where c.k = 'login_alert' and c.v #>> '{}' in ('all','lock','day','off')), 'lock') $$;
-- صاحب النظام الذي فعّل الإشعارات على جهاز ما زال داخلاً
create or replace function private.push_sec_to() returns table(user_id uuid) language sql stable set search_path = '' as $$
  select p.id from public.profiles p where p.is_super_admin
    and exists (select 1 from public.account_push a join auth.sessions s on s.id = a.session_id where a.user_id = p.id) $$;
create or replace function private.push_sec_who(p_ident text, p_known boolean) returns text language sql immutable set search_path = '' as $$
  select case when p_ident ~ '^\d{8,}$' then 'رقم ' || case when p_known then '' else 'غير مسجّل ' end || 'ينتهي بـ ' || right(p_ident, 4)
    else case when p_known then 'دخول بالبريد' else 'بريد غير مسجّل' end end $$;
create or replace function private.push_sec_n(n int) returns text language sql immutable set search_path = '' as $$
  select private.push_cnt(n, 'محاولة خاطئة واحدة', 'محاولتان خاطئتان', 'محاولات خاطئة', 'محاولة خاطئة') $$;

-- مع كل محاولة خاطئة. الحدود هي نفسها MODES في دالة accounts: من غيّرها هناك يغيّرها هنا. وأي خطأ هنا لا يوقف الدخول ولا القفل
create or replace function private.push_login_fail() returns trigger language plpgsql security definer set search_path = '' as $$
declare m text := private.push_sec_mode(); prod boolean; fid int; fip int; win int; since timestamptz; n1 int; n2 int; n3 int := 0;
  k text; t text; b text; who text; c int := 0;
begin
  begin
    if m not in ('all', 'lock') or not exists (select 1 from private.push_sec_to()) then return null; end if;
    prod := coalesce((select x.v #>> '{}' from public.app_config x where x.k = 'security_mode'), '') = 'prod';
    fid := case when prod then 5 else 10 end; fip := case when prod then 25 else 60 end; win := case when prod then 15 else 5 end;
    since := now() - make_interval(mins => win); who := private.push_sec_who(new.ident, new.user_id is not null);
    select count(*) filter (where case when new.device is not null then a.device = new.device when new.ip is not null then a.ip = new.ip else true end), count(*)
      into n1, n2 from public.login_attempts a where a.ident = new.ident and not a.ok and a.at >= since;
    if new.ip is not null then select count(*) into n3 from public.login_attempts a where a.ip = new.ip and not a.ok and a.at >= since; end if;
    if n1 >= fid or n2 >= fid * 5 then
      k := 'sec:lock:' || md5(new.ident); t := 'قُفل الدخول بعد ' || private.push_sec_n(case when n1 >= fid then n1 else n2 end); b := who || ' · القفل ' || win || ' دقيقة';
    elsif n3 >= fip then
      k := 'sec:lock:' || md5('ip:' || new.ip); t := 'قُفل اتصال بعد ' || private.push_sec_n(n3); b := 'من مكان واحد وبأرقام مختلفة · القفل ' || win || ' دقيقة';
    end if;
    b := replace(b, 'القفل 5 دقيقة', 'القفل 5 دقائق');
    -- قفل الرقم نفسه يُذكر مرة في الساعة
    if k is not null and exists (select 1 from public.push_queue q where q.ref like k || ':%' and q.created_at > now() - interval '1 hour') then k := null; end if;
    if k is null and m = 'all' and n1 < fid and n2 < fid * 5 and n3 < fip then
      -- حد 30 في الساعة حتى لا يُغرق أحد الهاتف بالمحاولات
      select count(*) into c from public.push_queue q where q.ref like 'sec:try:%' and q.created_at > now() - interval '1 hour';
      if c < 30 then k := 'sec:try'; t := 'محاولة دخول خاطئة';
        b := who || case when n1 > 1 then ' · ' || private.push_sec_n(n1) else '' end || case when c = 29 then ' · المحاولات كثيرة، فيتوقف إشعار كل محاولة ساعة ويبقى إشعار القفل' else '' end; end if;
    end if;
    if k is null then return null; end if;
    insert into public.push_queue(user_id, kind, title, body, ref) select u.user_id, 'sec', t, b, k || ':' || new.id from private.push_sec_to() u on conflict do nothing;
  exception when others then raise warning 'push_login_fail: %', sqlerrm; return null; end;
  -- إن تعذّر الإيقاظ يرسله المجدول خلال 5 دقائق
  begin perform private.push_wake(); exception when others then raise warning 'push_wake: %', sqlerrm; end;
  return null;
end $$;
drop trigger if exists push_login_fail_t on public.login_attempts;
create trigger push_login_fail_t after insert on public.login_attempts for each row when (not new.ok) execute function private.push_login_fail();

-- الملخص اليومي: محاولات أمس بتوقيت الكويت، ولا يُرسل شيء إن لم تكن محاولات
create or replace function private.push_sec_daily() returns void language plpgsql security definer set search_path = '' as $$
declare today date := (now() at time zone 'Asia/Kuwait')::date; n int; ids int; top record;
begin
  if private.push_sec_mode() <> 'day' then return; end if;
  with x as (select a.ident, count(*)::int c, bool_or(a.user_id is not null) kn from public.login_attempts a
    where not a.ok and a.at >= (today - 1)::timestamp at time zone 'Asia/Kuwait' and a.at < today::timestamp at time zone 'Asia/Kuwait' group by 1)
  select sum(x.c)::int, count(*)::int into n, ids from x;
  if coalesce(n, 0) = 0 then return; end if;
  select a.ident, count(*)::int c, bool_or(a.user_id is not null) kn into top from public.login_attempts a
    where not a.ok and a.at >= (today - 1)::timestamp at time zone 'Asia/Kuwait' and a.at < today::timestamp at time zone 'Asia/Kuwait' group by 1 order by 2 desc, 1 limit 1;
  insert into public.push_queue(user_id, kind, title, body, ref)
  select u.user_id, 'sec', 'الدخول أمس: ' || private.push_sec_n(n),
    case when ids = 1 then private.push_sec_who(top.ident, top.kn) else 'على ' || private.push_cnt(ids, '', 'حسابين', 'حسابات', 'حساباً') || ' · أكثرها ' || private.push_sec_who(top.ident, top.kn) || ' (' || top.c || ')' end,
    'sec:day:' || today from private.push_sec_to() u on conflict do nothing;
end $$;

-- كما في 031، ومعه ملخص صاحب النظام
create or replace function private.push_run() returns void language plpgsql security definer set search_path = '' as $$
declare t timestamp := now() at time zone 'Asia/Kuwait';
begin
  if not exists (select 1 from public.account_push) then return; end if;
  if extract(hour from t) >= 9 and extract(hour from t) < 21 and coalesce((select c.v from public.push_config c where c.k = 'daily'), '') <> t::date::text then
    insert into public.push_config values ('daily', t::date::text) on conflict (k) do update set v = excluded.v;
    perform private.push_daily();
    begin perform private.push_sec_daily(); exception when others then raise warning 'push_sec_daily: %', sqlerrm; end;
    delete from public.push_queue where created_at < now() - interval '90 days';
  end if;
  update public.push_queue set sent_at = now() where sent_at is null and created_at < now() - interval '24 hours';
  perform private.push_wake();
end $$;

-- كما في 031، و«sec» يصل كل أجهزة صاحب النظام المفعّلة لأن اختياره واحد لها كلها
create or replace function public.push_take(p_secret text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  if not exists (select 1 from public.push_config c where c.k = 'secret' and c.v = p_secret) then raise exception 'denied' using errcode = '42501'; end if;
  with d as (select q.id from public.push_queue q where q.sent_at is null and not private.push_quiet(q.user_id) order by q.id limit 200 for update skip locked),
  u as (update public.push_queue q set sent_at = now() from d where q.id = d.id returning q.*)
  select jsonb_agg(jsonb_build_object('endpoint', a.endpoint, 'p256dh', a.p256dh, 'auth', a.auth, 'title', u.title, 'body', u.body, 'tag', u.kind)) into r
  from u join public.account_push a on a.user_id = u.user_id and (u.kind = 'sec' or u.kind = any(a.events)) join auth.sessions s on s.id = a.session_id;
  return coalesce(r, '[]'::jsonb);
end $$;

-- ===== ما تستدعيه لوحة صاحب النظام =====
-- يقرأ الاختيار، ويغيّره إن أُرسل. ومعه عدد أجهزته المفعّلة ومحاولات آخر 24 ساعة
create or replace function public.sa_login_alert(p_mode text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if not exists (select 1 from public.profiles p where p.id = me and p.is_super_admin) then raise exception 'هذا لصاحب النظام فقط' using errcode = '42501'; end if;
  if p_mode is not null then
    if p_mode not in ('all', 'lock', 'day', 'off') then raise exception 'اختيار غير صالح'; end if;
    insert into public.app_config(k, v, updated_at) values ('login_alert', to_jsonb(p_mode), now()) on conflict (k) do update set v = excluded.v, updated_at = excluded.updated_at;
    insert into public.audit_log(org_id, user_id, action, table_name, after) values (null, me, 'set_login_alert', 'app_config', jsonb_build_object('mode', p_mode));
    if p_mode = 'off' then update public.push_queue set sent_at = now() where kind = 'sec' and sent_at is null; end if;
  end if;
  return (select jsonb_build_object('mode', private.push_sec_mode(), 'fails', count(*), 'idents', count(distinct a.ident),
      'devices', (select count(*) from public.account_push d join auth.sessions s on s.id = d.session_id where d.user_id = me))
    from public.login_attempts a where not a.ok and a.at > now() - interval '24 hours');
end $$;
-- مثال جاهز للتجربة: إشعار حقيقي إلى أجهزته بالشكل نفسه. مرة في الدقيقة. يعيد false إن كان وقت الهدوء يؤجله
create or replace function public.sa_login_alert_test() returns boolean
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if not exists (select 1 from private.push_sec_to() u where u.user_id = me) then raise exception 'فعّل الإشعارات على هذا الجهاز أولاً'; end if;
  insert into public.push_queue(user_id, kind, title, body, ref) values (me, 'sec', 'تجربة: قُفل الدخول بعد ' || private.push_sec_n(10), 'رقم ينتهي بـ 0000 · هذا مثال وليس محاولة حقيقية', 'sec:test:' || to_char(now(), 'YYYYMMDDHH24MI'))
  on conflict do nothing;
  if not found then raise exception 'أُرسل إشعار تجريبي قبل قليل. انتظر دقيقة ثم حاول'; end if;
  begin perform private.push_wake(); exception when others then raise warning 'push_wake: %', sqlerrm; end;
  return not private.push_quiet(me);
end $$;

do $$ declare f regprocedure; begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace s on s.oid = p.pronamespace
    where (s.nspname = 'private' and p.proname like 'push\_%') or (s.nspname = 'public' and p.proname in ('push_take', 'sa_login_alert', 'sa_login_alert_test')) loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;
grant execute on function public.push_take(text) to service_role;
grant execute on function public.sa_login_alert(text), public.sa_login_alert_test() to authenticated;
notify pgrst, 'reload schema';
