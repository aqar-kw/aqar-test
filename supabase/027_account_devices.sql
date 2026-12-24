-- 027: «حسابي» 1.3.0: الأجهزة المسجلة والخروج مما تختاره، ورفض الجهاز المُخرَج فوراً، وسجل النشاط، ووقت الهدوء، والاسم بالإنجليزية، وطلب إغلاق الحساب.
-- مبني من account-engine/sql/002_devices_activity.sql مع دوال نظام العقارات. إضافة فقط: لا يحذف جدولاً ولا عموداً، ويمكن إعادة تشغيله بلا ضرر.
-- للرجوع عن الفحص قبل كل طلب وحده: alter role authenticator reset pgrst.db_pre_request; notify pgrst, 'reload config';

-- ===== دوال نظام العقارات =====
-- بريد حقيقي، لا البريد الداخلي المبني على الجوال
create or replace function acc_hooks.real_email(p text) returns boolean language sql immutable set search_path = '' as $$
  select coalesce(p, '') <> '' and p !~* '@phone\.' $$;
create or replace function acc_hooks.user_name(p_user uuid) returns text language sql stable set search_path = '' as $$
  select p.full_name from public.profiles p where p.id = p_user $$;
-- مدير منشأة المستخدم أو صاحب النظام. ولا يُخرج المدير صاحب النظام ولا مديراً لمنشأة أخرى لا يديرها
create or replace function acc_hooks.can_manage(p_me uuid, p_user uuid) returns boolean language sql stable set search_path = '' as $$
  select acc_hooks.is_admin(p_me) or (not acc_hooks.is_admin(p_user)
    and exists (select 1 from public.memberships a join public.memberships b using (org_id) where a.user_id = p_me and a.role = 'manager' and a.active and b.user_id = p_user)
    and not exists (select 1 from public.memberships b where b.user_id = p_user and b.role = 'manager' and b.active
      and not exists (select 1 from public.memberships a where a.org_id = b.org_id and a.user_id = p_me and a.role = 'manager' and a.active))) $$;

-- ===== الجداول =====
alter table public.account_profile add column if not exists name_en text, add column if not exists quiet_from int, add column if not exists quiet_to int;

-- أجهزة المستخدم: اسمها الذي اختاره، وهل أكد أنها له
create table if not exists public.account_devices (
  user_id uuid not null references auth.users(id) on delete cascade,
  device text not null, name text, ua text, ip text,
  known boolean not null default true,
  first_at timestamptz not null default now(),
  primary key (user_id, device));
-- الجلسة المفتوحة على كل جهاز وآخر نشاط لها (auth.sessions لا تعرف الجهاز إذا مر الدخول على الخادم)
create table if not exists public.account_sessions (
  session_id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  device text, ua text, ip text,
  seen_at timestamptz not null default now());
create index if not exists account_sessions_user on public.account_sessions(user_id);
-- سجل نشاط الحساب: تغييرات الأمان والبيانات، بلا القيم نفسها
create table if not exists public.account_activity (
  id bigserial primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  at timestamptz not null default now(),
  kind text not null, detail text, session_id uuid, device text, ua text, ip text);
create index if not exists account_activity_user_at on public.account_activity(user_id, at desc);
-- طلبات إغلاق الحساب: تصل إلى المدير ولا تحذف شيئاً
create table if not exists public.account_close (
  user_id uuid primary key references auth.users(id) on delete cascade,
  note text, at timestamptz not null default now());

alter table public.account_devices enable row level security;
alter table public.account_sessions enable row level security;
alter table public.account_activity enable row level security;
alter table public.account_close enable row level security;
revoke all on public.account_devices, public.account_sessions, public.account_activity, public.account_close from public, anon, authenticated;
revoke all on sequence public.account_activity_id_seq from public, anon, authenticated;
grant select, insert, update, delete on public.account_devices, public.account_sessions, public.account_activity, public.account_close to service_role;
grant usage on sequence public.account_activity_id_seq to service_role;

-- الأجهزة التي سبق الدخول منها معروفة، فلا تنبيه عنها
insert into public.account_devices(user_id, device, ua, ip, first_at)
select distinct on (a.user_id, a.device) a.user_id, a.device, left(a.ua, 300), a.ip, a.at from public.login_attempts a join auth.users u on u.id = a.user_id
where a.ok and a.device is not null order by a.user_id, a.device, a.at on conflict do nothing;

-- ===== الجلسة =====
create or replace function acc_hooks.sid() returns uuid language plpgsql stable set search_path = '' as $$
begin return (auth.jwt() ->> 'session_id')::uuid; exception when others then return null; end $$;

create or replace function acc_hooks.hdr(p text) returns text language plpgsql stable set search_path = '' as $$
begin return nullif(current_setting('request.headers', true), '')::jsonb ->> p; exception when others then return null; end $$;
create or replace function acc_hooks.ip() returns text language sql stable set search_path = '' as $$
  select left(nullif(btrim(split_part(coalesce(acc_hooks.hdr('x-forwarded-for'), ''), ',', 1)), ''), 64) $$;

-- هل ما زالت جلسة هذا الطلب قائمة؟ رمز بلا رقم جلسة يمر كما كان
create or replace function public.acc_session_ok() returns boolean
language sql stable security definer set search_path = '' as $$
  select acc_hooks.sid() is null or exists (select 1 from auth.sessions s where s.id = acc_hooks.sid())
$$;
-- يعمل قبل كل طلب على القاعدة: الجهاز الذي أُخرج يُرفض فوراً بدل انتظار انتهاء رمزه (حتى ساعة)
create or replace function public.acc_check_session() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.acc_session_ok() then
    raise sqlstate 'PGRST' using
      message = json_build_object('code', 'SESSION_ENDED', 'message', 'أُخرج هذا الجهاز من الحساب', 'details', null, 'hint', null)::text,
      detail = json_build_object('status', 401, 'headers', json_build_object())::text;
  end if;
end $$;
revoke all on function public.acc_session_ok(), public.acc_check_session() from public;
grant execute on function public.acc_session_ok(), public.acc_check_session() to anon, authenticated, service_role;

-- ===== السجل =====
create or replace function acc_hooks.log(p_user uuid, p_kind text, p_detail text default null) returns void
language plpgsql set search_path = '' as $$
declare s public.account_sessions;
begin
  select * into s from public.account_sessions where session_id = acc_hooks.sid();
  insert into public.account_activity(user_id, kind, detail, session_id, device, ua, ip)
  values (p_user, p_kind, left(p_detail, 200), s.session_id, s.device, s.ua, coalesce(acc_hooks.ip(), s.ip));
end $$;

-- كلمة السر والبريد يتغيران من خدمة الدخول، فيُسجَّلان من جدولها. أي خطأ هنا لا يوقف التغيير
create or replace function acc_hooks.on_auth_change() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  begin
    if new.encrypted_password is distinct from old.encrypted_password then insert into public.account_activity(user_id, kind) values (new.id, 'password'); end if;
    if new.email is distinct from old.email and acc_hooks.real_email(new.email) then insert into public.account_activity(user_id, kind) values (new.id, 'email'); end if;
  exception when others then null; end;
  return null;
end $$;
drop trigger if exists acc_auth_change on auth.users;
create trigger acc_auth_change after update of encrypted_password, email on auth.users for each row execute function acc_hooks.on_auth_change();

-- يُكمل الجهاز الذي غيّر كلمة سره أو بريده بيانات سطره
create or replace function public.acc_activity_tag() returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); s public.account_sessions;
begin
  select * into s from public.account_sessions where session_id = acc_hooks.sid() and user_id = me; if not found then return; end if;
  update public.account_activity set session_id = s.session_id, device = s.device, ua = s.ua, ip = coalesce(acc_hooks.ip(), s.ip)
  where user_id = me and session_id is null and kind in ('password','email','phone') and at > now() - interval '2 minutes';
end $$;

create or replace function public.acc_activity(p_limit int default 100)
returns table(at timestamptz, kind text, detail text, device text, name text, ua text, ip text)
language sql stable security definer set search_path = '' as $$
  select a.at, a.kind, a.detail, a.device, d.name, a.ua, a.ip from public.account_activity a
  left join public.account_devices d on d.user_id = a.user_id and d.device = a.device
  where a.user_id = auth.uid() order by a.at desc, a.id desc limit least(greatest(p_limit, 1), 500)
$$;

-- ===== الأجهزة =====
-- نبضة الجهاز: عند الدخول وكل بضع دقائق. تسجل الجهاز وآخر نشاطه، وتعيد الأجهزة الجديدة التي لم تؤكد أنها لك
create or replace function public.acc_beat(p_device text, p_ua text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); s uuid := acc_hooks.sid(); dv text := left(regexp_replace(coalesce(p_device, ''), '[^A-Za-z0-9_-]', '', 'g'), 64); u text := left(p_ua, 300); addr text := acc_hooks.ip(); first boolean; n int;
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  if s is null or dv = '' or not exists (select 1 from auth.sessions x where x.id = s and x.user_id = me) then return jsonb_build_object('fresh', '[]'::jsonb); end if;
  if not exists (select 1 from public.account_devices d where d.user_id = me and d.device = dv) then
    first := not exists (select 1 from public.account_devices d where d.user_id = me);
    insert into public.account_devices(user_id, device, ua, ip, known) values (me, dv, u, addr, first) on conflict do nothing;
    get diagnostics n = row_count;
  end if;
  if not exists (select 1 from public.account_sessions a where a.session_id = s) then
    delete from public.account_sessions a where a.user_id = me and not exists (select 1 from auth.sessions x where x.id = a.session_id);
    delete from public.account_activity a where a.user_id = me and a.at < now() - interval '1 year';
  end if;
  insert into public.account_sessions as a (session_id, user_id, device, ua, ip) values (s, me, dv, u, addr)
  on conflict (session_id) do update set device = excluded.device, ua = excluded.ua, ip = excluded.ip, seen_at = now()
    where a.seen_at < now() - interval '1 minute' or a.device is distinct from excluded.device;
  if n = 1 and not first then perform acc_hooks.log(me, 'new_device'); end if;
  return jsonb_build_object('fresh', coalesce((select jsonb_agg(jsonb_build_object('device', d.device, 'ua', d.ua, 'ip', d.ip, 'at', d.first_at) order by d.first_at desc)
    from public.account_devices d where d.user_id = me and not d.known and d.device <> dv and d.first_at > now() - interval '30 days'
      and coalesce((select m.known from public.account_devices m where m.user_id = me and m.device = dv), false)), '[]'::jsonb));
end $$;

create or replace function public.acc_devices()
returns table(id uuid, device text, name text, ua text, ip text, created_at timestamptz, seen_at timestamptz, current boolean, known boolean)
language sql stable security definer set search_path = '' as $$
  select s.id, coalesce(a.device, l.device), d.name, coalesce(a.ua, l.ua, nullif(s.user_agent, '')), coalesce(a.ip, l.ip), s.created_at,
    greatest(a.seen_at, s.refreshed_at at time zone 'UTC', s.created_at), s.id is not distinct from acc_hooks.sid(), coalesce(d.known, true)
  from auth.sessions s
  left join public.account_sessions a on a.session_id = s.id
  left join lateral (select x.device, x.ua, x.ip from public.login_attempts x where a.session_id is null and x.user_id = s.user_id and x.ok
    and x.at between s.created_at - interval '5 seconds' and s.created_at + interval '20 seconds' order by x.at limit 1) l on true
  left join public.account_devices d on d.user_id = s.user_id and d.device = coalesce(a.device, l.device)
  where s.user_id = auth.uid() and (s.not_after is null or s.not_after > now())
  order by 8 desc, 7 desc limit 200
$$;

-- الخروج من جلسات بعينها، أو null لكل الأجهزة الأخرى. جلسات صاحبها وحده
create or replace function public.acc_devices_end(p_ids uuid[]) returns int
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); s uuid := acc_hooks.sid(); n int;
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  delete from auth.sessions x where x.user_id = me and x.id is distinct from s and (p_ids is null or x.id = any(p_ids[1:200]));
  get diagnostics n = row_count;
  if n > 0 then perform acc_hooks.log(me, 'devices_out', n::text); end if;
  return n;
end $$;

create or replace function public.acc_device_name(p_device text, p_name text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if length(btrim(coalesce(p_name, ''))) > 40 then raise exception 'الاسم حتى 40 حرفاً'; end if;
  update public.account_devices set name = nullif(btrim(p_name), '') where user_id = auth.uid() and device = p_device;
  if not found then raise exception 'الجهاز غير موجود'; end if;
end $$;

-- «أنا من دخل»: من جهاز آخر معروف، فلا يؤكد الجهاز الجديد نفسه
create or replace function public.acc_device_known(p_device text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if not exists (select 1 from public.account_sessions a join public.account_devices d on d.user_id = a.user_id and d.device = a.device
    where a.session_id = acc_hooks.sid() and a.user_id = me and d.known and d.device <> p_device) then raise exception 'أكّد الجهاز من جهاز آخر لك'; end if;
  update public.account_devices set known = true where user_id = me and device = p_device;
end $$;
-- «لست أنا»: يُخرج الجهاز وينساه، فيعود التنبيه إن دخل مرة أخرى
create or replace function public.acc_device_reject(p_device text) returns int
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); n int;
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  delete from auth.sessions x where x.user_id = me and x.id is distinct from acc_hooks.sid()
    and x.id in (select v.id from public.acc_devices() v where v.device = p_device);
  get diagnostics n = row_count;
  delete from public.account_devices d where d.user_id = me and d.device = p_device and not d.known;
  perform acc_hooks.log(me, 'reject_device', n::text);
  return n;
end $$;

-- المدير يُخرج مستخدماً من كل أجهزته، ومن تسمح به can_manage فقط
create or replace function public.acc_user_end(p_user uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); n int;
begin
  if me is null or p_user is null or me = p_user or not acc_hooks.can_manage(me, p_user) then raise exception 'هذا لمدير المستخدم فقط'; end if;
  delete from auth.sessions x where x.user_id = p_user; get diagnostics n = row_count;
  insert into public.account_activity(user_id, kind, detail) values (p_user, 'admin_out', n::text);
  perform acc_hooks.log(me, 'user_out', (select left(acc_hooks.user_name(p_user), 120)));
  return n;
end $$;

-- ===== طلب إغلاق الحساب =====
create or replace function public.acc_close_request(p_on boolean, p_note text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  if p_on then insert into public.account_close(user_id, note) values (me, left(nullif(btrim(p_note), ''), 300)) on conflict (user_id) do update set note = excluded.note, at = now();
  else delete from public.account_close where user_id = me; end if;
  if found then perform acc_hooks.log(me, case when p_on then 'close_on' else 'close_off' end); end if;
end $$;
create or replace function public.acc_close_list() returns table(user_id uuid, note text, at timestamptz)
language sql stable security definer set search_path = '' as $$
  select c.user_id, c.note, c.at from public.account_close c where c.user_id <> auth.uid() and acc_hooks.can_manage(auth.uid(), c.user_id) order by c.at desc limit 200
$$;

-- ===== القراءة والحفظ: الاسم بالإنجليزية، ووقت الهدوء، والسجل =====
create or replace function public.acc_me() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := auth.uid(); r public.account_profile;
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  select * into r from public.account_profile where user_id = me;
  return jsonb_build_object('photo', r.photo, 'idle_min', least(r.idle_min, acc_hooks.idle_cap(me)), 'idle_cap', acc_hooks.idle_cap(me),
    'name_en', r.name_en, 'quiet', case when r.quiet_from is null then null else jsonb_build_array(r.quiet_from, r.quiet_to) end,
    'pw_at', (select max(a.at) from public.account_activity a where a.user_id = me and a.kind = 'password'),
    'close_at', (select c.at from public.account_close c where c.user_id = me),
    'signed', exists (select 1 from public.account_private p where p.user_id = me and p.signature is not null));
end $$;

create or replace function public.acc_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); cap int; m int; k text; qf int; qt int; ch text[] := '{}';
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'طلب غير صالح'; end if;
  for k in select jsonb_object_keys(p) loop
    if k not in ('name','nameEn','photo','fields','custom','idleMin','quiet','signature','stamp','stamp2','signMode') then raise exception 'حقل غير معروف: %', left(k, 40); end if;
  end loop;

  if p ? 'name' and (length(btrim(coalesce(p ->> 'name', ''))) < 2 or length(p ->> 'name') > 120) then raise exception 'اكتب الاسم'; end if;
  if p ? 'nameEn' and nullif(btrim(p ->> 'nameEn'), '') is not null and btrim(p ->> 'nameEn') !~ '^[A-Za-z][A-Za-z .''-]{1,119}$' then raise exception 'اكتب الاسم بحروف إنجليزية'; end if;
  if not acc_hooks.img_ok(p ->> 'photo', 200000) then raise exception 'الصورة الشخصية غير صالحة أو كبيرة'; end if;
  if not (acc_hooks.img_ok(p ->> 'signature', 400000) and acc_hooks.img_ok(p ->> 'stamp', 400000) and acc_hooks.img_ok(p ->> 'stamp2', 400000)) then raise exception 'صورة التوقيع أو الختم غير صالحة أو كبيرة'; end if;

  if p ?| array['photo','idleMin','nameEn','quiet'] then
    if p ? 'idleMin' then
      m := (p ->> 'idleMin')::int; cap := acc_hooks.idle_cap(me);
      if m is not null and (m < 5 or m > cap) then raise exception 'مدة الخمول من 5 إلى % دقيقة', cap; end if;
    end if;
    if jsonb_typeof(p -> 'quiet') = 'array' then
      qf := (p -> 'quiet' ->> 0)::int; qt := (p -> 'quiet' ->> 1)::int;
      if qf is null or qt is null or qf not between 0 and 1439 or qt not between 0 and 1439 or qf = qt then raise exception 'وقت الهدوء غير صالح'; end if;
    end if;
    insert into public.account_profile as a (user_id, photo, idle_min, name_en, quiet_from, quiet_to) values (me, p ->> 'photo', m, nullif(btrim(p ->> 'nameEn'), ''), qf, qt)
    on conflict (user_id) do update set
      photo = case when p ? 'photo' then excluded.photo else a.photo end,
      idle_min = case when p ? 'idleMin' then excluded.idle_min else a.idle_min end,
      name_en = case when p ? 'nameEn' then excluded.name_en else a.name_en end,
      quiet_from = case when p ? 'quiet' then excluded.quiet_from else a.quiet_from end,
      quiet_to = case when p ? 'quiet' then excluded.quiet_to else a.quiet_to end,
      updated_at = now();
  end if;

  if p ?| array['signature','stamp','stamp2','signMode'] then
    insert into public.account_private as a (user_id, signature, stamp, stamp2, sign_mode)
    values (me, p ->> 'signature', p ->> 'stamp', p ->> 'stamp2', coalesce(p ->> 'signMode', 'fixed'))
    on conflict (user_id) do update set
      signature = case when p ? 'signature' then excluded.signature else a.signature end,
      stamp = case when p ? 'stamp' then excluded.stamp else a.stamp end,
      stamp2 = case when p ? 'stamp2' then excluded.stamp2 else a.stamp2 end,
      sign_mode = case when p ? 'signMode' then excluded.sign_mode else a.sign_mode end,
      updated_at = now();
  end if;

  perform acc_hooks.on_save(me, p);
  if p ?| array['name','nameEn'] then ch := ch || 'name'::text; end if;
  if p ? 'photo' then ch := ch || 'photo'::text; end if;
  if p ?| array['signature','signMode'] then ch := ch || 'sign'::text; end if;
  if p ?| array['stamp','stamp2'] then ch := ch || 'stamp'::text; end if;
  if p ? 'idleMin' then ch := ch || 'idle'::text; end if;
  foreach k in array ch loop perform acc_hooks.log(me, k); end loop;
  return public.acc_me();
end $$;

-- ===== الصلاحيات =====
revoke all on all functions in schema acc_hooks from public;
do $do$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('acc_me','acc_save','acc_activity','acc_activity_tag','acc_beat','acc_devices','acc_devices_end','acc_device_name','acc_device_known','acc_device_reject','acc_user_end','acc_close_request','acc_close_list')
  loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $do$;

-- ===== ما يخص نظام العقارات =====
-- تغيير الجوال يُسجَّل في نشاط صاحبه
create or replace function acc_hooks.on_phone_change() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  begin insert into public.account_activity(user_id, kind) values (new.id, 'phone'); exception when others then null; end;
  return null;
end $$;
revoke all on function acc_hooks.on_phone_change() from public;
drop trigger if exists acc_phone_change on public.profiles;
create trigger acc_phone_change after update of phone on public.profiles for each row when (old.phone is distinct from new.phone) execute function acc_hooks.on_phone_change();
-- الفحص قبل الطلب لا يشمل التحديث الفوري ولا الملفات، فلهما سياسة إضافية تُحسب مرة لكل طلب لا لكل سجل
drop policy if exists rec_session on public.records;
create policy rec_session on public.records as restrictive for all to authenticated using ((select public.acc_session_ok())) with check ((select public.acc_session_ok()));
drop policy if exists docs_session on storage.objects;
create policy docs_session on storage.objects as restrictive for all to authenticated using ((select public.acc_session_ok())) with check ((select public.acc_session_ok()));

-- ===== تفعيل الفحص قبل كل طلب =====
-- مشروع واحد له دالة واحدة قبل الطلب: إن كان للنظام دالة سابقة فاستدعِ acc_check_session() منها بدل هذا السطر
do $do$
begin
  if exists (select 1 from pg_roles where rolname = 'authenticator') then
    if exists (select 1 from pg_db_role_setting s, unnest(s.setconfig) c where s.setrole = 'authenticator'::regrole and c like 'pgrst.db_pre_request=%' and c not like '%acc_check_session%')
      then raise exception 'للمشروع دالة سابقة قبل الطلب: استدعِ منها public.acc_check_session()'; end if;
    alter role authenticator set pgrst.db_pre_request = 'public.acc_check_session';
  end if;
end $do$;
notify pgrst, 'reload config';
notify pgrst, 'reload schema';
