-- محرك «حسابي» المعياري: ملف القاعدة 001 (الإصدار 1.1.0)
-- يُطبَّق على كل نظام (Supabase) عند ربطه بالمحرك فقط، ويمكن إعادة تشغيله بلا ضرر.
-- كل الجداول هنا مغلقة على المتصفح: لا قراءة ولا كتابة مباشرة، بل بالدوال acc_* التي تعمل على صاحب الجلسة وحده.
--
-- بعد التطبيق يكتب كل نظام دواله الأربع في مخطط acc_hooks (نماذج في آخر الملف):
--   on_save  حفظ الاسم والحقول الخاصة في جداول النظام    role     دور المستخدم (لسقف الخمول)
--   can_see  من يرى صورة من                              is_admin من يغيّر سقف الخمول

create schema if not exists acc_hooks;
revoke all on schema acc_hooks from public;

-- ===== الجداول =====
-- ما يراه الزملاء (بإذن can_see) وتفضيلات الحساب
create table if not exists public.account_profile (
  user_id uuid primary key references auth.users(id) on delete cascade,
  photo text,
  idle_min int,
  updated_at timestamptz not null default now());

-- التوقيع والختم: لصاحبها وحده، ولا تأتي مع أي قائمة مستخدمين
create table if not exists public.account_private (
  user_id uuid primary key references auth.users(id) on delete cascade,
  signature text, stamp text, stamp2 text,
  sign_mode text not null default 'fixed' check (sign_mode in ('fixed','manual')),
  updated_at timestamptz not null default now());

-- سقف الخمول بالدقائق: {"default":60,"manager":120}
create table if not exists public.account_config (k text primary key, v jsonb not null);
insert into public.account_config(k, v) values ('idle_caps', '{"default":60}') on conflict do nothing;

-- سجل الدخول (نفس شكل جدول نظام العقارات، فيُستعمل الموجود إن وُجد)
create table if not exists public.login_attempts (
  id bigserial primary key, ident text not null, ip text, ok boolean not null default false,
  ua text, device text, user_id uuid, at timestamptz not null default now());
create index if not exists login_attempts_user_at on public.login_attempts(user_id, at desc);

-- اشتراكات إشعارات الأجهزة: كل جهاز صف
create table if not exists public.account_push (
  endpoint text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  p256dh text not null, auth text not null, ua text,
  events text[] not null default '{}',
  created_at timestamptz not null default now());
create index if not exists account_push_user on public.account_push(user_id);

alter table public.account_profile enable row level security;
alter table public.account_private enable row level security;
alter table public.account_config enable row level security;
alter table public.login_attempts enable row level security;
alter table public.account_push enable row level security;
revoke all on public.account_profile, public.account_private, public.account_config, public.login_attempts, public.account_push from public, anon, authenticated;
grant select, insert, update, delete on public.account_profile, public.account_private, public.account_config, public.login_attempts, public.account_push to service_role;

-- ===== دوال النظام: تُنشأ مرة واحدة، ولا تُستبدل عند إعادة التشغيل =====
do $do$
begin
  if to_regprocedure('acc_hooks.on_save(uuid,jsonb)') is null then
    execute $f$create function acc_hooks.on_save(p_user uuid, p jsonb) returns void language plpgsql set search_path = '' as $b$
      begin
        -- لا يُقبل حفظ لا مكان له، حتى لا يظن المستخدم أن بياناته حُفظت
        if p ? 'name' or p ? 'fields' or p ? 'custom' then raise exception 'acc_hooks.on_save لم تُكتب لهذا النظام بعد'; end if;
      end $b$$f$;
  end if;
  if to_regprocedure('acc_hooks.role(uuid)') is null then
    execute $f$create function acc_hooks.role(p_user uuid) returns text language sql stable set search_path = '' as $b$ select null::text $b$$f$;
  end if;
  if to_regprocedure('acc_hooks.can_see(uuid,uuid)') is null then
    execute $f$create function acc_hooks.can_see(p_me uuid, p_user uuid) returns boolean language sql stable set search_path = '' as $b$ select p_me = p_user $b$$f$;
  end if;
  if to_regprocedure('acc_hooks.is_admin(uuid)') is null then
    execute $f$create function acc_hooks.is_admin(p_me uuid) returns boolean language sql stable set search_path = '' as $b$ select false $b$$f$;
  end if;
end $do$;
revoke all on all functions in schema acc_hooks from public;

-- ===== دوال داخلية =====
create or replace function acc_hooks.img_ok(p text, p_max int) returns boolean
language sql immutable set search_path = '' as $$
  select p is null or (length(p) <= p_max and p ~ '^data:image/(png|jpeg|webp);base64,[A-Za-z0-9+/]+=*$')
$$;
create or replace function acc_hooks.idle_cap(p_user uuid) returns int
language plpgsql stable set search_path = '' as $$
declare c jsonb; r text := acc_hooks.role(p_user);
begin
  select v into c from public.account_config where k = 'idle_caps';
  return greatest(5, coalesce((c ->> r)::int, (c ->> 'default')::int, 60));
end $$;
revoke all on function acc_hooks.img_ok(text,int), acc_hooks.idle_cap(uuid) from public;

-- ===== القراءة =====
create or replace function public.acc_me() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := auth.uid(); r public.account_profile;
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  select * into r from public.account_profile where user_id = me;
  return jsonb_build_object('photo', r.photo, 'idle_min', least(r.idle_min, acc_hooks.idle_cap(me)), 'idle_cap', acc_hooks.idle_cap(me));
end $$;

create or replace function public.acc_sign_get() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := auth.uid(); r public.account_private;
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  select * into r from public.account_private where user_id = me;
  return jsonb_build_object('signature', r.signature, 'stamp', r.stamp, 'stamp2', r.stamp2, 'mode', coalesce(r.sign_mode, 'fixed'));
end $$;

-- صور الزملاء: ما تسمح به can_see فقط
create or replace function public.acc_photos(p_ids uuid[]) returns table(user_id uuid, photo text)
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  return query select a.user_id, a.photo from public.account_profile a
    where a.user_id = any(p_ids[1:500]) and a.photo is not null and acc_hooks.can_see(me, a.user_id);
end $$;

create or replace function public.acc_logins(p_limit int default 100)
returns table(at timestamptz, ok boolean, ip text, ua text, device text)
language sql stable security definer set search_path = '' as $$
  select a.at, a.ok, a.ip, a.ua, a.device from public.login_attempts a
  where a.user_id = auth.uid() order by a.at desc limit least(greatest(p_limit, 1), 500)
$$;

-- ===== الحفظ: كل التغييرات في عملية واحدة. أي خطأ يلغيها كلها =====
create or replace function public.acc_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); cap int; m int; k text;
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'طلب غير صالح'; end if;
  for k in select jsonb_object_keys(p) loop
    if k not in ('name','photo','fields','custom','idleMin','signature','stamp','stamp2','signMode') then raise exception 'حقل غير معروف: %', left(k, 40); end if;
  end loop;

  if p ? 'name' and (length(btrim(coalesce(p ->> 'name', ''))) < 2 or length(p ->> 'name') > 120) then raise exception 'اكتب الاسم'; end if;
  if not acc_hooks.img_ok(p ->> 'photo', 200000) then raise exception 'الصورة الشخصية غير صالحة أو كبيرة'; end if;
  if not (acc_hooks.img_ok(p ->> 'signature', 400000) and acc_hooks.img_ok(p ->> 'stamp', 400000) and acc_hooks.img_ok(p ->> 'stamp2', 400000)) then raise exception 'صورة التوقيع أو الختم غير صالحة أو كبيرة'; end if;

  if p ? 'photo' or p ? 'idleMin' then
    if p ? 'idleMin' then
      m := (p ->> 'idleMin')::int; cap := acc_hooks.idle_cap(me);
      if m is not null and (m < 5 or m > cap) then raise exception 'مدة الخمول من 5 إلى % دقيقة', cap; end if;
    end if;
    insert into public.account_profile as a (user_id, photo, idle_min) values (me, p ->> 'photo', m)
    on conflict (user_id) do update set
      photo = case when p ? 'photo' then excluded.photo else a.photo end,
      idle_min = case when p ? 'idleMin' then excluded.idle_min else a.idle_min end,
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
  return public.acc_me();
end $$;

-- سقف الخمول لكل دور: لمن تسمح له is_admin
create or replace function public.acc_set_idle_caps(p jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not acc_hooks.is_admin(auth.uid()) then raise exception 'هذا لمدير النظام فقط'; end if;
  if jsonb_typeof(p) <> 'object' or exists (select 1 from jsonb_each(p) e where jsonb_typeof(e.value) <> 'number' or (e.value)::text::numeric not between 5 and 1440)
    then raise exception 'السقف من 5 إلى 1440 دقيقة'; end if;
  update public.account_config set v = p where k = 'idle_caps';
end $$;

-- ===== إشعارات الجهاز =====
create or replace function public.acc_push_subscribe(p_endpoint text, p_p256dh text, p_auth text, p_ua text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  if coalesce(p_endpoint, '') !~ '^https://' or length(p_endpoint) > 1000 or coalesce(p_p256dh, '') = '' or length(p_p256dh) > 200 or coalesce(p_auth, '') = '' or length(p_auth) > 100
    then raise exception 'اشتراك غير صالح'; end if;
  -- الجهاز لآخر من دخل منه: يحتفظ باختياراته إن كان صاحبه، وإلا يبدأ من جديد
  insert into public.account_push as a (endpoint, user_id, p256dh, auth, ua) values (p_endpoint, me, p_p256dh, p_auth, left(p_ua, 300))
  on conflict (endpoint) do update set p256dh = excluded.p256dh, auth = excluded.auth, ua = excluded.ua,
    events = case when a.user_id = me then a.events else '{}' end, user_id = me;
end $$;
create or replace function public.acc_push_unsubscribe(p_endpoint text) returns void
language sql security definer set search_path = '' as $$
  delete from public.account_push where endpoint = p_endpoint and user_id = auth.uid()
$$;
create or replace function public.acc_push_events(p_endpoint text) returns text[]
language sql stable security definer set search_path = '' as $$
  select events from public.account_push where endpoint = p_endpoint and user_id = auth.uid()
$$;
create or replace function public.acc_push_set_events(p_endpoint text, p_events text[]) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(array_length(p_events, 1), 0) > 50 then raise exception 'طلب غير صالح'; end if;
  update public.account_push set events = coalesce(p_events, '{}') where endpoint = p_endpoint and user_id = auth.uid();
  if not found then raise exception 'فعّل الإشعارات على هذا الجهاز أولاً'; end if;
end $$;

-- ===== الصلاحيات: للمستخدم المسجّل فقط =====
do $do$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('acc_me','acc_sign_get','acc_photos','acc_logins','acc_save','acc_set_idle_caps','acc_push_subscribe','acc_push_unsubscribe','acc_push_events','acc_push_set_events')
  loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $do$;

/* ===== نماذج دوال النظام: انسخها وعدّلها (مثال: نظام العقارات) =====
create or replace function acc_hooks.on_save(p_user uuid, p jsonb) returns void language plpgsql set search_path = '' as $$
begin
  if p ? 'name' then update public.profiles set full_name = btrim(p ->> 'name') where id = p_user; end if;
  if p ? 'fields' or p ? 'custom' then raise exception 'حقل غير معروف'; end if;   -- أو احفظها بعد التحقق منها
end $$;
create or replace function acc_hooks.role(p_user uuid) returns text language sql stable set search_path = '' as $$
  select role from public.memberships where user_id = p_user and active order by role limit 1 $$;
create or replace function acc_hooks.can_see(p_me uuid, p_user uuid) returns boolean language sql stable set search_path = '' as $$
  select p_me = p_user or exists (select 1 from public.memberships a join public.memberships b using (org_id)
    where a.user_id = p_me and a.active and b.user_id = p_user) $$;
create or replace function acc_hooks.is_admin(p_me uuid) returns boolean language sql stable set search_path = '' as $$
  select coalesce((select is_super_admin from public.profiles where id = p_me), false) $$;
*/
