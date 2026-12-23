-- ============================================================================
-- نظام إدارة العقارات: إنشاء قاعدة البيانات من الصفر (الإصدار 0.16.0)
-- ملف مولَّد تلقائياً بالأمر: bash tools/build-setup-sql.sh  (لا تعدّله يدوياً)
-- المصدر: ملفات التغييرات المرقمة في مجلد supabase بترتيبها.
--
-- الاستعمال: مشروع Supabase جديد فارغ ← SQL Editor ← الصق الملف كله ← Run.
-- يعمل مرة واحدة على مشروع فارغ. الملف كله في معاملة واحدة: إن فشل سطر لا يُنشأ شيء.
-- بعده: انشر دالة الخادم accounts، ثم افتح الموقع وأنشئ حساب صاحب النظام فوراً.
-- الخطوات كاملة في: supabase/دليل-إنشاء-موقع-جديد.md
-- ============================================================================

begin;

-- ############################################################################
-- من الملف: 001_schema_rls.sql
-- ############################################################################

-- نظام إدارة العقارات: المرحلة 1 (الإصدار 0.5.0)
-- الجداول، وعزل المنشآت بـ RLS، والدوال المساعدة، وسجل العمليات.
-- كل جدول عمل يحمل org_id، ولا يرى أحد صفاً إلا إذا كان عضواً نشطاً في منشأته.

create extension if not exists pgcrypto with schema extensions;
create schema if not exists private;

-- ============ جداول المنصة ============

create table public.plans (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  billing text not null check (billing in ('monthly','yearly')),
  pricing text not null default 'fixed' check (pricing in ('fixed','per_unit')),
  price_kwd numeric(12,3) not null default 0,
  units_included int not null default 0,
  users_included int not null default 0,
  price_per_extra_unit numeric(12,3) not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  kind text not null default 'owner' check (kind in ('owner','office')),
  slug text unique,
  logo_url text,
  phone text,
  civil_or_cr text,
  status text not null default 'trial' check (status in ('trial','active','grace','readonly','suspended')),
  plan_id uuid references public.plans(id),
  units_limit int,
  users_limit int,
  trial_ends_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  phone text,
  email text,
  is_super_admin boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.memberships (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('manager','accountant','maint','guard','viewer','tenant')),
  prop_ids uuid[] not null default '{}',
  tenant_id uuid,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (org_id, user_id)
);

create table public.invites (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  email text,
  phone text,
  role text not null check (role in ('manager','accountant','maint','guard','viewer','tenant')),
  prop_ids uuid[] not null default '{}',
  tenant_id uuid,
  token text not null unique default encode(extensions.gen_random_bytes(24),'hex'),
  expires_at timestamptz not null default now() + interval '7 days',
  accepted_at timestamptz,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);

create table public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  plan_id uuid references public.plans(id),
  period_start date not null,
  period_end date not null,
  status text not null default 'active' check (status in ('trial','active','ended','canceled')),
  auto_renew boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.invoices (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  subscription_id uuid references public.subscriptions(id),
  no text not null,
  amount_kwd numeric(12,3) not null,
  due_date date not null,
  status text not null default 'unpaid' check (status in ('unpaid','paid','void')),
  paid_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  invoice_id uuid references public.invoices(id),
  method text not null check (method in ('knet','transfer','cash','link')),
  gateway_ref text,
  amount_kwd numeric(12,3) not null,
  paid_at timestamptz not null default now(),
  recorded_by uuid default auth.uid()
);

-- مدة مجانية يدوية يمنحها صاحب النظام مع سبب
create table public.free_grants (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  days int not null check (days > 0),
  reason text not null,
  granted_by uuid default auth.uid(),
  granted_at timestamptz not null default now()
);

-- إذن الدعم: العميل يسمح لصاحب النظام بالاطلاع لمدة يختارها (ends_at فارغ = دائم حتى يلغيه)
create table public.support_grants (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  granted_by uuid default auth.uid(),
  starts_at timestamptz not null default now(),
  ends_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.audit_log (
  id bigint generated always as identity primary key,
  org_id uuid,   -- بلا ربط حتى يبقى السجل ولا يتعطل حذف المنشأة
  user_id uuid,
  action text not null,
  table_name text,
  row_id uuid,
  before jsonb,
  after jsonb,
  at timestamptz not null default now()
);

create table public.platform_settings (
  key text primary key,
  value jsonb not null
);

-- ============ جداول العمل (لكل منشأة) ============

create table public.properties (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  name text not null,
  ptype text, cat text, gov text, area text, block text, street text, avenue text, plot text,
  owner_name text,
  shared_parking jsonb,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid()
);

create table public.units (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  prop_id uuid not null references public.properties(id) on delete cascade,
  no text not null,
  paci_no text,
  type text, floor text,
  rent numeric(12,3),
  rooms text, area numeric,
  pk text, link_unit_id uuid,
  svc boolean not null default false,
  maint boolean not null default false,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid()
);

create table public.tenants (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  name text not null,
  kind text check (kind in ('فرد','شركة')),
  phone text, civil text,
  user_id uuid references auth.users(id),
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid()
);

create table public.leases (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  no text not null,
  unit_id uuid not null references public.units(id),
  tenant_id uuid not null references public.tenants(id),
  start date not null,
  "end" date,
  rent numeric(12,3) not null,
  deposit numeric(12,3) not null default 0,
  purpose text,
  ended_at date,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid()
);

create table public.txns (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  no text not null,
  kind text not null check (kind in ('in','out')),
  cat text, amount numeric(12,3) not null check (amount > 0),
  date date not null, method text,
  prop_id uuid references public.properties(id),
  unit_id uuid references public.units(id),
  lease_id uuid references public.leases(id),
  tenant_id uuid references public.tenants(id),
  payee text, manual_no text, photo_path text,
  void_reason text, void_by uuid, void_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid()
);

create table public.maint (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  prop_id uuid references public.properties(id),
  unit_id uuid references public.units(id),
  title text not null, cat text,
  status text not null default 'open' check (status in ('open','prog','done','canceled')),
  block text, vendor text, cost numeric(12,3),
  date date, txn_id uuid references public.txns(id),
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid()
);

create table public.workers (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  name text not null, job text, phone text, civil text,
  salary numeric(12,3), prop_ids uuid[] not null default '{}',
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid()
);

create table public.maint_contracts (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  prop_id uuid references public.properties(id),
  vendor text not null, scope text,
  start date, "end" date, amount numeric(12,3), visits int,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid()
);

create table public.counters (
  org_id uuid not null references public.organizations(id) on delete cascade,
  kind text not null,
  last_no int not null default 0,
  primary key (org_id, kind)
);

-- فهارس org_id
create index on public.memberships(user_id);
create index on public.properties(org_id);
create index on public.units(org_id, prop_id);
create index on public.tenants(org_id);
create index on public.leases(org_id, unit_id);
create index on public.leases(tenant_id);
create index on public.txns(org_id, prop_id);
create index on public.txns(tenant_id);
create index on public.maint(org_id, prop_id);
create index on public.workers(org_id);
create index on public.maint_contracts(org_id);
create index on public.audit_log(org_id, at);
create index on public.support_grants(org_id);
create index on public.invites(org_id);
create index on public.subscriptions(org_id);
create index on public.invoices(org_id);
create index on public.payments(org_id);
create index on public.free_grants(org_id);

-- ============ الدوال المساعدة (خارج public حتى لا تُستدعى من الموقع) ============

create or replace function private.is_super_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select p.is_super_admin from public.profiles p where p.id = auth.uid()), false)
$$;

-- دوري في المنشأة إن كنت عضواً نشطاً والمنشأة غير موقوفة
create or replace function private.my_role(org uuid) returns text
language sql stable security definer set search_path = '' as $$
  select m.role from public.memberships m
  join public.organizations o on o.id = m.org_id
  where m.org_id = org and m.user_id = auth.uid() and m.active and o.status <> 'suspended'
$$;

create or replace function private.my_membership(org uuid) returns public.memberships
language sql stable security definer set search_path = '' as $$
  select m.* from public.memberships m
  join public.organizations o on o.id = m.org_id
  where m.org_id = org and m.user_id = auth.uid() and m.active and o.status <> 'suspended'
$$;

-- المنشأة تقبل الكتابة (ليست قراءة فقط ولا موقوفة)
create or replace function private.org_writable(org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.organizations o where o.id = org and o.status in ('trial','active','grace'))
$$;

-- إذن دعم ساري لصاحب النظام
create or replace function private.has_support(org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_super_admin() and exists (
    select 1 from public.support_grants g
    where g.org_id = org and g.revoked_at is null and g.starts_at <= now()
      and (g.ends_at is null or g.ends_at > now()))
$$;

-- رؤية عقار: الأدوار الكاملة ترى كل العقارات، والحارس عقاراته فقط
create or replace function private.can_see_prop(org uuid, prop uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select case
    when private.has_support(org) then true
    else coalesce((select case
        when m.role in ('manager','accountant','maint','viewer') then true
        when m.role = 'guard' then prop = any(m.prop_ids)
        else false end
      from private.my_membership(org) m), false)
  end
$$;

-- المستأجر: رقم المستأجر المرتبط بعضويتي
create or replace function private.my_tenant(org uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select m.tenant_id from private.my_membership(org) m where m.role = 'tenant'
$$;

-- يحق لي الكتابة بأحد هذه الأدوار
create or replace function private.can_write(org uuid, roles text[]) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and coalesce(private.my_role(org) = any(roles), false)
$$;

create or replace function private.prop_of_unit(u uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select prop_id from public.units where id = u
$$;

-- ============ تفعيل RLS على كل الجداول ============

do $$ declare t text; begin
  foreach t in array array['plans','organizations','profiles','memberships','invites','subscriptions','invoices',
    'payments','free_grants','support_grants','audit_log','platform_settings','properties','units','tenants',
    'leases','txns','maint','workers','maint_contracts','counters'] loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end $$;

-- ----- المنصة -----
create policy plans_read on public.plans for select to authenticated using (true);
create policy plans_admin on public.plans for all to authenticated
  using ((select private.is_super_admin())) with check ((select private.is_super_admin()));

create policy org_read on public.organizations for select to authenticated
  using ((select private.is_super_admin()) or private.my_role(id) is not null);
create policy org_admin on public.organizations for all to authenticated
  using ((select private.is_super_admin())) with check ((select private.is_super_admin()));

create policy profiles_self on public.profiles for select to authenticated
  using (id = (select auth.uid()) or (select private.is_super_admin())
    or exists (select 1 from public.memberships a join public.memberships b on a.org_id = b.org_id
               where a.user_id = (select auth.uid()) and a.role = 'manager' and a.active and b.user_id = profiles.id));
create policy profiles_insert_self on public.profiles for insert to authenticated
  with check (id = (select auth.uid()) and is_super_admin = false);
create policy profiles_update_self on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));
-- لا أحد يرفع نفسه صاحب نظام: التعديل مسموح لأعمدة الاسم والجوال والبريد فقط
revoke update on public.profiles from authenticated;
grant update (full_name, phone, email) on public.profiles to authenticated;

create policy memb_read on public.memberships for select to authenticated
  using (user_id = (select auth.uid()) or private.my_role(org_id) = 'manager' or (select private.is_super_admin()));
create policy memb_manage on public.memberships for all to authenticated
  using (private.can_write(org_id, array['manager']))
  with check (private.can_write(org_id, array['manager']));

create policy inv_manage on public.invites for all to authenticated
  using (private.my_role(org_id) = 'manager' or (select private.is_super_admin()))
  with check (private.can_write(org_id, array['manager']) or (select private.is_super_admin()));

-- الاشتراك والفواتير والدفعات: المدير والمحاسب يرون، وصاحب النظام يدير
create policy sub_read on public.subscriptions for select to authenticated
  using (private.my_role(org_id) in ('manager','accountant') or (select private.is_super_admin()));
create policy sub_admin on public.subscriptions for all to authenticated
  using ((select private.is_super_admin())) with check ((select private.is_super_admin()));
create policy invc_read on public.invoices for select to authenticated
  using (private.my_role(org_id) in ('manager','accountant') or (select private.is_super_admin()));
create policy invc_admin on public.invoices for all to authenticated
  using ((select private.is_super_admin())) with check ((select private.is_super_admin()));
create policy pay_read on public.payments for select to authenticated
  using (private.my_role(org_id) in ('manager','accountant') or (select private.is_super_admin()));
create policy pay_admin on public.payments for all to authenticated
  using ((select private.is_super_admin())) with check ((select private.is_super_admin()));
create policy free_read on public.free_grants for select to authenticated
  using (private.my_role(org_id) = 'manager' or (select private.is_super_admin()));
create policy free_admin on public.free_grants for all to authenticated
  using ((select private.is_super_admin())) with check ((select private.is_super_admin()));

-- إذن الدعم: يمنحه ويلغيه مدير المنشأة فقط، وصاحب النظام يراه
create policy sg_read on public.support_grants for select to authenticated
  using (private.my_role(org_id) = 'manager' or (select private.is_super_admin()));
create policy sg_insert on public.support_grants for insert to authenticated
  with check (private.my_role(org_id) = 'manager');
create policy sg_update on public.support_grants for update to authenticated
  using (private.my_role(org_id) = 'manager') with check (private.my_role(org_id) = 'manager');

-- سجل العمليات: يكتبه المُشغِّل فقط، ويقرؤه المدير وصاحب النظام
create policy audit_read on public.audit_log for select to authenticated
  using (private.my_role(org_id) = 'manager' or (select private.is_super_admin()));

create policy settings_admin on public.platform_settings for all to authenticated
  using ((select private.is_super_admin())) with check ((select private.is_super_admin()));

-- ----- العمل -----
-- العقارات
create policy prop_read on public.properties for select to authenticated
  using (private.can_see_prop(org_id, id));
create policy prop_write on public.properties for all to authenticated
  using (private.can_write(org_id, array['manager']))
  with check (private.can_write(org_id, array['manager']));

-- الوحدات
create policy unit_read on public.units for select to authenticated
  using (private.can_see_prop(org_id, prop_id)
    or exists (select 1 from public.leases l where l.unit_id = units.id and l.tenant_id = private.my_tenant(units.org_id)));
create policy unit_write on public.units for all to authenticated
  using (private.can_write(org_id, array['manager']))
  with check (private.can_write(org_id, array['manager']));

-- المستأجرون
create policy ten_read on public.tenants for select to authenticated
  using (private.my_role(org_id) in ('manager','accountant','viewer') or private.has_support(org_id)
    or id = private.my_tenant(org_id)
    or (private.my_role(org_id) = 'guard' and exists (
          select 1 from public.leases l join public.units u on u.id = l.unit_id
          where l.tenant_id = tenants.id and private.can_see_prop(tenants.org_id, u.prop_id))));
create policy ten_write on public.tenants for all to authenticated
  using (private.can_write(org_id, array['manager']))
  with check (private.can_write(org_id, array['manager']));

-- العقود
create policy lease_read on public.leases for select to authenticated
  using ((private.my_role(org_id) <> 'maint' and private.can_see_prop(org_id, private.prop_of_unit(unit_id)))
    or tenant_id = private.my_tenant(org_id));
create policy lease_write on public.leases for all to authenticated
  using (private.can_write(org_id, array['manager']))
  with check (private.can_write(org_id, array['manager']));

-- السندات: لا حذف لأي دور
create policy txn_read on public.txns for select to authenticated
  using ((private.my_role(org_id) in ('manager','accountant','viewer') or private.has_support(org_id))
    or (private.my_role(org_id) = 'guard' and kind = 'in' and private.can_see_prop(org_id, prop_id))
    or (tenant_id is not null and tenant_id = private.my_tenant(org_id)));
create policy txn_insert on public.txns for insert to authenticated
  with check (private.can_write(org_id, array['manager','accountant'])
    or (private.can_write(org_id, array['guard']) and kind = 'in' and private.can_see_prop(org_id, prop_id)));
create policy txn_update on public.txns for update to authenticated
  using (private.can_write(org_id, array['manager'])
    or (private.can_write(org_id, array['accountant']) and created_at::date = current_date)
    or (private.can_write(org_id, array['guard']) and created_by = (select auth.uid()) and created_at::date = current_date))
  with check (private.org_writable(org_id));

-- الصيانة
create policy maint_read on public.maint for select to authenticated
  using (private.can_see_prop(org_id, prop_id)
    or (unit_id is not null and exists (select 1 from public.leases l
          where l.unit_id = maint.unit_id and l.tenant_id = private.my_tenant(maint.org_id))));
create policy maint_insert on public.maint for insert to authenticated
  with check (private.can_write(org_id, array['manager','maint'])
    or (private.can_write(org_id, array['guard']) and private.can_see_prop(org_id, prop_id))
    or (private.can_write(org_id, array['tenant']) and exists (select 1 from public.leases l
          where l.unit_id = maint.unit_id and l.tenant_id = private.my_tenant(maint.org_id))));
create policy maint_update on public.maint for update to authenticated
  using (private.can_write(org_id, array['manager','maint']))
  with check (private.can_write(org_id, array['manager','maint']));

-- العمال وعقود الصيانة
create policy work_read on public.workers for select to authenticated
  using (private.my_role(org_id) in ('manager','accountant','viewer') or private.has_support(org_id));
create policy work_write on public.workers for all to authenticated
  using (private.can_write(org_id, array['manager'])) with check (private.can_write(org_id, array['manager']));
create policy mc_read on public.maint_contracts for select to authenticated
  using (private.my_role(org_id) in ('manager','accountant','maint','viewer') or private.has_support(org_id));
create policy mc_write on public.maint_contracts for all to authenticated
  using (private.can_write(org_id, array['manager'])) with check (private.can_write(org_id, array['manager']));

-- العدادات: لا وصول مباشر، فقط عبر next_no
-- (RLS مفعّل بلا سياسات = ممنوع)

-- ============ ترقيم السندات والعقود لكل منشأة ============
create or replace function public.next_no(org uuid, k text) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if private.my_role(org) is null or not private.org_writable(org) then
    raise exception 'not allowed';
  end if;
  insert into public.counters(org_id, kind, last_no) values (org, k, 1)
  on conflict (org_id, kind) do update set last_no = public.counters.last_no + 1
  returning last_no into n;
  return n;
end $$;
revoke execute on function public.next_no(uuid, text) from public, anon;
grant execute on function public.next_no(uuid, text) to authenticated;

-- ============ إنشاء منشأة جديدة (تسجيل ذاتي، تجربة 3 أشهر) ============
create or replace function public.create_org(p_name text, p_kind text default 'owner') returns uuid
language plpgsql security definer set search_path = '' as $$
declare o uuid;
begin
  if auth.uid() is null then raise exception 'login required'; end if;
  insert into public.organizations(name, kind, status, trial_ends_at)
  values (p_name, p_kind, 'trial', now() + interval '3 months') returning id into o;
  insert into public.memberships(org_id, user_id, role) values (o, auth.uid(), 'manager');
  insert into public.audit_log(org_id, user_id, action, table_name, row_id)
  values (o, auth.uid(), 'create_org', 'organizations', o);
  return o;
end $$;
revoke execute on function public.create_org(text, text) from public, anon;
grant execute on function public.create_org(text, text) to authenticated;

-- ============ سجل العمليات التلقائي ============
create or replace function private.audit() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.audit_log(org_id, user_id, action, table_name, row_id, before, after)
  values (coalesce(new.org_id, old.org_id), auth.uid(), lower(tg_op), tg_table_name,
          coalesce(new.id, old.id),
          case when tg_op <> 'INSERT' then to_jsonb(old) end,
          case when tg_op <> 'DELETE' then to_jsonb(new) end);
  return coalesce(new, old);
end $$;

do $$ declare t text; begin
  foreach t in array array['properties','units','tenants','leases','txns','maint','workers','maint_contracts',
    'memberships','support_grants','free_grants','payments'] loop
    execute format('create trigger audit_%1$s after insert or update or delete on public.%1$I
                    for each row execute function private.audit()', t);
  end loop;
end $$;

-- منع تغيير org_id بعد الإنشاء
create or replace function private.lock_org_id() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.org_id <> old.org_id then raise exception 'org_id cannot change'; end if;
  return new;
end $$;
do $$ declare t text; begin
  foreach t in array array['properties','units','tenants','leases','txns','maint','workers','maint_contracts','memberships'] loop
    execute format('create trigger lock_org_%1$s before update on public.%1$I
                    for each row execute function private.lock_org_id()', t);
  end loop;
end $$;

-- السند: لا يتغير بعد تسجيله إلا حقول الإلغاء وصورة الإيصال
create or replace function private.txn_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if (to_jsonb(new) - array['void_reason','void_by','void_at','photo_path','manual_no'])
     is distinct from (to_jsonb(old) - array['void_reason','void_by','void_at','photo_path','manual_no']) then
    raise exception 'receipt fields are locked; void it instead';
  end if;
  if old.void_at is not null and new.void_at is distinct from old.void_at then
    raise exception 'already voided';
  end if;
  return new;
end $$;
create trigger txn_guard before update on public.txns for each row execute function private.txn_guard();

-- الدوال الخاصة لا تُستدعى مباشرة من الموقع
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

-- ============ الصلاحيات على الجداول (المشروع الجديد لا يمنحها تلقائياً) ============
grant select, insert, update, delete on
  public.plans, public.organizations, public.memberships, public.invites, public.subscriptions,
  public.invoices, public.payments, public.free_grants, public.platform_settings,
  public.properties, public.units, public.tenants, public.leases, public.txns, public.maint,
  public.workers, public.maint_contracts
to authenticated;
grant select, insert, update on public.support_grants to authenticated;
grant select, insert on public.profiles to authenticated;
grant update (full_name, phone, email) on public.profiles to authenticated;
grant select on public.audit_log to authenticated;
revoke all on all tables in schema public from anon;
-- دالة أنشأها Supabase لتفعيل RLS تلقائياً: لا تُستدعى من الموقع
-- (موجودة فقط في المشاريع المنشأة بخيار تفعيل RLS التلقائي، فلا خطأ إن غابت)
do $$ begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
  end if;
end $$;

-- ============ المرحلة 2 (0.6.0): صلاحيات دالة الحسابات ============
grant select, insert, update, delete on public.profiles, public.memberships, public.organizations to service_role;
grant select, insert on public.audit_log to service_role;
create unique index if not exists profiles_phone_uniq on public.profiles(phone) where phone is not null;
revoke update (phone, email) on public.profiles from authenticated;

-- ===== 0.7.0: منع حذف عميل بعد التجربة (إيقاف فقط)، وشعار المنشأة يرفعه مديرها =====
create or replace function private.org_delete_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if old.status <> 'trial' or (old.trial_ends_at is not null and old.trial_ends_at < now()) then
    raise exception 'لا يُحذف عميل انتهت تجربته أو اشترك، استخدم الإيقاف';
  end if;
  return old;
end $$;
drop trigger if exists org_delete_guard on public.organizations;
create trigger org_delete_guard before delete on public.organizations for each row execute function private.org_delete_guard();

create or replace function public.set_org_logo(p_org uuid, p_logo text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if private.my_role(p_org) is distinct from 'manager' and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_logo is not null and (length(p_logo) > 200000 or p_logo !~ '^data:image/(png|jpeg|webp);base64,') then raise exception 'invalid logo'; end if;
  update public.organizations set logo_url = p_logo where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_logo', 'organizations', p_org);
end $$;
revoke execute on function public.set_org_logo(uuid, text) from public, anon;
grant execute on function public.set_org_logo(uuid, text) to authenticated;

-- ===== 0.7.5: مستوى إذن الدعم =====
alter table public.support_grants add column if not exists level text not null default 'view';
alter table public.support_grants drop constraint if exists support_grants_level_chk;
alter table public.support_grants add constraint support_grants_level_chk check (level in ('view','edit','full'));
create or replace function private.support_level(org uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when not private.is_super_admin() then null else (
    select g.level from public.support_grants g
    where g.org_id = org and g.revoked_at is null and g.starts_at <= now()
      and (g.ends_at is null or g.ends_at > now())
    order by case g.level when 'full' then 3 when 'edit' then 2 else 1 end desc limit 1) end
$$;
grant execute on function private.support_level(uuid) to authenticated;

-- ===== 0.7.6: علامة المنشأة التجريبية =====
alter table public.organizations add column if not exists demo boolean not null default false;

-- ===== 0.7.11: ترويسة المكتب للطباعة =====
alter table public.organizations add column if not exists letterhead text;
create or replace function public.set_org_letterhead(p_org uuid, p_img text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if private.my_role(p_org) is distinct from 'manager' and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_img is not null and (length(p_img) > 700000 or p_img !~ '^data:image/(png|jpeg|webp);base64,') then raise exception 'invalid image'; end if;
  update public.organizations set letterhead = p_img where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_letterhead', 'organizations', p_org);
end $$;
revoke execute on function public.set_org_letterhead(uuid, text) from public, anon;
grant execute on function public.set_org_letterhead(uuid, text) to authenticated;

-- ===== 0.8.1 الدخول والتأمين =====
create table if not exists public.app_config (k text primary key, v jsonb not null, updated_at timestamptz default now());
alter table public.app_config enable row level security;
insert into public.app_config(k,v) values ('security_mode','"dev"') on conflict do nothing;

create table if not exists public.login_attempts (
  id bigserial primary key, ident text not null, ip text, ok boolean not null default false,
  ua text, device text, user_id uuid, at timestamptz not null default now());
alter table public.login_attempts enable row level security;
create index if not exists login_attempts_ident_at on public.login_attempts(ident, at desc);
create index if not exists login_attempts_ip_at on public.login_attempts(ip, at desc);
create index if not exists login_attempts_user_at on public.login_attempts(user_id, at desc);

-- سجل الدخول لمدير المنشأة (أو صاحب النظام)
create or replace function public.get_login_log(p_org uuid, p_limit int default 200)
returns table(at timestamptz, ok boolean, ident text, full_name text, ip text, ua text, device text)
language plpgsql security definer set search_path = public as $$
begin
  if not (exists(select 1 from profiles where id = auth.uid() and is_super_admin)
       or exists(select 1 from memberships where org_id = p_org and user_id = auth.uid() and role = 'manager' and active)) then
    raise exception 'not allowed';
  end if;
  return query
    select a.at, a.ok, a.ident, p.full_name, a.ip, a.ua, a.device
    from login_attempts a
    join profiles p on (p.id = a.user_id or (a.user_id is null and (a.ident = p.phone or lower(a.ident) = lower(p.email))))
    join memberships m on m.user_id = p.id and m.org_id = p_org
    order by a.at desc limit least(greatest(p_limit,1),1000);
end $$;
revoke all on function public.get_login_log(uuid,int) from public, anon;
grant execute on function public.get_login_log(uuid,int) to authenticated;

-- بعد تأكيد بريد حقيقي: ينسخ بريد الدخول إلى الملف الشخصي
create or replace function public.sync_my_email()
returns text language plpgsql security definer set search_path = public as $$
declare e text;
begin
  select email into e from auth.users where id = auth.uid();
  if e is null then raise exception 'no user'; end if;
  update profiles set email = e where id = auth.uid();
  return e;
end $$;
revoke all on function public.sync_my_email() from public, anon;
grant execute on function public.sync_my_email() to authenticated;
grant select, insert, update, delete on public.app_config, public.login_attempts to service_role;
grant usage, select on sequence public.login_attempts_id_seq to service_role;
create or replace function public.get_my_logins(p_limit int default 30)
returns table(at timestamptz, ok boolean, ip text, ua text, device text)
language sql security definer set search_path = public stable as $$
  select a.at, a.ok, a.ip, a.ua, a.device from login_attempts a
  where a.user_id = auth.uid() order by a.at desc limit least(greatest(p_limit,1),200);
$$;
revoke all on function public.get_my_logins(int) from public, anon;
grant execute on function public.get_my_logins(int) to authenticated;


-- ############################################################################
-- من الملف: 002_compound.sql
-- ############################################################################

-- 0.8.5: المجمع (عقار فيه عدة عمارات)
-- العمارات تُحفظ في العقار كقائمة [{ id, name }]، وكل وحدة تحمل معرف عمارتها.
-- يُطبَّق عند نقل البيانات من المتصفح إلى القاعدة (لم يُطبَّق بعد).
alter table public.properties add column if not exists blds jsonb;
alter table public.properties add column if not exists num jsonb;
alter table public.units add column if not exists bld text;
-- رقم الوحدة فريد داخل العمارة (أو داخل العقار إن لم يكن مجمعاً)
create unique index if not exists units_no_per_bld on public.units (prop_id, coalesce(bld, ''), no);


-- ############################################################################
-- من الملف: 003_profiles_insert_lock.sql
-- ############################################################################

-- 0.8.8 (مراجعة أمنية يومية، 18-12-2026)
-- المشكلة: أي مستخدم مسجَّل بلا ملف شخصي (مثل حساب أُنشئ مباشرة من خدمة الدخول) كان يستطيع إنشاء ملفه
-- بنفسه وكتابة جوال أو بريد شخص آخر لم يُسجَّل بعد. وعندها لو أضاف مدير منشأة ذلك الجوال كموظف،
-- تربط دالة الحسابات الحساب الخطأ بالمنشأة، ويدخل الدخول بالبريد إلى حساب غير صاحبه.
-- الحل: إنشاء الملف الشخصي من دالة الحسابات على الخادم فقط (مفتاح الخدمة)، لا من الموقع.
-- الموقع لا يُنشئ ملفات شخصية أصلاً، فلا يتأثر أي شيء ظاهر.
drop policy if exists profiles_insert_self on public.profiles;
revoke insert on public.profiles from authenticated;
-- البريد للدخول بالبريد يجب ألا يتكرر بين حسابين
create unique index if not exists profiles_email_uniq on public.profiles (lower(email)) where email is not null;


-- ############################################################################
-- من الملف: 004_grants_hardening.sql
-- ############################################################################

-- 0.8.9 (18-12-2026): تشديد الصلاحيات الافتراضية
-- وُجد عند مقارنة القاعدة الفعلية بملف الإنشاء: Supabase يمنح تلقائياً كل جدول جديد صلاحيات
-- TRUNCATE وTRIGGER وREFERENCES للزائر (anon) والمستخدم المسجَّل (authenticated). TRUNCATE يتجاوز RLS.
-- لا تُستعمل من الموقع (واجهة البيانات لا تنفذها)، لكن لا داعي لوجودها، فتُسحب الآن ومن أي جدول يُنشأ لاحقاً.
revoke truncate, trigger, references on all tables in schema public from anon, authenticated;
-- جدولا الإعداد وسجل محاولات الدخول للخادم وحده (دالة الحسابات بمفتاح الخدمة)
revoke all on public.app_config, public.login_attempts from anon, authenticated;
-- الزائر لا يقرأ ولا يكتب أي جدول (الدخول عبر دالة الحسابات على الخادم)
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;
-- الجداول التي تُنشأ لاحقاً: لا شيء للزائر، ولا TRUNCATE/TRIGGER/REFERENCES للمستخدم
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke truncate, trigger, references on tables from authenticated;


-- ############################################################################
-- من الملف: 005_split_costs.sql
-- ############################################################################

-- 0.9.0: الشقة الأم المقسمة و«على من التكاليف»
-- يُطبَّق عند نقل البيانات من المتصفح إلى القاعدة (لم يُطبَّق بعد)، مثل 002.
-- الشقة الأم: split (تاريخ التقسيم ومن قام به) وutil (طريقة توزيع الكهرباء والماء: بالتساوي أو بنسبة لكل وحدة).
-- الوحدة الفرعية: parent_id للأم، وretired إن أُلغي التقسيم وعليها تاريخ (تبقى للكشوف فقط).
alter table public.units add column if not exists parent_id uuid references public.units(id) on delete restrict;
alter table public.units add column if not exists split jsonb;
alter table public.units add column if not exists util jsonb;
alter table public.units add column if not exists retired date;
create index if not exists units_parent on public.units (parent_id) where parent_id is not null;
-- على من التكاليف: افتراضي العقار، ثم اختيار العقد (elec, water, ac, maint, common = incl|tenant|owner)
alter table public.properties add column if not exists costs jsonb;
alter table public.leases add column if not exists costs jsonb;
-- المستحقات الإضافية على العقد: كهرباء وماء موزعة، صيانة أو مشتركات على المستأجر بعد اعتمادها
alter table public.leases add column if not exists extras jsonb not null default '[]'::jsonb;
-- طلب الصيانة: على من (فارغ = تلقائي من العقد) والتحميل المعتمد على المستأجر
alter table public.maint add column if not exists who text check (who is null or who in ('owner','tenant'));
alter table public.maint add column if not exists charge jsonb;


-- ############################################################################
-- من الملف: 006_records.sql
-- ############################################################################

-- 0.10.0 (18-12-2026): نقل بيانات العقارات من المتصفح إلى قاعدة البيانات
-- كل سجل من بيانات المنشأة (عقار، وحدة، مستأجر، عقد، سند، طلب صيانة) يُحفظ كما هو في النظام،
-- في جدول واحد records: منشأة + نوع السجل + رقمه + بياناته. فتبقى كل ميزات النظام (المجمع، الشقة المقسمة،
-- «على من»، صور الإيصالات، البيانات التجريبية) دون جدول أو عمود جديد لكل ميزة.
-- الجداول المفصلة من 001 (properties, units ...) تبقى فارغة ومحجوزة لتقارير القاعدة لاحقاً.
-- العزل: لا يرى أحد سجلاً إلا عضو نشط في منشأته (والحارس عقاراته فقط)، أو صاحب النظام بإذن دعم ساري.

create table if not exists public.records (
  org_id uuid not null references public.organizations(id) on delete cascade,
  col text not null check (col in ('props','units','tenants','leases','txns','maint')),
  id text not null check (length(id) between 1 and 64),
  prop_id text,                    -- عقار السجل (لحصر الحارس في عقاراته)، فارغ للمستأجر
  data jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid default auth.uid(),
  primary key (org_id, col, id)
);
create index if not exists records_org_upd on public.records (org_id, updated_at);
alter table public.records enable row level security;

-- القراءة: أعضاء المنشأة (الحارس سجلات عقاراته وما لا عقار له كالمستأجرين)، أو صاحب النظام بإذن ساري
create or replace function private.rec_read(org uuid, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.support_level(org) is not null or coalesce((select case
      when m.role in ('manager','accountant','maint','viewer') then true
      when m.role = 'guard' then prop is null or prop = any(m.prop_ids::text[])
      else false end
    from private.my_membership(org) m), false)
$$;

-- الكتابة (إضافة وتعديل): حسب الدور ونوع السجل، والمنشأة غير موقوفة ولا قراءة فقط.
-- صاحب النظام بإذن «اطلاع وتعديل» أو «تحكم كامل».
create or replace function private.rec_write(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) in ('edit','full'), false) or coalesce((select case
      when m.role = 'manager' then true
      when m.role = 'accountant' then c in ('tenants','leases','txns','maint')
      when m.role = 'maint' then c in ('maint','txns')
      when m.role = 'guard' then c in ('txns','tenants') and (prop is null or prop = any(m.prop_ids::text[]))
      else false end
    from private.my_membership(org) m), false))
$$;

-- الحذف: المدير، والمحاسب لغير العقارات والوحدات، وصاحب النظام بإذن «تحكم كامل» فقط
create or replace function private.rec_delete(org uuid, c text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) = 'full', false) or coalesce((select case
      when m.role = 'manager' then true
      when m.role = 'accountant' then c in ('tenants','leases','txns','maint')
      else false end
    from private.my_membership(org) m), false))
$$;

drop policy if exists rec_select on public.records;
drop policy if exists rec_insert on public.records;
drop policy if exists rec_update on public.records;
drop policy if exists rec_delete on public.records;
create policy rec_select on public.records for select to authenticated using (private.rec_read(org_id, prop_id));
create policy rec_insert on public.records for insert to authenticated with check (private.rec_write(org_id, col, prop_id));
create policy rec_update on public.records for update to authenticated
  using (private.rec_read(org_id, prop_id) and private.rec_write(org_id, col, prop_id))
  with check (private.rec_write(org_id, col, prop_id));
create policy rec_delete on public.records for delete to authenticated using (private.rec_read(org_id, prop_id) and private.rec_delete(org_id, col));

-- وقت التعديل ومن قام به يكتبهما الخادم، ولا تنتقل السجلات بين المنشآت
create or replace function private.rec_stamp() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and (new.org_id <> old.org_id or new.col <> old.col or new.id <> old.id) then
    raise exception 'record key cannot change';
  end if;
  new.updated_at := now(); new.updated_by := auth.uid();
  return new;
end $$;
drop trigger if exists rec_stamp on public.records;
create trigger rec_stamp before insert or update on public.records for each row execute function private.rec_stamp();

-- سجل العمليات: كل إضافة وتعديل وحذف (بدون صورة الإيصال حتى لا يتضخم السجل)
alter table public.audit_log add column if not exists row_key text;
create or replace function private.audit_records() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and new.data = old.data then return new; end if;
  insert into public.audit_log(org_id, user_id, action, table_name, row_key, before, after)
  values (coalesce(new.org_id, old.org_id), auth.uid(), lower(tg_op), 'records.' || coalesce(new.col, old.col),
          coalesce(new.id, old.id),
          case when tg_op <> 'INSERT' then old.data - 'photo' end,
          case when tg_op <> 'DELETE' then new.data - 'photo' end);
  return coalesce(new, old);
end $$;
drop trigger if exists audit_records on public.records;
create trigger audit_records after insert or update or delete on public.records for each row execute function private.audit_records();

grant select, insert, update, delete on public.records to authenticated;
revoke all on public.records from anon;
revoke truncate, trigger, references on public.records from authenticated;
grant select, insert, update, delete on public.records to service_role;

-- اطلاع صاحب النظام على بيانات عميل: يُسجَّل كل فتح، ويراه مدير المنشأة في «إذن الدعم الفني»
create or replace function public.log_support_open(p_org uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare lv text := private.support_level(p_org);
begin
  if lv is null then raise exception 'no support grant'; end if;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id, after)
  values (p_org, auth.uid(), 'support_open', 'organizations', p_org, jsonb_build_object('level', lv));
  return lv;
end $$;
revoke execute on function public.log_support_open(uuid) from public, anon;
grant execute on function public.log_support_open(uuid) to authenticated;

-- الأرقام العامة لكل عميل (عدد العقارات والوحدات) لصاحب النظام، دون أي تفاصيل ودون إذن
create or replace function public.org_counts() returns table(org_id uuid, props int, units int)
language sql stable security definer set search_path = '' as $$
  select r.org_id, (count(*) filter (where r.col = 'props'))::int, (count(*) filter (where r.col = 'units'))::int
  from public.records r where private.is_super_admin() group by r.org_id
$$;
revoke execute on function public.org_counts() from public, anon;
grant execute on function public.org_counts() to authenticated;


-- ############################################################################
-- من الملف: 007_audit_read_support.sql
-- ############################################################################

-- 0.10.4 (19-12-2026، المراجعة الدورية): سجل العمليات لا يكشف بيانات العملاء لصاحب النظام بلا إذن دعم
-- منذ 0.10.0 يحفظ سجل العمليات (audit_log) نسخة «قبل» و«بعد» من كل سجل في records (أسماء المستأجرين، المبالغ، العقود).
-- وكانت سياسة القراءة تسمح لصاحب النظام بقراءة السجل كله لكل المنشآت، فيرى بياناتهم من السجل دون إذن دعم ساري،
-- وهذا يتجاوز قاعدة 0.10.0 (لا اطلاع على بيانات العميل إلا بإذن، ويُسجَّل الفتح).
-- الآن: مدير المنشأة يقرأ سجل منشأته كما كان. وصاحب النظام يقرأ أحداث الإدارة (الشعار، الترويسة، فتح العميل...)
-- لكل المنشآت، أما أحداث بيانات العقارات (records.*) فلا يقرؤها إلا ما دام لديه إذن دعم ساري لتلك المنشأة.
drop policy if exists audit_read on public.audit_log;
create policy audit_read on public.audit_log for select to authenticated
  using (
    private.my_role(org_id) = 'manager'
    or ((select private.is_super_admin())
        and (table_name is null or table_name not like 'records.%' or private.support_level(org_id) is not null))
  );


-- ############################################################################
-- من الملف: 008_print_layout.sql
-- ############################################################################

-- ============================================================================
-- 0.11.0: رأس الصفحة وتذييلها ومقاس الورق لكل مستند
-- letterhead_a5: صورة ترويسة ثانية لمستندات A5 (الإيصالات والسندات). إن كانت فارغة تُستعمل ترويسة A4.
-- print_cfg: إعدادات الطباعة (الطريقة: صورة/رأس وتذييل مكتوبان/بدون، نصوص الرأس والتذييل، مكان الشعار،
--            رقم الصفحة، ومقاس الورق لكل نوع مستند: A4 / A4 عرضي / A5 عرضي / A5 / حراري 80 و58 مم).
-- يُشغَّل مرة واحدة على قاعدة موجودة، ويدخل تلقائياً في setup.sql.
-- ============================================================================
alter table public.organizations add column if not exists letterhead_a5 text;
alter table public.organizations add column if not exists print_cfg jsonb;

create or replace function public.set_org_letterhead_a5(p_org uuid, p_img text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if private.my_role(p_org) is distinct from 'manager' and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_img is not null and (length(p_img) > 700000 or p_img !~ '^data:image/(png|jpeg|webp);base64,') then raise exception 'invalid image'; end if;
  update public.organizations set letterhead_a5 = p_img where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_letterhead_a5', 'organizations', p_org);
end $$;
revoke execute on function public.set_org_letterhead_a5(uuid, text) from public, anon;
grant execute on function public.set_org_letterhead_a5(uuid, text) to authenticated;

create or replace function public.set_org_print(p_org uuid, p_cfg jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if private.my_role(p_org) is distinct from 'manager' and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_cfg is not null and (jsonb_typeof(p_cfg) <> 'object' or length(p_cfg::text) > 20000) then raise exception 'invalid print settings'; end if;
  update public.organizations set print_cfg = p_cfg where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_print', 'organizations', p_org);
end $$;
revoke execute on function public.set_org_print(uuid, jsonb) from public, anon;
grant execute on function public.set_org_print(uuid, jsonb) to authenticated;


-- ############################################################################
-- من الملف: 009_txn_dedupe.sql
-- ############################################################################

-- 0.13.11 (21-12-2026): منع تسجيل السند نفسه مرتين من جهازين
-- البلاغ: فُتح «تحصيل سريع» لنفس الدفعة على الجوال والكمبيوتر معاً، فسُجّلت مرتين وظهر سندا قبض مكرران.
-- الحل: كل سند مرتبط بعقد أو بطلب صيانة يحمل في بياناته مفتاحاً ck من حالة الشاشة التي رآها المستخدم
-- (النوع + العقد + آخر سند من النوع نفسه عليه، أو طلب الصيانة + سنده السابق).
-- هذا الفهرس الفريد يجعل القاعدة نفسها تقبل أول سند بالمفتاح وترفض الثاني (خطأ 23505) في نفس لحظة الحفظ،
-- فلا يُعتمد على نسخة الجهاز. والسندات القديمة بلا مفتاح لا يشملها الفهرس.
create unique index if not exists records_txn_ck on public.records (org_id, (data->>'ck'))
  where col = 'txns' and data ? 'ck';


-- ############################################################################
-- من الملف: 010_doc_no_unique.sql
-- ############################################################################

-- 0.13.12 (21-12-2026): رقم السند لا يتكرر من جهازين
-- البلاغ: جهازان سجّلا في نفس اللحظة فأخذ السندان الرقم نفسه «ق 1/2026»، لأن كل جهاز يحسب الرقم التالي من نسخته.
-- الحل: القاعدة تمنع تكرار رقم المستند التلقائي في المنشأة: سندات القبض «ق» والصرف «ص» والحجوزات «ح» بصيغة رقم/سنة.
-- الجهاز الذي يُرفض رقمه يأخذ الرقم التالي ويعيد الإرسال تلقائياً (لا يتغيّر شكل الترقيم).
-- أرقام العقود «ع» لا يشملها لأنها تُكتب يدوياً أحياناً، ولا أرقام البيانات التجريبية القديمة (ق-0001).
create unique index if not exists records_doc_no on public.records (org_id, col, (data->>'no'))
  where (col = 'txns' and data->>'no' ~ '^[قص] [0-9]+/[0-9]{4}$')
     or (col = 'leases' and data->>'no' ~ '^ح [0-9]+/[0-9]{4}$');


-- ############################################################################
-- من الملف: 011_guard_scope_doc_no.sql
-- ############################################################################

-- 0.13.13 (22-12-2026، المراجعة الدورية): حصر الحارس في عقاراته فعلاً، ورقم السند التالي من القاعدة
-- 1) كان الحارس يقرأ ويكتب كل سجل بلا عقار، والمقصود المستأجرون فقط (لا عقار لهم في السجل).
--    فكانت مصروفات المكتب العامة (سند صرف بلا عقار) مقروءة له من خارج الشاشات. الآن بلا عقار = المستأجرون فقط.
-- 2) كان عقار السجل prop_id يُؤخذ كما يرسله المتصفح، فيمكن لحارس أن يسجّل سنداً على عقار غير عقاره.
--    الآن يأخذه الخادم من بيانات السجل نفسها قبل فحص الصلاحية.
-- 3) next_doc_no: الحارس لا يرى سندات باقي العقارات، فكان رقمه التالي أقل من الموجود بكثير ويُرفض مرة بعد مرة.
--    الدالة تعطي الرقم التالي في المنشأة كلها، وهو رقم فقط بلا أي بيانات أخرى.

create or replace function private.rec_read(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.support_level(org) is not null or coalesce((select case
      when m.role in ('manager','accountant','maint','viewer') then true
      when m.role = 'guard' then c = 'tenants' or prop = any(m.prop_ids::text[])
      else false end
    from private.my_membership(org) m), false)
$$;

create or replace function private.rec_write(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) in ('edit','full'), false) or coalesce((select case
      when m.role = 'manager' then true
      when m.role = 'accountant' then c in ('tenants','leases','txns','maint')
      when m.role = 'maint' then c in ('maint','txns')
      when m.role = 'guard' then c = 'tenants' or (c = 'txns' and prop = any(m.prop_ids::text[]))
      else false end
    from private.my_membership(org) m), false))
$$;

drop policy if exists rec_select on public.records;
drop policy if exists rec_update on public.records;
drop policy if exists rec_delete on public.records;
create policy rec_select on public.records for select to authenticated using (private.rec_read(org_id, col, prop_id));
create policy rec_update on public.records for update to authenticated
  using (private.rec_read(org_id, col, prop_id) and private.rec_write(org_id, col, prop_id))
  with check (private.rec_write(org_id, col, prop_id));
create policy rec_delete on public.records for delete to authenticated using (private.rec_read(org_id, col, prop_id) and private.rec_delete(org_id, col));
drop function if exists private.rec_read(uuid, text);

create or replace function private.rec_stamp() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and (new.org_id <> old.org_id or new.col <> old.col or new.id <> old.id) then
    raise exception 'record key cannot change';
  end if;
  new.prop_id := case new.col when 'props' then new.id when 'tenants' then null
    else coalesce(nullif(new.data->>'propId', ''), new.prop_id) end;
  new.updated_at := now(); new.updated_by := auth.uid();
  return new;
end $$;

create or replace function public.next_doc_no(p_org uuid, p_prefix text, p_year text) returns int
language plpgsql stable security definer set search_path = '' as $$
declare n int;
begin
  if coalesce(private.my_role(p_org) in ('manager','accountant','maint','guard'), false) is not true
     and coalesce(private.support_level(p_org) in ('edit','full'), false) is not true then raise exception 'not allowed'; end if;
  if p_prefix not in ('ق','ص','ح') or p_year !~ '^[0-9]{4}$' then raise exception 'invalid number'; end if;
  select max(substring(r.data->>'no' from '^[^ ]+ ([0-9]{1,8})/')::int) into n from public.records r
    where r.org_id = p_org and r.col = case when p_prefix = 'ح' then 'leases' else 'txns' end
      and r.data->>'no' ~ ('^' || p_prefix || ' [0-9]{1,8}/' || p_year || '$');
  return coalesce(n, 0) + 1;
end $$;
revoke execute on function public.next_doc_no(uuid, text, text) from public, anon;
grant execute on function public.next_doc_no(uuid, text, text) to authenticated;


-- ############################################################################
-- من الملف: 012_documents.sql
-- ############################################################################

-- 0.14.0 (22-12-2026): المستندات والأرشفة، ومنع الحذف النهائي
-- 1) نوع سجل جديد docs في records (حالة المستند، النسخة الموقّعة، مكان الأصل، سجل الحركات).
-- 2) لا يُحذف عقد ولا سند ولا طلب صيانة ولا مستند ولا أي سجل آخر (البيانات التجريبية وحدها تُحذف).
-- 3) المستند الموقّع لا تتغير ملفاته، وسجل حركاته لا يُنقص، والإلغاء والأرشفة والاستبدال للمدير.
-- 4) مخزن ملفات خاص docs: قراءة ورفع فقط، بلا تعديل ولا حذف.

alter table public.records drop constraint if exists records_col_check;
alter table public.records add constraint records_col_check check (col in ('props','units','tenants','leases','txns','maint','docs'));

create or replace function private.rec_write(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) in ('edit','full'), false) or coalesce((select case
      when m.role = 'manager' then true
      when m.role = 'accountant' then c in ('tenants','leases','txns','maint','docs')
      when m.role = 'maint' then c in ('maint','txns','docs')
      when m.role = 'guard' then c = 'tenants' or (c in ('txns','docs') and prop = any(m.prop_ids::text[]))
      else false end
    from private.my_membership(org) m), false))
$$;

create or replace function private.rec_no_delete() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- حذف المنشأة نفسها (من لوحة القاعدة) يحذف سجلاتها، والبيانات التجريبية تُحذف
  if old.data ? 'demo' or not exists (select 1 from public.organizations o where o.id = old.org_id) then return old; end if;
  raise exception 'hard delete is not allowed: archive or cancel instead' using errcode = '42501';
end $$;
drop trigger if exists rec_no_delete on public.records;
create trigger rec_no_delete before delete on public.records for each row execute function private.rec_no_delete();

create or replace function private.rec_guard_update() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- لا يُوسم سجل حقيقي «تجريبياً» ليُحذف
  if new.data ? 'demo' and not old.data ? 'demo' then
    raise exception 'cannot mark a real record as demo' using errcode = '42501';
  end if;
  if new.col <> 'docs' then return new; end if;
  if old.data ? 'signed' and ((new.data->'signed') is distinct from (old.data->'signed')
      or (new.data->'files') is distinct from (old.data->'files') or (new.data->'snap') is distinct from coalesce(old.data->'snap', new.data->'snap')) then
    raise exception 'signed document is locked' using errcode = '42501';
  end if;
  if not coalesce(new.data->'log', '[]'::jsonb) @> coalesce(old.data->'log', '[]'::jsonb) then
    raise exception 'audit log cannot be reduced' using errcode = '42501';
  end if;
  if ((new.data->'void') is distinct from (old.data->'void') or (new.data->'arch') is distinct from (old.data->'arch') or (new.data->'next') is distinct from (old.data->'next'))
     and coalesce(private.my_role(new.org_id) = 'manager', false) is not true
     and coalesce(private.support_level(new.org_id) in ('edit','full'), false) is not true then
    raise exception 'manager only' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists rec_guard_update on public.records;
create trigger rec_guard_update before update on public.records for each row execute function private.rec_guard_update();

-- مخزن الملفات. المسار: المنشأة/العقار (أو _)/المستند/الملف
do $$ begin
  if to_regclass('storage.objects') is null then return; end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('docs', 'docs', false, 5242880, array['image/jpeg','image/png','image/webp','application/pdf'])
  on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
  execute 'drop policy if exists docs_read on storage.objects';
  execute $p$create policy docs_read on storage.objects for select to authenticated using (
    bucket_id = 'docs' and private.rec_read(((storage.foldername(name))[1])::uuid, 'docs', nullif((storage.foldername(name))[2], '_')))$p$;
  execute 'drop policy if exists docs_add on storage.objects';
  execute $p$create policy docs_add on storage.objects for insert to authenticated with check (
    bucket_id = 'docs' and private.rec_write(((storage.foldername(name))[1])::uuid, 'docs', nullif((storage.foldername(name))[2], '_')))$p$;
end $$;


-- ############################################################################
-- من الملف: 013_records_read_speed.sql
-- ############################################################################

-- 0.14.2 (23-12-2026): تسريع قراءة السجلات. كانت سياسة القراءة تستدعي private.rec_read لكل سجل
-- (نحو 6 ثوانٍ للدفعة في منشأة بها 7800 سجل، ومهلة الطلب 8 ثوانٍ فيتعذّر التحميل).
-- الآن تُحسب صلاحيات المستخدم مرة واحدة في الطلب، ثم تُقارن بأعمدة السجل. الصلاحيات نفسها بلا تغيير.

-- المنشآت التي يقرأ المستخدم كل سجلاتها (مدير، محاسب، صيانة، مشاهد، أو إذن دعم)
create or replace function private.read_all_orgs() returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(x.org), '{}') from (
    select m.org_id as org from public.memberships m where m.user_id = auth.uid()
    union
    select g.org_id from public.support_grants g where private.is_super_admin()
  ) x where private.rec_read(x.org, '', null)
$$;

-- منشآت المستخدم فيها حارس (يقرأ كل المستأجرين)
create or replace function private.guard_orgs() returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(m.org_id), '{}') from public.memberships m
  join public.organizations o on o.id = m.org_id
  where m.user_id = auth.uid() and m.active and o.status <> 'suspended' and m.role = 'guard'
$$;

-- عقارات الحارس بصيغة «المنشأة/العقار»
create or replace function private.guard_props() returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(m.org_id::text || '/' || p), '{}') from public.memberships m
  join public.organizations o on o.id = m.org_id
  cross join unnest(m.prop_ids::text[]) p
  where m.user_id = auth.uid() and m.active and o.status <> 'suspended' and m.role = 'guard'
$$;

grant execute on function private.read_all_orgs(), private.guard_orgs(), private.guard_props() to authenticated;

drop policy if exists rec_select on public.records;
create policy rec_select on public.records for select to authenticated using (
  org_id = any ((select private.read_all_orgs())::uuid[])
  or (col = 'tenants' and org_id = any ((select private.guard_orgs())::uuid[]))
  or (org_id::text || '/' || prop_id) = any ((select private.guard_props())::text[])
);


-- ############################################################################
-- من الملف: 014_org_img_ver.sql
-- ############################################################################

-- 0.14.4 (23-12-2026): بصمة صور المنشأة (الشعار والترويسة)، حتى لا تُنزَّل الصور مع كل دخول بل عند تغيّرها فقط.
-- دالة محسوبة تظهر كعمود img_ver في organizations، وتخضع لنفس صلاحيات قراءة المنشأة.
create or replace function public.img_ver(o public.organizations) returns text
language sql stable set search_path = '' as $$
  select md5(coalesce(o.logo_url, '') || '|' || coalesce(o.letterhead, '') || '|' || coalesce(o.letterhead_a5, ''))
$$;
revoke execute on function public.img_ver(public.organizations) from public, anon;
grant execute on function public.img_ver(public.organizations) to authenticated;
notify pgrst, 'reload schema';


-- ############################################################################
-- من الملف: 015_review_locks.sql
-- ############################################################################

-- 0.14.5 (23-12-2026): بنود المراجعة الشاملة S1 وS2 وD3
-- S1) فتح منشأة جديدة لصاحب النظام فقط (دالة الخادم accounts). كانت create_org متاحة لأي حساب مسجّل.
-- S2) السند المالي: بعد يوم تسجيله لا يتغير مبلغه ولا تاريخه ولا رقمه ولا أطرافه ولا إلغاؤه إلا من المدير
--     (أو صاحب النظام بإذن دعم للتعديل). كانت القاعدة في المتصفح وحده.
-- D3) لا عقدان ولا حجزان متداخلان على الوحدة نفسها، ولا على الشقة الأم مع وحداتها، ولو من جهازين معاً.

revoke execute on function public.create_org(text, text) from public, anon, authenticated;

-- هل سُجّل السند اليوم (بتوقيت الكويت)؟ التاريخ غير المفهوم يُعد قديماً
create or replace function private.txn_today(d jsonb) returns boolean
language plpgsql stable set search_path = '' as $$
declare v text := coalesce(nullif(d->>'at', ''), d->>'date'); t date := (now() at time zone 'Asia/Kuwait')::date;
begin
  if v is null then return false; end if;
  if length(v) <= 10 then return v = t::text; end if;
  return (v::timestamptz at time zone 'Asia/Kuwait')::date = t;
exception when others then return false;
end $$;

create or replace function private.rec_guard_update() returns trigger
language plpgsql security definer set search_path = '' as $$
declare k text;
begin
  -- لا يُوسم سجل حقيقي «تجريبياً» ليُحذف
  if new.data ? 'demo' and not old.data ? 'demo' then
    raise exception 'cannot mark a real record as demo' using errcode = '42501';
  end if;
  if new.col = 'txns' and auth.uid() is not null and new.data is distinct from old.data
     and not private.txn_today(old.data)
     and coalesce(private.my_role(new.org_id) = 'manager', false) is not true
     and coalesce(private.support_level(new.org_id) in ('edit','full'), false) is not true then
    foreach k in array array['amount','date','no','kind','cat','propId','unitId','leaseId','tenantId','payee','ck','by','byId','at','void'] loop
      if (new.data->k) is distinct from (old.data->k) then
        raise exception 'receipt is locked: manager only' using errcode = '42501';
      end if;
    end loop;
  end if;
  if new.col = 'txns' and auth.uid() is not null and not old.data ? 'demo' and (new.data->'at') is distinct from (old.data->'at') then
    raise exception 'receipt time cannot change' using errcode = '42501';
  end if;
  if new.col <> 'docs' then return new; end if;
  if old.data ? 'signed' and ((new.data->'signed') is distinct from (old.data->'signed')
      or (new.data->'files') is distinct from (old.data->'files') or (new.data->'snap') is distinct from coalesce(old.data->'snap', new.data->'snap')) then
    raise exception 'signed document is locked' using errcode = '42501';
  end if;
  if not coalesce(new.data->'log', '[]'::jsonb) @> coalesce(old.data->'log', '[]'::jsonb) then
    raise exception 'audit log cannot be reduced' using errcode = '42501';
  end if;
  if ((new.data->'void') is distinct from (old.data->'void') or (new.data->'arch') is distinct from (old.data->'arch') or (new.data->'next') is distinct from (old.data->'next'))
     and coalesce(private.my_role(new.org_id) = 'manager', false) is not true
     and coalesce(private.support_level(new.org_id) in ('edit','full'), false) is not true then
    raise exception 'manager only' using errcode = '42501';
  end if;
  return new;
end $$;

create index if not exists records_lease_unit on public.records (org_id, (data->>'unitId')) where col = 'leases';

-- العقد القائم: غير ملغى ولا مؤرشف، وحجزه غير ملغى
create or replace function private.lease_live(d jsonb) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(d->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(d->'bk'->'cancel', 'null'::jsonb) = 'null'::jsonb
$$;

create or replace function private.lease_no_overlap() returns trigger
language plpgsql security definer set search_path = '' as $$
declare u text := new.data->>'unitId'; s text := coalesce(new.data->>'start', ''); e text := coalesce(nullif(new.data->>'end', ''), '9999');
  ud jsonb; root text; us text[];
begin
  if coalesce(u, '') = '' or not private.lease_live(new.data) then return new; end if;
  if tg_op = 'INSERT' then
    -- البيانات التجريبية تُحمَّل دفعة واحدة جاهزة. والسجل الموجود (upsert) يُفحص في UPDATE
    if new.data ? 'demo' or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id = new.id) then return new; end if;
  -- تعديل لا يغيّر الوحدة ولا يوسّع المدة (مثل الإخلاء) لا يحتاج فحصاً
  elsif private.lease_live(old.data) and old.data->>'unitId' = u and s >= coalesce(old.data->>'start', '')
        and e <= coalesce(nullif(old.data->>'end', ''), '9999') then return new;
  end if;
  select r.data into ud from public.records r where r.org_id = new.org_id and r.col = 'units' and r.id = u;
  root := coalesce(nullif(ud->>'parentId', ''), u);
  -- قفل على الشقة كلها حتى ينتهي الحفظ: الجهاز الثاني ينتظر ثم يرى عقد الأول
  perform pg_advisory_xact_lock(hashtextextended(new.org_id::text || '/' || root, 0));
  us := array[u];
  if root <> u then us := us || root; end if;
  if coalesce((ud->>'split')::boolean, false) then
    select us || coalesce(array_agg(r.id), '{}') into us from public.records r
    where r.org_id = new.org_id and r.col = 'units' and r.data->>'parentId' = u and coalesce(r.data->>'retired', '') in ('', 'false', '0');
  end if;
  if exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id <> new.id
      and r.data->>'unitId' = any(us) and private.lease_live(r.data)
      and coalesce(r.data->>'start', '') <= e and coalesce(nullif(r.data->>'end', ''), '9999') >= s) then
    raise exception 'lease overlap on unit' using errcode = '23P01';
  end if;
  return new;
end $$;
drop trigger if exists lease_no_overlap on public.records;
create trigger lease_no_overlap before insert or update on public.records
  for each row when (new.col = 'leases') execute function private.lease_no_overlap();


-- ############################################################################
-- من الملف: 016_print_fonts.sql
-- ############################################################################

-- 0.15.0 (23-12-2026): مخزن المستندات (bucket docs) يقبل ملفات الخطوط أيضاً، حتى يصل الخط المرفوع من
-- «الإعدادات ← الطباعة» إلى كل أجهزة المنشأة. الصلاحيات والحجم الأقصى (5 ميجا) كما هي.
-- بدون هذا الملف تعمل الطباعة كاملة، ويبقى الخط المرفوع على الجهاز الذي رُفع منه.
update storage.buckets
set allowed_mime_types = array['image/jpeg','image/png','image/webp','application/pdf','font/ttf','font/otf','font/woff','font/woff2']
where id = 'docs';


-- ############################################################################
-- تحديث ذاكرة واجهة البيانات حتى ترى الجداول الجديدة فوراً
-- ############################################################################
notify pgrst, 'reload schema';

commit;

-- فحص سريع بعد التشغيل (اختياري): يجب أن تكون كل الجداول rls = true
-- select tablename, rowsecurity as rls from pg_tables where schemaname = 'public' order by 1;
