-- 077: حسابات لوحة المنصة وأدوارها وسجل التدقيق (النقطة 33). يُشغَّل بعد 076.
-- الأدوار: owner مالك المنصة · manager مدير المنصة · reviewer مراجع إعلانات · editor محرر محتوى · viewer مشاهد مؤشرات.
-- المالك هو profiles.is_super_admin كما كان، فكل فحص قديم «لصاحب النظام» يبقى للمالك وحده، وباقي الأدوار ممنوعة من كل شيء
-- إلا ما تمنحه private.platform_can. ولا علاقة لهذه الأدوار بأدوار حسابات الإدارة (memberships).
-- كل قسم منصة جديد (الإعلانات، الفنيون، البنرات، المؤشرات) يفحص private.platform_can ويسجّل بـ private.platform_log.
-- إضافة فقط، ويمكن إعادة تشغيله بلا ضرر. بعده تُنشر دالة accounts.

-- ---------- الفريق ----------
create table if not exists private.platform_team (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  role text not null check (role in ('owner', 'manager', 'reviewer', 'editor', 'viewer')),
  active boolean not null default true,
  -- كلمة سر مؤقتة لم تُغيَّر بعد: لا صلاحية لصاحبها حتى يغيّرها
  must_change boolean not null default false,
  why text,               -- new حساب جديد · reset أُعيد تعيين كلمة السر
  why_at timestamptz,
  why_by uuid,
  created_at timestamptz not null default now()
);

-- الدور المكتوب ولو لم يكتمل تفعيله أو كان موقوفاً. null = ليس من فريق المنصة
create or replace function private.team_role(p_user uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when exists (select 1 from public.profiles p where p.id = p_user and p.is_super_admin) then 'owner'
    else (select t.role from private.platform_team t where t.user_id = p_user) end
$$;
-- الدور الساري: فعّال وغيّر كلمة سره المؤقتة
create or replace function private.platform_role(p_user uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when exists (select 1 from public.profiles p where p.id = p_user and p.is_super_admin) then 'owner'
    else (select t.role from private.platform_team t where t.user_id = p_user and t.active and not t.must_change and t.role <> 'owner') end
$$;

-- مصفوفة الصلاحيات (المكان الوحيد). المالك كل شيء
create or replace function private.platform_keys(p_role text) returns text[]
language sql immutable set search_path = '' as $$
  select case p_role
    when 'owner' then array['team.manage', 'security.manage', 'plans.manage', 'clients.manage', 'legal.publish', 'ads.review', 'techs.review', 'reports.handle', 'content.edit', 'metrics.read', 'audit.read']
    when 'manager' then array['ads.review', 'techs.review', 'reports.handle', 'content.edit', 'metrics.read', 'audit.read']
    when 'reviewer' then array['ads.review', 'techs.review', 'reports.handle']
    when 'editor' then array['content.edit']
    when 'viewer' then array['metrics.read']
    else array[]::text[] end
$$;
create or replace function private.platform_can(p_key text) returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and p_key = any(private.platform_keys(private.platform_role(auth.uid())))
$$;

-- ---------- سجل تدقيق المنصة: إضافة فقط ----------
create table if not exists private.platform_audit (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  by_id uuid,
  by_name text,
  by_role text,
  action text not null,
  target_type text,
  target text,
  target_name text,
  before jsonb,
  after jsonb,
  -- ما يخص بيانات حسابات العملاء يراه المالك وحده
  owner_only boolean not null default false
);
create index if not exists platform_audit_at on private.platform_audit(at desc);

create or replace function private.platform_audit_lock() returns trigger
language plpgsql set search_path = '' as $$
begin raise exception 'سجل التدقيق لا يُعدَّل ولا يُحذف' using errcode = '42501'; end $$;
drop trigger if exists platform_audit_lock on private.platform_audit;
create trigger platform_audit_lock before update or delete on private.platform_audit for each row execute function private.platform_audit_lock();
drop trigger if exists platform_audit_lock_all on private.platform_audit;
create trigger platform_audit_lock_all before truncate on private.platform_audit for each statement execute function private.platform_audit_lock();
revoke all on private.platform_team, private.platform_audit from public, anon, authenticated, service_role;

create or replace function private.platform_log(p_by uuid, p_action text, p_type text default null, p_target text default null,
  p_name text default null, p_before jsonb default null, p_after jsonb default null, p_owner_only boolean default false) returns void
language sql security definer set search_path = '' as $$
  insert into private.platform_audit(by_id, by_name, by_role, action, target_type, target, target_name, before, after, owner_only)
  values (p_by, (select full_name from public.profiles where id = p_by), private.team_role(p_by), p_action, p_type, p_target, p_name, p_before, p_after, p_owner_only)
$$;

-- ما يفعله فريق المنصة ويُكتب أصلاً في audit_log يُنسخ إلى سجل المنصة (بلا سجلات بيانات العملاء records.*)
create or replace function private.platform_mirror() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.user_id is not null and private.team_role(new.user_id) is not null and coalesce(new.table_name, '') not like 'records.%' then
    perform private.platform_log(new.user_id, new.action, new.table_name, coalesce(new.row_key, new.row_id::text),
      (select o.name from public.organizations o where o.id = new.org_id), new.before, new.after, new.org_id is not null);
  end if;
  return new;
end $$;
drop trigger if exists platform_mirror on public.audit_log;
create trigger platform_mirror after insert on public.audit_log for each row execute function private.platform_mirror();

-- تعديل حساب إدارة أو باقة أو وضع فرض المخطط لا يكتب في audit_log، فيُسجَّل هنا
create or replace function private.platform_watch() returns trigger
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); n jsonb; o jsonb; b jsonb; a jsonb; skip text[] := array['logo_url', 'letterhead', 'letterhead_a5', 'print_cfg', 'img_ver'];
begin
  if me is null or private.team_role(me) is null then return null; end if;
  if tg_op <> 'INSERT' then o := to_jsonb(old) - skip; end if;
  if tg_op <> 'DELETE' then n := to_jsonb(new) - skip; end if;
  if tg_op = 'UPDATE' then
    select jsonb_object_agg(x.key, o -> x.key), jsonb_object_agg(x.key, x.value) into b, a from jsonb_each(n) x where x.value is distinct from o -> x.key;
    if a is null then return null; end if;
  else b := o; a := n; end if;
  perform private.platform_log(me, lower(tg_op) || '_' || tg_table_name, tg_table_name, coalesce(n, o) ->> case when tg_table_name = 'rec_modes' then 'col' else 'id' end,
    coalesce(n, o) ->> case when tg_table_name = 'rec_modes' then 'col' else 'name' end, b, a, tg_table_name = 'organizations');
  return null;
end $$;
drop trigger if exists platform_watch on public.organizations;
create trigger platform_watch after update on public.organizations for each row execute function private.platform_watch();
drop trigger if exists platform_watch on public.plans;
create trigger platform_watch after insert or update or delete on public.plans for each row execute function private.platform_watch();
drop trigger if exists platform_watch on private.rec_modes;
create trigger platform_watch after update on private.rec_modes for each row execute function private.platform_watch();

-- دخول فاشل متكرر على حساب من الفريق: سطر عند الخامسة خلال 15 دقيقة
create or replace function private.platform_fails() returns trigger
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if new.user_id is null or private.team_role(new.user_id) is null then return new; end if;
  select count(*) into n from public.login_attempts a where a.user_id = new.user_id and not a.ok and a.at > new.at - interval '15 minutes';
  -- سطر واحد كل 15 دقيقة مهما كثرت المحاولات
  if n >= 5 and not exists (select 1 from private.platform_audit x where x.action = 'login_fails' and x.by_id = new.user_id and x.at > now() - interval '15 minutes') then
    perform private.platform_log(new.user_id, 'login_fails', 'profiles', new.user_id::text,
      (select full_name from public.profiles where id = new.user_id), null, jsonb_build_object('count', n));
  end if;
  return new;
end $$;
drop trigger if exists platform_fails on public.login_attempts;
create trigger platform_fails after insert on public.login_attempts for each row when (not new.ok) execute function private.platform_fails();

-- ---------- الحراسة ----------
-- لا يبقى النظام بلا مالك مهما كان طريق التعديل
create or replace function private.last_owner_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.is_super_admin and (tg_op = 'DELETE' or not new.is_super_admin)
     and not exists (select 1 from public.profiles p where p.is_super_admin and p.id <> old.id) then
    raise exception 'لا يمكن حذف أو تعطيل آخر مالك للمنصة';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
drop trigger if exists last_owner_guard on public.profiles;
create trigger last_owner_guard before update of is_super_admin or delete on public.profiles for each row execute function private.last_owner_guard();

-- حساب فريق المنصة لا يكون عضواً في حساب إدارة عميل
create or replace function private.team_no_member() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from private.platform_team t where t.user_id = new.user_id) then
    raise exception 'هذا الجوال لحساب من فريق المنصة، ولا يُضاف لحساب إدارة';
  end if;
  return new;
end $$;
drop trigger if exists team_no_member on public.memberships;
create trigger team_no_member before insert on public.memberships for each row execute function private.team_no_member();

create or replace function private.team_gate() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.platform_can('team.manage') then raise exception 'هذا لمالك المنصة فقط' using errcode = '42501'; end if;
end $$;

-- ---------- ما يستدعيه الموقع ----------
-- حالتي في فريق المنصة. null = لست منه
create or replace function public.platform_me() returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when private.team_role(auth.uid()) is null then null else (
    select jsonb_build_object('role', private.team_role(auth.uid()), 'active', coalesce(t.active, true), 'must_change', coalesce(t.must_change, false),
      'why', t.why, 'why_at', t.why_at, 'why_by', (select full_name from public.profiles where id = t.why_by),
      'perms', to_jsonb(private.platform_keys(private.platform_role(auth.uid()))))
    from (select 1) one left join private.platform_team t on t.user_id = auth.uid()) end
$$;

create or replace function public.platform_team_list() returns table(user_id uuid, name text, phone text, role text, active boolean, must_change boolean, last_in timestamptz)
language plpgsql security definer set search_path = '' as $$
begin
  perform private.team_gate();
  return query
  select p.id, p.full_name, p.phone, private.team_role(p.id), coalesce(t.active, true), coalesce(t.must_change, false),
    (select max(a.at) from public.login_attempts a where a.user_id = p.id and a.ok)
  from public.profiles p left join private.platform_team t on t.user_id = p.id
  where p.is_super_admin or t.user_id is not null
  order by array_position(array['owner', 'manager', 'reviewer', 'editor', 'viewer'], private.team_role(p.id)), p.full_name;
end $$;

-- الدور أو الإيقاف. لا يعدّل أحد حسابه هو، فلا يقفل المالك نفسه خارج النظام
create or replace function public.platform_team_update(p_user uuid, p_role text, p_active boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare was text; t private.platform_team; own boolean;
begin
  perform private.team_gate();
  if p_user = auth.uid() then raise exception 'لا تعدّل دورك أو تعطّل حسابك بنفسك. يقوم به مالك آخر، أو انقل الملكية'; end if;
  if p_role is null or p_role not in ('owner', 'manager', 'reviewer', 'editor', 'viewer') or p_active is null then raise exception 'اختر الدور والحالة'; end if;
  -- تغييران معاً لا يتركان النظام بلا مالك
  perform pg_advisory_xact_lock(hashtext('platform_team'));
  was := private.team_role(p_user);
  if was is null then raise exception 'ليس من فريق المنصة'; end if;
  select * into t from private.platform_team where user_id = p_user for update;
  own := p_role = 'owner' and p_active and not coalesce(t.must_change, false);
  if was = p_role and coalesce(t.active, true) = p_active then return; end if;
  if not own then update public.profiles set is_super_admin = false where id = p_user and is_super_admin; end if;
  if own then
    update public.profiles set is_super_admin = true where id = p_user;
    delete from private.platform_team where user_id = p_user;
  else
    insert into private.platform_team(user_id, role, active) values (p_user, p_role, p_active)
    on conflict (user_id) do update set role = excluded.role, active = excluded.active;
  end if;
  -- التعطيل يُخرجه من كل أجهزته فوراً
  if not p_active then delete from auth.sessions where user_id = p_user; end if;
  perform private.platform_log(auth.uid(), case when p_active and not coalesce(t.active, true) then 'team_enable' when not p_active then 'team_disable' else 'team_role' end,
    'team', p_user::text, (select full_name from public.profiles where id = p_user),
    jsonb_build_object('role', was, 'active', coalesce(t.active, true)), jsonb_build_object('role', p_role, 'active', p_active));
end $$;

-- نقل الملكية: العضو يصير مالكاً، وأنت تصير مدير منصة
create or replace function public.platform_transfer_owner(p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); was text;
begin
  perform private.team_gate();
  if p_user = me then raise exception 'أنت المالك'; end if;
  perform pg_advisory_xact_lock(hashtext('platform_team'));
  was := private.platform_role(p_user);
  if was is null then raise exception 'تنتقل الملكية إلى عضو فعّال غيّر كلمة سره المؤقتة'; end if;
  update public.profiles set is_super_admin = true where id = p_user;
  delete from private.platform_team where user_id = p_user;
  update public.profiles set is_super_admin = false where id = me;
  insert into private.platform_team(user_id, role) values (me, 'manager') on conflict (user_id) do update set role = 'manager', active = true, must_change = false;
  perform private.platform_log(me, 'owner_transfer', 'team', p_user::text, (select full_name from public.profiles where id = p_user),
    jsonb_build_object('role', was), jsonb_build_object('role', 'owner', 'previous_owner', 'manager'));
end $$;

-- عدّادات بلا أسماء (مؤشرات الزوار تأتي مع النقطة 43)
create or replace function public.platform_metrics() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.platform_can('metrics.read') then raise exception 'لا تملك صلاحية المؤشرات' using errcode = '42501'; end if;
  return (select jsonb_build_object('clients', count(*), 'trial', count(*) filter (where status = 'trial'), 'active', count(*) filter (where status = 'active'),
    'stop', count(*) filter (where status in ('readonly', 'suspended', 'grace'))) from public.organizations);
end $$;

-- قراءة السجل للمالك ومدير المنصة، بالفترة بتوقيت الكويت
create or replace function public.platform_audit_list(p_from date default null, p_to date default null, p_limit int default 1000)
returns table(id bigint, at timestamptz, by_name text, by_role text, action text, target_type text, target text, target_name text, before jsonb, after jsonb)
language plpgsql stable security definer set search_path = '' as $$
declare owner boolean := private.platform_role(auth.uid()) = 'owner';
begin
  if not private.platform_can('audit.read') then raise exception 'سجل التدقيق لمالك المنصة ومديرها' using errcode = '42501'; end if;
  return query
  select a.id, a.at, a.by_name, a.by_role, a.action, a.target_type, a.target, a.target_name, a.before, a.after
  from private.platform_audit a
  where (owner or not a.owner_only)
    and (p_from is null or a.at >= p_from::timestamp at time zone 'Asia/Kuwait')
    and (p_to is null or a.at < (p_to + 1)::timestamp at time zone 'Asia/Kuwait')
  order by a.at desc, a.id desc limit least(greatest(coalesce(p_limit, 1000), 1), 2000);
end $$;

-- «وصف النظام» من نصوص الصفحة: للمالك ومدير المنصة ومحرر المحتوى (كان للمالك وحده، ملف 036)
create or replace function public.sa_app_sub(p_text text) returns text
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); t text := btrim(regexp_replace(coalesce(p_text, ''), '\s+', ' ', 'g')); old text;
begin
  if not private.platform_can('content.edit') then raise exception 'تعديل نصوص الصفحة ليس من صلاحيتك' using errcode = '42501'; end if;
  if length(t) > 40 then raise exception 'الوصف 40 حرفاً على الأكثر'; end if;
  select c.v #>> '{}' into old from public.app_config c where c.k = 'brand_sub';
  if t = '' then delete from public.app_config where k = 'brand_sub';
  else insert into public.app_config(k, v, updated_at) values ('brand_sub', to_jsonb(t), now()) on conflict (k) do update set v = excluded.v, updated_at = excluded.updated_at; end if;
  insert into public.audit_log(org_id, user_id, action, table_name, before, after) values (null, me, 'set_app_sub', 'app_config', jsonb_build_object('text', coalesce(old, '')), jsonb_build_object('text', t));
  return nullif(t, '');
end $$;

-- ---------- ما تستدعيه دالة accounts (مفتاح الخدمة) ----------
create or replace function public.team_flags(p_user uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('role', private.team_role(p_user),
    'blocked', exists (select 1 from private.platform_team t where t.user_id = p_user and not t.active),
    'pending', exists (select 1 from private.platform_team t where t.user_id = p_user and t.must_change))
$$;

create or replace function public.team_add(p_by uuid, p_user uuid, p_role text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(private.platform_role(p_by), '') <> 'owner' then raise exception 'هذا لمالك المنصة فقط' using errcode = '42501'; end if;
  if p_role is null or p_role not in ('owner', 'manager', 'reviewer', 'editor', 'viewer') then raise exception 'اختر الدور'; end if;
  if private.team_role(p_user) is not null or exists (select 1 from public.memberships m where m.user_id = p_user) then raise exception 'هذا الجوال مسجّل لحساب آخر'; end if;
  insert into private.platform_team(user_id, role, must_change, why, why_at, why_by) values (p_user, p_role, true, 'new', now(), p_by);
  perform private.platform_log(p_by, 'team_add', 'team', p_user::text, (select full_name from public.profiles where id = p_user), null, jsonb_build_object('role', p_role));
end $$;

-- قبل كتابة كلمة السر المؤقتة: يُعلَّم الحساب ويُخرج من أجهزته، ويرى صاحبه من أعادها ومتى عند دخوله
create or replace function public.team_password_reset(p_by uuid, p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare r text;
begin
  if coalesce(private.platform_role(p_by), '') <> 'owner' then raise exception 'هذا لمالك المنصة فقط' using errcode = '42501'; end if;
  if p_by = p_user then raise exception 'غيّر كلمة سرك من «حسابي»'; end if;
  perform pg_advisory_xact_lock(hashtext('platform_team'));
  r := private.team_role(p_user);
  if r is null then raise exception 'ليس من فريق المنصة'; end if;
  insert into private.platform_team(user_id, role, must_change, why, why_at, why_by) values (p_user, r, true, 'reset', now(), p_by)
  on conflict (user_id) do update set must_change = true, why = 'reset', why_at = now(), why_by = p_by;
  update public.profiles set is_super_admin = false where id = p_user and is_super_admin;
  delete from auth.sessions where user_id = p_user;
  perform private.platform_log(p_by, 'team_password_reset', 'team', p_user::text, (select full_name from public.profiles where id = p_user));
end $$;

-- صاحب الحساب غيّر كلمة سره المؤقتة: تُفعَّل صلاحياته
create or replace function public.team_password_done(p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare t private.platform_team;
begin
  select * into t from private.platform_team where user_id = p_user and must_change for update;
  if not found then return; end if;
  update private.platform_team set must_change = false, why = null, why_at = null, why_by = null where user_id = p_user;
  if t.role = 'owner' and t.active then
    update public.profiles set is_super_admin = true where id = p_user;
    delete from private.platform_team where user_id = p_user;
  end if;
  perform private.platform_log(p_user, 'team_password_changed', 'team', p_user::text, (select full_name from public.profiles where id = p_user));
end $$;

revoke all on function private.team_role(uuid), private.platform_role(uuid), private.platform_keys(text), private.platform_can(text),
  private.platform_log(uuid, text, text, text, text, jsonb, jsonb, boolean), private.platform_audit_lock(), private.platform_mirror(),
  private.platform_watch(), private.platform_fails(), private.last_owner_guard(), private.team_no_member(), private.team_gate() from public, anon, authenticated;
revoke all on function public.platform_me(), public.platform_team_list(), public.platform_team_update(uuid, text, boolean), public.platform_transfer_owner(uuid),
  public.platform_metrics(), public.platform_audit_list(date, date, int), public.sa_app_sub(text) from public, anon;
grant execute on function public.platform_me(), public.platform_team_list(), public.platform_team_update(uuid, text, boolean), public.platform_transfer_owner(uuid),
  public.platform_metrics(), public.platform_audit_list(date, date, int), public.sa_app_sub(text) to authenticated;
revoke all on function public.team_flags(uuid), public.team_add(uuid, uuid, text), public.team_password_reset(uuid, uuid), public.team_password_done(uuid) from public, anon, authenticated;
grant execute on function public.team_flags(uuid), public.team_add(uuid, uuid, text), public.team_password_reset(uuid, uuid), public.team_password_done(uuid) to service_role;

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 077 بنجاح' as "النتيجة",
  (select count(*) from pg_trigger where tgname in ('platform_audit_lock', 'platform_mirror', 'last_owner_guard', 'team_no_member') and not tgisinternal) = 4 as "الحراسة",
  (select count(*) from public.profiles where is_super_admin) as "عدد المالكين";
