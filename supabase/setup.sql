-- ============================================================================
-- نظام إدارة العقارات: إنشاء قاعدة البيانات من الصفر (الإصدار 0.133.0)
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
-- من الملف: 017_property_transfer.sql
-- ############################################################################

-- 0.17.0 (23-12-2026): نقل إدارة العقار مباشرة بين منشأتين برمز (البنود 10-16 من خطة النقل)
-- 1) المنشأة المسلِّمة تُنهي إدارة العقار ثم تنشئ رمزاً صالحاً 7 أيام ولمرة واحدة، ويمكن إلغاؤه.
-- 2) المستلمة تكتب الرمز فترى ملخصاً، ثم تقبل أو ترفض. لا يُنسخ شيء قبل القبول.
-- 3) عند القبول تُنسخ في معاملة واحدة: العقار ووحداته ومستأجرو عقوده القائمة وعقوده وحجوزاته وصيانته المفتوحة ونسخ العقود الموقّعة.
--    لا تنتقل السندات ولا المصروفات ولا الملاحظات الداخلية، ولا يتغير شيء من سجلات المسلِّمة إلا علامة «تم الاستلام».
-- 4) إن تغيّر العقار أو عقوده أو سنداته بعد إنشاء الرمز يُرفض القبول، ويُطلب رمز جديد، حتى لا تنتقل أرصدة قديمة.
-- الصلاحية: مدير المنشأة، أو صاحب النظام بإذن دعم «تحكم كامل».

create table if not exists private.prop_transfers (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  from_org uuid not null references public.organizations(id) on delete cascade,
  prop_id text not null,
  bal jsonb not null,              -- رصيد كل عقد قائم يوم التسليم: موجب متأخر، سالب مدفوع مقدماً
  sig text not null,               -- بصمة سجلات العقار وقت إنشاء الرمز
  status text not null default 'open' check (status in ('open','canceled','rejected','accepted')),
  created_by uuid, created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days',
  to_org uuid references public.organizations(id) on delete set null,
  to_prop text, done_by uuid, done_at timestamptz
);
create index if not exists prop_transfers_from on private.prop_transfers (from_org, prop_id, created_at desc);
create unique index if not exists prop_transfers_open on private.prop_transfers (from_org, prop_id) where status = 'open';
alter table private.prop_transfers enable row level security;

-- ملفات العقود الموقّعة التي تنتظر النسخ إلى مجلد المستلمة. قراءة الأصل مسموحة لها حتى يتم النسخ فقط
create table if not exists private.transfer_files (
  org_id uuid not null references public.organizations(id) on delete cascade,
  prop_id text not null, path_from text not null, path_to text not null,
  done_at timestamptz,
  primary key (org_id, path_to)
);
create index if not exists transfer_files_from on private.transfer_files (path_from) where done_at is null;
alter table private.transfer_files enable row level security;
revoke all on private.prop_transfers, private.transfer_files from public, anon, authenticated;

create or replace function private.xfer_allowed(org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.my_role(org) = 'manager', false) or coalesce(private.support_level(org) = 'full', false)
$$;

create or replace function private.xfer_pick(d jsonb, ks text[]) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_object_agg(e.key, e.value), '{}') from jsonb_each(d) e where e.key = any(ks) and e.value <> 'null'::jsonb
$$;

create or replace function private.xfer_num(v text) returns numeric
language sql immutable set search_path = '' as $$
  select case when v ~ '^-?[0-9]+(\.[0-9]+)?$' then v::numeric else 0 end
$$;

-- العقود والحجوزات القائمة يوم التسليم أو بعده
create or replace function private.xfer_leases(org uuid, pid text, d text) returns setof public.records
language sql stable security definer set search_path = '' as $$
  select l.* from public.records l
  join public.records u on u.org_id = org and u.col = 'units' and u.id = l.data->>'unitId' and u.data->>'propId' = pid
  where l.org_id = org and l.col = 'leases' and private.lease_live(l.data)
    and coalesce(nullif(l.data->>'end', ''), '9999') >= d
    and coalesce(u.data->'void', 'null'::jsonb) = 'null'::jsonb
$$;

-- كل ما يؤثر على ما سينتقل: العقار ووحداته وعقوده وسندات عقوده حتى يوم التسليم
create or replace function private.xfer_rows(org uuid, pid text, d text) returns table (k text, at timestamptz)
language sql stable security definer set search_path = '' as $$
  with us as (select r.id, r.updated_at from public.records r where r.org_id = org and r.col = 'units' and r.data->>'propId' = pid),
       ls as (select r.id, r.updated_at from public.records r where r.org_id = org and r.col = 'leases' and r.data->>'unitId' in (select us.id from us))
  select 'p' || r.id, r.updated_at from public.records r where r.org_id = org and r.col = 'props' and r.id = pid
  union all select 'u' || us.id, us.updated_at from us
  union all select 'l' || ls.id, ls.updated_at from ls
  union all select 't' || r.id, r.updated_at from public.records r
    where r.org_id = org and r.col = 'txns' and r.data->>'leaseId' in (select ls.id from ls) and coalesce(r.data->>'date', '') <= d
$$;

create or replace function private.xfer_sig(org uuid, pid text, d text) returns text
language sql stable security definer set search_path = '' as $$
  select md5(coalesce(string_agg(x.k || extract(epoch from x.at)::text, ',' order by x.k), '')) from private.xfer_rows(org, pid, d) x
$$;

create or replace function private.xfer_status(t private.prop_transfers) returns text
language sql stable set search_path = '' as $$
  select case when t.status = 'open' and t.expires_at <= now() then 'expired' else t.status end
$$;

-- آخر رمز للعقار عند المسلِّمة
create or replace function public.transfer_status(p_org uuid, p_prop text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare t private.prop_transfers;
begin
  if not private.xfer_allowed(p_org) then raise exception 'not allowed' using errcode = '42501'; end if;
  select * into t from private.prop_transfers x where x.from_org = p_org and x.prop_id = p_prop order by x.created_at desc limit 1;
  if t.id is null then return null; end if;
  return jsonb_build_object('status', private.xfer_status(t), 'expires', t.expires_at, 'at', coalesce(t.done_at, t.created_at),
    'code', case when private.xfer_status(t) = 'open' then t.code end,
    'stale', t.status = 'open' and t.sig is distinct from private.xfer_sig(p_org, p_prop, (select r.data->'moved'->>'date' from public.records r where r.org_id = p_org and r.col = 'props' and r.id = p_prop)));
end $$;

-- p_seen: آخر تعديل وصل لجهاز المستخدم. إن وُجد أحدث منه فأرصدته قديمة ويُطلب التحديث أولاً
create or replace function public.transfer_create(p_org uuid, p_prop text, p_bal jsonb, p_seen timestamptz) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare p jsonb; d text; c text := ''; b bytea; i int; abc constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
begin
  if not private.xfer_allowed(p_org) then raise exception 'not allowed' using errcode = '42501'; end if;
  -- قفل سجل العقار: لا يُنشأ رمزان معاً، ولا يُتراجع عن التسليم أثناء الإنشاء
  select r.data into p from public.records r where r.org_id = p_org and r.col = 'props' and r.id = p_prop for update;
  d := p->'moved'->>'date';
  if d is null then raise exception 'xfer: not moved'; end if;
  if p->'moved' ? 'acc' then raise exception 'xfer: already accepted'; end if;
  if exists (select 1 from private.xfer_rows(p_org, p_prop, d) x where x.at > p_seen)
     or exists (select 1 from private.xfer_leases(p_org, p_prop, d) l where jsonb_typeof(p_bal->l.id) is distinct from 'number') then
    raise exception 'xfer: stale'; end if;
  update private.prop_transfers set status = 'canceled', done_at = now(), done_by = auth.uid() where from_org = p_org and prop_id = p_prop and status = 'open';
  -- 12 حرفاً من 32 = 60 بت عشوائية، فلا يُخمَّن
  b := extensions.gen_random_bytes(12);
  for i in 0..11 loop c := c || substr(abc, 1 + (get_byte(b, i) & 31), 1); end loop;
  insert into private.prop_transfers (code, from_org, prop_id, bal, sig, created_by)
  values (c, p_org, p_prop, p_bal, private.xfer_sig(p_org, p_prop, d), auth.uid());
  insert into public.audit_log (org_id, user_id, action, table_name, row_key) values (p_org, auth.uid(), 'transfer_code', 'records.props', p_prop);
  return public.transfer_status(p_org, p_prop);
end $$;

create or replace function public.transfer_cancel(p_org uuid, p_prop text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.xfer_allowed(p_org) then raise exception 'not allowed' using errcode = '42501'; end if;
  update private.prop_transfers set status = 'canceled', done_at = now(), done_by = auth.uid() where from_org = p_org and prop_id = p_prop and status = 'open';
  if found then insert into public.audit_log (org_id, user_id, action, table_name, row_key) values (p_org, auth.uid(), 'transfer_cancel', 'records.props', p_prop); end if;
end $$;

-- الرمز كما يكتبه المستخدم (بشرطات أو مسافات أو حروف صغيرة)، مع قفل صفّه. يرمي سبباً واضحاً إن لم يعد صالحاً
create or replace function private.xfer_open(p_org uuid, p_code text) returns private.prop_transfers
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; s text; p jsonb;
begin
  if not private.xfer_allowed(p_org) then raise exception 'not allowed' using errcode = '42501'; end if;
  if not private.org_writable(p_org) then raise exception 'xfer: org read only'; end if;
  select * into t from private.prop_transfers x where x.code = regexp_replace(upper(coalesce(p_code, '')), '[^A-Z0-9]', '', 'g') for update;
  if t.id is null then raise exception 'xfer: not found'; end if;
  s := private.xfer_status(t);
  if s <> 'open' then raise exception 'xfer: %', s; end if;
  if t.from_org = p_org then raise exception 'xfer: same org'; end if;
  select r.data into p from public.records r where r.org_id = t.from_org and r.col = 'props' and r.id = t.prop_id for update;
  if p->'moved'->>'date' is null or coalesce(p->'void', 'null'::jsonb) <> 'null'::jsonb
     or t.sig is distinct from private.xfer_sig(t.from_org, t.prop_id, p->'moved'->>'date') then raise exception 'xfer: changed'; end if;
  return t;
end $$;

create or replace function private.xfer_civil(d jsonb) returns text
language sql immutable set search_path = '' as $$
  select nullif(regexp_replace(translate(coalesce(d->>'civil', ''), '٠١٢٣٤٥٦٧٨٩', '0123456789'), '[^0-9]', '', 'g'), '')
$$;

-- نسخ العقود الموقّعة السارية: آخر نسخة معتمدة لكل عقد
create or replace function private.xfer_docs(org uuid, pid text, d text) returns setof public.records
language sql stable security definer set search_path = '' as $$
  select distinct on (r.data->>'ref') r.* from public.records r
  where r.org_id = org and r.col = 'docs' and r.data->>'src' = 'l'
    and r.data->>'ref' in (select l.id from private.xfer_leases(org, pid, d) l)
    and coalesce(r.data->'signed', 'null'::jsonb) <> 'null'::jsonb
    and coalesce(r.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(r.data->'arch', 'null'::jsonb) = 'null'::jsonb
  order by r.data->>'ref', private.xfer_num(r.data->>'ver') desc
$$;

create or replace function public.transfer_preview(p_org uuid, p_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; d text; o jsonb;
begin
  t := private.xfer_open(p_org, p_code);
  select r.data into p from public.records r where r.org_id = t.from_org and r.col = 'props' and r.id = t.prop_id;
  d := p->'moved'->>'date';
  select jsonb_build_object(
      'leases', count(*) filter (where not l.data ? 'bk'), 'bks', count(*) filter (where l.data ? 'bk'),
      'due', case when p->'moved'->>'arr' = 'new' then coalesce(sum(greatest((t.bal->>l.id)::numeric, 0)), 0) else 0 end,
      'pre', coalesce(sum(greatest(-(t.bal->>l.id)::numeric, 0)), 0),
      'dep', case when p->'moved'->>'dep' = 'new' then coalesce(sum(private.xfer_num(l.data->>'deposit')) filter (where coalesce(l.data->>'depAt', 'us') = 'us'), 0) else 0 end)
    into o from private.xfer_leases(t.from_org, t.prop_id, d) l;
  return o || jsonb_build_object('name', p->>'name', 'owner', p->>'owner', 'area', p->>'area', 'date', d, 'expires', t.expires_at,
    'from', (select g.name from public.organizations g where g.id = t.from_org),
    'units', (select count(*) from public.records r where r.org_id = t.from_org and r.col = 'units' and r.data->>'propId' = t.prop_id
        and coalesce(r.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(r.data->>'retired', '') in ('', 'false', '0')),
    'maint', (select count(*) from public.records r where r.org_id = t.from_org and r.col = 'maint' and r.data->>'propId' = t.prop_id
        and coalesce(r.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(r.data->>'status', '') <> 'done'),
    'docs', (select count(*) from private.xfer_docs(t.from_org, t.prop_id, d)),
    'linked', (select count(*) from public.records a where a.org_id = t.from_org and a.col = 'tenants'
        and a.id in (select l.data->>'tenantId' from private.xfer_leases(t.from_org, t.prop_id, d) l)
        and private.xfer_civil(a.data) in (select private.xfer_civil(b.data) from public.records b where b.org_id = p_org and b.col = 'tenants'
            and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb)));
end $$;

create or replace function public.transfer_reject(p_org uuid, p_code text) returns void
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers;
begin
  t := private.xfer_open(p_org, p_code);
  update private.prop_transfers set status = 'rejected', to_org = p_org, done_at = now(), done_by = auth.uid() where id = t.id;
  insert into public.audit_log (org_id, user_id, action, table_name, row_key)
  values (p_org, auth.uid(), 'transfer_reject', 'records.props', null), (t.from_org, null, 'transfer_reject', 'records.props', t.prop_id);
end $$;

create or replace function public.transfer_accept(p_org uuid, p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; m jsonb; d text; np text := gen_random_uuid()::text; nm text := btrim(coalesce(p_name, ''));
  fo text; tn text; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  um jsonb := '{}'; tm jsonb := '{}'; lm jsonb := '{}'; r public.records; x jsonb; nid text; tid text; v numeric; n int; yr text; fs jsonb; f jsonb; nf int := 0; pt text;
begin
  t := private.xfer_open(p_org, p_code);
  select a.data into p from public.records a where a.org_id = t.from_org and a.col = 'props' and a.id = t.prop_id;
  m := p->'moved'; d := m->>'date';
  if nm = '' then nm := p->>'name'; end if;
  -- التطبيق يحذف البيانات التجريبية من المنشأة غير التجريبية، فلا تُستلم فيها
  if p ? 'demo' and not (select g.demo from public.organizations g where g.id = p_org) then raise exception 'xfer: demo'; end if;
  if exists (select 1 from public.records a where a.org_id = p_org and a.col = 'props' and btrim(a.data->>'name') = nm
      and coalesce(a.data->'void', 'null'::jsonb) = 'null'::jsonb and not a.data ? 'moved') then raise exception 'xfer: name exists'; end if;
  select g.name into fo from public.organizations g where g.id = t.from_org;
  select g.name into tn from public.organizations g where g.id = p_org;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  who := coalesce(who, '');

  -- العقار، ومعه تاريخ إدارته: من سلّمه ومتى
  insert into public.records (org_id, col, id, data) values (p_org, 'props', np,
    (p - array['id','moved','movedLog','note','notes','created','void','got']) || jsonb_build_object('id', np, 'name', nm,
      'got', jsonb_build_object('from', fo, 'date', d, 'by', who, 'at', at),
      'hist', coalesce(p->'hist', '[]'::jsonb) || jsonb_build_array(jsonb_build_object('org', fo, 'from', p->'got'->>'date', 'to', d))));

  -- الوحدات: كلها إلا المؤرشف وما أُلغي من التقسيم بلا عقد قائم
  for r in select u.* from public.records u where u.org_id = t.from_org and u.col = 'units' and u.data->>'propId' = t.prop_id
      and coalesce(u.data->'void', 'null'::jsonb) = 'null'::jsonb
      and (coalesce(u.data->>'retired', '') in ('', 'false', '0') or exists (select 1 from private.xfer_leases(t.from_org, t.prop_id, d) l where l.data->>'unitId' = u.id)) loop
    um := um || jsonb_build_object(r.id, gen_random_uuid()::text);
  end loop;
  insert into public.records (org_id, col, id, data)
  select p_org, 'units', um->>u.id,
    (u.data - array['id','propId','parentId','link','note','notes','created','dispute','disputes']) || jsonb_build_object('id', um->>u.id, 'propId', np)
      || case when um ? coalesce(u.data->>'parentId', '') then jsonb_build_object('parentId', um->>(u.data->>'parentId')) else '{}' end
      || case when um ? coalesce(u.data->>'link', '') then jsonb_build_object('link', um->>(u.data->>'link')) else '{}' end
      || case when jsonb_typeof(u.data->'dispute') = 'object' then jsonb_build_object('dispute', private.xfer_pick(u.data->'dispute', array['stage','since','caseNo','court','hearing'])) else '{}' end
  from public.records u where u.org_id = t.from_org and u.col = 'units' and um ? u.id;

  -- المستأجرون: من عنده الرقم المدني نفسه يُربط بسجله الموجود ولا تتغير بياناته
  for r in select a.* from public.records a where a.org_id = t.from_org and a.col = 'tenants'
      and a.id in (select l.data->>'tenantId' from private.xfer_leases(t.from_org, t.prop_id, d) l) loop
    tid := null;
    if private.xfer_civil(r.data) is not null then
      select b.id into tid from public.records b where b.org_id = p_org and b.col = 'tenants' and private.xfer_civil(b.data) = private.xfer_civil(r.data)
        and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb order by b.updated_at limit 1;
    end if;
    if tid is null then
      tid := gen_random_uuid()::text;
      insert into public.records (org_id, col, id, data) values (p_org, 'tenants', tid,
        private.xfer_pick(r.data, array['name','civil','phone','nat','kind','work','email','guest','demo']) || jsonb_build_object('id', tid));
    end if;
    tm := tm || jsonb_build_object(r.id, tid);
  end loop;

  -- العقود والحجوزات بأرصدتها يوم التسليم. رقم العقد يبقى كما في الورق، والحجز يأخذ رقماً جديداً لأن أرقامه لا تتكرر
  for r in select l.* from private.xfer_leases(t.from_org, t.prop_id, d) l order by l.data->>'start', l.id loop
    nid := gen_random_uuid()::text; lm := lm || jsonb_build_object(r.id, nid); v := round((t.bal->>r.id)::numeric, 3);
    x := private.xfer_pick(r.data, array['no','start','end','per','rent','deposit','purpose','notes','costs','demo'])
      || jsonb_build_object('id', nid, 'unitId', um->>(r.data->>'unitId'), 'tenantId', coalesce(tm->>(r.data->>'tenantId'), ''), 'created', jsonb_build_object('by', who, 'byId', auth.uid(), 'at', at));
    if jsonb_typeof(r.data->'bk') = 'object' then x := x || jsonb_build_object('bk', private.xfer_pick(r.data->'bk', array['per','inT','outT'])); end if;
    if r.data->>'no' ~ '^ح [0-9]+/[0-9]{4}$' then
      yr := right(r.data->>'no', 4);
      perform pg_advisory_xact_lock(hashtextextended(p_org::text || '/bk/' || yr, 0));
      select coalesce(max(substring(b.data->>'no' from '^ح ([0-9]{1,8})/')::int), 0) + 1 into n from public.records b
        where b.org_id = p_org and b.col = 'leases' and b.data->>'no' ~ ('^ح [0-9]{1,8}/' || yr || '$');
      x := x || jsonb_build_object('no', 'ح ' || n || '/' || yr);
    end if;
    if r.data->>'start' < d then x := x || jsonb_build_object('mgFrom', d); end if;
    if v > 0 and m->>'arr' = 'new' then x := x || jsonb_build_object('prevDue', v); end if;
    if v < 0 then x := x || jsonb_build_object('prevPaid', -v); end if;
    if coalesce(r.data->>'depAt', 'us') <> 'us' then x := x || jsonb_build_object('depAt', r.data->>'depAt');
    elsif m->>'dep' is distinct from 'new' and private.xfer_num(r.data->>'deposit') > 0 then x := x || '{"depAt":"prev"}'; end if;
    -- مستحقات إضافية مؤرخة بعد يوم التسليم (ما قبله داخل الرصيد)
    select jsonb_agg(private.xfer_pick(e, array['id','date','amount','desc','src'])) into fs from jsonb_array_elements(case when jsonb_typeof(r.data->'extras') = 'array' then r.data->'extras' else '[]' end) e
      where e->>'date' > d and coalesce(e->'void', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb);
    if fs is not null then x := x || jsonb_build_object('extras', fs); end if;
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'leases', nid, np, x);
  end loop;

  insert into public.records (org_id, col, id, data)
  select p_org, 'maint', a.id, private.xfer_pick(a.data, array['title','cat','status','block','date','demo']) || jsonb_build_object('id', a.id, 'propId', np, 'unitId', coalesce(um->>(a.data->>'unitId'), ''))
  from (select gen_random_uuid()::text as id, b.data from public.records b
    where b.org_id = t.from_org and b.col = 'maint' and b.data->>'propId' = t.prop_id
      and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(b.data->>'status', '') <> 'done') a;

  -- النسخ الموقّعة: السجل الآن، وملفاته ينسخها التطبيق إلى مجلد المستلمة بعد القبول
  for r in select * from private.xfer_docs(t.from_org, t.prop_id, d) loop
    nid := 'l-' || (lm->>(r.data->>'ref')); fs := '[]';
    for f in select e from jsonb_array_elements(coalesce(r.data->'files', '[]')) e where coalesce(e->'off', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb) loop
      if f->>'path' is not null then
        -- لا يُنسخ إلا ملف داخل مجلد المسلِّمة نفسها
        if f->>'path' not like t.from_org::text || '/%' then continue; end if;
        pt := p_org::text || '/' || np || '/' || nid || '/' || gen_random_uuid()::text || coalesce(substring(f->>'path' from '\.[A-Za-z0-9]{1,5}$'), '');
        insert into private.transfer_files (org_id, prop_id, path_from, path_to) values (p_org, np, f->>'path', pt);
        f := f || jsonb_build_object('path', pt); nf := nf + 1;
      end if;
      fs := fs || jsonb_build_array(private.xfer_pick(f, array['id','name','type','size','path','data','by','at']));
    end loop;
    select l.data into x from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = lm->>(r.data->>'ref');
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'docs', nid, np,
      private.xfer_pick(r.data, array['src','type','code','title','signed','printed','demo']) || jsonb_build_object('id', nid, 'ver', 1, 'ref', x->>'id', 'files', fs,
        'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId', 'created', jsonb_build_object('by', who, 'at', at),
        'snap', coalesce(r.data->'snap', '{}'::jsonb) || jsonb_build_object('no', coalesce(x->>'no', ''), 'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId'),
        'log', jsonb_build_array(jsonb_build_object('t', 'انتقل مع العقار', 'n', 'من ' || fo, 'by', who, 'at', at))));
  end loop;
  if not p ? 'demo' then
    update public.records set data = data - 'demo' where org_id = p_org and data ? 'demo' and (prop_id = np or (col = 'tenants' and id in (select e.value from jsonb_each_text(tm) e)));
  end if;
  if nf > 0 then update public.records set data = jsonb_set(data, '{got,files}', to_jsonb(nf)) where org_id = p_org and col = 'props' and id = np; end if;

  -- المسلِّمة: علامة الاستلام على العقار، وبعدها لا يُتراجع عن التسليم
  update public.records set data = jsonb_set(data, '{moved,acc}', jsonb_build_object('org', tn, 'at', at)) where org_id = t.from_org and col = 'props' and id = t.prop_id;
  update private.prop_transfers set status = 'accepted', to_org = p_org, to_prop = np, done_at = now(), done_by = auth.uid() where id = t.id;
  insert into public.audit_log (org_id, user_id, action, table_name, row_key)
  values (p_org, auth.uid(), 'transfer_in', 'records.props', np), (t.from_org, null, 'transfer_out', 'records.props', t.prop_id);
  return jsonb_build_object('prop', np, 'files', nf);
end $$;

-- بعد القبول لا يتغير تسليم العقار عند المسلِّمة، ولو من جهاز لم يصله الخبر بعد
create or replace function private.xfer_lock() returns trigger
language plpgsql set search_path = '' as $$
begin
  if (new.data->'moved') is distinct from (old.data->'moved') then
    raise exception 'transferred property is locked' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists xfer_lock on public.records;
create trigger xfer_lock before update on public.records
  for each row when (old.col = 'props' and (old.data->'moved') ? 'acc') execute function private.xfer_lock();

-- الملفات التي تنتظر النسخ، وتأكيد ما نُسخ
create or replace function public.transfer_files(p_org uuid, p_prop text) returns table (path_from text, path_to text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.xfer_allowed(p_org) then raise exception 'not allowed' using errcode = '42501'; end if;
  return query select f.path_from, f.path_to from private.transfer_files f where f.org_id = p_org and f.prop_id = p_prop and f.done_at is null;
end $$;

create or replace function public.transfer_files_done(p_org uuid, p_prop text, p_paths text[]) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if not private.xfer_allowed(p_org) then raise exception 'not allowed' using errcode = '42501'; end if;
  update private.transfer_files f set done_at = now() where f.org_id = p_org and f.prop_id = p_prop and f.path_to = any(p_paths) and f.done_at is null;
  select count(*) into n from private.transfer_files f where f.org_id = p_org and f.prop_id = p_prop and f.done_at is null;
  update public.records r set data = case when n = 0 then r.data #- '{got,files}' else jsonb_set(r.data, '{got,files}', to_jsonb(n)) end
    where r.org_id = p_org and r.col = 'props' and r.id = p_prop and r.data ? 'got';
  return n;
end $$;

create or replace function private.xfer_file_read(p text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.transfer_files f where f.path_from = p and f.done_at is null and private.xfer_allowed(f.org_id))
$$;

do $$ declare f text; begin
  foreach f in array array['transfer_status(uuid,text)','transfer_create(uuid,text,jsonb,timestamptz)','transfer_cancel(uuid,text)','transfer_preview(uuid,text)',
    'transfer_reject(uuid,text)','transfer_accept(uuid,text,text)','transfer_files(uuid,text)','transfer_files_done(uuid,text,text[])'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  -- الدوال الداخلية تتجاوز الصلاحيات، فلا يستدعيها المستخدم مباشرة
  foreach f in array array['xfer_leases(uuid,text,text)','xfer_rows(uuid,text,text)','xfer_sig(uuid,text,text)','xfer_open(uuid,text)','xfer_docs(uuid,text,text)','xfer_allowed(uuid)'] loop
    execute format('revoke execute on function private.%s from public, anon, authenticated', f);
  end loop;
  grant execute on function private.xfer_file_read(text) to authenticated;
  if to_regclass('storage.objects') is null then return; end if;
  execute 'drop policy if exists docs_read_transfer on storage.objects';
  execute $p$create policy docs_read_transfer on storage.objects for select to authenticated using (bucket_id = 'docs' and private.xfer_file_read(name))$p$;
end $$;
notify pgrst, 'reload schema';


-- ############################################################################
-- من الملف: 018_review_fixes.sql
-- ############################################################################

-- 018: بنود المراجعة S5 وS6 وS7 وS9 وS10 وS13 (الإصدار 0.18.0). آمن للتشغيل أكثر من مرة.

-- S6) حد المستخدمين والوحدات في الباقة يُفرض في القاعدة نفسها
create or replace function private.users_limit_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare lim int;
begin
  if not new.active or new.role = 'tenant' then return new; end if;
  if tg_op = 'UPDATE' and old.active and old.role <> 'tenant' then return new; end if;
  select users_limit into lim from public.organizations where id = new.org_id;
  if lim is not null and (select count(*) from public.memberships m where m.org_id = new.org_id and m.active and m.role <> 'tenant' and m.id <> new.id) >= lim then
    raise exception 'وصلت حد المستخدمين في باقتك (%)', lim;
  end if;
  return new;
end $$;
drop trigger if exists users_limit_guard on public.memberships;
create trigger users_limit_guard before insert or update on public.memberships for each row execute function private.users_limit_guard();

create or replace function private.units_limit_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare lim int;
begin
  if new.col <> 'units' then return new; end if;
  select units_limit into lim from public.organizations where id = new.org_id;
  if lim is null or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'units' and r.id = new.id) then return new; end if;
  if (select count(*) from public.records r where r.org_id = new.org_id and r.col = 'units' and not (r.data ? 'void')) >= lim then
    raise exception 'وصلت حد الوحدات في باقتك (%)', lim;
  end if;
  return new;
end $$;
drop trigger if exists units_limit_guard on public.records;
create trigger units_limit_guard before insert on public.records for each row execute function private.units_limit_guard();

-- S9) لا حذف نهائياً لمنشأة: أُزيل أمر delete_client من دالة الحسابات، وتُسحب صلاحية الحذف
revoke delete on public.organizations from anon, authenticated, service_role;

-- S10) رمز تجهيز سري يُطلب عند إنشاء أول حساب في موقع جديد (يقرؤه صاحب المشروع من محرر SQL فقط)
insert into public.app_config(k, v) values ('setup_code', to_jsonb(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10)))
on conflict (k) do nothing;

-- S13) اطلاع الدعم لا يعمل إلا بعد تسجيل الفتح في القاعدة (خلال آخر 24 ساعة)، لا بمجرد وجود الإذن
create index if not exists audit_support_open on public.audit_log(org_id, user_id, at) where action = 'support_open';
create or replace function private.support_grant_level(org uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when not private.is_super_admin() then null else (
    select g.level from public.support_grants g
    where g.org_id = org and g.revoked_at is null and g.starts_at <= now()
      and (g.ends_at is null or g.ends_at > now())
    order by case g.level when 'full' then 3 when 'edit' then 2 else 1 end desc limit 1) end
$$;
revoke execute on function private.support_grant_level(uuid) from public, anon;
create or replace function private.support_level(org uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when exists (select 1 from public.audit_log a where a.org_id = org and a.user_id = auth.uid()
      and a.action = 'support_open' and a.at > now() - interval '24 hours')
    then private.support_grant_level(org) end
$$;
create or replace function public.log_support_open(p_org uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare lv text := private.support_grant_level(p_org);
begin
  if lv is null then raise exception 'no support grant'; end if;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id, after)
  values (p_org, auth.uid(), 'support_open', 'organizations', p_org, jsonb_build_object('level', lv));
  return lv;
end $$;
revoke execute on function public.log_support_open(uuid) from public, anon;
grant execute on function public.log_support_open(uuid) to authenticated;

-- S7) التجربة المنتهية: 7 أيام سماح ثم اطلاع فقط
create or replace function private.org_writable(org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.organizations o where o.id = org and o.status in ('trial','active','grace')
    and not (o.status = 'trial' and o.trial_ends_at is not null and o.trial_ends_at + interval '7 days' < now()))
$$;

-- S5) دور الصيانة: يقرأ العقارات والوحدات وطلبات الصيانة وسندات صرف الصيانة فقط، واسم المستأجر وهاتفه بدالة مستقلة.
--     لا يقرأ العقود ولا سندات القبض ولا بيانات المستأجرين ولا المستندات.
create or replace function private.rec_read(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.support_level(org) is not null or coalesce((select case
      when m.role in ('manager','accountant','viewer') then true
      when m.role = 'maint' then c in ('props','units','maint','txns')
      when m.role = 'guard' then c = 'tenants' or prop = any(m.prop_ids::text[])
      else false end
    from private.my_membership(org) m), false)
$$;

create or replace function private.rec_write(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) in ('edit','full'), false) or coalesce((select case
      when m.role = 'manager' then true
      when m.role = 'accountant' then c in ('tenants','leases','txns','maint','docs')
      when m.role = 'maint' then c in ('maint','txns')
      when m.role = 'guard' then c = 'tenants' or (c in ('txns','docs') and prop = any(m.prop_ids::text[]))
      else false end
    from private.my_membership(org) m), false))
$$;

create or replace function private.maint_orgs() returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(m.org_id), '{}') from public.memberships m
  join public.organizations o on o.id = m.org_id
  where m.user_id = auth.uid() and m.active and o.status <> 'suspended' and m.role = 'maint'
$$;
revoke execute on function private.maint_orgs() from public, anon;
grant execute on function private.maint_orgs() to authenticated;

drop policy if exists rec_select on public.records;
create policy rec_select on public.records for select to authenticated using (
  org_id = any ((select private.read_all_orgs())::uuid[])
  or (col = 'tenants' and org_id = any ((select private.guard_orgs())::uuid[]))
  or (org_id::text || '/' || prop_id) = any ((select private.guard_props())::text[])
  or (org_id = any ((select private.maint_orgs())::uuid[])
      and (col in ('props','units','maint') or (col = 'txns' and data->>'kind' = 'out' and data->>'cat' = 'صيانة')))
);

-- الصيانة تضيف سند صرف صيانة فقط، ولا تعدّل سنداً محفوظاً
create or replace function private.maint_txn_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.col <> 'txns' or coalesce(private.my_role(new.org_id), '') <> 'maint' then return new; end if;
  if tg_op = 'UPDATE' then
    if new.data is distinct from old.data then raise exception 'maintenance cannot change a voucher' using errcode = '42501'; end if;
  elsif coalesce(new.data->>'kind', '') <> 'out' or coalesce(new.data->>'cat', '') <> 'صيانة' or coalesce(new.data->>'leaseId', '') <> '' then
    raise exception 'maintenance can only add maintenance expense vouchers' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists maint_txn_guard on public.records;
create trigger maint_txn_guard before insert or update on public.records for each row execute function private.maint_txn_guard();

create or replace function public.maint_contacts(p_org uuid) returns table (unit_id text, name text, phone text)
language plpgsql stable security definer set search_path = '' as $$
declare d date := (now() at time zone 'Asia/Kuwait')::date;
begin
  if coalesce(private.my_role(p_org) = 'maint', false) is not true then raise exception 'not allowed' using errcode = '42501'; end if;
  return query
    select l.data->>'unitId', t.data->>'name', t.data->>'phone'
    from public.records l
    join public.records t on t.org_id = l.org_id and t.col = 'tenants' and t.id = l.data->>'tenantId'
    where l.org_id = p_org and l.col = 'leases' and not (l.data ? 'void')
      and l.data->>'start' <= d::text and (coalesce(l.data->>'end', '') = '' or l.data->>'end' >= d::text);
end $$;
revoke execute on function public.maint_contacts(uuid) from public, anon;
grant execute on function public.maint_contacts(uuid) to authenticated;


-- ############################################################################
-- من الملف: 019_doc_letters.sql
-- ############################################################################

-- 0.19.0 (23-12-2026): حروف أرقام المستندات يختارها كل عميل (organizations.print_cfg.no)
-- منع تكرار الرقم والرقم التالي كانا يعرفان «ق ص ح» فقط، فصارا يقبلان أي حروف.
-- يُشغَّل مرة واحدة من SQL Editor بعد 018.

drop index if exists public.records_doc_no;
create unique index records_doc_no on public.records (org_id, col, (data->>'no'))
  where (col = 'txns' and data->>'no' ~ '^[[:alnum:]]{1,10} [0-9]+/[0-9]{4}$')
     or (col = 'leases' and data ? 'bk' and data->>'no' ~ '^[[:alnum:]]{1,10} [0-9]+/[0-9]{4}$');

create or replace function public.next_doc_no(p_org uuid, p_prefix text, p_year text) returns int
language plpgsql stable security definer set search_path = '' as $$
declare n int;
begin
  if coalesce(private.my_role(p_org) in ('manager','accountant','maint','guard'), false) is not true
     and coalesce(private.support_level(p_org) in ('edit','full'), false) is not true then raise exception 'not allowed'; end if;
  if p_prefix !~ '^[[:alnum:]]{1,10}$' or p_year !~ '^[0-9]{4}$' then raise exception 'invalid number'; end if;
  select max(substring(r.data->>'no' from '^[^ ]+ ([0-9]{1,8})/')::int) into n from public.records r
    where r.org_id = p_org and r.col in ('txns','leases')
      and r.data->>'no' ~ ('^' || p_prefix || ' [0-9]{1,8}/' || p_year || '$');
  return coalesce(n, 0) + 1;
end $$;
revoke execute on function public.next_doc_no(uuid, text, text) from public, anon;
grant execute on function public.next_doc_no(uuid, text, text) to authenticated;

create or replace function public.transfer_accept(p_org uuid, p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; m jsonb; d text; np text := gen_random_uuid()::text; nm text := btrim(coalesce(p_name, ''));
  fo text; tn text; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  um jsonb := '{}'; tm jsonb := '{}'; lm jsonb := '{}'; r public.records; x jsonb; nid text; tid text; v numeric; n int; yr text; fs jsonb; f jsonb; nf int := 0; pt text; pf text;
begin
  t := private.xfer_open(p_org, p_code);
  select a.data into p from public.records a where a.org_id = t.from_org and a.col = 'props' and a.id = t.prop_id;
  m := p->'moved'; d := m->>'date';
  if nm = '' then nm := p->>'name'; end if;
  -- التطبيق يحذف البيانات التجريبية من المنشأة غير التجريبية، فلا تُستلم فيها
  if p ? 'demo' and not (select g.demo from public.organizations g where g.id = p_org) then raise exception 'xfer: demo'; end if;
  if exists (select 1 from public.records a where a.org_id = p_org and a.col = 'props' and btrim(a.data->>'name') = nm
      and coalesce(a.data->'void', 'null'::jsonb) = 'null'::jsonb and not a.data ? 'moved') then raise exception 'xfer: name exists'; end if;
  select g.name into fo from public.organizations g where g.id = t.from_org;
  select g.name into tn from public.organizations g where g.id = p_org;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  who := coalesce(who, '');

  -- العقار، ومعه تاريخ إدارته: من سلّمه ومتى
  insert into public.records (org_id, col, id, data) values (p_org, 'props', np,
    (p - array['id','moved','movedLog','note','notes','created','void','got']) || jsonb_build_object('id', np, 'name', nm,
      'got', jsonb_build_object('from', fo, 'date', d, 'by', who, 'at', at),
      'hist', coalesce(p->'hist', '[]'::jsonb) || jsonb_build_array(jsonb_build_object('org', fo, 'from', p->'got'->>'date', 'to', d))));

  -- الوحدات: كلها إلا المؤرشف وما أُلغي من التقسيم بلا عقد قائم
  for r in select u.* from public.records u where u.org_id = t.from_org and u.col = 'units' and u.data->>'propId' = t.prop_id
      and coalesce(u.data->'void', 'null'::jsonb) = 'null'::jsonb
      and (coalesce(u.data->>'retired', '') in ('', 'false', '0') or exists (select 1 from private.xfer_leases(t.from_org, t.prop_id, d) l where l.data->>'unitId' = u.id)) loop
    um := um || jsonb_build_object(r.id, gen_random_uuid()::text);
  end loop;
  insert into public.records (org_id, col, id, data)
  select p_org, 'units', um->>u.id,
    (u.data - array['id','propId','parentId','link','note','notes','created','dispute','disputes']) || jsonb_build_object('id', um->>u.id, 'propId', np)
      || case when um ? coalesce(u.data->>'parentId', '') then jsonb_build_object('parentId', um->>(u.data->>'parentId')) else '{}' end
      || case when um ? coalesce(u.data->>'link', '') then jsonb_build_object('link', um->>(u.data->>'link')) else '{}' end
      || case when jsonb_typeof(u.data->'dispute') = 'object' then jsonb_build_object('dispute', private.xfer_pick(u.data->'dispute', array['stage','since','caseNo','court','hearing'])) else '{}' end
  from public.records u where u.org_id = t.from_org and u.col = 'units' and um ? u.id;

  -- المستأجرون: من عنده الرقم المدني نفسه يُربط بسجله الموجود ولا تتغير بياناته
  for r in select a.* from public.records a where a.org_id = t.from_org and a.col = 'tenants'
      and a.id in (select l.data->>'tenantId' from private.xfer_leases(t.from_org, t.prop_id, d) l) loop
    tid := null;
    if private.xfer_civil(r.data) is not null then
      select b.id into tid from public.records b where b.org_id = p_org and b.col = 'tenants' and private.xfer_civil(b.data) = private.xfer_civil(r.data)
        and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb order by b.updated_at limit 1;
    end if;
    if tid is null then
      tid := gen_random_uuid()::text;
      insert into public.records (org_id, col, id, data) values (p_org, 'tenants', tid,
        private.xfer_pick(r.data, array['name','civil','phone','nat','kind','work','email','guest','demo']) || jsonb_build_object('id', tid));
    end if;
    tm := tm || jsonb_build_object(r.id, tid);
  end loop;

  -- العقود والحجوزات بأرصدتها يوم التسليم. رقم العقد يبقى كما في الورق، والحجز يأخذ رقماً جديداً لأن أرقامه لا تتكرر
  for r in select l.* from private.xfer_leases(t.from_org, t.prop_id, d) l order by l.data->>'start', l.id loop
    nid := gen_random_uuid()::text; lm := lm || jsonb_build_object(r.id, nid); v := round((t.bal->>r.id)::numeric, 3);
    x := private.xfer_pick(r.data, array['no','start','end','per','rent','deposit','purpose','notes','costs','demo'])
      || jsonb_build_object('id', nid, 'unitId', um->>(r.data->>'unitId'), 'tenantId', coalesce(tm->>(r.data->>'tenantId'), ''), 'created', jsonb_build_object('by', who, 'byId', auth.uid(), 'at', at));
    if jsonb_typeof(r.data->'bk') = 'object' then x := x || jsonb_build_object('bk', private.xfer_pick(r.data->'bk', array['per','inT','outT'])); end if;
    -- الحجز المستلَم يأخذ حرف الجهة المستلمة ورقمها التالي
    if jsonb_typeof(r.data->'bk') = 'object' and r.data->>'no' ~ '^[[:alnum:]]{1,10} [0-9]+/[0-9]{4}$' then
      yr := right(r.data->>'no', 4);
      perform pg_advisory_xact_lock(hashtextextended(p_org::text || '/bk/' || yr, 0));
      select coalesce(nullif(g.print_cfg->'no'->>'book', ''), 'ح') into pf from public.organizations g where g.id = p_org;
      if pf !~ '^[[:alnum:]]{1,10}$' then pf := 'ح'; end if;
      select coalesce(max(substring(b.data->>'no' from '^[^ ]+ ([0-9]{1,8})/')::int), 0) + 1 into n from public.records b
        where b.org_id = p_org and b.col = 'leases' and b.data->>'no' ~ ('^[[:alnum:]]{1,10} [0-9]{1,8}/' || yr || '$');
      x := x || jsonb_build_object('no', pf || ' ' || n || '/' || yr);
    end if;
    if r.data->>'start' < d then x := x || jsonb_build_object('mgFrom', d); end if;
    if v > 0 and m->>'arr' = 'new' then x := x || jsonb_build_object('prevDue', v); end if;
    if v < 0 then x := x || jsonb_build_object('prevPaid', -v); end if;
    if coalesce(r.data->>'depAt', 'us') <> 'us' then x := x || jsonb_build_object('depAt', r.data->>'depAt');
    elsif m->>'dep' is distinct from 'new' and private.xfer_num(r.data->>'deposit') > 0 then x := x || '{"depAt":"prev"}'; end if;
    -- مستحقات إضافية مؤرخة بعد يوم التسليم (ما قبله داخل الرصيد)
    select jsonb_agg(private.xfer_pick(e, array['id','date','amount','desc','src'])) into fs from jsonb_array_elements(case when jsonb_typeof(r.data->'extras') = 'array' then r.data->'extras' else '[]' end) e
      where e->>'date' > d and coalesce(e->'void', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb);
    if fs is not null then x := x || jsonb_build_object('extras', fs); end if;
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'leases', nid, np, x);
  end loop;

  insert into public.records (org_id, col, id, data)
  select p_org, 'maint', a.id, private.xfer_pick(a.data, array['title','cat','status','block','date','demo']) || jsonb_build_object('id', a.id, 'propId', np, 'unitId', coalesce(um->>(a.data->>'unitId'), ''))
  from (select gen_random_uuid()::text as id, b.data from public.records b
    where b.org_id = t.from_org and b.col = 'maint' and b.data->>'propId' = t.prop_id
      and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(b.data->>'status', '') <> 'done') a;

  -- النسخ الموقّعة: السجل الآن، وملفاته ينسخها التطبيق إلى مجلد المستلمة بعد القبول
  for r in select * from private.xfer_docs(t.from_org, t.prop_id, d) loop
    nid := 'l-' || (lm->>(r.data->>'ref')); fs := '[]';
    for f in select e from jsonb_array_elements(coalesce(r.data->'files', '[]')) e where coalesce(e->'off', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb) loop
      if f->>'path' is not null then
        -- لا يُنسخ إلا ملف داخل مجلد المسلِّمة نفسها
        if f->>'path' not like t.from_org::text || '/%' then continue; end if;
        pt := p_org::text || '/' || np || '/' || nid || '/' || gen_random_uuid()::text || coalesce(substring(f->>'path' from '\.[A-Za-z0-9]{1,5}$'), '');
        insert into private.transfer_files (org_id, prop_id, path_from, path_to) values (p_org, np, f->>'path', pt);
        f := f || jsonb_build_object('path', pt); nf := nf + 1;
      end if;
      fs := fs || jsonb_build_array(private.xfer_pick(f, array['id','name','type','size','path','data','by','at']));
    end loop;
    select l.data into x from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = lm->>(r.data->>'ref');
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'docs', nid, np,
      private.xfer_pick(r.data, array['src','type','code','title','signed','printed','demo']) || jsonb_build_object('id', nid, 'ver', 1, 'ref', x->>'id', 'files', fs,
        'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId', 'created', jsonb_build_object('by', who, 'at', at),
        'snap', coalesce(r.data->'snap', '{}'::jsonb) || jsonb_build_object('no', coalesce(x->>'no', ''), 'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId'),
        'log', jsonb_build_array(jsonb_build_object('t', 'انتقل مع العقار', 'n', 'من ' || fo, 'by', who, 'at', at))));
  end loop;
  if not p ? 'demo' then
    update public.records set data = data - 'demo' where org_id = p_org and data ? 'demo' and (prop_id = np or (col = 'tenants' and id in (select e.value from jsonb_each_text(tm) e)));
  end if;
  if nf > 0 then update public.records set data = jsonb_set(data, '{got,files}', to_jsonb(nf)) where org_id = p_org and col = 'props' and id = np; end if;

  -- المسلِّمة: علامة الاستلام على العقار، وبعدها لا يُتراجع عن التسليم
  update public.records set data = jsonb_set(data, '{moved,acc}', jsonb_build_object('org', tn, 'at', at)) where org_id = t.from_org and col = 'props' and id = t.prop_id;
  update private.prop_transfers set status = 'accepted', to_org = p_org, to_prop = np, done_at = now(), done_by = auth.uid() where id = t.id;
  insert into public.audit_log (org_id, user_id, action, table_name, row_key)
  values (p_org, auth.uid(), 'transfer_in', 'records.props', np), (t.from_org, null, 'transfer_out', 'records.props', t.prop_id);
  return jsonb_build_object('prop', np, 'files', nf);
end $$;


-- ############################################################################
-- من الملف: 020_maint_no.sql
-- ############################################################################

-- 0.21.0 (23-12-2026): رقم لكل طلب صيانة. يمنع تكراره، ويرقم الطلبات القديمة بترتيب تاريخها.
-- يُشغَّل مرة واحدة من SQL Editor بعد 019.

drop index if exists public.records_doc_no;
create unique index records_doc_no on public.records (org_id, col, (data->>'no'))
  where (col in ('txns','maint') and data->>'no' ~ '^[[:alnum:]]{1,10} [0-9]+/[0-9]{4}$')
     or (col = 'leases' and data ? 'bk' and data->>'no' ~ '^[[:alnum:]]{1,10} [0-9]+/[0-9]{4}$');

create or replace function public.next_doc_no(p_org uuid, p_prefix text, p_year text) returns int
language plpgsql stable security definer set search_path = '' as $$
declare n int;
begin
  if coalesce(private.my_role(p_org) in ('manager','accountant','maint','guard'), false) is not true
     and coalesce(private.support_level(p_org) in ('edit','full'), false) is not true then raise exception 'not allowed'; end if;
  if p_prefix !~ '^[[:alnum:]]{1,10}$' or p_year !~ '^[0-9]{4}$' then raise exception 'invalid number'; end if;
  select max(substring(r.data->>'no' from '^[^ ]+ ([0-9]{1,8})/')::int) into n from public.records r
    where r.org_id = p_org and r.col in ('txns','leases','maint')
      and r.data->>'no' ~ ('^' || p_prefix || ' [0-9]{1,8}/' || p_year || '$');
  return coalesce(n, 0) + 1;
end $$;
revoke execute on function public.next_doc_no(uuid, text, text) from public, anon;
grant execute on function public.next_doc_no(uuid, text, text) to authenticated;

-- الطلبات القديمة: رقم بحرف المنشأة وسنة تاريخ الطلب. العقارات المنقولة إلى إدارة أخرى لا تُلمس
with m as (
  select r.org_id, r.id,
    case when g.print_cfg->'no'->>'maint' ~ '^[[:alnum:]]{1,10}$' then g.print_cfg->'no'->>'maint' else 'ط' end pf,
    case when r.data->>'date' ~ '^[0-9]{4}-' then left(r.data->>'date', 4) else to_char(now(), 'YYYY') end yr,
    r.data->>'date' d
  from public.records r join public.organizations g on g.id = r.org_id
  where r.col = 'maint' and coalesce(r.data->>'no', '') = ''
    and not exists (select 1 from public.records p where p.org_id = r.org_id and p.col = 'props' and p.id = r.data->>'propId' and p.data ? 'moved')
), k as (
  select m.*, row_number() over (partition by org_id, yr order by d, id)
    + coalesce((select max(substring(b.data->>'no' from ' ([0-9]{1,8})/')::int) from public.records b
        where b.org_id = m.org_id and b.col = 'maint' and b.data->>'no' ~ ('^[[:alnum:]]{1,10} [0-9]{1,8}/' || m.yr || '$')), 0) n
  from m
)
update public.records r set data = r.data || jsonb_build_object('no', k.pf || ' ' || k.n || '/' || k.yr)
  from k where r.org_id = k.org_id and r.col = 'maint' and r.id = k.id;


-- ############################################################################
-- من الملف: 021_transfer_currency.sql
-- ############################################################################

-- 0.23.0 (23-12-2026): لا يُنقل عقار بالرمز بين منشأتين عملتهما مختلفة
-- عملة المنشأة في organizations.print_cfg.loc.cur، ومن لم تختر فعملتها الافتراضية KWD (كما في config.js).
-- بلا هذا الفحص يصير إيجار 300 دينار 300 جنيه عند المستلمة. لا يغيّر الملف أي بيانات، ويمكن تشغيله أكثر من مرة.
create or replace function private.xfer_open(p_org uuid, p_code text) returns private.prop_transfers
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; s text; p jsonb; c1 text; c2 text;
begin
  if not private.xfer_allowed(p_org) then raise exception 'not allowed' using errcode = '42501'; end if;
  if not private.org_writable(p_org) then raise exception 'xfer: org read only'; end if;
  select * into t from private.prop_transfers x where x.code = regexp_replace(upper(coalesce(p_code, '')), '[^A-Z0-9]', '', 'g') for update;
  if t.id is null then raise exception 'xfer: not found'; end if;
  s := private.xfer_status(t);
  if s <> 'open' then raise exception 'xfer: %', s; end if;
  if t.from_org = p_org then raise exception 'xfer: same org'; end if;
  select coalesce(g.print_cfg->'loc'->>'cur', 'KWD') into c1 from public.organizations g where g.id = t.from_org;
  select coalesce(g.print_cfg->'loc'->>'cur', 'KWD') into c2 from public.organizations g where g.id = p_org;
  if c1 <> c2 then raise exception 'xfer: currency'; end if;
  select r.data into p from public.records r where r.org_id = t.from_org and r.col = 'props' and r.id = t.prop_id for update;
  if p->'moved'->>'date' is null or coalesce(p->'void', 'null'::jsonb) <> 'null'::jsonb
     or t.sig is distinct from private.xfer_sig(t.from_org, t.prop_id, p->'moved'->>'date') then raise exception 'xfer: changed'; end if;
  return t;
end $$;


-- ############################################################################
-- من الملف: 022_next_doc_no_speed.sql
-- ############################################################################

-- 0.23.1 (23-12-2026): رقم السند التالي من فهرس مباشر بدل قراءة كل سندات المنشأة. النتيجة نفسها.
-- آمن إن شُغّل أكثر من مرة. يُشغَّل بعد 021.

drop index if exists public.records_doc_seq;
create index records_doc_seq on public.records
  (org_id, split_part(data->>'no', ' ', 1), right(data->>'no', 4), (substring(data->>'no' from ' ([0-9]{1,8})/')::int))
  where col in ('txns','leases','maint') and data->>'no' ~ '^[[:alnum:]]{1,10} [0-9]{1,8}/[0-9]{4}$';

-- شروط الاستعلام مطابقة لتعريف الفهرس حرفياً، وأي تغيير في أحدهما يُكرَّر في الآخر
create or replace function public.next_doc_no(p_org uuid, p_prefix text, p_year text) returns int
language plpgsql stable security definer set search_path = '' as $$
declare n int;
begin
  if coalesce(private.my_role(p_org) in ('manager','accountant','maint','guard'), false) is not true
     and coalesce(private.support_level(p_org) in ('edit','full'), false) is not true then raise exception 'not allowed'; end if;
  if p_prefix !~ '^[[:alnum:]]{1,10}$' or p_year !~ '^[0-9]{4}$' then raise exception 'invalid number'; end if;
  select max(substring(r.data->>'no' from ' ([0-9]{1,8})/')::int) into n from public.records r
    where r.org_id = p_org and r.col in ('txns','leases','maint')
      and r.data->>'no' ~ '^[[:alnum:]]{1,10} [0-9]{1,8}/[0-9]{4}$'
      and split_part(r.data->>'no', ' ', 1) = p_prefix and right(r.data->>'no', 4) = p_year;
  return coalesce(n, 0) + 1;
end $$;
revoke execute on function public.next_doc_no(uuid, text, text) from public, anon;
grant execute on function public.next_doc_no(uuid, text, text) to authenticated;


-- ############################################################################
-- من الملف: 023_letters_space.sql
-- ############################################################################

-- 0.24.0 (23-12-2026): حروف الترقيم العربية تقبل المسافة (مثل «سند قبض 3/2026»)، حتى 10 أحرف.
-- يحدّث منع تكرار الرقم والرقم التالي واستلام الحجوزات المنقولة. لا يغيّر أي بيانات ويمكن تشغيله أكثر من مرة. بعد 022.

drop index if exists public.records_doc_no;
create unique index records_doc_no on public.records (org_id, col, (data->>'no'))
  where (col in ('txns','maint') and data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]+/[0-9]{4}$')
     or (col = 'leases' and data ? 'bk' and data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]+/[0-9]{4}$');

drop index if exists public.records_doc_seq;
create index records_doc_seq on public.records
  (org_id, regexp_replace(data->>'no', ' [0-9]{1,8}/[0-9]{4}$', ''), right(data->>'no', 4), (substring(data->>'no' from ' ([0-9]{1,8})/')::int))
  where col in ('txns','leases','maint') and data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/[0-9]{4}$';

-- شروط الاستعلام مطابقة لتعريف الفهرس حرفياً، وأي تغيير في أحدهما يُكرَّر في الآخر
create or replace function public.next_doc_no(p_org uuid, p_prefix text, p_year text) returns int
language plpgsql stable security definer set search_path = '' as $$
declare n int;
begin
  if coalesce(private.my_role(p_org) in ('manager','accountant','maint','guard'), false) is not true
     and coalesce(private.support_level(p_org) in ('edit','full'), false) is not true then raise exception 'not allowed'; end if;
  if length(p_prefix) > 10 or p_prefix !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' or p_year !~ '^[0-9]{4}$' then raise exception 'invalid number'; end if;
  select max(substring(r.data->>'no' from ' ([0-9]{1,8})/')::int) into n from public.records r
    where r.org_id = p_org and r.col in ('txns','leases','maint')
      and r.data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/[0-9]{4}$'
      and regexp_replace(r.data->>'no', ' [0-9]{1,8}/[0-9]{4}$', '') = p_prefix and right(r.data->>'no', 4) = p_year;
  return coalesce(n, 0) + 1;
end $$;
revoke execute on function public.next_doc_no(uuid, text, text) from public, anon;
grant execute on function public.next_doc_no(uuid, text, text) to authenticated;


create or replace function public.transfer_accept(p_org uuid, p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; m jsonb; d text; np text := gen_random_uuid()::text; nm text := btrim(coalesce(p_name, ''));
  fo text; tn text; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  um jsonb := '{}'; tm jsonb := '{}'; lm jsonb := '{}'; r public.records; x jsonb; nid text; tid text; v numeric; n int; yr text; fs jsonb; f jsonb; nf int := 0; pt text; pf text;
begin
  t := private.xfer_open(p_org, p_code);
  select a.data into p from public.records a where a.org_id = t.from_org and a.col = 'props' and a.id = t.prop_id;
  m := p->'moved'; d := m->>'date';
  if nm = '' then nm := p->>'name'; end if;
  -- التطبيق يحذف البيانات التجريبية من المنشأة غير التجريبية، فلا تُستلم فيها
  if p ? 'demo' and not (select g.demo from public.organizations g where g.id = p_org) then raise exception 'xfer: demo'; end if;
  if exists (select 1 from public.records a where a.org_id = p_org and a.col = 'props' and btrim(a.data->>'name') = nm
      and coalesce(a.data->'void', 'null'::jsonb) = 'null'::jsonb and not a.data ? 'moved') then raise exception 'xfer: name exists'; end if;
  select g.name into fo from public.organizations g where g.id = t.from_org;
  select g.name into tn from public.organizations g where g.id = p_org;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  who := coalesce(who, '');

  -- العقار، ومعه تاريخ إدارته: من سلّمه ومتى
  insert into public.records (org_id, col, id, data) values (p_org, 'props', np,
    (p - array['id','moved','movedLog','note','notes','created','void','got']) || jsonb_build_object('id', np, 'name', nm,
      'got', jsonb_build_object('from', fo, 'date', d, 'by', who, 'at', at),
      'hist', coalesce(p->'hist', '[]'::jsonb) || jsonb_build_array(jsonb_build_object('org', fo, 'from', p->'got'->>'date', 'to', d))));

  -- الوحدات: كلها إلا المؤرشف وما أُلغي من التقسيم بلا عقد قائم
  for r in select u.* from public.records u where u.org_id = t.from_org and u.col = 'units' and u.data->>'propId' = t.prop_id
      and coalesce(u.data->'void', 'null'::jsonb) = 'null'::jsonb
      and (coalesce(u.data->>'retired', '') in ('', 'false', '0') or exists (select 1 from private.xfer_leases(t.from_org, t.prop_id, d) l where l.data->>'unitId' = u.id)) loop
    um := um || jsonb_build_object(r.id, gen_random_uuid()::text);
  end loop;
  insert into public.records (org_id, col, id, data)
  select p_org, 'units', um->>u.id,
    (u.data - array['id','propId','parentId','link','note','notes','created','dispute','disputes']) || jsonb_build_object('id', um->>u.id, 'propId', np)
      || case when um ? coalesce(u.data->>'parentId', '') then jsonb_build_object('parentId', um->>(u.data->>'parentId')) else '{}' end
      || case when um ? coalesce(u.data->>'link', '') then jsonb_build_object('link', um->>(u.data->>'link')) else '{}' end
      || case when jsonb_typeof(u.data->'dispute') = 'object' then jsonb_build_object('dispute', private.xfer_pick(u.data->'dispute', array['stage','since','caseNo','court','hearing'])) else '{}' end
  from public.records u where u.org_id = t.from_org and u.col = 'units' and um ? u.id;

  -- المستأجرون: من عنده الرقم المدني نفسه يُربط بسجله الموجود ولا تتغير بياناته
  for r in select a.* from public.records a where a.org_id = t.from_org and a.col = 'tenants'
      and a.id in (select l.data->>'tenantId' from private.xfer_leases(t.from_org, t.prop_id, d) l) loop
    tid := null;
    if private.xfer_civil(r.data) is not null then
      select b.id into tid from public.records b where b.org_id = p_org and b.col = 'tenants' and private.xfer_civil(b.data) = private.xfer_civil(r.data)
        and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb order by b.updated_at limit 1;
    end if;
    if tid is null then
      tid := gen_random_uuid()::text;
      insert into public.records (org_id, col, id, data) values (p_org, 'tenants', tid,
        private.xfer_pick(r.data, array['name','civil','phone','nat','kind','work','email','guest','demo']) || jsonb_build_object('id', tid));
    end if;
    tm := tm || jsonb_build_object(r.id, tid);
  end loop;

  -- العقود والحجوزات بأرصدتها يوم التسليم. رقم العقد يبقى كما في الورق، والحجز يأخذ رقماً جديداً لأن أرقامه لا تتكرر
  for r in select l.* from private.xfer_leases(t.from_org, t.prop_id, d) l order by l.data->>'start', l.id loop
    nid := gen_random_uuid()::text; lm := lm || jsonb_build_object(r.id, nid); v := round((t.bal->>r.id)::numeric, 3);
    x := private.xfer_pick(r.data, array['no','start','end','per','rent','deposit','purpose','notes','costs','demo'])
      || jsonb_build_object('id', nid, 'unitId', um->>(r.data->>'unitId'), 'tenantId', coalesce(tm->>(r.data->>'tenantId'), ''), 'created', jsonb_build_object('by', who, 'byId', auth.uid(), 'at', at));
    if jsonb_typeof(r.data->'bk') = 'object' then x := x || jsonb_build_object('bk', private.xfer_pick(r.data->'bk', array['per','inT','outT'])); end if;
    -- الحجز المستلَم يأخذ حرف الجهة المستلمة ورقمها التالي
    if jsonb_typeof(r.data->'bk') = 'object' and r.data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]+/[0-9]{4}$' then
      yr := right(r.data->>'no', 4);
      perform pg_advisory_xact_lock(hashtextextended(p_org::text || '/bk/' || yr, 0));
      select coalesce(nullif(g.print_cfg->'no'->>'book', ''), 'ح') into pf from public.organizations g where g.id = p_org;
      if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then pf := 'ح'; end if;
      select coalesce(max(substring(b.data->>'no' from ' ([0-9]{1,8})/')::int), 0) + 1 into n from public.records b
        where b.org_id = p_org and b.col = 'leases' and b.data->>'no' ~ ('^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/' || yr || '$');
      x := x || jsonb_build_object('no', pf || ' ' || n || '/' || yr);
    end if;
    if r.data->>'start' < d then x := x || jsonb_build_object('mgFrom', d); end if;
    if v > 0 and m->>'arr' = 'new' then x := x || jsonb_build_object('prevDue', v); end if;
    if v < 0 then x := x || jsonb_build_object('prevPaid', -v); end if;
    if coalesce(r.data->>'depAt', 'us') <> 'us' then x := x || jsonb_build_object('depAt', r.data->>'depAt');
    elsif m->>'dep' is distinct from 'new' and private.xfer_num(r.data->>'deposit') > 0 then x := x || '{"depAt":"prev"}'; end if;
    -- مستحقات إضافية مؤرخة بعد يوم التسليم (ما قبله داخل الرصيد)
    select jsonb_agg(private.xfer_pick(e, array['id','date','amount','desc','src'])) into fs from jsonb_array_elements(case when jsonb_typeof(r.data->'extras') = 'array' then r.data->'extras' else '[]' end) e
      where e->>'date' > d and coalesce(e->'void', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb);
    if fs is not null then x := x || jsonb_build_object('extras', fs); end if;
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'leases', nid, np, x);
  end loop;

  insert into public.records (org_id, col, id, data)
  select p_org, 'maint', a.id, private.xfer_pick(a.data, array['title','cat','status','block','date','demo']) || jsonb_build_object('id', a.id, 'propId', np, 'unitId', coalesce(um->>(a.data->>'unitId'), ''))
  from (select gen_random_uuid()::text as id, b.data from public.records b
    where b.org_id = t.from_org and b.col = 'maint' and b.data->>'propId' = t.prop_id
      and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(b.data->>'status', '') <> 'done') a;

  -- النسخ الموقّعة: السجل الآن، وملفاته ينسخها التطبيق إلى مجلد المستلمة بعد القبول
  for r in select * from private.xfer_docs(t.from_org, t.prop_id, d) loop
    nid := 'l-' || (lm->>(r.data->>'ref')); fs := '[]';
    for f in select e from jsonb_array_elements(coalesce(r.data->'files', '[]')) e where coalesce(e->'off', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb) loop
      if f->>'path' is not null then
        -- لا يُنسخ إلا ملف داخل مجلد المسلِّمة نفسها
        if f->>'path' not like t.from_org::text || '/%' then continue; end if;
        pt := p_org::text || '/' || np || '/' || nid || '/' || gen_random_uuid()::text || coalesce(substring(f->>'path' from '\.[A-Za-z0-9]{1,5}$'), '');
        insert into private.transfer_files (org_id, prop_id, path_from, path_to) values (p_org, np, f->>'path', pt);
        f := f || jsonb_build_object('path', pt); nf := nf + 1;
      end if;
      fs := fs || jsonb_build_array(private.xfer_pick(f, array['id','name','type','size','path','data','by','at']));
    end loop;
    select l.data into x from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = lm->>(r.data->>'ref');
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'docs', nid, np,
      private.xfer_pick(r.data, array['src','type','code','title','signed','printed','demo']) || jsonb_build_object('id', nid, 'ver', 1, 'ref', x->>'id', 'files', fs,
        'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId', 'created', jsonb_build_object('by', who, 'at', at),
        'snap', coalesce(r.data->'snap', '{}'::jsonb) || jsonb_build_object('no', coalesce(x->>'no', ''), 'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId'),
        'log', jsonb_build_array(jsonb_build_object('t', 'انتقل مع العقار', 'n', 'من ' || fo, 'by', who, 'at', at))));
  end loop;
  if not p ? 'demo' then
    update public.records set data = data - 'demo' where org_id = p_org and data ? 'demo' and (prop_id = np or (col = 'tenants' and id in (select e.value from jsonb_each_text(tm) e)));
  end if;
  if nf > 0 then update public.records set data = jsonb_set(data, '{got,files}', to_jsonb(nf)) where org_id = p_org and col = 'props' and id = np; end if;

  -- المسلِّمة: علامة الاستلام على العقار، وبعدها لا يُتراجع عن التسليم
  update public.records set data = jsonb_set(data, '{moved,acc}', jsonb_build_object('org', tn, 'at', at)) where org_id = t.from_org and col = 'props' and id = t.prop_id;
  update private.prop_transfers set status = 'accepted', to_org = p_org, to_prop = np, done_at = now(), done_by = auth.uid() where id = t.id;
  insert into public.audit_log (org_id, user_id, action, table_name, row_key)
  values (p_org, auth.uid(), 'transfer_in', 'records.props', np), (t.from_org, null, 'transfer_out', 'records.props', t.prop_id);
  return jsonb_build_object('prop', np, 'files', nf);
end $$;


-- ############################################################################
-- من الملف: 024_passport_match.sql
-- ############################################################################

-- 0.25.0 (23-12-2026): رقم الهوية قد يكون جواز سفر فيه حروف
-- عند نقل عقار بالرمز يُربط المستأجر بسجله الموجود عند المستلمة إن تطابق رقم هويته. كانت المقارنة بالأرقام وحدها،
-- فجوازان مثل A1234567 وB1234567 يُعدّان شخصاً واحداً. الآن تُقارن الحروف أيضاً. لا يغيّر الملف أي بيانات، ويمكن تشغيله أكثر من مرة.
create or replace function private.xfer_civil(d jsonb) returns text
language sql immutable set search_path = '' as $$
  select nullif(regexp_replace(upper(translate(coalesce(d->>'civil', ''), '٠١٢٣٤٥٦٧٨٩', '0123456789')), '[^0-9A-Z]', '', 'g'), '')
$$;


-- ############################################################################
-- من الملف: 025_account.sql
-- ############################################################################

-- 025: صفحة «حسابي» بالمحرك المعياري (0.33.0): الاسم، الصورة، التوقيع، والخروج عند الخمول لكل مستخدم.
-- مبني من account-engine/sql/001_account_engine.sql مع دوال نظام العقارات. إضافة فقط: لا يغيّر جدولاً موجوداً، ويمكن إعادة تشغيله بلا ضرر.
-- كل الجداول الجديدة مغلقة على المتصفح: لا قراءة ولا كتابة مباشرة، بل بالدوال acc_* التي تعمل على صاحب الجلسة وحده.
-- إشعارات الجهاز (account_push) جاهزة في القاعدة، والإرسال لم يُبنَ بعد.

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

-- سقف الخمول بالدقائق لكل وضع أمان
create table if not exists public.account_config (k text primary key, v jsonb not null);
insert into public.account_config(k, v) values ('idle_caps', '{"dev":120,"prod":30,"default":30}') on conflict do nothing;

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

-- ===== دوال نظام العقارات =====
-- الاسم وحده يُحفظ في profiles. لا حقول خاصة هنا، ووضع الأمان يغيّره الخادم (دالة accounts) لا هذه الدالة
create or replace function acc_hooks.on_save(p_user uuid, p jsonb) returns void language plpgsql set search_path = '' as $$
begin
  if p ? 'fields' or p ? 'custom' then raise exception 'حقل غير معروف'; end if;
  if p ? 'name' then update public.profiles set full_name = btrim(p ->> 'name') where id = p_user; end if;
end $$;
-- سقف الخمول هنا حسب وضع الأمان (dev أو prod) لا حسب الدور
create or replace function acc_hooks.role(p_user uuid) returns text language sql stable set search_path = '' as $$
  select coalesce((select c.v #>> '{}' from public.app_config c where c.k = 'security_mode'), 'dev') $$;
create or replace function acc_hooks.is_admin(p_me uuid) returns boolean language sql stable set search_path = '' as $$
  select coalesce((select p.is_super_admin from public.profiles p where p.id = p_me), false) $$;
-- الصورة لصاحبها ولمدير منشأته ولصاحب النظام: نفس من يرى بياناته في profiles
create or replace function acc_hooks.can_see(p_me uuid, p_user uuid) returns boolean language sql stable set search_path = '' as $$
  select p_me = p_user or acc_hooks.is_admin(p_me) or exists (select 1 from public.memberships a join public.memberships b using (org_id)
    where a.user_id = p_me and a.role = 'manager' and a.active and b.user_id = p_user) $$;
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


-- ############################################################################
-- من الملف: 026_doc_signature.sql
-- ############################################################################

-- 0.34.0 (24-12-2026): توقيع من سجّل السند أو الحجز، ليُطبع في خانته
-- يحتاج 025_account.sql الذي ينشئ public.account_private (التوقيع لصاحبه وحده). بدونه تعيد الدالة null ولا يتعطل شيء.
-- من سجّل السند يُؤخذ من سجل العمليات (يكتبه الخادم)، لا مما أرسله المتصفح، ويجب أن يتفقا.
-- إن عدّل شخص آخر مبلغ السند أو تاريخه أو صاحبه بعد تسجيله فلا يُعاد التوقيع: لا يوقّع أحد على ما لم يكتبه.
-- لا يغيّر الملف أي بيانات، ويمكن تشغيله أكثر من مرة.

create index if not exists audit_rec_row on public.audit_log (org_id, table_name, row_key) where row_key is not null;

-- ما يعنيه التوقيع في السند والحجز. تغيّر غيره (ملاحظة، صورة، عدد مرات الطباعة) لا يسقط التوقيع
create or replace function private.sign_core(d jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_array(d->'kind', d->'amount', d->'date', d->'cat', d->'payee', d->'payer', d->'tenantId', d->'leaseId', d->'unitId', d->'propId', d->'no',
    d->'rent', d->'deposit', d->'start', d->'end', d->'bk'->'cancel')
$$;

create or replace function public.doc_signature(p_org uuid, p_col text, p_id text) returns text
language plpgsql stable security definer set search_path = '' as $$
declare r record; who uuid; s text;
begin
  if auth.uid() is null or p_col not in ('txns', 'leases') or to_regclass('public.account_private') is null then return null; end if;
  -- أعضاء المنشأة الذين يقرؤون السجل نفسه. إذن الدعم الفني لا يكفي
  if (private.my_membership(p_org)).id is null then return null; end if;
  select x.data, x.prop_id into r from public.records x where x.org_id = p_org and x.col = p_col and x.id = p_id;
  if not found or not private.rec_read(p_org, p_col, r.prop_id) then return null; end if;
  -- العقد يوقّعه المؤجر بيده. الحجز وحده من جدول العقود
  if p_col = 'leases' and jsonb_typeof(r.data->'bk') is distinct from 'object' then return null; end if;
  select a.user_id into who from public.audit_log a
    where a.org_id = p_org and a.table_name = 'records.' || p_col and a.row_key = p_id and a.action = 'insert' order by a.id desc limit 1;
  if who is null or who::text is distinct from coalesce(r.data->>'byId', r.data->'created'->>'byId') then return null; end if;
  if not exists (select 1 from public.memberships m where m.org_id = p_org and m.user_id = who) then return null; end if;
  if exists (select 1 from public.audit_log a where a.org_id = p_org and a.table_name = 'records.' || p_col and a.row_key = p_id and a.action = 'update'
    and a.user_id is distinct from who and private.sign_core(a.before) is distinct from private.sign_core(a.after)) then return null; end if;
  execute 'select signature from public.account_private where user_id = $1' into s using who;
  return s;
end $$;
revoke execute on function public.doc_signature(uuid, text, text) from public, anon;
grant execute on function public.doc_signature(uuid, text, text) to authenticated;


-- ############################################################################
-- من الملف: 027_account_devices.sql
-- ############################################################################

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


-- ############################################################################
-- من الملف: 028_sign_stamp.sql
-- ############################################################################

-- 028 (0.44.0): مقاس التوقيع والختم بالمليمتر، وطباعة الختم الشخصي وختم الحالة على السندات.
-- يُشغَّل بعد 027. إضافة فقط: عمود واحد، ودالة doc_sign، ولا يغيّر أي بيانات. يمكن تشغيله أكثر من مرة.
-- بدونه يعمل التطبيق كما كان: التوقيع يُطبع بمقاسه القديم، والختم الشخصي لا يُطبع.

alter table public.account_private add column if not exists sign_opts jsonb not null default '{}';

-- المقاس بالمليمتر [العرض، الارتفاع]، ومكان ظهور ختم الحالة: in القبض، out الصرف، all كلاهما
create or replace function acc_hooks.sign_opts_ok(p jsonb) returns boolean language plpgsql immutable set search_path = '' as $$
declare k text; v jsonb;
begin
  if jsonb_typeof(p) is distinct from 'object' then return false; end if;
  for k, v in select * from jsonb_each(p) loop
    if k = 'stamp2On' then
      if jsonb_typeof(v) <> 'string' or (v #>> '{}') not in ('in', 'out', 'all') then return false; end if;
    elsif k in ('signature', 'stamp', 'stamp2') then
      if jsonb_typeof(v) <> 'array' then return false; end if;
      if jsonb_array_length(v) <> 2 or jsonb_typeof(v -> 0) <> 'number' or jsonb_typeof(v -> 1) <> 'number' then return false; end if;
      if (v ->> 0)::numeric not between 8 and 80 or (v ->> 1)::numeric not between 8 and 60 then return false; end if;
    else return false; end if;
  end loop;
  return true;
end $$;
revoke all on function acc_hooks.sign_opts_ok(jsonb) from public;

create or replace function public.acc_sign_get() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := auth.uid(); r public.account_private;
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  select * into r from public.account_private where user_id = me;
  return jsonb_build_object('signature', r.signature, 'stamp', r.stamp, 'stamp2', r.stamp2, 'mode', coalesce(r.sign_mode, 'fixed'), 'opts', coalesce(r.sign_opts, '{}'::jsonb));
end $$;

create or replace function public.acc_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); cap int; m int; k text; qf int; qt int; ch text[] := '{}';
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'طلب غير صالح'; end if;
  for k in select jsonb_object_keys(p) loop
    if k not in ('name','nameEn','photo','fields','custom','idleMin','quiet','signature','stamp','stamp2','signMode','signOpts') then raise exception 'حقل غير معروف: %', left(k, 40); end if;
  end loop;

  if p ? 'name' and (length(btrim(coalesce(p ->> 'name', ''))) < 2 or length(p ->> 'name') > 120) then raise exception 'اكتب الاسم'; end if;
  if p ? 'nameEn' and nullif(btrim(p ->> 'nameEn'), '') is not null and btrim(p ->> 'nameEn') !~ '^[A-Za-z][A-Za-z .''-]{1,119}$' then raise exception 'اكتب الاسم بحروف إنجليزية'; end if;
  if not acc_hooks.img_ok(p ->> 'photo', 200000) then raise exception 'الصورة الشخصية غير صالحة أو كبيرة'; end if;
  if not (acc_hooks.img_ok(p ->> 'signature', 400000) and acc_hooks.img_ok(p ->> 'stamp', 400000) and acc_hooks.img_ok(p ->> 'stamp2', 400000)) then raise exception 'صورة التوقيع أو الختم غير صالحة أو كبيرة'; end if;

  if p ? 'signOpts' and not acc_hooks.sign_opts_ok(p -> 'signOpts') then raise exception 'مقاس التوقيع أو الختم غير صالح'; end if;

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

  if p ?| array['signature','stamp','stamp2','signMode','signOpts'] then
    insert into public.account_private as a (user_id, signature, stamp, stamp2, sign_mode, sign_opts)
    values (me, p ->> 'signature', p ->> 'stamp', p ->> 'stamp2', coalesce(p ->> 'signMode', 'fixed'), coalesce(p -> 'signOpts', '{}'::jsonb))
    on conflict (user_id) do update set
      signature = case when p ? 'signature' then excluded.signature else a.signature end,
      stamp = case when p ? 'stamp' then excluded.stamp else a.stamp end,
      stamp2 = case when p ? 'stamp2' then excluded.stamp2 else a.stamp2 end,
      sign_mode = case when p ? 'signMode' then excluded.sign_mode else a.sign_mode end,
      sign_opts = a.sign_opts || excluded.sign_opts,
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
revoke all on function public.acc_sign_get(), public.acc_save(jsonb) from public, anon;
grant execute on function public.acc_sign_get(), public.acc_save(jsonb) to authenticated;

-- ===== من سجّل السند: نفس فحوص 026، في دالة واحدة للتوقيع والختم =====
create or replace function private.doc_signer(p_org uuid, p_col text, p_id text) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare r record; who uuid;
begin
  if auth.uid() is null or p_col not in ('txns', 'leases') then return null; end if;
  -- أعضاء المنشأة الذين يقرؤون السجل نفسه. إذن الدعم الفني لا يكفي
  if (private.my_membership(p_org)).id is null then return null; end if;
  select x.data, x.prop_id into r from public.records x where x.org_id = p_org and x.col = p_col and x.id = p_id;
  if not found or not private.rec_read(p_org, p_col, r.prop_id) then return null; end if;
  -- العقد يوقّعه المؤجر بيده. الحجز وحده من جدول العقود
  if p_col = 'leases' and jsonb_typeof(r.data->'bk') is distinct from 'object' then return null; end if;
  select a.user_id into who from public.audit_log a
    where a.org_id = p_org and a.table_name = 'records.' || p_col and a.row_key = p_id and a.action = 'insert' order by a.id desc limit 1;
  if who is null or who::text is distinct from coalesce(r.data->>'byId', r.data->'created'->>'byId') then return null; end if;
  if not exists (select 1 from public.memberships m where m.org_id = p_org and m.user_id = who) then return null; end if;
  if exists (select 1 from public.audit_log a where a.org_id = p_org and a.table_name = 'records.' || p_col and a.row_key = p_id and a.action = 'update'
    and a.user_id is distinct from who and private.sign_core(a.before) is distinct from private.sign_core(a.after)) then return null; end if;
  return who;
end $$;
revoke execute on function private.doc_signer(uuid, text, text) from public, anon, authenticated;

-- التوقيع والختم الشخصي بمقاسهما. وختم الحالة لسند قبض أو صرف غير ملغي، حسب اختيار صاحبه
create or replace function public.doc_sign(p_org uuid, p_col text, p_id text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare who uuid := private.doc_signer(p_org, p_col, p_id); s public.account_private; d jsonb; onk text; two boolean := false;
begin
  if who is null then return null; end if;
  select * into s from public.account_private where user_id = who;
  if not found then return null; end if;
  if p_col = 'txns' and s.stamp2 is not null then
    select x.data into d from public.records x where x.org_id = p_org and x.col = p_col and x.id = p_id;
    onk := coalesce(s.sign_opts ->> 'stamp2On', 'out');
    two := coalesce(jsonb_typeof(d -> 'void'), 'null') = 'null' and (onk = 'all' or onk = case when d ->> 'kind' = 'out' then 'out' else 'in' end);
  end if;
  return jsonb_build_object('signature', s.signature, 'stamp', s.stamp, 'stamp2', case when two then s.stamp2 end, 'opts', s.sign_opts);
end $$;
revoke execute on function public.doc_sign(uuid, text, text) from public, anon;
grant execute on function public.doc_sign(uuid, text, text) to authenticated;
notify pgrst, 'reload schema';


-- ############################################################################
-- من الملف: 029_inner_email.sql
-- ############################################################################

-- 029: بريد الدخول الداخلي عشوائي بدل «رقم الجوال@phone.aqar.app».
-- السبب: من يعرف جوال مستخدم كان يعرف بريد دخوله، فيجرّب كلمات السر على خدمة الدخول مباشرة ويتجاوز قفل المحاولات.
-- الدخول لا يتغيّر على أحد: الجوال وكلمة السر كما هما، ولا يخرج أي جهاز. البريد الحقيقي المؤكد لا يُمس.
-- انشر دالة accounts (0.49.1) قبل هذا الملف. ويمكن إعادة تشغيله بلا ضرر.

do $$
declare u record; e text;
begin
  for u in select id from auth.users where email ~ '^[0-9]+@phone\.' for update loop
    e := 'u' || replace(gen_random_uuid()::text, '-', '') || '@phone.aqar.app';
    update auth.users set email = e where id = u.id;
    update auth.identities set identity_data = identity_data || jsonb_build_object('email', e)
      where user_id = u.id and provider = 'email';
  end loop;
end $$;

-- البريد الداخلي لا يبقى في الملفات الشخصية: مدير أي منشأة للمستخدم يقرؤها
update public.profiles set email = null where email ~* '@phone\.';

create or replace function public.sync_my_email()
returns text language plpgsql security definer set search_path = public as $$
declare e text;
begin
  select email into e from auth.users where id = auth.uid();
  if e is null then raise exception 'no user'; end if;
  if e ~* '@phone\.' then return null; end if;
  update profiles set email = e where id = auth.uid();
  return e;
end $$;
revoke all on function public.sync_my_email() from public, anon;
grant execute on function public.sync_my_email() to authenticated;


-- ############################################################################
-- من الملف: 030_transfer_tax.sql
-- ############################################################################

-- 0.50.0 (24-12-2026): استلام العقار المنقول يحمل ضريبة الإيجار المسجلة على العقد (نسبتها وتاريخ بدايتها).
-- نفس دالة 023 مع سطر الضريبة. لا يغيّر أي بيانات ويمكن تشغيله أكثر من مرة. بعد 023.

create or replace function public.transfer_accept(p_org uuid, p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; m jsonb; d text; np text := gen_random_uuid()::text; nm text := btrim(coalesce(p_name, ''));
  fo text; tn text; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  um jsonb := '{}'; tm jsonb := '{}'; lm jsonb := '{}'; r public.records; x jsonb; nid text; tid text; v numeric; n int; yr text; fs jsonb; f jsonb; nf int := 0; pt text; pf text;
begin
  t := private.xfer_open(p_org, p_code);
  select a.data into p from public.records a where a.org_id = t.from_org and a.col = 'props' and a.id = t.prop_id;
  m := p->'moved'; d := m->>'date';
  if nm = '' then nm := p->>'name'; end if;
  -- التطبيق يحذف البيانات التجريبية من المنشأة غير التجريبية، فلا تُستلم فيها
  if p ? 'demo' and not (select g.demo from public.organizations g where g.id = p_org) then raise exception 'xfer: demo'; end if;
  if exists (select 1 from public.records a where a.org_id = p_org and a.col = 'props' and btrim(a.data->>'name') = nm
      and coalesce(a.data->'void', 'null'::jsonb) = 'null'::jsonb and not a.data ? 'moved') then raise exception 'xfer: name exists'; end if;
  select g.name into fo from public.organizations g where g.id = t.from_org;
  select g.name into tn from public.organizations g where g.id = p_org;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  who := coalesce(who, '');

  -- العقار، ومعه تاريخ إدارته: من سلّمه ومتى
  insert into public.records (org_id, col, id, data) values (p_org, 'props', np,
    (p - array['id','moved','movedLog','note','notes','created','void','got']) || jsonb_build_object('id', np, 'name', nm,
      'got', jsonb_build_object('from', fo, 'date', d, 'by', who, 'at', at),
      'hist', coalesce(p->'hist', '[]'::jsonb) || jsonb_build_array(jsonb_build_object('org', fo, 'from', p->'got'->>'date', 'to', d))));

  -- الوحدات: كلها إلا المؤرشف وما أُلغي من التقسيم بلا عقد قائم
  for r in select u.* from public.records u where u.org_id = t.from_org and u.col = 'units' and u.data->>'propId' = t.prop_id
      and coalesce(u.data->'void', 'null'::jsonb) = 'null'::jsonb
      and (coalesce(u.data->>'retired', '') in ('', 'false', '0') or exists (select 1 from private.xfer_leases(t.from_org, t.prop_id, d) l where l.data->>'unitId' = u.id)) loop
    um := um || jsonb_build_object(r.id, gen_random_uuid()::text);
  end loop;
  insert into public.records (org_id, col, id, data)
  select p_org, 'units', um->>u.id,
    (u.data - array['id','propId','parentId','link','note','notes','created','dispute','disputes']) || jsonb_build_object('id', um->>u.id, 'propId', np)
      || case when um ? coalesce(u.data->>'parentId', '') then jsonb_build_object('parentId', um->>(u.data->>'parentId')) else '{}' end
      || case when um ? coalesce(u.data->>'link', '') then jsonb_build_object('link', um->>(u.data->>'link')) else '{}' end
      || case when jsonb_typeof(u.data->'dispute') = 'object' then jsonb_build_object('dispute', private.xfer_pick(u.data->'dispute', array['stage','since','caseNo','court','hearing'])) else '{}' end
  from public.records u where u.org_id = t.from_org and u.col = 'units' and um ? u.id;

  -- المستأجرون: من عنده الرقم المدني نفسه يُربط بسجله الموجود ولا تتغير بياناته
  for r in select a.* from public.records a where a.org_id = t.from_org and a.col = 'tenants'
      and a.id in (select l.data->>'tenantId' from private.xfer_leases(t.from_org, t.prop_id, d) l) loop
    tid := null;
    if private.xfer_civil(r.data) is not null then
      select b.id into tid from public.records b where b.org_id = p_org and b.col = 'tenants' and private.xfer_civil(b.data) = private.xfer_civil(r.data)
        and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb order by b.updated_at limit 1;
    end if;
    if tid is null then
      tid := gen_random_uuid()::text;
      insert into public.records (org_id, col, id, data) values (p_org, 'tenants', tid,
        private.xfer_pick(r.data, array['name','civil','phone','nat','kind','work','email','guest','demo']) || jsonb_build_object('id', tid));
    end if;
    tm := tm || jsonb_build_object(r.id, tid);
  end loop;

  -- العقود والحجوزات بأرصدتها يوم التسليم. رقم العقد يبقى كما في الورق، والحجز يأخذ رقماً جديداً لأن أرقامه لا تتكرر
  for r in select l.* from private.xfer_leases(t.from_org, t.prop_id, d) l order by l.data->>'start', l.id loop
    nid := gen_random_uuid()::text; lm := lm || jsonb_build_object(r.id, nid); v := round((t.bal->>r.id)::numeric, 3);
    x := private.xfer_pick(r.data, array['no','start','end','per','rent','deposit','purpose','notes','costs','demo'])
      || jsonb_build_object('id', nid, 'unitId', um->>(r.data->>'unitId'), 'tenantId', coalesce(tm->>(r.data->>'tenantId'), ''), 'created', jsonb_build_object('by', who, 'byId', auth.uid(), 'at', at));
    -- ضريبة الإيجار: نسبتها وتاريخ بدايتها كما في العقد (0.50.0)
    if private.xfer_num(r.data->'tax'->>'r') between 0.01 and 100 then
      x := x || jsonb_build_object('tax', jsonb_build_object('r', private.xfer_num(r.data->'tax'->>'r'), 'from', coalesce(r.data->'tax'->>'from', r.data->>'start')));
    end if;
    if jsonb_typeof(r.data->'bk') = 'object' then x := x || jsonb_build_object('bk', private.xfer_pick(r.data->'bk', array['per','inT','outT'])); end if;
    -- الحجز المستلَم يأخذ حرف الجهة المستلمة ورقمها التالي
    if jsonb_typeof(r.data->'bk') = 'object' and r.data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]+/[0-9]{4}$' then
      yr := right(r.data->>'no', 4);
      perform pg_advisory_xact_lock(hashtextextended(p_org::text || '/bk/' || yr, 0));
      select coalesce(nullif(g.print_cfg->'no'->>'book', ''), 'ح') into pf from public.organizations g where g.id = p_org;
      if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then pf := 'ح'; end if;
      select coalesce(max(substring(b.data->>'no' from ' ([0-9]{1,8})/')::int), 0) + 1 into n from public.records b
        where b.org_id = p_org and b.col = 'leases' and b.data->>'no' ~ ('^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/' || yr || '$');
      x := x || jsonb_build_object('no', pf || ' ' || n || '/' || yr);
    end if;
    if r.data->>'start' < d then x := x || jsonb_build_object('mgFrom', d); end if;
    if v > 0 and m->>'arr' = 'new' then x := x || jsonb_build_object('prevDue', v); end if;
    if v < 0 then x := x || jsonb_build_object('prevPaid', -v); end if;
    if coalesce(r.data->>'depAt', 'us') <> 'us' then x := x || jsonb_build_object('depAt', r.data->>'depAt');
    elsif m->>'dep' is distinct from 'new' and private.xfer_num(r.data->>'deposit') > 0 then x := x || '{"depAt":"prev"}'; end if;
    -- مستحقات إضافية مؤرخة بعد يوم التسليم (ما قبله داخل الرصيد)
    select jsonb_agg(private.xfer_pick(e, array['id','date','amount','desc','src'])) into fs from jsonb_array_elements(case when jsonb_typeof(r.data->'extras') = 'array' then r.data->'extras' else '[]' end) e
      where e->>'date' > d and coalesce(e->'void', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb);
    if fs is not null then x := x || jsonb_build_object('extras', fs); end if;
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'leases', nid, np, x);
  end loop;

  insert into public.records (org_id, col, id, data)
  select p_org, 'maint', a.id, private.xfer_pick(a.data, array['title','cat','status','block','date','demo']) || jsonb_build_object('id', a.id, 'propId', np, 'unitId', coalesce(um->>(a.data->>'unitId'), ''))
  from (select gen_random_uuid()::text as id, b.data from public.records b
    where b.org_id = t.from_org and b.col = 'maint' and b.data->>'propId' = t.prop_id
      and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(b.data->>'status', '') <> 'done') a;

  -- النسخ الموقّعة: السجل الآن، وملفاته ينسخها التطبيق إلى مجلد المستلمة بعد القبول
  for r in select * from private.xfer_docs(t.from_org, t.prop_id, d) loop
    nid := 'l-' || (lm->>(r.data->>'ref')); fs := '[]';
    for f in select e from jsonb_array_elements(coalesce(r.data->'files', '[]')) e where coalesce(e->'off', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb) loop
      if f->>'path' is not null then
        -- لا يُنسخ إلا ملف داخل مجلد المسلِّمة نفسها
        if f->>'path' not like t.from_org::text || '/%' then continue; end if;
        pt := p_org::text || '/' || np || '/' || nid || '/' || gen_random_uuid()::text || coalesce(substring(f->>'path' from '\.[A-Za-z0-9]{1,5}$'), '');
        insert into private.transfer_files (org_id, prop_id, path_from, path_to) values (p_org, np, f->>'path', pt);
        f := f || jsonb_build_object('path', pt); nf := nf + 1;
      end if;
      fs := fs || jsonb_build_array(private.xfer_pick(f, array['id','name','type','size','path','data','by','at']));
    end loop;
    select l.data into x from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = lm->>(r.data->>'ref');
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'docs', nid, np,
      private.xfer_pick(r.data, array['src','type','code','title','signed','printed','demo']) || jsonb_build_object('id', nid, 'ver', 1, 'ref', x->>'id', 'files', fs,
        'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId', 'created', jsonb_build_object('by', who, 'at', at),
        'snap', coalesce(r.data->'snap', '{}'::jsonb) || jsonb_build_object('no', coalesce(x->>'no', ''), 'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId'),
        'log', jsonb_build_array(jsonb_build_object('t', 'انتقل مع العقار', 'n', 'من ' || fo, 'by', who, 'at', at))));
  end loop;
  if not p ? 'demo' then
    update public.records set data = data - 'demo' where org_id = p_org and data ? 'demo' and (prop_id = np or (col = 'tenants' and id in (select e.value from jsonb_each_text(tm) e)));
  end if;
  if nf > 0 then update public.records set data = jsonb_set(data, '{got,files}', to_jsonb(nf)) where org_id = p_org and col = 'props' and id = np; end if;

  -- المسلِّمة: علامة الاستلام على العقار، وبعدها لا يُتراجع عن التسليم
  update public.records set data = jsonb_set(data, '{moved,acc}', jsonb_build_object('org', tn, 'at', at)) where org_id = t.from_org and col = 'props' and id = t.prop_id;
  update private.prop_transfers set status = 'accepted', to_org = p_org, to_prop = np, done_at = now(), done_by = auth.uid() where id = t.id;
  insert into public.audit_log (org_id, user_id, action, table_name, row_key)
  values (p_org, auth.uid(), 'transfer_in', 'records.props', np), (t.from_org, null, 'transfer_out', 'records.props', t.prop_id);
  return jsonb_build_object('prop', np, 'files', nf);
end $$;


-- ############################################################################
-- من الملف: 031_push_send.sql
-- ############################################################################

-- 031: إشعارات الأجهزة (بند 23): إيجار متأخر، عقد ينتهي، طلب صيانة جديد. تصل والموقع مغلق إلى من فعّلها من «حسابي».
-- يحتاج نشر دالة الخادم push (supabase/functions/push). بلا رسوم: pg_cron وpg_net من Supabase نفسه.
-- إضافة فقط، ويمكن إعادة تشغيله بلا ضرر. لإيقاف الإرسال وحده: select cron.unschedule('aqar-push');

-- قاعدة بلا هاتين الإضافتين (فحص محلي) يعمل فيها كل شيء إلا الإرسال نفسه
do $$ begin
  create extension if not exists pg_cron;
  create extension if not exists pg_net;
exception when others then raise notice 'pg_cron أو pg_net غير متاح: %', sqlerrm; end $$;

-- الجهاز مربوط بجلسته: من خرج أو أُخرج من جهاز لا تصله إشعارات عليه
alter table public.account_push add column if not exists session_id uuid;
alter table public.account_push alter column events set default array['late','end','mnt'];

-- المفاتيح تنشئها الدالة push أول مرة، ولا تُكتب في أي ملف
create table if not exists public.push_config (k text primary key, v text not null);
create table if not exists public.push_queue (
  id bigserial primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null, title text not null, body text, ref text not null,
  created_at timestamptz not null default now(), sent_at timestamptz,
  unique (user_id, ref));
create index if not exists push_queue_due on public.push_queue(id) where sent_at is null;
alter table public.push_config enable row level security;
alter table public.push_queue enable row level security;
revoke all on public.push_config, public.push_queue from public, anon, authenticated, service_role;
revoke all on sequence public.push_queue_id_seq from public, anon, authenticated, service_role;
insert into public.push_config values ('secret', encode(extensions.gen_random_bytes(32), 'hex')) on conflict do nothing;

create or replace function public.acc_push_subscribe(p_endpoint text, p_p256dh text, p_auth text, p_ua text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  if coalesce(p_endpoint, '') !~ '^https://' or length(p_endpoint) > 1000 or coalesce(p_p256dh, '') = '' or length(p_p256dh) > 200 or coalesce(p_auth, '') = '' or length(p_auth) > 100
    then raise exception 'اشتراك غير صالح'; end if;
  -- الجهاز لآخر من دخل منه: يحتفظ باختياراته إن كان صاحبه، وإلا يبدأ بكل الأنواع
  insert into public.account_push as a (endpoint, user_id, p256dh, auth, ua, session_id) values (p_endpoint, me, p_p256dh, p_auth, left(p_ua, 300), acc_hooks.sid())
  on conflict (endpoint) do update set p256dh = excluded.p256dh, auth = excluded.auth, ua = excluded.ua, session_id = excluded.session_id,
    events = case when a.user_id = me then a.events else excluded.events end, user_id = me;
end $$;

-- ===== المتأخر على العقد: نفس حساب الموقع (leaseDue وarrears في app.js) لغير الحجوزات =====
create or replace function private.push_num(p text) returns numeric language sql immutable set search_path = '' as $$
  select case when p ~ '^\s*-?\d*\.?\d+\s*$' then round(p::numeric, 3) else 0 end $$;
create or replace function private.push_day(p text) returns date language sql immutable set search_path = '' as $$
  select case when p ~ '^\d{4}-\d\d-\d\d' and pg_input_is_valid(left(p, 10), 'date') then left(p, 10)::date end $$;
create or replace function private.push_dec(p_org uuid) returns int language sql stable set search_path = '' as $$
  select case coalesce(nullif(o.print_cfg->'loc'->>'cur', ''), 'KWD') when 'KWD' then 3 when 'BHD' then 3 when 'OMR' then 3 when 'JOD' then 3 when 'LYD' then 3 when 'TND' then 3 when 'IQD' then 0 when 'LBP' then 0 when 'SYP' then 0 when 'YER' then 0 when 'SOS' then 0 when 'DJF' then 0 when 'KMF' then 0 else 2 end
  from public.organizations o where o.id = p_org $$;

-- دفعات الإيجار المستحقة حتى يوم: مقدماً في أول كل فترة، مع الضريبة إن وُجدت
create or replace function private.push_charges(l jsonb, p_upto date, p_moved date, p_dec int) returns table(day date, amount numeric)
language sql immutable set search_path = '' as $$
  select c.d, private.push_num(l->>'rent') + case when private.push_num(l->'tax'->>'r') > 0 and c.d >= coalesce(private.push_day(l->'tax'->>'from'), c.s)
      then round(private.push_num(l->>'rent') * private.push_num(l->'tax'->>'r') / 100 + 0.000000001, p_dec) else 0 end
  from (select a.s, (a.s + make_interval(months => k * a.n))::date d
    from (select private.push_day(l->>'start') s, case l->>'per' when 'q' then 3 when 'h' then 6 when 'y' then 12 else 1 end n) a,
      lateral generate_series(0, least(599, ((extract(year from p_upto) - extract(year from a.s)) * 12 + extract(month from p_upto) - extract(month from a.s))::int / a.n)) k) c
  where c.d <= least(p_upto, coalesce(private.push_day(l->>'end'), p_upto)) and (p_moved is null or c.d < p_moved)
    and c.d >= coalesce(private.push_day(l->>'mgFrom'), c.d)
$$;

create or replace function private.push_paid(p_org uuid, p_lease text) returns numeric language sql stable set search_path = '' as $$
  select coalesce(sum(case when t.data->>'kind' = 'in' then 1 else -1 end * private.push_num(t.data->>'amount')), 0)
  from public.records t where t.org_id = p_org and t.col = 'txns' and t.data->>'leaseId' = p_lease and coalesce(t.data->>'void', '') in ('', 'false')
    and case when t.data->>'kind' = 'in' then t.data->>'cat' in ('إيجار','عربون حجز','باقي الحجز','مستحقات إضافية') else t.data->>'cat' = 'رد عربون' end
$$;

-- رصيد العقد القديم عند استبداله بعقد جديد (0.49.0): المدفوع مقدماً عليه يُحسب للجديد
create or replace function private.push_credit(p_org uuid, p_old text, p_moved date, p_dec int, p_deep int default 0) returns numeric
language plpgsql stable set search_path = '' as $$
declare o jsonb; b numeric;
begin
  select data into o from public.records where org_id = p_org and col = 'leases' and id = p_old;
  if o is null or p_deep > 20 then return 0; end if;
  b := coalesce((select sum(amount) from private.push_charges(o, private.push_day(o->'moved'->>'date') - 1, p_moved, p_dec)), 0)
    + private.push_extras(p_org, p_old, o, date '9999-01-01', p_moved, p_dec, p_deep) - private.push_paid(p_org, p_old);
  return greatest(0, -b);
end $$;
-- المستحقات الإضافية، وما نُقل من إدارة سابقة أو عقد سابق
create or replace function private.push_extras(p_org uuid, p_id text, l jsonb, p_upto date, p_moved date, p_dec int, p_deep int default 0) returns numeric
language plpgsql stable set search_path = '' as $$
declare s numeric := 0; o jsonb; today date := (now() at time zone 'Asia/Kuwait')::date;
begin
  if jsonb_typeof(l->'extras') = 'array' then
    select coalesce(sum(private.push_num(x->>'amount')), 0) into s from jsonb_array_elements(l->'extras') x
    where coalesce(x->>'void', '') in ('', 'false') and private.push_day(x->>'date') <= p_upto; end if;
  if coalesce(private.push_day(l->>'mgFrom'), private.push_day(l->>'start')) <= p_upto then
    s := s + greatest(0, private.push_num(l->>'prevDue')) - greatest(0, private.push_num(l->>'prevPaid')); end if;
  if coalesce(l->>'from', '') <> '' then
    select data into o from public.records where org_id = p_org and col = 'leases' and id = l->>'from';
    if o is not null and coalesce(o->>'void', '') in ('', 'false') and coalesce(o->'moved'->>'sw', '') not in ('', 'false') and o->'moved'->>'to' = p_id
       and private.push_day(o->'moved'->>'date') <= least(p_upto, today) then
      s := s - private.push_credit(p_org, l->>'from', p_moved, p_dec, p_deep + 1); end if;
  end if;
  return s;
end $$;

-- العقود التي عليها متأخر، وآخر يوم استحقاق لكل منها. p_from وp_to يحصران آخر استحقاق (للسرعة)
create or replace function private.push_late(p_org uuid, p_from date default null, p_to date default null)
returns table(lease text, prop text, unit text, due date, amount numeric)
language plpgsql stable set search_path = '' as $$
declare today date := (now() at time zone 'Asia/Kuwait')::date; dec int := private.push_dec(p_org);
begin
  return query
  with pp as (select r.id, private.push_day(r.data->'moved'->>'date') mv from public.records r where r.org_id = p_org and r.col = 'props' and coalesce(r.data->>'void', '') in ('', 'false')),
  ls as (select r.id, r.data d, u.id uid, pp.id pid, pp.mv from public.records r
      join public.records u on u.org_id = p_org and u.col = 'units' and u.id = r.data->>'unitId'
      join pp on pp.id = u.data->>'propId' and (pp.mv is null or pp.mv > today)
    where r.org_id = p_org and r.col = 'leases' and coalesce(r.data->>'void', '') in ('', 'false') and jsonb_typeof(r.data->'bk') is distinct from 'object'),
  ch as (select ls.*, c.last, c.total from ls cross join lateral (select max(x.day) last, coalesce(sum(x.amount), 0) total from private.push_charges(ls.d, today, ls.mv, dec) x) c
    where (p_from is null or c.last >= p_from) and (p_to is null or c.last <= p_to)),
  pd as (select t.data->>'leaseId' lid, sum(case when t.data->>'kind' = 'in' then 1 else -1 end * private.push_num(t.data->>'amount')) s
    from public.records t where t.org_id = p_org and t.col = 'txns' and coalesce(t.data->>'leaseId', '') <> '' and coalesce(t.data->>'void', '') in ('', 'false')
      and case when t.data->>'kind' = 'in' then t.data->>'cat' in ('إيجار','عربون حجز','باقي الحجز','مستحقات إضافية') else t.data->>'cat' = 'رد عربون' end group by 1),
  al as (select ch.id, ch.pid, ch.uid, ch.last, ch.total + private.push_extras(p_org, ch.id, ch.d, today, ch.mv, dec)
      + case when coalesce(ch.d->'moved'->>'sw', '') not in ('', 'false') and private.push_day(ch.d->'moved'->>'date') <= today
          and exists (select 1 from public.records n where n.org_id = p_org and n.col = 'leases' and n.id = ch.d->'moved'->>'to' and coalesce(n.data->>'void', '') in ('', 'false'))
        then private.push_credit(p_org, ch.id, ch.mv, dec) else 0 end - coalesce(pd.s, 0) amt
    from ch left join pd on pd.lid = ch.id)
  select al.id, al.pid, al.uid, al.last, round(al.amt, 3) from al where al.amt > 0.5 / 10 ^ dec;
end $$;

-- ===== من يصله ماذا =====
-- أعضاء المنشأة الذين فعّلوا هذا النوع على جهاز ما زال داخلاً. الحارس: المتأخر في عقاراته فقط. فني الصيانة: الصيانة فقط
create or replace function private.push_to(p_org uuid, p_kind text) returns table(user_id uuid, props text[], org_name text)
language sql stable set search_path = '' as $$
  select m.user_id, case when m.role = 'guard' then m.prop_ids::text[] end,
    case when (select count(*) from public.memberships x where x.user_id = m.user_id and x.active) > 1 then o.name end
  from public.memberships m join public.organizations o on o.id = m.org_id and o.status <> 'suspended'
  where m.org_id = p_org and m.active
    and (m.role in ('manager','accountant','viewer') or (m.role = 'guard' and p_kind = 'late') or (m.role = 'maint' and p_kind = 'mnt'))
    and exists (select 1 from public.account_push a join auth.sessions s on s.id = a.session_id where a.user_id = m.user_id and p_kind = any(a.events))
$$;
create or replace function private.push_unit(p_org uuid, p_unit text, p_prop text) returns text language sql stable set search_path = '' as $$
  select left(concat_ws(' ', (select r.data->>'name' from public.records r where r.org_id = p_org and r.col = 'props' and r.id = p_prop),
    (select 'وحدة ' || (r.data->>'no') from public.records r where r.org_id = p_org and r.col = 'units' and r.id = p_unit)), 80) $$;
-- العدد بصيغته: الواحد والاثنان بلا رقم
create or replace function private.push_cnt(n int, one text, two text, few text, many text) returns text language sql immutable set search_path = '' as $$
  select case when n = 1 then one when n = 2 then two when n % 100 between 3 and 10 then n || ' ' || few else n || ' ' || many end $$;

-- مرة كل يوم: المتأخر بعد 3 أيام من الاستحقاق، والعقد قبل نهايته بشهر ثم بأسبوع. كل عقد يُذكر مرة واحدة لكل موعد
-- النص بلا مبلغ ولا اسم مستأجر، لأنه يظهر على شاشة الجهاز المقفلة
create or replace function private.push_daily() returns void language plpgsql security definer set search_path = '' as $$
declare g record; today date := (now() at time zone 'Asia/Kuwait')::date;
begin
  for g in select distinct m.org_id org from public.memberships m join public.account_push a on a.user_id = m.user_id where m.active loop
    begin
      with x as materialized (select l.lease || ':' || l.due k, l.prop, private.push_unit(g.org, l.unit, l.prop) t from private.push_late(g.org, today - 9, today - 3) l where l.due is not null),
      y as (select u.user_id, u.org_name, x.k, x.t from private.push_to(g.org, 'late') u join x on u.props is null or x.prop = any(u.props)
        where not exists (select 1 from public.push_queue q where q.user_id = u.user_id and q.ref = 'late:' || x.k)),
      z as (select y.user_id, y.org_name, count(*)::int n, (array_agg(y.t order by y.t))[1:3] ts, min(y.k) k from y group by 1, 2),
      -- صفوف «مرسلة» لكل عقد حتى لا يتكرر، وصف واحد يُرسل
      i as (insert into public.push_queue(user_id, kind, title, ref, sent_at) select y.user_id, 'late', '', 'late:' || y.k, now() from y on conflict do nothing)
      insert into public.push_queue(user_id, kind, title, body, ref)
      select z.user_id, 'late', 'إيجار متأخر: ' || private.push_cnt(z.n, 'عقد واحد', 'عقدان', 'عقود', 'عقداً') || coalesce(' · ' || z.org_name, ''),
        array_to_string(z.ts, '، ') || case when z.n > 3 then ' و' || (z.n - 3) || ' غيرها' else '' end, 'day:late:' || g.org || ':' || today from z on conflict do nothing;

      with x as materialized (select r.id || ':' || (r.data->>'end') || case when e.d - today <= 7 then ':7' else ':30' end k, private.push_unit(g.org, r.data->>'unitId', u.data->>'propId') t
        from public.records r cross join lateral (select private.push_day(r.data->>'end') d) e
        join public.records u on u.org_id = g.org and u.col = 'units' and u.id = r.data->>'unitId'
        join public.records p on p.org_id = g.org and p.col = 'props' and p.id = u.data->>'propId' and coalesce(p.data->>'void', '') in ('', 'false') and coalesce(private.push_day(p.data->'moved'->>'date'), today + 1) > today
        where r.org_id = g.org and r.col = 'leases' and coalesce(r.data->>'void', '') in ('', 'false') and jsonb_typeof(r.data->'bk') is distinct from 'object'
          and coalesce(r.data->'moved'->>'sw', '') in ('', 'false') and (e.d between today and today + 7 or e.d between today + 24 and today + 30)),
      y as (select u.user_id, u.org_name, x.k, x.t from private.push_to(g.org, 'end') u cross join x
        where not exists (select 1 from public.push_queue q where q.user_id = u.user_id and q.ref = 'end:' || x.k)),
      z as (select y.user_id, y.org_name, count(*)::int n, (array_agg(y.t order by y.t))[1:3] ts from y group by 1, 2),
      i as (insert into public.push_queue(user_id, kind, title, ref, sent_at) select y.user_id, 'end', '', 'end:' || y.k, now() from y on conflict do nothing)
      insert into public.push_queue(user_id, kind, title, body, ref)
      select z.user_id, 'end', 'ينتهي قريباً: ' || private.push_cnt(z.n, 'عقد واحد', 'عقدان', 'عقود', 'عقداً') || coalesce(' · ' || z.org_name, ''),
        array_to_string(z.ts, '، ') || case when z.n > 3 then ' و' || (z.n - 3) || ' غيرها' else '' end, 'day:end:' || g.org || ':' || today from z on conflict do nothing;
    exception when others then raise warning 'push_daily %: %', g.org, sqlerrm; end;
  end loop;
end $$;

-- طلب صيانة جديد: فوراً لغير من سجّله. وأي خطأ هنا لا يوقف الحفظ
create or replace function private.push_maint() returns trigger language plpgsql security definer set search_path = '' as $$
declare g record;
begin
  if not exists (select 1 from n where n.col = 'maint') then return null; end if;
  begin
    for g in select n.org_id org, count(*)::int c, min(n.id) id, left(min(n.data->>'title'), 80) title, min(n.data->>'unitId') uid, min(n.prop_id) pid
      from n where n.col = 'maint' and coalesce(n.data->>'status', '') <> 'done' and coalesce(n.data->>'void', '') in ('', 'false') group by 1 loop
      insert into public.push_queue(user_id, kind, title, body, ref)
      select u.user_id, 'mnt', case when g.c = 1 then 'طلب صيانة جديد' else 'صيانة: ' || private.push_cnt(g.c, '', 'طلبان جديدان', 'طلبات جديدة', 'طلباً جديداً') end || coalesce(' · ' || u.org_name, ''),
        case when g.c = 1 then concat_ws(' · ', nullif(g.title, ''), nullif(private.push_unit(g.org, g.uid, g.pid), '')) else '' end, 'mnt:' || g.org || ':' || g.id
      from private.push_to(g.org, 'mnt') u where u.user_id is distinct from auth.uid() on conflict do nothing;
    end loop;
  exception when others then raise warning 'push_maint: %', sqlerrm; end;
  return null;
end $$;
drop trigger if exists push_maint_t on public.records;
create trigger push_maint_t after insert on public.records referencing new table as n for each statement execute function private.push_maint();

-- ===== الإرسال =====
-- وقت الهدوء بتوقيت الكويت: ما يصل خلاله ينتظر نهايته
create or replace function private.push_quiet(p_user uuid) returns boolean language sql stable set search_path = '' as $$
  select coalesce((select case when q.quiet_from < q.quiet_to then t.m >= q.quiet_from and t.m < q.quiet_to else t.m >= q.quiet_from or t.m < q.quiet_to end
    from public.account_profile q, (select (extract(hour from now() at time zone 'Asia/Kuwait') * 60 + extract(minute from now() at time zone 'Asia/Kuwait'))::int m) t
    where q.user_id = p_user and q.quiet_from is not null and q.quiet_to is not null), false) $$;

-- كل 5 دقائق: اليومي بعد التاسعة صباحاً، ثم إيقاظ دالة الإرسال إن وُجد ما يُرسل
create or replace function private.push_run() returns void language plpgsql security definer set search_path = '' as $$
declare t timestamp := now() at time zone 'Asia/Kuwait'; url text; sec text;
begin
  if not exists (select 1 from public.account_push) then return; end if;
  if extract(hour from t) >= 9 and extract(hour from t) < 21 and coalesce((select c.v from public.push_config c where c.k = 'daily'), '') <> t::date::text then
    insert into public.push_config values ('daily', t::date::text) on conflict (k) do update set v = excluded.v;
    perform private.push_daily();
    delete from public.push_queue where created_at < now() - interval '90 days';
  end if;
  update public.push_queue set sent_at = now() where sent_at is null and created_at < now() - interval '24 hours';
  if not exists (select 1 from public.push_queue q where q.sent_at is null and not private.push_quiet(q.user_id)) then return; end if;
  select c.v into url from public.push_config c where c.k = 'url'; select c.v into sec from public.push_config c where c.k = 'secret';
  if url is null then return; end if;
  execute 'select net.http_post(url := $1, headers := $2, body := $3)' using url, jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', sec), '{"action":"send"}'::jsonb;
end $$;

-- هل الإرسال مجهّز في هذه القاعدة؟ وبدونه لا يظهر قسم «إشعارات الجهاز» في «حسابي»
create or replace function public.acc_push_ready() returns boolean language sql stable security definer set search_path = '' as $$
  select count(*) = 2 from pg_extension where extname in ('pg_cron', 'pg_net') $$;
revoke all on function public.acc_push_ready() from public, anon;
grant execute on function public.acc_push_ready() to authenticated;
-- ما يلي للدالة push وحدها (مفتاح الخدمة)
create or replace function public.push_keys(p_url text default null, p_public text default null, p_private text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if p_public is not null and p_private is not null then
    insert into public.push_config values ('vapid', jsonb_build_object('pub', p_public, 'prv', p_private)::text) on conflict (k) do nothing; end if;
  if p_url ~ '^https://' then insert into public.push_config values ('url', p_url) on conflict (k) do update set v = excluded.v where push_config.v <> excluded.v; end if;
  return (select c.v::jsonb from public.push_config c where c.k = 'vapid');
end $$;
create or replace function public.push_take(p_secret text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  if not exists (select 1 from public.push_config c where c.k = 'secret' and c.v = p_secret) then raise exception 'denied' using errcode = '42501'; end if;
  with d as (select q.id from public.push_queue q where q.sent_at is null and not private.push_quiet(q.user_id) order by q.id limit 200 for update skip locked),
  u as (update public.push_queue q set sent_at = now() from d where q.id = d.id returning q.*)
  select jsonb_agg(jsonb_build_object('endpoint', a.endpoint, 'p256dh', a.p256dh, 'auth', a.auth, 'title', u.title, 'body', u.body, 'tag', u.kind)) into r
  from u join public.account_push a on a.user_id = u.user_id and u.kind = any(a.events) join auth.sessions s on s.id = a.session_id;
  return coalesce(r, '[]'::jsonb);
end $$;
create or replace function public.push_dead(p_endpoints text[]) returns void language sql security definer set search_path = '' as $$
  delete from public.account_push where endpoint = any(p_endpoints) $$;

do $$ declare f regprocedure; begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace s on s.oid = p.pronamespace
    where (s.nspname = 'private' and p.proname like 'push\_%') or (s.nspname = 'public' and p.proname in ('push_keys','push_take','push_dead')) loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    if f::text ~ '^(public\.)?push_(keys|take|dead)\(' then execute format('grant execute on function %s to service_role', f); end if;
  end loop;
end $$;

do $$ begin
  perform 1 from pg_extension where extname = 'pg_cron';
  if found then execute $c$select cron.schedule('aqar-push', '*/5 * * * *', 'select private.push_run()')$c$; end if;
end $$;
notify pgrst, 'reload schema';


-- ############################################################################
-- من الملف: 032_password_key.sql
-- ############################################################################

-- 032: مفتاح كلمات السر. دالة accounts تحوّل به كلمة السر قبل حفظها في خدمة الدخول،
-- فمن يعرف البريد الحقيقي لمستخدم لا يستطيع تجربة كلمات السر على خدمة الدخول مباشرة ويتجاوز قفل المحاولات.
-- المستخدم يدخل بكلمة سره نفسها، ويتحوّل حسابه وحده في أول دخول بعد هذا الملف (وتخرج أجهزته الأخرى مرة واحدة).
-- انشر دالة accounts (0.51.2) قبله. ويمكن إعادة تشغيله بلا ضرر: المفتاح الموجود لا يتغير.
-- تحذير: لا تغيّر pw_key ولا تحذفه، فبدونه لا يدخل أحد. النسخة الاحتياطية للقاعدة تشمله.
insert into public.app_config(k, v) values ('pw_key', to_jsonb(encode(extensions.gen_random_bytes(32), 'hex'))) on conflict (k) do nothing;

-- لا يُحذف المفتاح ولا يتغير بالخطأ
create or replace function private.pw_key_guard() returns trigger language plpgsql set search_path = '' as $$
begin
  if old.k = 'pw_key' and (tg_op = 'DELETE' or new.k is distinct from old.k or new.v is distinct from old.v) then
    raise exception 'pw_key لا يُغيَّر ولا يُحذف: بدونه لا يدخل أحد';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
drop trigger if exists pw_key_guard on public.app_config;
create trigger pw_key_guard before update or delete on public.app_config for each row execute function private.pw_key_guard();


-- ############################################################################
-- من الملف: 033_login_alerts.sql
-- ############################################################################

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


-- ############################################################################
-- من الملف: 034_login_fails.sql
-- ############################################################################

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


-- ############################################################################
-- من الملف: 035_login_phone.sql
-- ############################################################################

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


-- ############################################################################
-- من الملف: 036_app_sub.sql
-- ############################################################################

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


-- ############################################################################
-- من الملف: 037_login_alert_count.sql
-- ############################################################################

-- 037: إشعار الدخول الخاطئ: إشعار واحد لكل رقم يتجدد عدده (المحاولة 2، 3، 4)، والرقم المختلف إشعار مستقل لا يحل محل غيره. يُشغَّل بعد 035.
-- يغيّر نص إشعار «كل محاولة» ووسم الإشعار (tag) فقط. لا يغيّر الدخول ولا القفل ولا حدوده ولا السجل ولا الجرس، ولا تُنشر أي دالة.
-- يمكن إعادة تشغيله بلا ضرر. ولا يُعاد تشغيل 031 أو 033 بعده.

-- كما في 033، ومعه العدّاد، وبصمة الرقم في ref ليعرف push_take إشعارات الرقم نفسه
create or replace function private.push_login_fail() returns trigger language plpgsql security definer set search_path = '' as $$
declare m text := private.push_sec_mode(); prod boolean; fid int; fip int; win int; since timestamptz; n1 int; n2 int; n3 int := 0; n4 int;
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
      if c < 30 then
        -- العدّاد: محاولات هذا الرقم من كل الأجهزة خلال 24 ساعة، ويبدأ من جديد بعد دخول ناجح
        select count(*) into n4 from public.login_attempts a where a.ident = new.ident and not a.ok and a.at > now() - interval '24 hours'
          and a.id > coalesce((select max(g.id) from public.login_attempts g where g.ident = new.ident and g.ok), 0);
        k := 'sec:try:' || md5(new.ident); t := 'دخول خاطئ: المحاولة ' || greatest(n4, 1);
        b := who || case when c = 29 then ' · المحاولات كثيرة، فيتوقف إشعار كل محاولة ساعة ويبقى إشعار القفل' else '' end; end if;
    end if;
    if k is null then return null; end if;
    insert into public.push_queue(user_id, kind, title, body, ref) select u.user_id, 'sec', t, b, k || ':' || new.id from private.push_sec_to() u on conflict do nothing;
  exception when others then raise warning 'push_login_fail: %', sqlerrm; return null; end;
  -- إن تعذّر الإيقاظ يرسله المجدول خلال 5 دقائق
  begin perform private.push_wake(); exception when others then raise warning 'push_wake: %', sqlerrm; end;
  return null;
end $$;

-- كما في 033، والوسم لكل رقم وحده، فإشعار القفل يحل محل محاولات الرقم نفسه. وما تجمّع لرقم واحد (بعد وقت الهدوء مثلاً) يُرسل آخره فقط
create or replace function public.push_take(p_secret text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  if not exists (select 1 from public.push_config c where c.k = 'secret' and c.v = p_secret) then raise exception 'denied' using errcode = '42501'; end if;
  with d as (select q.id from public.push_queue q where q.sent_at is null and not private.push_quiet(q.user_id) order by q.id limit 200 for update skip locked),
  u as (update public.push_queue q set sent_at = now() from d where q.id = d.id returning q.*),
  w as (select u.*, case when u.kind = 'sec' then coalesce('sec:' || substring(u.ref from '^sec:(?:try|lock):([0-9a-f]{32}):'), substring(u.ref from '^sec:[a-z]+'), 'sec') else u.kind end tag from u),
  t as (select w.* from w where w.kind <> 'sec' or not exists (select 1 from w x where x.user_id = w.user_id and x.tag = w.tag and x.id > w.id))
  select jsonb_agg(jsonb_build_object('endpoint', a.endpoint, 'p256dh', a.p256dh, 'auth', a.auth, 'title', u.title, 'body', u.body, 'tag', u.tag)) into r
  from t u join public.account_push a on a.user_id = u.user_id and (u.kind = 'sec' or u.kind = any(a.events)) join auth.sessions s on s.id = a.session_id;
  return coalesce(r, '[]'::jsonb);
end $$;


-- ############################################################################
-- من الملف: 038_rent_adjust.sql
-- ############################################################################

-- 0.59.0 (26-12-2026): الخصم والمبلغ الإضافي على العقد. لا يغيّر أي بيانات ويمكن تشغيله أكثر من مرة. بعد 030.
-- 1) استلام العقار المنقول يحمل أسطر الخصم والإضافي السارية. 2) «رفع الخصم» على السند يُقفل مع بقية السند بعد يومه.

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
    foreach k in array array['amount','date','no','kind','cat','propId','unitId','leaseId','tenantId','payee','ck','by','byId','at','void','lift'] loop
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

create or replace function public.transfer_accept(p_org uuid, p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; m jsonb; d text; np text := gen_random_uuid()::text; nm text := btrim(coalesce(p_name, ''));
  fo text; tn text; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  um jsonb := '{}'; tm jsonb := '{}'; lm jsonb := '{}'; r public.records; x jsonb; nid text; tid text; v numeric; n int; yr text; fs jsonb; f jsonb; nf int := 0; pt text; pf text;
begin
  t := private.xfer_open(p_org, p_code);
  select a.data into p from public.records a where a.org_id = t.from_org and a.col = 'props' and a.id = t.prop_id;
  m := p->'moved'; d := m->>'date';
  if nm = '' then nm := p->>'name'; end if;
  -- التطبيق يحذف البيانات التجريبية من المنشأة غير التجريبية، فلا تُستلم فيها
  if p ? 'demo' and not (select g.demo from public.organizations g where g.id = p_org) then raise exception 'xfer: demo'; end if;
  if exists (select 1 from public.records a where a.org_id = p_org and a.col = 'props' and btrim(a.data->>'name') = nm
      and coalesce(a.data->'void', 'null'::jsonb) = 'null'::jsonb and not a.data ? 'moved') then raise exception 'xfer: name exists'; end if;
  select g.name into fo from public.organizations g where g.id = t.from_org;
  select g.name into tn from public.organizations g where g.id = p_org;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  who := coalesce(who, '');

  -- العقار، ومعه تاريخ إدارته: من سلّمه ومتى
  insert into public.records (org_id, col, id, data) values (p_org, 'props', np,
    (p - array['id','moved','movedLog','note','notes','created','void','got']) || jsonb_build_object('id', np, 'name', nm,
      'got', jsonb_build_object('from', fo, 'date', d, 'by', who, 'at', at),
      'hist', coalesce(p->'hist', '[]'::jsonb) || jsonb_build_array(jsonb_build_object('org', fo, 'from', p->'got'->>'date', 'to', d))));

  -- الوحدات: كلها إلا المؤرشف وما أُلغي من التقسيم بلا عقد قائم
  for r in select u.* from public.records u where u.org_id = t.from_org and u.col = 'units' and u.data->>'propId' = t.prop_id
      and coalesce(u.data->'void', 'null'::jsonb) = 'null'::jsonb
      and (coalesce(u.data->>'retired', '') in ('', 'false', '0') or exists (select 1 from private.xfer_leases(t.from_org, t.prop_id, d) l where l.data->>'unitId' = u.id)) loop
    um := um || jsonb_build_object(r.id, gen_random_uuid()::text);
  end loop;
  insert into public.records (org_id, col, id, data)
  select p_org, 'units', um->>u.id,
    (u.data - array['id','propId','parentId','link','note','notes','created','dispute','disputes']) || jsonb_build_object('id', um->>u.id, 'propId', np)
      || case when um ? coalesce(u.data->>'parentId', '') then jsonb_build_object('parentId', um->>(u.data->>'parentId')) else '{}' end
      || case when um ? coalesce(u.data->>'link', '') then jsonb_build_object('link', um->>(u.data->>'link')) else '{}' end
      || case when jsonb_typeof(u.data->'dispute') = 'object' then jsonb_build_object('dispute', private.xfer_pick(u.data->'dispute', array['stage','since','caseNo','court','hearing'])) else '{}' end
  from public.records u where u.org_id = t.from_org and u.col = 'units' and um ? u.id;

  -- المستأجرون: من عنده الرقم المدني نفسه يُربط بسجله الموجود ولا تتغير بياناته
  for r in select a.* from public.records a where a.org_id = t.from_org and a.col = 'tenants'
      and a.id in (select l.data->>'tenantId' from private.xfer_leases(t.from_org, t.prop_id, d) l) loop
    tid := null;
    if private.xfer_civil(r.data) is not null then
      select b.id into tid from public.records b where b.org_id = p_org and b.col = 'tenants' and private.xfer_civil(b.data) = private.xfer_civil(r.data)
        and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb order by b.updated_at limit 1;
    end if;
    if tid is null then
      tid := gen_random_uuid()::text;
      insert into public.records (org_id, col, id, data) values (p_org, 'tenants', tid,
        private.xfer_pick(r.data, array['name','civil','phone','nat','kind','work','email','guest','demo']) || jsonb_build_object('id', tid));
    end if;
    tm := tm || jsonb_build_object(r.id, tid);
  end loop;

  -- العقود والحجوزات بأرصدتها يوم التسليم. رقم العقد يبقى كما في الورق، والحجز يأخذ رقماً جديداً لأن أرقامه لا تتكرر
  for r in select l.* from private.xfer_leases(t.from_org, t.prop_id, d) l order by l.data->>'start', l.id loop
    nid := gen_random_uuid()::text; lm := lm || jsonb_build_object(r.id, nid); v := round((t.bal->>r.id)::numeric, 3);
    x := private.xfer_pick(r.data, array['no','start','end','per','rent','deposit','purpose','notes','costs','demo'])
      || jsonb_build_object('id', nid, 'unitId', um->>(r.data->>'unitId'), 'tenantId', coalesce(tm->>(r.data->>'tenantId'), ''), 'created', jsonb_build_object('by', who, 'byId', auth.uid(), 'at', at));
    -- ضريبة الإيجار: نسبتها وتاريخ بدايتها كما في العقد (0.50.0)
    if private.xfer_num(r.data->'tax'->>'r') between 0.01 and 100 then
      x := x || jsonb_build_object('tax', jsonb_build_object('r', private.xfer_num(r.data->'tax'->>'r'), 'from', coalesce(r.data->'tax'->>'from', r.data->>'start')));
    end if;
    -- أسطر الخصم والمبلغ الإضافي السارية (0.59.0)، بلا أسماء موظفي الجهة المسلِّمة
    if jsonb_typeof(r.data->'adj') = 'array' then
      x := x || jsonb_build_object('adj', coalesce((select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to'])) from jsonb_array_elements(r.data->'adj') e where not e ? 'void'), '[]'::jsonb));
    end if;
    if jsonb_typeof(r.data->'bk') = 'object' then x := x || jsonb_build_object('bk', private.xfer_pick(r.data->'bk', array['per','inT','outT'])); end if;
    -- الحجز المستلَم يأخذ حرف الجهة المستلمة ورقمها التالي
    if jsonb_typeof(r.data->'bk') = 'object' and r.data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]+/[0-9]{4}$' then
      yr := right(r.data->>'no', 4);
      perform pg_advisory_xact_lock(hashtextextended(p_org::text || '/bk/' || yr, 0));
      select coalesce(nullif(g.print_cfg->'no'->>'book', ''), 'ح') into pf from public.organizations g where g.id = p_org;
      if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then pf := 'ح'; end if;
      select coalesce(max(substring(b.data->>'no' from ' ([0-9]{1,8})/')::int), 0) + 1 into n from public.records b
        where b.org_id = p_org and b.col = 'leases' and b.data->>'no' ~ ('^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/' || yr || '$');
      x := x || jsonb_build_object('no', pf || ' ' || n || '/' || yr);
    end if;
    if r.data->>'start' < d then x := x || jsonb_build_object('mgFrom', d); end if;
    if v > 0 and m->>'arr' = 'new' then x := x || jsonb_build_object('prevDue', v); end if;
    if v < 0 then x := x || jsonb_build_object('prevPaid', -v); end if;
    if coalesce(r.data->>'depAt', 'us') <> 'us' then x := x || jsonb_build_object('depAt', r.data->>'depAt');
    elsif m->>'dep' is distinct from 'new' and private.xfer_num(r.data->>'deposit') > 0 then x := x || '{"depAt":"prev"}'; end if;
    -- مستحقات إضافية مؤرخة بعد يوم التسليم (ما قبله داخل الرصيد)
    select jsonb_agg(private.xfer_pick(e, array['id','date','amount','desc','src'])) into fs from jsonb_array_elements(case when jsonb_typeof(r.data->'extras') = 'array' then r.data->'extras' else '[]' end) e
      where e->>'date' > d and coalesce(e->'void', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb);
    if fs is not null then x := x || jsonb_build_object('extras', fs); end if;
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'leases', nid, np, x);
  end loop;

  insert into public.records (org_id, col, id, data)
  select p_org, 'maint', a.id, private.xfer_pick(a.data, array['title','cat','status','block','date','demo']) || jsonb_build_object('id', a.id, 'propId', np, 'unitId', coalesce(um->>(a.data->>'unitId'), ''))
  from (select gen_random_uuid()::text as id, b.data from public.records b
    where b.org_id = t.from_org and b.col = 'maint' and b.data->>'propId' = t.prop_id
      and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(b.data->>'status', '') <> 'done') a;

  -- النسخ الموقّعة: السجل الآن، وملفاته ينسخها التطبيق إلى مجلد المستلمة بعد القبول
  for r in select * from private.xfer_docs(t.from_org, t.prop_id, d) loop
    nid := 'l-' || (lm->>(r.data->>'ref')); fs := '[]';
    for f in select e from jsonb_array_elements(coalesce(r.data->'files', '[]')) e where coalesce(e->'off', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb) loop
      if f->>'path' is not null then
        -- لا يُنسخ إلا ملف داخل مجلد المسلِّمة نفسها
        if f->>'path' not like t.from_org::text || '/%' then continue; end if;
        pt := p_org::text || '/' || np || '/' || nid || '/' || gen_random_uuid()::text || coalesce(substring(f->>'path' from '\.[A-Za-z0-9]{1,5}$'), '');
        insert into private.transfer_files (org_id, prop_id, path_from, path_to) values (p_org, np, f->>'path', pt);
        f := f || jsonb_build_object('path', pt); nf := nf + 1;
      end if;
      fs := fs || jsonb_build_array(private.xfer_pick(f, array['id','name','type','size','path','data','by','at']));
    end loop;
    select l.data into x from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = lm->>(r.data->>'ref');
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'docs', nid, np,
      private.xfer_pick(r.data, array['src','type','code','title','signed','printed','demo']) || jsonb_build_object('id', nid, 'ver', 1, 'ref', x->>'id', 'files', fs,
        'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId', 'created', jsonb_build_object('by', who, 'at', at),
        'snap', coalesce(r.data->'snap', '{}'::jsonb) || jsonb_build_object('no', coalesce(x->>'no', ''), 'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId'),
        'log', jsonb_build_array(jsonb_build_object('t', 'انتقل مع العقار', 'n', 'من ' || fo, 'by', who, 'at', at))));
  end loop;
  if not p ? 'demo' then
    update public.records set data = data - 'demo' where org_id = p_org and data ? 'demo' and (prop_id = np or (col = 'tenants' and id in (select e.value from jsonb_each_text(tm) e)));
  end if;
  if nf > 0 then update public.records set data = jsonb_set(data, '{got,files}', to_jsonb(nf)) where org_id = p_org and col = 'props' and id = np; end if;

  -- المسلِّمة: علامة الاستلام على العقار، وبعدها لا يُتراجع عن التسليم
  update public.records set data = jsonb_set(data, '{moved,acc}', jsonb_build_object('org', tn, 'at', at)) where org_id = t.from_org and col = 'props' and id = t.prop_id;
  update private.prop_transfers set status = 'accepted', to_org = p_org, to_prop = np, done_at = now(), done_by = auth.uid() where id = t.id;
  insert into public.audit_log (org_id, user_id, action, table_name, row_key)
  values (p_org, auth.uid(), 'transfer_in', 'records.props', np), (t.from_org, null, 'transfer_out', 'records.props', t.prop_id);
  return jsonb_build_object('prop', np, 'files', nf);
end $$;


-- ############################################################################
-- من الملف: 039_record_schema.sql
-- ############################################################################

-- 0.60.0 (27-12-2026): مخطط السجلات بوضع «التسجيل فقط». بعد 038، ويمكن تشغيله أكثر من مرة.
-- ما يفعله: يعرّف لكل نوع سجل خاناته المسموحة ونوعها وقيمها وحدودها وروابطها، ويفحص كل سجل عند حفظه،
--           ويكتب المخالفة في جدول record_issues الذي يراه مدير المنشأة وحده.
-- ما لا يفعله: لا يرفض أي حفظ، ولا يعدّل أي سجل ولا يحذفه. أي خطأ داخل الفحص نفسه يُتجاهل ويكمل الحفظ.
-- التراجع الكامل (إيقاف الفحص دون مسّ البيانات):
--   drop trigger if exists rec_check_ins on public.records; drop trigger if exists rec_check_upd on public.records; drop trigger if exists rec_check_del on public.records;

-- ===== 1) المخطط: سطر لكل خانة. خانة جديدة في التطبيق = سطر جديد هنا =====
create table if not exists private.rec_fields (
  col   text not null,                  -- نوع السجل
  path  text not null,                  -- الخانة، وداخل كائن أو قائمة: «الخانة.الداخلية»
  title text not null,                  -- اسمها بالعربية في سجل المخالفات
  kind  text not null check (kind in ('text','id','num','flag','date','stamp','obj','arr')),
  req   boolean not null default false, -- مطلوبة
  vals  text[],                         -- القيم المسموحة
  lo    numeric,                        -- أقل رقم
  hi    numeric,                        -- أكبر رقم
  len   int,                            -- أقصى طول للنص
  link  text,                           -- النوع الذي تشير إليه
  primary key (col, path)
);
alter table private.rec_fields enable row level security;
revoke all on private.rec_fields from public, anon, authenticated;

-- أقصى حجم للسجل بالبايت
create table if not exists private.rec_sizes (col text primary key, title text not null, max_bytes int not null);
alter table private.rec_sizes enable row level security;
revoke all on private.rec_sizes from public, anon, authenticated;
insert into private.rec_sizes values
 ('props','عقار',20480),('units','وحدة',20480),('tenants','مستأجر',10240),('leases','عقد',61440),
 ('txns','سند',10240),('maint','طلب صيانة',10240),('docs','مستند',153600)
on conflict (col) do update set title = excluded.title, max_bytes = excluded.max_bytes;

delete from private.rec_fields where true;

-- خانات مشتركة
insert into private.rec_fields(col, path, title, kind, req, len)
  select c, 'id', 'المعرّف', 'id', true, 64 from unnest(array['props','units','tenants','leases','txns','maint','docs']) c;
insert into private.rec_fields(col, path, title, kind)
  select c, 'demo', 'علامة البيانات التجريبية', 'flag' from unnest(array['props','units','tenants','leases','txns','maint','docs']) c;
insert into private.rec_fields(col, path, title, kind, len)
  select c, f.path, f.title, f.kind, f.len from unnest(array['props','units','tenants','leases','txns','maint','docs']) c,
  (values ('created','الإنشاء','obj',null::int),('created.by','أنشأه','text',120),('created.byId','معرّف المنشئ','id',64),('created.at','وقت الإنشاء','stamp',null),
          ('void','الإلغاء أو الأرشفة','obj',null),('void.reason','سبب الإلغاء','text',500),('void.arch','مؤرشف','flag',null),
          ('void.by','ألغاه','text',120),('void.byId','معرّف من ألغاه','id',64),('void.at','وقت الإلغاء','stamp',null)) f(path, title, kind, len);

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link) values
-- العقار
 ('props','name','اسم العقار','text',true,null,null,null,120,null),
 ('props','ptype','نوع العقار','text',true,'{res,inv,com,mix,chalet,farm,ind,craft,cmp}',null,null,null,null),
 ('props','cat','وصف النوع','text',false,null,null,null,80,null),
 ('props','gov','المحافظة','text',false,null,null,null,80,null),
 ('props','area','المنطقة','text',false,null,null,null,80,null),
 ('props','block','القطعة','text',false,null,null,null,40,null),
 ('props','street','الشارع','text',false,null,null,null,120,null),
 ('props','avenue','الجادة','text',false,null,null,null,80,null),
 ('props','plot','القسيمة','text',false,null,null,null,40,null),
 ('props','paci','الرقم الآلي','text',false,null,null,null,40,null),
 ('props','owner','المالك','text',false,null,null,null,120,null),
 ('props','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('props','imported','مستورد من Excel','flag',false,null,null,null,null,null),
 ('props','costs','على من التكاليف','obj',false,null,null,null,null,null),
 ('props','bkc','إعدادات الحجز','obj',false,null,null,null,null,null),
 ('props','bkc.we','أيام نهاية الأسبوع','arr',false,null,null,null,null,null),
 ('props','bkc.inT','وقت الدخول','text',false,null,null,null,5,null),
 ('props','bkc.outT','وقت الخروج','text',false,null,null,null,5,null),
 ('props','blds','العمارات','arr',false,null,null,null,null,null),
 ('props','blds.id','معرّف العمارة','id',false,null,null,null,64,null),
 ('props','blds.name','اسم العمارة','text',false,null,null,null,40,null),
 ('props','sharedParking','المواقف المشتركة','arr',false,null,null,null,null,null),
 ('props','sharedParking.loc','مكان المواقف','text',false,null,null,null,40,null),
 ('props','sharedParking.n','عدد المواقف','num',false,null,0,100000,null,null),
 ('props','sharedParking.bld','عمارة المواقف','id',false,null,null,null,64,null),
 ('props','num','ترقيم الوحدات','obj',false,null,null,null,null,null),
 ('props','got','استلام الإدارة','obj',false,null,null,null,null,null),
 ('props','got.from','الإدارة السابقة','text',false,null,null,null,120,null),
 ('props','got.date','تاريخ الاستلام','date',false,null,null,null,null,null),
 ('props','got.by','استلمه','text',false,null,null,null,120,null),
 ('props','got.at','وقت الاستلام','stamp',false,null,null,null,null,null),
 ('props','hist','تاريخ الإدارة','arr',false,null,null,null,null,null),
 ('props','hist.org','الإدارة','text',false,null,null,null,120,null),
 ('props','hist.from','من تاريخ','date',false,null,null,null,null,null),
 ('props','hist.to','إلى تاريخ','date',false,null,null,null,null,null),
 ('props','moved','نقل الإدارة','obj',false,null,null,null,null,null),
 ('props','moved.date','تاريخ النقل','date',false,null,null,null,null,null),
 ('props','moved.to','نُقل إلى','text',false,null,null,null,120,null),
 ('props','moved.reason','سبب النقل','text',false,null,null,null,500,null),
 ('props','moved.arr','المتأخرات','text',false,'{old,new}',null,null,null,null),
 ('props','moved.dep','التأمينات','text',false,'{keep,new}',null,null,null,null),
 ('props','moved.note','ملاحظة النقل','text',false,null,null,null,2000,null),
 ('props','moved.by','نقله','text',false,null,null,null,120,null),
 ('props','moved.byId','معرّف من نقله','id',false,null,null,null,64,null),
 ('props','moved.at','وقت النقل','stamp',false,null,null,null,null,null),
 ('props','moved.acc','قبول المستلم','obj',false,null,null,null,null,null),
 ('props','movedLog','سجل النقل السابق','arr',false,null,null,null,null,null),
-- الوحدة
 ('units','propId','العقار','id',true,null,null,null,64,'props'),
 ('units','bld','العمارة','id',false,null,null,null,64,null),
 ('units','no','رقم الوحدة','text',true,null,null,null,40,null),
 ('units','floor','الدور','text',false,null,null,null,40,null),
 ('units','type','نوع الوحدة','text',false,'{شقة,غرفة,استديو,دوبلكس,بنتهاوس,مكتب,محل,معرض,دور,شاليه,مزرعة,جاخور,مخزن,ورشة,موقف,ملحق,"غرفة حارس",سرداب}',null,null,null,null),
 ('units','desc','الوصف','text',false,null,null,null,120,null),
 ('units','maint','تحت الصيانة','text',false,'{نعم}',null,null,null,null),
 ('units','rent','الإيجار المطلوب','num',false,null,0,1000000000,null,null),
 ('units','pwd','سعر اليوم','num',false,null,0,1000000000,null,null),
 ('units','pwe','سعر نهاية الأسبوع','num',false,null,0,1000000000,null,null),
 ('units','pwk','سعر الأسبوع','num',false,null,0,1000000000,null,null),
 ('units','pk','نوع الموقف','text',false,'{assigned,rent}',null,null,null,null),
 ('units','link','الوحدة المربوطة','id',false,null,null,null,64,'units'),
 ('units','elec','عداد الكهرباء','text',false,null,null,null,60,null),
 ('units','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('units','svc','وحدة خدمة','flag',false,null,null,null,null,null),
 ('units','parentId','الشقة الأم','id',false,null,null,null,64,'units'),
 ('units','split','التقسيم','obj',false,null,null,null,null,null),
 ('units','split.at','تاريخ التقسيم','stamp',false,null,null,null,null,null),
 ('units','split.by','قسّمها','text',false,null,null,null,120,null),
 ('units','split.imported','تقسيم مستورد','flag',false,null,null,null,null,null),
 ('units','unsplit','تاريخ إلغاء التقسيم','date',false,null,null,null,null,null),
 ('units','retired','تاريخ الإيقاف','date',false,null,null,null,null,null),
 ('units','util','توزيع الكهرباء والماء','obj',false,null,null,null,null,null),
 ('units','util.mode','طريقة التوزيع','text',false,'{equal,pct}',null,null,null,null),
 ('units','util.pct','نسب التوزيع','obj',false,null,null,null,null,null),
 ('units','dispute','النزاع','obj',false,null,null,null,null,null),
 ('units','dispute.stage','مرحلة النزاع','text',false,'{إنذار,"مطالبة ودية","دعوى مرفوعة",حكم,"تنفيذ أو إخلاء"}',null,null,null,null),
 ('units','dispute.since','بداية النزاع','date',false,null,null,null,null,null),
 ('units','dispute.caseNo','رقم القضية','text',false,null,null,null,60,null),
 ('units','dispute.court','المحكمة','text',false,null,null,null,120,null),
 ('units','dispute.lawyer','المحامي','text',false,null,null,null,120,null),
 ('units','dispute.hearing','الجلسة القادمة','date',false,null,null,null,null,null),
 ('units','dispute.notes','ملاحظات النزاع','text',false,null,null,null,2000,null),
 ('units','dispute.log','سجل النزاع','arr',false,null,null,null,null,null),
 ('units','disputes','النزاعات السابقة','arr',false,null,null,null,null,null),
 ('units','area','المساحة','num',false,null,0,10000000,null,null),
 ('units','rooms','الغرف','num',false,null,0,1000,null,null),
 ('units','master','غرف الماستر','num',false,null,0,1000,null,null),
 ('units','halls','الصالات','num',false,null,0,1000,null,null),
 ('units','baths','الحمامات','num',false,null,0,1000,null,null),
 ('units','front','عرض الواجهة','num',false,null,0,10000,null,null),
 ('units','height','الارتفاع','num',false,null,0,1000,null,null),
 ('units','levels','عدد الأدوار','num',false,null,0,300,null,null),
 ('units','kitchen','المطبخ','text',false,'{عادي,"أمريكي (مفتوح)",بدون}',null,null,null,null),
 ('units','kitchenette','مطبخ صغير','text',false,'{نعم,لا}',null,null,null,null),
 ('units','maid','غرفة خادمة','text',false,'{نعم,لا}',null,null,null,null),
 ('units','balcony','بلكونة','text',false,'{نعم,لا}',null,null,null,null),
 ('units','mezzIn','ميزانين داخلي','text',false,'{نعم,لا}',null,null,null,null),
 ('units','loc','الموقع','text',false,'{"على الشارع",داخلي}',null,null,null,null),
 ('units','truck','باب للشاحنات','text',false,'{نعم,لا}',null,null,null,null),
 ('units','power','الكهرباء','text',false,'{عادي,صناعي}',null,null,null,null),
 ('units','wc','حمام','text',false,'{نعم,لا}',null,null,null,null),
 ('units','labor','سكن عمال','text',false,'{نعم,لا}',null,null,null,null),
 ('units','ac','التكييف','text',false,'{مركزي,"وحدات (سبليت)",شباك,بدون}',null,null,null,null),
 ('units','furn','الأثاث','text',false,'{"غير مفروشة",مفروشة,"مفروشة جزئياً"}',null,null,null,null),
-- المستأجر
 ('tenants','name','الاسم','text',true,null,null,null,160,null),
 ('tenants','civil','رقم الهوية','text',false,null,null,null,40,null),
 ('tenants','phone','الهاتف','text',false,null,null,null,40,null),
 ('tenants','nat','الجنسية','text',false,null,null,null,60,null),
 ('tenants','kind','فرد أو شركة','text',false,'{فرد,شركة}',null,null,null,null),
 ('tenants','work','جهة العمل','text',false,null,null,null,160,null),
 ('tenants','email','البريد','text',false,null,null,null,160,null),
 ('tenants','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('tenants','guest','نزيل حجز','flag',false,null,null,null,null,null),
-- العقد والحجز
 ('leases','no','رقم العقد','text',false,null,null,null,60,null),
 ('leases','unitId','الوحدة','id',true,null,null,null,64,'units'),
 ('leases','tenantId','المستأجر','id',true,null,null,null,64,'tenants'),
 ('leases','start','بداية العقد','date',true,null,null,null,null,null),
 ('leases','end','نهاية العقد','date',false,null,null,null,null,null),
 ('leases','per','دورة الدفع','text',false,'{m,q,h,y}',null,null,null,null),
 ('leases','rent','الإيجار','num',true,null,0,1000000000,null,null),
 ('leases','deposit','التأمين','num',false,null,0,1000000000,null,null),
 ('leases','purpose','الغرض','text',false,null,null,null,120,null),
 ('leases','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('leases','costs','على من التكاليف','obj',false,null,null,null,null,null),
 ('leases','tax','الضريبة','obj',false,null,null,null,null,null),
 ('leases','tax.r','نسبة الضريبة','num',false,null,0,100,null,null),
 ('leases','tax.from','بداية الضريبة','date',false,null,null,null,null,null),
 ('leases','adj','الخصم والمبلغ الإضافي','arr',false,null,null,null,null,null),
 ('leases','adj.id','معرّف السطر','id',false,null,null,null,64,null),
 ('leases','adj.sign','خصم أو إضافي','num',false,null,-1,1,null,null),
 ('leases','adj.a','مبلغ السطر','num',false,null,0,1000000000,null,null),
 ('leases','adj.desc','بيان السطر','text',false,null,null,null,500,null),
 ('leases','adj.from','بداية السطر','date',false,null,null,null,null,null),
 ('leases','adj.n','عدد الدفعات','num',false,null,0,1200,null,null),
 ('leases','adj.to','نهاية السطر','date',false,null,null,null,null,null),
 ('leases','adj.end','إنهاء السطر','obj',false,null,null,null,null,null),
 ('leases','adj.void','إلغاء السطر','obj',false,null,null,null,null,null),
 ('leases','adj.by','أضافه','text',false,null,null,null,120,null),
 ('leases','adj.byId','معرّف من أضافه','id',false,null,null,null,64,null),
 ('leases','adj.at','وقت الإضافة','stamp',false,null,null,null,null,null),
 ('leases','extras','المستحقات الإضافية','arr',false,null,null,null,null,null),
 ('leases','extras.id','معرّف المستحق','id',false,null,null,null,64,null),
 ('leases','extras.date','تاريخ المستحق','date',false,null,null,null,null,null),
 ('leases','extras.amount','مبلغ المستحق','num',false,null,0,1000000000,null,null),
 ('leases','extras.desc','بيان المستحق','text',false,null,null,null,500,null),
 ('leases','extras.src','مصدر المستحق','text',false,'{util,maint,common}',null,null,null,null),
 ('leases','extras.ref','مرجع المستحق','id',false,null,null,null,64,null),
 ('leases','extras.maintId','طلب الصيانة','id',false,null,null,null,64,'maint'),
 ('leases','extras.unitId','وحدة المستحق','id',false,null,null,null,64,'units'),
 ('leases','extras.by','أضافه','text',false,null,null,null,120,null),
 ('leases','extras.byId','معرّف من أضافه','id',false,null,null,null,64,null),
 ('leases','extras.at','وقت الإضافة','stamp',false,null,null,null,null,null),
 ('leases','extras.void','إلغاء المستحق','obj',false,null,null,null,null,null),
 ('leases','mgFrom','تاريخ استلام الإدارة','date',false,null,null,null,null,null),
 ('leases','prevDue','متأخرات سابقة','num',false,null,0,1000000000,null,null),
 ('leases','prevPaid','مدفوع سابقاً','num',false,null,0,1000000000,null,null),
 ('leases','depAt','مكان التأمين','text',false,'{owner,prev}',null,null,null,null),
 ('leases','evicted','الإخلاء','obj',false,null,null,null,null,null),
 ('leases','evicted.date','تاريخ الإخلاء','date',false,null,null,null,null,null),
 ('leases','evicted.note','ملاحظة الإخلاء','text',false,null,null,null,2000,null),
 ('leases','evicted.by','أخلاه','text',false,null,null,null,120,null),
 ('leases','evicted.byId','معرّف من أخلاه','id',false,null,null,null,64,null),
 ('leases','evicted.at','وقت الإخلاء','stamp',false,null,null,null,null,null),
 ('leases','moved','نقل العقد','obj',false,null,null,null,null,null),
 ('leases','from','العقد السابق','id',false,null,null,null,64,'leases'),
 ('leases','bk','الحجز','obj',false,null,null,null,null,null),
 ('leases','bk.per','نوع الحجز','text',false,'{d,w}',null,null,null,null),
 ('leases','bk.inT','وقت الدخول','text',false,null,null,null,5,null),
 ('leases','bk.outT','وقت الخروج','text',false,null,null,null,5,null),
 ('leases','bk.cancel','إلغاء الحجز','obj',false,null,null,null,null,null),
 ('leases','bk.secCut','خصم من التأمين','obj',false,null,null,null,null,null),
-- السند
 ('txns','no','رقم السند','text',false,null,null,null,40,null),
 ('txns','kind','قبض أو صرف','text',true,'{in,out}',null,null,null,null),
 ('txns','cat','التصنيف','text',true,'{إيجار,"عربون حجز","باقي الحجز","مستحقات إضافية",تأمين,"رسوم خدمات",أخرى,صيانة,"كهرباء وماء","رواتب عمال",نظافة,عمولة,"رد تأمين","رد عربون","مصروفات إدارية"}',null,null,null,null),
 ('txns','amount','المبلغ','num',true,null,0,1000000000,null,null),
 ('txns','date','التاريخ','date',true,null,null,null,null,null),
 ('txns','method','طريقة الدفع','text',false,null,null,null,40,null),
 ('txns','propId','العقار','id',false,null,null,null,64,'props'),
 ('txns','unitId','الوحدة','id',false,null,null,null,64,'units'),
 ('txns','leaseId','العقد','id',false,null,null,null,64,'leases'),
 ('txns','tenantId','المستأجر','id',false,null,null,null,64,'tenants'),
 ('txns','payee','المستفيد','text',false,null,null,null,160,null),
 ('txns','payer','الدافع','text',false,null,null,null,160,null),
 ('txns','note','البيان','text',false,null,null,null,2000,null),
 ('txns','ref','المرجع أو رقم الشيك','text',false,null,null,null,80,null),
 ('txns','bank','البنك','text',false,null,null,null,80,null),
 ('txns','ck','مفتاح منع التكرار','text',false,null,null,null,200,null),
 ('txns','by','سجّله','text',false,null,null,null,120,null),
 ('txns','byId','معرّف من سجّله','id',false,null,null,null,64,null),
 ('txns','at','وقت التسجيل','stamp',false,null,null,null,null,null),
 ('txns','manualNo','رقم الإيصال اليدوي','text',false,null,null,null,40,null),
 ('txns','photo','صورة الإيصال (قديمة)','text',false,null,null,null,2000000,null),
 ('txns','photoPath','مكان صورة الإيصال','text',false,null,null,null,300,null),
 ('txns','photoAt','وقت الصورة','obj',false,null,null,null,null,null),
 ('txns','printed','الطباعة','obj',false,null,null,null,null,null),
 ('txns','for','عن','text',false,null,null,null,1000,null),
 ('txns','vat','ضريبة السند','obj',false,null,null,null,null,null),
 ('txns','vat.r','نسبة الضريبة','num',false,null,0,100,null,null),
 ('txns','vat.a','مبلغ الضريبة','num',false,null,0,1000000000,null,null),
 ('txns','nodet','بلا تفصيل','flag',false,null,null,null,null,null),
 ('txns','lift','رفع الخصم','obj',false,null,null,null,null,null),
 ('txns','lift.to','الخصم المرفوع إلى','text',false,'{owner,office}',null,null,null,null),
 ('txns','lift.a','مبلغ رفع الخصم','num',false,null,0,1000000000,null,null),
 ('txns','lift.due','استحقاق رفع الخصم','date',false,null,null,null,null,null),
 ('txns','lift.desc','بيان رفع الخصم','text',false,null,null,null,500,null),
-- الصيانة
 ('maint','no','رقم الطلب','text',false,null,null,null,40,null),
 ('maint','title','العنوان','text',true,null,null,null,200,null),
 ('maint','propId','العقار','id',true,null,null,null,64,'props'),
 ('maint','unitId','الوحدة','id',false,null,null,null,64,'units'),
 ('maint','cat','التصنيف','text',false,'{تكييف,كهرباء,سباكة,دهان,نجارة,مصاعد,نظافة,"حريق وسلامة",أخرى}',null,null,null,null),
 ('maint','status','الحالة','text',true,'{open,prog,done}',null,null,null,null),
 ('maint','block','توقف الوحدة','text',false,'{نعم,لا}',null,null,null,null),
 ('maint','date','التاريخ','date',false,null,null,null,null,null),
 ('maint','vendor','الفني أو الشركة','text',false,null,null,null,160,null),
 ('maint','cost','التكلفة','num',false,null,0,1000000000,null,null),
 ('maint','who','على من','text',false,'{owner,tenant}',null,null,null,null),
 ('maint','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('maint','txnId','سند الصرف','id',false,null,null,null,64,'txns'),
 ('maint','charge','اعتماد المبلغ على المستأجر','obj',false,null,null,null,null,null),
 ('maint','charge.ok','اعتُمد','flag',false,null,null,null,null,null),
 ('maint','charge.amount','المبلغ المعتمد','num',false,null,0,1000000000,null,null),
 ('maint','charge.n','عدد العقود','num',false,null,0,100000,null,null),
 ('maint','charge.ref','مرجع الاعتماد','id',false,null,null,null,64,null),
 ('maint','charge.by','اعتمده','text',false,null,null,null,120,null),
 ('maint','charge.byId','معرّف من اعتمده','id',false,null,null,null,64,null),
 ('maint','charge.at','وقت الاعتماد','stamp',false,null,null,null,null,null),
-- المستند
 ('docs','src','المصدر','text',false,'{l,t}',null,null,null,null),
 ('docs','ref','العقد أو السند','id',false,null,null,null,64,null),
 ('docs','ver','النسخة','num',false,null,1,1000,null,null),
 ('docs','type','نوع المستند','text',true,'{contract,booking,receipt,voucher,addendum,handover,evict,cheque,id,poa,license,insurance,mcontract,municipal,other}',null,null,null,null),
 ('docs','form','النموذج','text',false,null,null,null,40,null),
 ('docs','title','العنوان','text',false,null,null,null,200,null),
 ('docs','date','التاريخ','date',false,null,null,null,null,null),
 ('docs','exp','تاريخ الانتهاء','date',false,null,null,null,null,null),
 ('docs','note','ملاحظة','text',false,null,null,null,2000,null),
 ('docs','no','رقم المستند','text',false,null,null,null,80,null),
 ('docs','code','رمز التحقق','text',false,null,null,null,20,null),
 ('docs','propId','العقار','id',false,null,null,null,64,'props'),
 ('docs','unitId','الوحدة','id',false,null,null,null,64,'units'),
 ('docs','tenantId','المستأجر','id',false,null,null,null,64,'tenants'),
 ('docs','files','المرفقات','arr',false,null,null,null,null,null),
 ('docs','files.id','معرّف الملف','id',false,null,null,null,64,null),
 ('docs','files.name','اسم الملف','text',false,null,null,null,255,null),
 ('docs','files.type','صيغة الملف','text',false,null,null,null,100,null),
 ('docs','files.size','حجم الملف','num',false,null,0,1000000000,null,null),
 ('docs','files.path','مكان الملف','text',false,null,null,null,300,null),
 ('docs','files.data','محتوى الملف داخل السجل','text',false,null,null,null,100000,null),
 ('docs','files.by','رفعه','text',false,null,null,null,120,null),
 ('docs','files.byId','معرّف من رفعه','id',false,null,null,null,64,null),
 ('docs','files.at','وقت الرفع','stamp',false,null,null,null,null,null),
 ('docs','files.off','مستبعد','flag',false,null,null,null,null,null),
 ('docs','log','سجل المستند','arr',false,null,null,null,null,null),
 ('docs','printed','الطباعة','obj',false,null,null,null,null,null),
 ('docs','printed.n','عدد مرات الطباعة','num',false,null,0,100000,null,null),
 ('docs','printed.first','أول طباعة','stamp',false,null,null,null,null,null),
 ('docs','printed.last','آخر طباعة','stamp',false,null,null,null,null,null),
 ('docs','signed','الاعتماد','obj',false,null,null,null,null,null),
 ('docs','signed.by','اعتمده','text',false,null,null,null,120,null),
 ('docs','signed.at','وقت الاعتماد','stamp',false,null,null,null,null,null),
 ('docs','snap','لقطة العقد','obj',false,null,null,null,null,null),
 ('docs','clauses','بنود العقد','arr',false,null,null,null,null,null),
 ('docs','loc','الدولة والعملة وقت التوقيع','obj',false,null,null,null,null,null),
 ('docs','tpl','شكل الطباعة','num',false,null,0,100,null,null),
 ('docs','cust','مكان النسخة الأصلية','obj',false,null,null,null,null,null),
 ('docs','cust.where','المكان','text',false,'{office,tenant,digital,lost}',null,null,null,null),
 ('docs','cust.on','تاريخ المكان','date',false,null,null,null,null,null),
 ('docs','cust.note','ملاحظة المكان','text',false,null,null,null,2000,null),
 ('docs','cust.file','رقم الملف','text',false,null,null,null,40,null),
 ('docs','cust.drawer','الدرج','text',false,null,null,null,40,null),
 ('docs','cust.shelf','الرف','text',false,null,null,null,40,null),
 ('docs','cust.to','المستلم','text',false,null,null,null,160,null),
 ('docs','cust.staff','الموظف المسلّم','text',false,null,null,null,120,null),
 ('docs','parent','المستند الأصل','id',false,null,null,null,80,null),
 ('docs','prev','النسخة السابقة','id',false,null,null,null,80,'docs'),
 ('docs','next','النسخة التالية','id',false,null,null,null,80,'docs'),
 ('docs','redo','سبب النسخة','text',false,'{new,replace}',null,null,null,null),
 ('docs','arch','الأرشفة','obj',false,null,null,null,null,null),
 ('docs','paras','نص النموذج','arr',false,null,null,null,null,null),
 ('docs','signs','خانات التوقيع','arr',false,null,null,null,null,null),
 ('docs','mg','بيانات إشعار الإدارة','obj',false,null,null,null,null,null);

-- «على من التكاليف» للعقار والعقد
insert into private.rec_fields(col, path, title, kind, vals)
  select c, 'costs.' || k.k, k.t, 'text', '{incl,tenant,owner}' from unnest(array['props','leases']) c,
  (values ('elec','الكهرباء على'),('water','الماء على'),('ac','التكييف على'),('maint','الصيانة على'),('common','الخدمات المشتركة على')) k(k, t);
-- معرّف المستند قد يكون «l-» ومعه معرّف العقد ورقم النسخة
update private.rec_fields set len = 80 where col = 'docs' and path = 'id';

-- ===== 2) سجل المخالفات: سطر واحد لكل خانة مخالفة في السجل، ويبقى بعد التصحيح ومعه وقت التصحيح =====
create table if not exists public.record_issues (
  org_id   uuid not null references public.organizations(id) on delete cascade,
  col      text not null,
  rec_id   text not null,
  field    text not null,              -- اسم الخانة في السجل
  rule     text not null check (rule in ('unknown','type','empty','value','range','date','order','missing','link','match','len','size')),
  title    text not null default '',   -- اسم الخانة بالعربية
  detail   text not null default '',   -- البيان
  link_to  text,                       -- السجل المفقود الذي تشير إليه الخانة
  demo     boolean not null default false,
  by_id    uuid,                       -- من حفظ السجل
  at       timestamptz not null default now(),
  fixed_at timestamptz,
  primary key (org_id, col, rec_id, field, rule)
);
create index if not exists record_issues_link on public.record_issues(org_id, link_to) where link_to is not null and fixed_at is null;
alter table public.record_issues enable row level security;
revoke all on public.record_issues from public, anon, authenticated;
grant select on public.record_issues to authenticated;

-- المدير يرى مخالفات منشأته، وصاحب النظام فقط بإذن دعم سارٍ من العميل
create or replace function private.issue_orgs() returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(x.org), '{}') from (
    select m.org_id as org from public.memberships m where m.user_id = auth.uid() and private.my_role(m.org_id) = 'manager'
    union
    select g.org_id from public.support_grants g where private.is_super_admin() and private.support_level(g.org_id) is not null
  ) x
$$;
revoke execute on function private.issue_orgs() from public, anon;
grant execute on function private.issue_orgs() to authenticated;
drop policy if exists issues_select on public.record_issues;
create policy issues_select on public.record_issues for select to authenticated using (org_id = any ((select private.issue_orgs())::uuid[]));

-- ===== 3) الفحص: يأخذ سجلات ويرجع مخالفاتها، ولا يكتب شيئاً =====
create or replace function private.rec_find(p_rows public.records[])
returns table(org_id uuid, col text, rec_id text, field text, rule text, title text, detail text, link_to text, demo boolean, by_id uuid)
language plpgsql stable set search_path = '' set jit = off as $$
#variable_conflict use_column
begin
  return query
  with r as materialized (
    select x.org_id, x.col, x.id, x.updated_by, x.data, octet_length(x.data::text) as bytes, z.max_bytes,
      x.data ? 'demo' as demo, jsonb_typeof(x.data) = 'object' as ok
    from unnest(p_rows) x join private.rec_sizes z on z.col = x.col
  ), top as (
    -- السجل الذي يتجاوز نصف ميغابايت يُسجَّل حجمه فقط ولا تُفحص خاناته حتى لا يبطئ الحفظ
    select r.org_id, r.col, r.id, e.key as path, e.value as v
    from r cross join lateral jsonb_each(case when r.ok and r.bytes <= 524288 then r.data else '{}'::jsonb end) e
  ), parents as (
    select distinct f.col, split_part(f.path, '.', 1) as path from private.rec_fields f where f.path like '%.%'
  ), items as (
    select t.org_id, t.col, t.id, t.path, x.v
    from top t join parents p on p.col = t.col and p.path = t.path
    cross join lateral jsonb_array_elements(case jsonb_typeof(t.v) when 'array' then t.v when 'object' then jsonb_build_array(t.v) else '[]'::jsonb end) x(v)
  ), cells as (
    select * from top
    union all
    select i.org_id, i.col, i.id, i.path || '.' || e.key, e.value
    from items i cross join lateral jsonb_each(case when jsonb_typeof(i.v) = 'object' then i.v else '{}'::jsonb end) e
  ), c as materialized (
    select a.org_id, a.col, a.id, a.path, a.v, jsonb_typeof(a.v) as t, a.v #>> '{}' as s, f.title, f.kind, f.req, f.vals, f.lo, f.hi, f.len, f.link, f.path is not null as known
    from cells a left join private.rec_fields f on f.col = a.col and f.path = a.path
  ), found as (
    -- خانة واحدة = مخالفة واحدة: أول قاعدة تنطبق
    select c.org_id, c.col, c.id, c.path, q.rule, c.title, q.detail, null::text as link_to
    from c cross join lateral (select
      case
        when not c.known then 'unknown'
        when c.t = 'null' then null
        when c.s = '' and c.t = 'string' then case when c.req then 'missing' when c.kind = 'num' then 'empty' when c.kind in ('obj','arr','flag') then 'type' end
        when c.t <> all (case c.kind when 'num' then '{number}' when 'flag' then '{number,boolean}' when 'obj' then '{object}' when 'arr' then '{array}' else '{string}' end::text[]) then 'type'
        when c.kind = 'date' and not (c.s ~ '^\d{4}-\d{2}-\d{2}$' and pg_input_is_valid(c.s, 'date')) then 'date'
        when c.kind = 'stamp' and not (c.s ~ '^\d{4}-\d{2}-\d{2}(T|$)' and pg_input_is_valid(c.s, 'timestamptz')) then 'date'
        when c.kind = 'date' and left(c.s, 4)::int not between 1950 and 2150 then 'range'
        when c.kind = 'num' and ((c.v)::text::numeric < c.lo or (c.v)::text::numeric > c.hi) then 'range'
        when c.vals is not null and c.s <> all (c.vals) then 'value'
        when c.len is not null and length(c.s) > c.len then 'len'
      end) k(rule) cross join lateral (select k.rule, case k.rule
        when 'unknown' then 'خانة غير معروفة في المخطط'
        when 'missing' then 'خانة مطلوبة وهي فارغة'
        when 'empty' then 'خانة رقم فارغة محفوظة كنص فارغ'
        when 'type' then 'المتوقع ' || case c.kind when 'num' then 'رقم' when 'flag' then 'علامة' when 'obj' then 'مجموعة خانات' when 'arr' then 'قائمة' else 'نص' end
          || ' والمحفوظ ' || case c.t when 'string' then 'نص' when 'number' then 'رقم' when 'boolean' then 'نعم/لا' when 'array' then 'قائمة' else 'مجموعة خانات' end
          || case when c.kind = 'num' and c.t = 'string' then ': «' || left(c.s, 30) || '»' else '' end
        when 'date' then 'تاريخ غير صحيح: «' || left(c.s, 30) || '»'
        when 'range' then 'خارج الحد المسموح: ' || left(c.s, 30)
        when 'value' then 'قيمة غير معروفة: «' || left(c.s, 30) || '»'
        when 'len' then 'طول النص ' || length(c.s) || ' والمسموح ' || c.len
      end) q(rule, detail)
    where k.rule is not null
    union all
    -- خانة مطلوبة غير موجودة أصلاً
    select r.org_id, r.col, r.id, f.path, 'missing', f.title, 'خانة مطلوبة غير موجودة', null
    from r join private.rec_fields f on f.col = r.col and f.req
    where r.ok and coalesce(jsonb_typeof(r.data -> f.path), 'null') = 'null'
    union all
    select r.org_id, r.col, r.id, '-', 'type', 'السجل كله', 'محتوى السجل ليس مجموعة خانات', null from r where not r.ok
    union all
    select r.org_id, r.col, r.id, '-', 'size', 'السجل كله', 'الحجم ' || ceil(r.bytes / 1024.0) || ' كيلوبايت والمسموح ' || r.max_bytes / 1024, null from r where r.bytes > r.max_bytes
    union all
    select r.org_id, r.col, r.id, 'id', 'match', 'المعرّف', 'المعرّف داخل السجل يختلف عن مفتاحه', null from r where r.ok and r.data ->> 'id' <> r.id
    union all
    -- رابط إلى سجل غير موجود في المنشأة نفسها
    select c.org_id, c.col, c.id, c.path, 'link', c.title, 'السجل المشار إليه غير موجود: ' || z.title, c.link || ':' || left(c.s, 80)
    from c join private.rec_sizes z on z.col = c.link
    where c.link is not null and c.t = 'string' and c.s <> ''
      and not exists (select 1 from public.records y where y.org_id = c.org_id and y.col = c.link and y.id = c.s)
    union all
    select r.org_id, r.col, r.id, 'ref', 'link', 'العقد أو السند', 'السجل المشار إليه غير موجود: ' || case r.data ->> 'src' when 'l' then 'عقد' else 'سند' end,
      case r.data ->> 'src' when 'l' then 'leases' else 'txns' end || ':' || left(r.data ->> 'ref', 80)
    from r where r.col = 'docs' and r.data ->> 'src' in ('l','t') and coalesce(r.data ->> 'ref', '') <> ''
      and not exists (select 1 from public.records y where y.org_id = r.org_id and y.col = case r.data ->> 'src' when 'l' then 'leases' else 'txns' end and y.id = r.data ->> 'ref')
    union all
    -- العقد: النهاية قبل البداية
    select r.org_id, r.col, r.id, 'end', 'order', 'نهاية العقد', 'النهاية ' || left(r.data ->> 'end', 10) || ' قبل البداية ' || left(r.data ->> 'start', 10), null
    from r where r.col = 'leases' and r.data ->> 'end' ~ '^\d{4}-\d{2}-\d{2}$' and r.data ->> 'start' ~ '^\d{4}-\d{2}-\d{2}$' and r.data ->> 'end' < r.data ->> 'start'
    union all
    -- السند: التصنيف لا يناسب القبض أو الصرف
    select r.org_id, r.col, r.id, 'cat', 'match', 'التصنيف', 'تصنيف «' || left(r.data ->> 'cat', 30) || '» لا يناسب سند ' || case r.data ->> 'kind' when 'in' then 'قبض' else 'صرف' end, null
    from r where r.col = 'txns' and ((r.data ->> 'kind' = 'in' and r.data ->> 'cat' in ('صيانة','كهرباء وماء','رواتب عمال','نظافة','عمولة','رد تأمين','رد عربون','مصروفات إدارية'))
      or (r.data ->> 'kind' = 'out' and r.data ->> 'cat' in ('إيجار','عربون حجز','باقي الحجز','مستحقات إضافية','تأمين','رسوم خدمات')))
    union all
    -- السند: وحدته أو مستأجره يختلفان عن عقده
    select r.org_id, r.col, r.id, k.f, 'match', k.t, '«' || k.t || '» في السند ليس كما في العقد', null
    from r join public.records l on l.org_id = r.org_id and l.col = 'leases' and l.id = r.data ->> 'leaseId'
    cross join (values ('unitId','الوحدة'),('tenantId','المستأجر')) k(f, t)
    where r.col = 'txns' and coalesce(r.data ->> k.f, '') <> '' and r.data ->> k.f <> l.data ->> k.f
    union all
    -- السند والصيانة: العقار يختلف عن عقار الوحدة
    select r.org_id, r.col, r.id, 'propId', 'match', 'العقار', 'العقار يختلف عن عقار الوحدة', null
    from r join public.records u on u.org_id = r.org_id and u.col = 'units' and u.id = r.data ->> 'unitId'
    where r.col in ('txns','maint') and coalesce(r.data ->> 'propId', '') <> '' and r.data ->> 'propId' <> u.data ->> 'propId'
    union all
    -- الوحدة: عمارتها ليست من عمارات العقار
    select r.org_id, r.col, r.id, 'bld', 'link', 'العمارة', 'العمارة غير موجودة في العقار', null
    from r join public.records p on p.org_id = r.org_id and p.col = 'props' and p.id = r.data ->> 'propId'
    where r.col = 'units' and coalesce(r.data ->> 'bld', '') <> '' and not coalesce(p.data -> 'blds', '[]'::jsonb) @> jsonb_build_array(jsonb_build_object('id', r.data ->> 'bld'))
  ), one as (
    -- عناصر القائمة تُجمع: أول مثال وعددها، وحد أقصى 40 مخالفة للسجل
    select f.org_id, f.col, f.id, left(f.path, 80) as path, f.rule, min(coalesce(f.title, '')) as title,
      min(f.detail) || case when count(*) > 1 then ' (' || count(*) || ' مرات)' else '' end as detail, min(f.link_to) as link_to,
      row_number() over (partition by f.org_id, f.col, f.id order by left(f.path, 80), f.rule) as n
    from found f group by f.org_id, f.col, f.id, left(f.path, 80), f.rule
  )
  select o.org_id, o.col, o.id, o.path, o.rule, o.title, o.detail, o.link_to, r.demo, r.updated_by
  from one o join r on r.org_id = o.org_id and r.col = o.col and r.id = o.id where o.n <= 40;
end $$;
revoke execute on function private.rec_find(public.records[]) from public, anon, authenticated;

-- ===== 4) التسجيل: يكتب المخالفات الجديدة، ويختم ما صُحّح =====
create or replace function private.rec_log(p_rows public.records[]) returns int
language plpgsql set search_path = '' as $$
declare f jsonb; k int := 0;
begin
  select jsonb_agg(to_jsonb(x)) into f from private.rec_find(p_rows) x;
  if f is not null then
    insert into public.record_issues as i (org_id, col, rec_id, field, rule, title, detail, link_to, demo, by_id)
      select x.org_id, x.col, x.rec_id, x.field, x.rule, x.title, x.detail, x.link_to, x.demo, x.by_id
      from jsonb_to_recordset(f) x(org_id uuid, col text, rec_id text, field text, rule text, title text, detail text, link_to text, demo boolean, by_id uuid)
      order by 1, 2, 3, 4, 5
    on conflict (org_id, col, rec_id, field, rule) do update
      set title = excluded.title, detail = excluded.detail, link_to = excluded.link_to, demo = excluded.demo, by_id = excluded.by_id,
          at = case when i.fixed_at is null then i.at else now() end, fixed_at = null
      where i.fixed_at is not null or i.detail <> excluded.detail or i.link_to is distinct from excluded.link_to or i.demo <> excluded.demo;
    k := jsonb_array_length(f);
  end if;
  -- مخالفة قديمة لم تعد موجودة في السجل = صُحّحت
  update public.record_issues i set fixed_at = now()
    from unnest(p_rows) r
    where i.org_id = r.org_id and i.col = r.col and i.rec_id = r.id and i.fixed_at is null
      and (i.org_id, i.col, i.rec_id, i.field, i.rule) not in (
        select x.org_id, x.col, x.rec_id, x.field, x.rule from jsonb_to_recordset(coalesce(f, '[]'::jsonb)) x(org_id uuid, col text, rec_id text, field text, rule text));
  return k;
end $$;
revoke execute on function private.rec_log(public.records[]) from public, anon, authenticated;

-- يعمل بعد الحفظ مرة واحدة لكل طلب حفظ (لا لكل سجل)، فيرى كل ما وصل في الطلب نفسه
create or replace function private.rec_check() returns trigger
language plpgsql security definer set search_path = '' set lock_timeout = '500ms' as $$
declare a public.records[];
begin
  begin
    if tg_op = 'DELETE' then
      delete from public.record_issues i using o where i.org_id = o.org_id and i.col = o.col and i.rec_id = o.id;
      return null;
    end if;
    select array_agg(row(n.*)::public.records) into a from n;
    if a is null then return null; end if;
    perform private.rec_log(a);
    -- التطبيق يرسل السجلات على دفعات، فقد يصل العقد قبل وحدته: تزول المخالفة حين يصل السجل الناقص
    if tg_op = 'INSERT' then
      delete from public.record_issues i using n
        where i.org_id = n.org_id and i.link_to = n.col || ':' || n.id and i.fixed_at is null and i.rule = 'link';
    end if;
  exception when query_canceled or others then
    -- التسجيل لا يوقف الحفظ أبداً: أي خطأ هنا (حتى انتهاء المهلة) يُكتب في سجل الخادم فقط
    raise log 'rec_check: % %', sqlstate, sqlerrm;
  end;
  return null;
end $$;
revoke execute on function private.rec_check() from public, anon, authenticated;

drop trigger if exists rec_check_ins on public.records;
create trigger rec_check_ins after insert on public.records referencing new table as n for each statement execute function private.rec_check();
drop trigger if exists rec_check_upd on public.records;
create trigger rec_check_upd after update on public.records referencing new table as n for each statement execute function private.rec_check();
drop trigger if exists rec_check_del on public.records;
create trigger rec_check_del after delete on public.records referencing old table as o for each statement execute function private.rec_check();

-- ===== 5) فحص كل السجلات الموجودة (زر «فحص الآن») =====
create or replace function public.check_records(p_org uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare a public.records[]; c text := ''; i text := ''; k int := 0;
begin
  if auth.uid() is not null and not p_org = any (private.issue_orgs()) then raise exception 'not allowed' using errcode = '42501'; end if;
  loop
    select array_agg(x order by x.col, x.id) into a from (
      select r.* from public.records r where r.org_id = p_org and (r.col, r.id) > (c, i) order by r.col, r.id limit 1000) x;
    exit when a is null;
    k := k + private.rec_log(a);
    c := a[array_length(a, 1)].col; i := a[array_length(a, 1)].id;
  end loop;
  return k;
end $$;
revoke execute on function public.check_records(uuid) from public, anon;
grant execute on function public.check_records(uuid) to authenticated;


-- ############################################################################
-- من الملف: 040_record_enforce.sql
-- ############################################################################

-- 0.61.0 (27-12-2026): فرض مخطط السجلات نوعاً بنوع. بعد 039، ويمكن تشغيله أكثر من مرة.
-- ما يفعله من لحظة تشغيله:
--   1) المنشئ ووقته يُختمان من جلسة المستخدم ووقت الخادم، وما يرسله المتصفح لهما يُتجاهل بصمت.
--   2) مفتاح لكل نوع سجل: log «تسجيل فقط» أو reject «رفض». على قاعدة فيها بيانات تبدأ كل الأنواع log، فلا يُرفض أي حفظ حتى يُفعَّل النوع.
-- وحين يُفعَّل نوع: يُرفض ما يخالف مخططه أو قواعد حالته برسالة عربية. المخالفة القديمة الباقية كما هي في السجل لا توقف حفظه.
-- ما لا يفعله: لا يعدّل أي سجل موجود ولا يحذفه، ولا يمسّ استلام العقار بالرمز ولا محرر SQL.
-- التفعيل والإيقاف (أو من لوحة صاحب النظام): select public.set_rec_mode('tenants','reject');   select public.set_rec_mode('tenants','log');
-- إيقاف كل الأنواع فوراً:                     update private.rec_modes set mode = 'log' where true;

-- ===== 1) مفتاح كل نوع =====
create table if not exists private.rec_modes (
  col   text primary key references private.rec_sizes(col),
  ord   int not null,                    -- ترتيب التفعيل المقترح
  mode  text not null default 'log' check (mode in ('log','reject')),
  at    timestamptz not null default now(),
  by_id uuid
);
alter table private.rec_modes enable row level security;
revoke all on private.rec_modes from public, anon, authenticated;
-- موقع جديد بلا بيانات يبدأ بالرفض، والقائم يبدأ بالتسجيل فقط
insert into private.rec_modes(col, ord, mode)
  select v.c, v.o, case when exists (select 1 from public.records) then 'log' else 'reject' end
  from (values ('tenants',1),('props',2),('maint',3),('txns',4),('docs',5),('leases',6),('units',7)) v(c, o)
on conflict (col) do nothing;

create or replace function private.rec_rejects(c text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.rec_modes m where m.col = c and m.mode = 'reject')
$$;
revoke execute on function private.rec_rejects(text) from public, anon, authenticated;

-- حالة الأنواع: الوضع لكل من دخل حسابه، وعدد المخالفات القائمة في كل المنشآت لصاحب النظام فقط (رقم بلا تفاصيل)
create or replace function public.rec_modes() returns table(col text, title text, ord int, mode text, at timestamptz, open int)
language sql stable security definer set search_path = '' as $$
  select m.col, z.title, m.ord, m.mode, m.at,
    case when private.is_super_admin() then (select count(*)::int from public.record_issues i where i.col = m.col and i.fixed_at is null) end
  from private.rec_modes m join private.rec_sizes z on z.col = m.col order by m.ord
$$;
revoke execute on function public.rec_modes() from public, anon;
grant execute on function public.rec_modes() to authenticated;

-- التبديل لصاحب النظام فقط (أو من محرر SQL حيث لا جلسة مستخدم)
create or replace function public.set_rec_mode(p_col text, p_mode text) returns text
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and private.is_super_admin() is not true then raise exception 'not allowed' using errcode = '42501'; end if;
  update private.rec_modes set mode = p_mode, at = now(), by_id = auth.uid() where col = p_col;
  if not found then raise exception 'نوع سجل غير معروف: %', p_col using errcode = '22023'; end if;
  return p_mode;
end $$;
revoke execute on function public.set_rec_mode(text, text) from public, anon;
grant execute on function public.set_rec_mode(text, text) to authenticated;

-- ===== 2) إضافات المخطط: خانة «معرّف من اعتمده» وقاعدتا «الخصم» و«الحالة» =====
insert into private.rec_fields(col, path, title, kind, len) values ('docs','signed.byId','معرّف من اعتمده','id',64)
on conflict (col, path) do nothing;
alter table public.record_issues drop constraint if exists record_issues_rule_check;
alter table public.record_issues add constraint record_issues_rule_check
  check (rule in ('unknown','type','empty','value','range','date','order','missing','link','match','len','size','disc','state'));

-- مخالفات 039 ومعها: مجموع خصم العقد أكبر من إيجاره في أي تاريخ (كما يفحصها التطبيق)
create or replace function private.rec_all(p_rows public.records[])
returns table(org_id uuid, col text, rec_id text, field text, rule text, title text, detail text, link_to text, demo boolean, by_id uuid)
language sql stable set search_path = '' as $$
  select * from private.rec_find(p_rows)
  union all
  select r.org_id, r.col, r.id, 'adj', 'disc', 'الخصم والمبلغ الإضافي', 'مجموع الخصم ' || max(x.s) || ' أكبر من إيجار العقد ' || (r.data ->> 'rent'), null, r.data ? 'demo', r.updated_by
  from unnest(p_rows) r
  cross join lateral (
    with a as (select (e ->> 'a')::numeric as a, coalesce(e ->> 'from', '') as f, nullif(e ->> 'to', '') as t
      from jsonb_array_elements(case when jsonb_typeof(r.data -> 'adj') = 'array' then r.data -> 'adj' else '[]' end) e
      where jsonb_typeof(e -> 'a') = 'number' and e -> 'sign' = '-1' and coalesce(e -> 'void', 'null') = 'null')
    select sum(a.a) as s from (select distinct f as d from a) q join a on a.f <= q.d and (a.t is null or q.d < a.t) group by q.d
  ) x
  where r.col = 'leases' and jsonb_typeof(r.data -> 'rent') = 'number' and x.s > (r.data ->> 'rent')::numeric + 0.0005
  group by r.org_id, r.col, r.id, r.data, r.updated_by
$$;
revoke execute on function private.rec_all(public.records[]) from public, anon, authenticated;

-- ===== 3) ختم المنشئ والوقت من الخادم =====
-- كائن فيه by/byId/at: إن كان هو نفسه المحفوظ يبقى ختمه الأول، والجديد أو المتغير يُختم الآن
create or replace function private.seal_obj(n jsonb, o jsonb, st jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(n) is distinct from 'object' then n
    when jsonb_typeof(o) = 'object' and (n -> 'at' = o -> 'at' or n - '{by,byId,at}'::text[] = o - '{by,byId,at}'::text[])
      then (n - '{by,byId,at}'::text[]) || private.xfer_pick(o, '{by,byId,at}')
    else n || st end
$$;

-- قائمة عناصرها لها id (المستحقات، أسطر الخصم، الملفات): العنصر المحفوظ يبقى ختمه، والجديد يُختم
create or replace function private.seal_list(n jsonb, o jsonb, st jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_agg(case when jsonb_typeof(e.v) <> 'object' then e.v else
      (case when p.v is null then e.v || st else (e.v - '{by,byId,at}'::text[]) || private.xfer_pick(p.v, '{by,byId,at}') end)
      || case when jsonb_typeof(e.v -> 'void') = 'object' then jsonb_build_object('void', private.seal_obj(e.v -> 'void', p.v -> 'void', st)) else '{}' end
      || case when jsonb_typeof(e.v -> 'end') = 'object' then jsonb_build_object('end', private.seal_obj(e.v -> 'end', p.v -> 'end', st)) else '{}' end
    end order by e.i), '[]')
  from jsonb_array_elements(n) with ordinality e(v, i)
  left join lateral (select x.v from jsonb_array_elements(case when jsonb_typeof(o) = 'array' then o else '[]' end) x(v)
    where jsonb_typeof(x.v) = 'object' and x.v ->> 'id' = e.v ->> 'id' limit 1) p on true
$$;

-- سجل حركات المستند: السطر المحفوظ في موضعه يبقى كما هو، والمضاف يُختم. وما نقص أو تغيّر يرفضه 012 كما كان
create or replace function private.seal_log(n jsonb, o jsonb, st jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_agg(case when jsonb_typeof(e.v) <> 'object' then e.v
      when jsonb_typeof(o -> (e.i::int - 1)) = 'object' then case when e.v - '{by,at}'::text[] = (o -> (e.i::int - 1)) - '{by,at}'::text[] then o -> (e.i::int - 1) else e.v end
      else e.v || (st - 'byId') end order by e.i), '[]')
  from jsonb_array_elements(n) with ordinality e(v, i)
$$;

-- بيانات زر «البيانات التجريبية» في منشأة تجريبية: تُحمَّل بتواريخها القديمة كما هي. وما يسجّله مستخدم بنفسه يحمل byId فلا يُستثنى
create or replace function private.demo_new(p_org uuid, d jsonb) returns boolean
language sql stable security definer set search_path = '' as $$
  select d ? 'demo' and not d ? 'byId' and not coalesce(d -> 'created' ? 'byId', false) and not coalesce(d -> 'signed' ? 'byId', false)
    and exists (select 1 from public.organizations o where o.id = p_org and o.demo)
$$;

create or replace function private.rec_seal() returns trigger
language plpgsql security definer set search_path = '' as $$
declare d jsonb := new.data; o jsonb; st jsonb; k text; z private.rec_sizes; n int;
begin
  if jsonb_typeof(d) is distinct from 'object' then return new; end if;
  -- السجل الضخم يُرفض قبل أي عمل آخر
  if private.rec_rejects(new.col) then
    n := octet_length(d::text); select * into z from private.rec_sizes s where s.col = new.col;
    if n > z.max_bytes and (tg_op = 'INSERT' or n > octet_length(old.data::text)) then
      raise exception 'حجم السجل كبير: % كيلوبايت، والمسموح %', ceil(n / 1024.0), z.max_bytes / 1024 using errcode = '23514', detail = 'size';
    end if;
  end if;
  if tg_op = 'UPDATE' then
    o := old.data;
    if d = o then return new; end if;
  elsif private.demo_new(new.org_id, d)
    -- الحفظ فوق سجل موجود (upsert) يُختم في UPDATE بالمقارنة مع المحفوظ
    or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  st := jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''),
    'byId', coalesce(auth.uid()::text, ''), 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  -- المنشئ: مرة واحدة عند الإضافة، ولا يتغير بعدها
  if o is null then
    d := d || jsonb_build_object('created', st);
    if new.col = 'txns' then d := d || st; end if;
  else
    d := (d - 'created') || private.xfer_pick(o, '{created}');
    if new.col = 'txns' then d := (d - '{by,byId,at}'::text[]) || private.xfer_pick(o, '{by,byId,at}'); end if;
  end if;
  foreach k in array case new.col when 'props' then '{void,moved}' when 'leases' then '{void,evicted,moved}' when 'txns' then '{void,printed,photoAt}'
      when 'maint' then '{void,charge}' when 'docs' then '{void,arch,signed}' else '{void}' end::text[] loop
    if jsonb_typeof(d -> k) = 'object' then d := d || jsonb_build_object(k, private.seal_obj(d -> k, o -> k, st)); end if;
  end loop;
  if new.col = 'leases' and jsonb_typeof(d -> 'bk' -> 'cancel') = 'object' then
    d := jsonb_set(d, '{bk,cancel}', private.seal_obj(d -> 'bk' -> 'cancel', o -> 'bk' -> 'cancel', st));
  end if;
  foreach k in array case new.col when 'leases' then '{extras,adj}' when 'docs' then '{files}' else '{}' end::text[] loop
    if jsonb_typeof(d -> k) = 'array' then d := d || jsonb_build_object(k, private.seal_list(d -> k, o -> k, st)); end if;
  end loop;
  if new.col = 'docs' and jsonb_typeof(d -> 'log') = 'array' then d := d || jsonb_build_object('log', private.seal_log(d -> 'log', o -> 'log', st)); end if;
  new.data := d;
  return new;
end $$;

-- ===== 4) قواعد الحالات: التوقيع، والعقد الموقّع، والسند بعد يومه =====
-- التعديلات التي طُبّقت على عقد موقّع: كل ملحق يُجيز تعديلاً واحداً
create table if not exists private.lease_amends (
  org_id   uuid not null references public.organizations(id) on delete cascade,
  doc_id   text not null,                -- الملحق
  lease_id text not null,
  keys     text[] not null,              -- الخانات التي تغيّرت
  by_id    uuid,
  at       timestamptz not null default now(),
  primary key (org_id, doc_id)
);
alter table private.lease_amends enable row level security;
revoke all on private.lease_amends from public, anon, authenticated;
create index if not exists records_doc_ref on public.records (org_id, (data->>'ref')) where col = 'docs';

-- هل في المستند نسخة موقّعة مرفوعة فعلاً؟ ملف غير مستبعد موجود في مخزن المنشأة، أو صورة الإيصال على السند
create or replace function private.doc_has_file(p_org uuid, d jsonb) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare ps text[]; ok boolean;
begin
  select array_agg(f ->> 'path') into ps from jsonb_array_elements(case when jsonb_typeof(d -> 'files') = 'array' then d -> 'files' else '[]' end) f
    where coalesce(f -> 'off', 'null') in ('null', 'false', '0') and f ->> 'path' like p_org::text || '/%';
  if d ->> 'src' = 't' then
    if exists (select 1 from public.records t where t.org_id = p_org and t.col = 'txns' and t.id = d ->> 'ref' and coalesce(t.data ->> 'photo', '') <> '') then return true; end if;
    select ps || array_agg(t.data ->> 'photoPath') into ps from public.records t where t.org_id = p_org and t.col = 'txns' and t.id = d ->> 'ref' and t.data ->> 'photoPath' like p_org::text || '/%';
  end if;
  if ps is null then return false; end if;
  if to_regclass('storage.objects') is null then return true; end if;
  execute 'select exists (select 1 from storage.objects where bucket_id = ''docs'' and name = any($1))' into ok using ps;
  return ok;
end $$;

-- يرجع سبب الرفض بالعربية، أو فارغاً
create or replace function private.rec_state(p_op text, n public.records, od jsonb) returns text
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_variable
declare d jsonb := n.data; mgr boolean; rl text; ks text[]; ad text; nil constant jsonb := 'null';
begin
  if jsonb_typeof(d) is distinct from 'object' then return null; end if;
  rl := coalesce(private.my_role(n.org_id), '');
  mgr := rl = 'manager' or coalesce(private.support_level(n.org_id) in ('edit','full'), false);
  if od is not null then
    select coalesce(array_agg(k order by k), '{}') into ks from (select jsonb_object_keys(d) union select jsonb_object_keys(od)) x(k)
      where coalesce(nullif(d -> k, '""'), nil) is distinct from coalesce(nullif(od -> k, '""'), nil);  -- الخانة الفارغة كأنها غير موجودة
  end if;

  if n.col = 'docs' then
    if p_op = 'INSERT' then
      if coalesce(d -> 'signed', nil) <> nil then return 'لا يُسجَّل مستند «موقّع» من البداية: ارفع النسخة الموقّعة ثم اعتمدها'; end if;
      if not mgr and (coalesce(d -> 'void', nil) <> nil or coalesce(d -> 'arch', nil) <> nil or coalesce(d -> 'next', nil) <> nil or coalesce(d ->> 'prev', '') <> '') then
        return 'إلغاء المستند وأرشفته واستبداله للمدير فقط'; end if;
      if not mgr and d ->> 'type' = 'addendum' then return 'إنشاء ملحق العقد للمدير فقط'; end if;
      return null;
    end if;
    if 'signed' = any(ks) and coalesce(od -> 'signed', nil) = nil then
      if jsonb_typeof(d -> 'signed') <> 'object' then return 'بيانات الاعتماد غير صحيحة'; end if;
      if rl = 'guard' and not mgr and d ->> 'src' is distinct from 't' then return 'الحارس يعتمد سندات عقاراته فقط'; end if;
      if coalesce(d -> 'void', nil) <> nil or coalesce(d -> 'next', nil) <> nil then return 'لا يُعتمد مستند ملغي أو مستبدَل'; end if;
      if not d ? 'demo' and not private.doc_has_file(n.org_id, d) then return 'لا يُعتمد المستند «موقّعاً» قبل رفع نسخته الموقّعة'; end if;
    end if;
    if coalesce(od -> 'signed', nil) <> nil and not ks <@ (array['cust','printed','log','next','arch','void','exp','created'] || case when coalesce(od -> 'snap', nil) = nil then array['snap'] else '{}' end) then
      return 'المستند موقّع ومقفل، ولا تتغير بياناته'; end if;
    return null;
  end if;

  if od is null then return null; end if;

  if n.col = 'leases' then
    if 'void' = any(ks) and not mgr then return 'إلغاء العقد للمدير فقط'; end if;
    if 'adj' = any(ks) and not mgr then return 'الخصم والمبلغ الإضافي للمدير فقط'; end if;
    -- بنود العقد: كل خانة إلا ما يُسجَّل عليه أثناء سريانه (المستحقات والإخلاء والنقل والإلغاء)
    ks := array(select k from unnest(ks) k where k <> all ('{extras,evicted,moved,void,created,demo,bk,end}')
      union select 'bk' where coalesce(d -> 'bk', '{}') - '{cancel,secCut}'::text[] is distinct from coalesce(od -> 'bk', '{}') - '{cancel,secCut}'::text[]
      union select 'end' where 'end' = any(ks) and not 'moved' = any(ks)
        and not ('evicted' = any(ks) and d ->> 'end' is not distinct from d -> 'evicted' ->> 'date'));
    if ks <> '{}' then
      -- النسخة الموقّعة السارية تقفل العقد. والنسخة المحدّثة التي ينشئها المدير تفتحه حتى توقَّع
      select r.id into ad from public.records r where r.org_id = n.org_id and r.col = 'docs' and r.data ->> 'ref' = n.id and r.data ->> 'src' = 'l'
        and coalesce(r.data -> 'signed', nil) <> nil and coalesce(r.data -> 'next', nil) = nil limit 1;
      if ad is not null then
        select r.id into ad from public.records r where r.org_id = n.org_id and r.col = 'docs' and r.data ->> 'ref' = n.id and r.data ->> 'type' = 'addendum' and r.data ->> 'parent' = ad
          and coalesce(r.data -> 'void', nil) = nil and coalesce(r.data -> 'arch', nil) = nil and coalesce(r.data ->> 'prev', '') = ''
          and not exists (select 1 from private.lease_amends a where a.org_id = r.org_id and a.doc_id = r.id)
          order by r.data -> 'created' ->> 'at' limit 1;
        if ad is null then return 'العقد موقّع ومقفل: لا تتغير بنوده إلا بملحق أو نسخة محدّثة من صفحة المستند'; end if;
        insert into private.lease_amends(org_id, doc_id, lease_id, keys, by_id) values (n.org_id, ad, n.id, ks, auth.uid()) on conflict do nothing;
      end if;
    end if;
  elsif n.col = 'txns' and not mgr and not private.txn_today(od) then
    -- بعد يوم السند: الصورة ورقم الإيصال اليدوي والطباعة فقط، والباقي للمدير
    ks := array(select k from unnest(ks) k where k <> all ('{photo,photoPath,photoAt,manualNo,printed,nodet,created}') and not (k in ('for','vat') and coalesce(od -> k, nil) = nil));
    if ks <> '{}' then return 'السند بعد يوم تسجيله لا يعدّله أو يلغيه إلا المدير'; end if;
  elsif n.col = 'maint' and rl = 'maint' and ks && '{who,charge}' then
    return 'تحديد من يتحمل التكلفة واعتمادها للمدير أو المحاسب';
  end if;
  return null;
end $$;
revoke execute on function private.rec_state(text, public.records, jsonb), private.doc_has_file(uuid, jsonb), private.demo_new(uuid, jsonb) from public, anon, authenticated;

create or replace function private.rec_state_check() returns trigger
language plpgsql security definer set search_path = '' as $$
declare m text; od jsonb;
begin
  if tg_op = 'UPDATE' then od := old.data; if new.data = od then return new; end if;
  elsif private.demo_new(new.org_id, new.data)
    or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  m := private.rec_state(tg_op, new, od);
  if m is null then return new; end if;
  if private.rec_rejects(new.col) then raise exception '%', m using errcode = '23514', detail = 'state'; end if;
  insert into public.record_issues as i (org_id, col, rec_id, field, rule, title, detail, demo, by_id)
    values (new.org_id, new.col, new.id, '-', 'state', 'حالة السجل', m, new.data ? 'demo', auth.uid())
  on conflict (org_id, col, rec_id, field, rule) do update set detail = excluded.detail, by_id = excluded.by_id, at = now(), fixed_at = null;
  return new;
end $$;
revoke execute on function private.rec_seal(), private.rec_state_check() from public, anon, authenticated;

-- الأسماء تحدد الترتيب: الختم أولاً (قبل قفل السند والمستند من 012 و015)، ثم قواعد الحالة
-- authenticated فقط: كل حفظ يأتي من المتصفح أو API. أما دوال الخادم (استلام العقار بالرمز) فتعمل بصلاحية صاحبها
drop trigger if exists a1_rec_seal on public.records;
create trigger a1_rec_seal before insert or update on public.records for each row when (current_user = 'authenticated') execute function private.rec_seal();
drop trigger if exists a2_rec_state on public.records;
create trigger a2_rec_state before insert or update on public.records for each row when (current_user = 'authenticated') execute function private.rec_state_check();

-- ===== 5) الفحص بعد الحفظ: يرفض النوع المفعَّل، ويسجّل كما كان =====
drop function if exists private.rec_log(public.records[]);
create or replace function private.rec_log(p_rows public.records[], p_found jsonb default null) returns int
language plpgsql set search_path = '' as $$
declare f jsonb := p_found; k int := 0;
begin
  if f is null then select coalesce(jsonb_agg(to_jsonb(x)), '[]') into f from private.rec_all(p_rows) x; end if;
  if f <> '[]' then
    insert into public.record_issues as i (org_id, col, rec_id, field, rule, title, detail, link_to, demo, by_id)
      select x.org_id, x.col, x.rec_id, x.field, x.rule, x.title, x.detail, x.link_to, x.demo, x.by_id
      from jsonb_to_recordset(f) x(org_id uuid, col text, rec_id text, field text, rule text, title text, detail text, link_to text, demo boolean, by_id uuid)
      order by 1, 2, 3, 4, 5
    on conflict (org_id, col, rec_id, field, rule) do update
      set title = excluded.title, detail = excluded.detail, link_to = excluded.link_to, demo = excluded.demo, by_id = excluded.by_id,
          at = case when i.fixed_at is null then i.at else now() end, fixed_at = null
      where i.fixed_at is not null or i.detail <> excluded.detail or i.link_to is distinct from excluded.link_to or i.demo <> excluded.demo;
    k := jsonb_array_length(f);
  end if;
  -- مخالفة قديمة لم تعد موجودة في السجل = صُحّحت. ومخالفة الحالة تُغلق مع أول حفظ سليم بعدها، لا في الحفظ نفسه
  update public.record_issues i set fixed_at = now()
    from unnest(p_rows) r
    where i.org_id = r.org_id and i.col = r.col and i.rec_id = r.id and i.fixed_at is null and not (i.rule = 'state' and i.at = now())
      and (i.org_id, i.col, i.rec_id, i.field, i.rule) not in (
        select x.org_id, x.col, x.rec_id, x.field, x.rule from jsonb_to_recordset(f) x(org_id uuid, col text, rec_id text, field text, rule text));
  return k;
end $$;
revoke execute on function private.rec_log(public.records[], jsonb) from public, anon, authenticated;

create or replace function private.rec_check() returns trigger
language plpgsql security definer set search_path = '' set lock_timeout = '500ms' as $$
declare a public.records[]; b public.records[]; f jsonb; x record;
begin
  if tg_op = 'DELETE' then
    begin
      delete from public.record_issues i using o where i.org_id = o.org_id and i.col = o.col and i.rec_id = o.id;
    exception when query_canceled or others then raise log 'rec_check: % %', sqlstate, sqlerrm;
    end;
    return null;
  end if;
  select array_agg(row(n.*)::public.records) into a from n;
  if a is null then return null; end if;

  -- الرفض: ما وصل من المتصفح أو API لنوع مفعَّل. المخالفة التي كانت في السجل نفسه قبل التعديل لا توقفه
  if tg_argv[0] = 'api' and exists (select 1 from private.rec_modes m where m.mode = 'reject' and m.col in (select r.col from unnest(a) r)) then
    select coalesce(jsonb_agg(to_jsonb(q)), '[]') into f from private.rec_all(a) q;
    if f <> '[]' then
      if tg_op = 'UPDATE' then
        select array_agg(row(o.*)::public.records) into b from o where (o.org_id, o.col, o.id) in (select (e ->> 'org_id')::uuid, e ->> 'col', e ->> 'rec_id' from jsonb_array_elements(f) e);
      end if;
      select e ->> 'rule' as rule, e ->> 'field' as field, e ->> 'detail' as detail, coalesce(nullif(e ->> 'title', ''), e ->> 'field') as title into x
        from jsonb_array_elements(f) e join private.rec_modes m on m.col = e ->> 'col' and m.mode = 'reject'
        where not exists (select 1 from private.rec_all(b) w where w.org_id::text = e ->> 'org_id' and w.col = e ->> 'col' and w.rec_id = e ->> 'rec_id'
          and w.field = e ->> 'field' and w.rule = e ->> 'rule' and w.detail = e ->> 'detail')
        order by (e ->> 'rule' = 'link'), e ->> 'field' limit 1;
      -- الرابط الناقص رمزه 23503: التطبيق يعيد إرساله بعد أن يصل السجل المرتبط
      if x.rule is not null then
        raise exception '%: %', x.title, x.detail using errcode = case x.rule when 'link' then '23503' else '23514' end, detail = x.rule || ':' || x.field;
      end if;
    end if;
  end if;

  begin
    perform private.rec_log(a, f);
    -- التطبيق يرسل السجلات على دفعات، فقد يصل العقد قبل وحدته: تزول المخالفة حين يصل السجل الناقص
    if tg_op = 'INSERT' then
      delete from public.record_issues i using n
        where i.org_id = n.org_id and i.link_to = n.col || ':' || n.id and i.fixed_at is null and i.rule = 'link';
    end if;
  exception when query_canceled or others then
    -- التسجيل لا يوقف الحفظ أبداً: أي خطأ هنا (حتى انتهاء المهلة) يُكتب في سجل الخادم فقط
    raise log 'rec_check: % %', sqlstate, sqlerrm;
  end;
  return null;
end $$;
revoke execute on function private.rec_check() from public, anon, authenticated;

drop trigger if exists rec_check_ins on public.records;
create trigger rec_check_ins after insert on public.records referencing new table as n for each statement when (current_user <> 'authenticated') execute function private.rec_check();
drop trigger if exists rec_check_upd on public.records;
create trigger rec_check_upd after update on public.records referencing old table as o new table as n for each statement when (current_user <> 'authenticated') execute function private.rec_check();
drop trigger if exists rec_check_ins_api on public.records;
create trigger rec_check_ins_api after insert on public.records referencing new table as n for each statement when (current_user = 'authenticated') execute function private.rec_check('api');
drop trigger if exists rec_check_upd_api on public.records;
create trigger rec_check_upd_api after update on public.records referencing old table as o new table as n for each statement when (current_user = 'authenticated') execute function private.rec_check('api');


-- ############################################################################
-- من الملف: 041_doc_files.sql
-- ############################################################################

-- 0.62.0 (27-12-2026): منع الأكواد الضارة في المستندات المرفوعة. بعد 040، ويمكن تشغيله أكثر من مرة، ولا يعدّل أي سجل موجود.
-- 1) ملفات المستند مكانها مخزن الملفات فقط: أي محتوى مكتوب داخل السجل (files[].data) يُرفض من التطبيق وAPI، ومعه أي مسار خارج مجلد المنشأة
--    أو صيغة غير الصور وPDF. الرفض دائم ولا يتبع مفتاح «فرض المخطط» لأنه قاعدة أمان.
-- 2) الملف المحفوظ من قبل كما هو لا يوقف تعديل مستنده (مثل صور البيانات التجريبية القديمة).
-- 3) نقل العقار: لا ينتقل إلا ملف موجود في المخزن وصيغته صورة أو PDF، ولا ينتقل محتوى مكتوب داخل السجل.

-- الصيغ المقبولة لملفات المستندات. SVG وHTML ليسا منها لأنهما يحملان أكواداً
create or replace function private.doc_mime(t text) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(lower(t) in ('image/jpeg','image/png','image/webp','application/pdf'), false)
$$;

create or replace function private.doc_path(p_org uuid, p text) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(starts_with(p, p_org::text || '/') and p ~ '^[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)+\.(jpg|jpeg|png|webp|pdf)$', false)
$$;

-- ===== 1) الحفظ من التطبيق أو API =====
create or replace function private.doc_files_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare fs jsonb := new.data -> 'files'; o jsonb := '[]'; f jsonb;
begin
  if jsonb_typeof(new.data) is distinct from 'object' or coalesce(fs, 'null') = 'null' then return new; end if;
  if tg_op = 'UPDATE' then
    if fs is not distinct from old.data -> 'files' then return new; end if;
    if jsonb_typeof(old.data -> 'files') = 'array' then o := old.data -> 'files'; end if;
  -- الحفظ فوق سجل موجود (upsert) يُفحص في UPDATE بالمقارنة مع المحفوظ
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  if jsonb_typeof(fs) <> 'array' then raise exception 'المرفقات: قائمة الملفات غير صحيحة' using errcode = '23514', detail = 'file'; end if;
  for f in select e from jsonb_array_elements(fs) e loop
    if jsonb_typeof(f) <> 'object' then raise exception 'المرفقات: قائمة الملفات غير صحيحة' using errcode = '23514', detail = 'file'; end if;
    -- ملف كان محفوظاً بالمحتوى والمكان والصيغة نفسها
    if exists (select 1 from jsonb_array_elements(o) e where jsonb_typeof(e) = 'object' and e -> 'data' is not distinct from f -> 'data'
        and e -> 'path' is not distinct from f -> 'path' and e -> 'type' is not distinct from f -> 'type') then continue; end if;
    if coalesce(f -> 'data', 'null') <> 'null' then
      raise exception 'المرفقات: محتوى الملف لا يُحفظ داخل السجل. ارفعه من «المستندات» صورة أو PDF' using errcode = '23514', detail = 'file';
    end if;
    if not private.doc_path(new.org_id, f ->> 'path') then
      raise exception 'المرفقات: مكان الملف ليس في مخزن هذه المنشأة' using errcode = '23514', detail = 'file';
    end if;
    if coalesce(f -> 'type', 'null') <> 'null' and not private.doc_mime(f ->> 'type') then
      raise exception 'المرفقات: صيغة الملف غير مقبولة، المقبول صور أو PDF' using errcode = '23514', detail = 'file';
    end if;
  end loop;
  return new;
end $$;
-- بعد الختم وقواعد الحالة (a1 وa2)، ولما يصل من المتصفح أو API. دوال الخادم ومحرر SQL (استعادة نسخة) لا يشملهما
drop trigger if exists a3_doc_files on public.records;
create trigger a3_doc_files before insert or update on public.records for each row when (current_user = 'authenticated' and new.col = 'docs') execute function private.doc_files_guard();

-- ===== 2) نقل العقار: الملف المتحقق منه، أو فارغ إن لم يكن =====
create or replace function private.xfer_file(p_org uuid, f jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m text;
begin
  if jsonb_typeof(f) is distinct from 'object' or not starts_with(coalesce(f ->> 'path', ''), p_org::text || '/') then return null; end if;
  if to_regclass('storage.objects') is null then return null; end if;
  -- الصيغة من المخزن نفسه، لا مما كُتب في السجل
  execute 'select lower(metadata ->> ''mimetype'') from storage.objects where bucket_id = ''docs'' and name = $1' into m using f ->> 'path';
  if not private.doc_mime(m) then return null; end if;
  return private.xfer_pick(f, array['id','name','size','path','by','at']) || jsonb_build_object('type', m);
end $$;

-- كما في 038، والتغيير في حلقة ملفات النسخ الموقّعة فقط
create or replace function public.transfer_accept(p_org uuid, p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; m jsonb; d text; np text := gen_random_uuid()::text; nm text := btrim(coalesce(p_name, ''));
  fo text; tn text; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  um jsonb := '{}'; tm jsonb := '{}'; lm jsonb := '{}'; r public.records; x jsonb; nid text; tid text; v numeric; n int; yr text; fs jsonb; f jsonb; nf int := 0; nx int; pt text; pf text;
begin
  t := private.xfer_open(p_org, p_code);
  select a.data into p from public.records a where a.org_id = t.from_org and a.col = 'props' and a.id = t.prop_id;
  m := p->'moved'; d := m->>'date';
  if nm = '' then nm := p->>'name'; end if;
  -- التطبيق يحذف البيانات التجريبية من المنشأة غير التجريبية، فلا تُستلم فيها
  if p ? 'demo' and not (select g.demo from public.organizations g where g.id = p_org) then raise exception 'xfer: demo'; end if;
  if exists (select 1 from public.records a where a.org_id = p_org and a.col = 'props' and btrim(a.data->>'name') = nm
      and coalesce(a.data->'void', 'null'::jsonb) = 'null'::jsonb and not a.data ? 'moved') then raise exception 'xfer: name exists'; end if;
  select g.name into fo from public.organizations g where g.id = t.from_org;
  select g.name into tn from public.organizations g where g.id = p_org;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  who := coalesce(who, '');

  -- العقار، ومعه تاريخ إدارته: من سلّمه ومتى
  insert into public.records (org_id, col, id, data) values (p_org, 'props', np,
    (p - array['id','moved','movedLog','note','notes','created','void','got']) || jsonb_build_object('id', np, 'name', nm,
      'got', jsonb_build_object('from', fo, 'date', d, 'by', who, 'at', at),
      'hist', coalesce(p->'hist', '[]'::jsonb) || jsonb_build_array(jsonb_build_object('org', fo, 'from', p->'got'->>'date', 'to', d))));

  -- الوحدات: كلها إلا المؤرشف وما أُلغي من التقسيم بلا عقد قائم
  for r in select u.* from public.records u where u.org_id = t.from_org and u.col = 'units' and u.data->>'propId' = t.prop_id
      and coalesce(u.data->'void', 'null'::jsonb) = 'null'::jsonb
      and (coalesce(u.data->>'retired', '') in ('', 'false', '0') or exists (select 1 from private.xfer_leases(t.from_org, t.prop_id, d) l where l.data->>'unitId' = u.id)) loop
    um := um || jsonb_build_object(r.id, gen_random_uuid()::text);
  end loop;
  insert into public.records (org_id, col, id, data)
  select p_org, 'units', um->>u.id,
    (u.data - array['id','propId','parentId','link','note','notes','created','dispute','disputes']) || jsonb_build_object('id', um->>u.id, 'propId', np)
      || case when um ? coalesce(u.data->>'parentId', '') then jsonb_build_object('parentId', um->>(u.data->>'parentId')) else '{}' end
      || case when um ? coalesce(u.data->>'link', '') then jsonb_build_object('link', um->>(u.data->>'link')) else '{}' end
      || case when jsonb_typeof(u.data->'dispute') = 'object' then jsonb_build_object('dispute', private.xfer_pick(u.data->'dispute', array['stage','since','caseNo','court','hearing'])) else '{}' end
  from public.records u where u.org_id = t.from_org and u.col = 'units' and um ? u.id;

  -- المستأجرون: من عنده الرقم المدني نفسه يُربط بسجله الموجود ولا تتغير بياناته
  for r in select a.* from public.records a where a.org_id = t.from_org and a.col = 'tenants'
      and a.id in (select l.data->>'tenantId' from private.xfer_leases(t.from_org, t.prop_id, d) l) loop
    tid := null;
    if private.xfer_civil(r.data) is not null then
      select b.id into tid from public.records b where b.org_id = p_org and b.col = 'tenants' and private.xfer_civil(b.data) = private.xfer_civil(r.data)
        and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb order by b.updated_at limit 1;
    end if;
    if tid is null then
      tid := gen_random_uuid()::text;
      insert into public.records (org_id, col, id, data) values (p_org, 'tenants', tid,
        private.xfer_pick(r.data, array['name','civil','phone','nat','kind','work','email','guest','demo']) || jsonb_build_object('id', tid));
    end if;
    tm := tm || jsonb_build_object(r.id, tid);
  end loop;

  -- العقود والحجوزات بأرصدتها يوم التسليم. رقم العقد يبقى كما في الورق، والحجز يأخذ رقماً جديداً لأن أرقامه لا تتكرر
  for r in select l.* from private.xfer_leases(t.from_org, t.prop_id, d) l order by l.data->>'start', l.id loop
    nid := gen_random_uuid()::text; lm := lm || jsonb_build_object(r.id, nid); v := round((t.bal->>r.id)::numeric, 3);
    x := private.xfer_pick(r.data, array['no','start','end','per','rent','deposit','purpose','notes','costs','demo'])
      || jsonb_build_object('id', nid, 'unitId', um->>(r.data->>'unitId'), 'tenantId', coalesce(tm->>(r.data->>'tenantId'), ''), 'created', jsonb_build_object('by', who, 'byId', auth.uid(), 'at', at));
    -- ضريبة الإيجار: نسبتها وتاريخ بدايتها كما في العقد (0.50.0)
    if private.xfer_num(r.data->'tax'->>'r') between 0.01 and 100 then
      x := x || jsonb_build_object('tax', jsonb_build_object('r', private.xfer_num(r.data->'tax'->>'r'), 'from', coalesce(r.data->'tax'->>'from', r.data->>'start')));
    end if;
    -- أسطر الخصم والمبلغ الإضافي السارية (0.59.0)، بلا أسماء موظفي الجهة المسلِّمة
    if jsonb_typeof(r.data->'adj') = 'array' then
      x := x || jsonb_build_object('adj', coalesce((select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to'])) from jsonb_array_elements(r.data->'adj') e where not e ? 'void'), '[]'::jsonb));
    end if;
    if jsonb_typeof(r.data->'bk') = 'object' then x := x || jsonb_build_object('bk', private.xfer_pick(r.data->'bk', array['per','inT','outT'])); end if;
    -- الحجز المستلَم يأخذ حرف الجهة المستلمة ورقمها التالي
    if jsonb_typeof(r.data->'bk') = 'object' and r.data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]+/[0-9]{4}$' then
      yr := right(r.data->>'no', 4);
      perform pg_advisory_xact_lock(hashtextextended(p_org::text || '/bk/' || yr, 0));
      select coalesce(nullif(g.print_cfg->'no'->>'book', ''), 'ح') into pf from public.organizations g where g.id = p_org;
      if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then pf := 'ح'; end if;
      select coalesce(max(substring(b.data->>'no' from ' ([0-9]{1,8})/')::int), 0) + 1 into n from public.records b
        where b.org_id = p_org and b.col = 'leases' and b.data->>'no' ~ ('^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/' || yr || '$');
      x := x || jsonb_build_object('no', pf || ' ' || n || '/' || yr);
    end if;
    if r.data->>'start' < d then x := x || jsonb_build_object('mgFrom', d); end if;
    if v > 0 and m->>'arr' = 'new' then x := x || jsonb_build_object('prevDue', v); end if;
    if v < 0 then x := x || jsonb_build_object('prevPaid', -v); end if;
    if coalesce(r.data->>'depAt', 'us') <> 'us' then x := x || jsonb_build_object('depAt', r.data->>'depAt');
    elsif m->>'dep' is distinct from 'new' and private.xfer_num(r.data->>'deposit') > 0 then x := x || '{"depAt":"prev"}'; end if;
    -- مستحقات إضافية مؤرخة بعد يوم التسليم (ما قبله داخل الرصيد)
    select jsonb_agg(private.xfer_pick(e, array['id','date','amount','desc','src'])) into fs from jsonb_array_elements(case when jsonb_typeof(r.data->'extras') = 'array' then r.data->'extras' else '[]' end) e
      where e->>'date' > d and coalesce(e->'void', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb);
    if fs is not null then x := x || jsonb_build_object('extras', fs); end if;
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'leases', nid, np, x);
  end loop;

  insert into public.records (org_id, col, id, data)
  select p_org, 'maint', a.id, private.xfer_pick(a.data, array['title','cat','status','block','date','demo']) || jsonb_build_object('id', a.id, 'propId', np, 'unitId', coalesce(um->>(a.data->>'unitId'), ''))
  from (select gen_random_uuid()::text as id, b.data from public.records b
    where b.org_id = t.from_org and b.col = 'maint' and b.data->>'propId' = t.prop_id
      and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(b.data->>'status', '') <> 'done') a;

  -- النسخ الموقّعة: السجل الآن، وملفاته ينسخها التطبيق إلى مجلد المستلمة بعد القبول
  for r in select * from private.xfer_docs(t.from_org, t.prop_id, d) loop
    nid := 'l-' || (lm->>(r.data->>'ref')); fs := '[]'; nx := 0;
    for f in select e from jsonb_array_elements(coalesce(r.data->'files', '[]')) e where coalesce(e->'off', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb) loop
      -- 0.62.0: لا يُنسخ إلا ملف موجود فعلاً في مجلد المسلِّمة بالمخزن وصيغته صورة أو PDF. والمحتوى المكتوب داخل السجل لا ينتقل أبداً
      f := private.xfer_file(t.from_org, f);
      if f is null then nx := nx + 1; continue; end if;
      pt := p_org::text || '/' || np || '/' || nid || '/' || gen_random_uuid()::text || case f->>'type' when 'application/pdf' then '.pdf' when 'image/png' then '.png' when 'image/webp' then '.webp' else '.jpg' end;
      insert into private.transfer_files (org_id, prop_id, path_from, path_to) values (p_org, np, f->>'path', pt);
      nf := nf + 1; fs := fs || jsonb_build_array(f || jsonb_build_object('path', pt));
    end loop;
    select l.data into x from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = lm->>(r.data->>'ref');
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'docs', nid, np,
      private.xfer_pick(r.data, array['src','type','code','title','signed','printed','demo']) || jsonb_build_object('id', nid, 'ver', 1, 'ref', x->>'id', 'files', fs,
        'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId', 'created', jsonb_build_object('by', who, 'at', at),
        'snap', coalesce(r.data->'snap', '{}'::jsonb) || jsonb_build_object('no', coalesce(x->>'no', ''), 'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId'),
        'log', jsonb_build_array(jsonb_build_object('t', 'انتقل مع العقار', 'n', 'من ' || fo || case when nx > 0 then ' · ملفات لم تنتقل: ' || nx || ' (ليست صورة أو PDF في مخزن الملفات)' else '' end, 'by', who, 'at', at))));
  end loop;
  if not p ? 'demo' then
    update public.records set data = data - 'demo' where org_id = p_org and data ? 'demo' and (prop_id = np or (col = 'tenants' and id in (select e.value from jsonb_each_text(tm) e)));
  end if;
  if nf > 0 then update public.records set data = jsonb_set(data, '{got,files}', to_jsonb(nf)) where org_id = p_org and col = 'props' and id = np; end if;

  -- المسلِّمة: علامة الاستلام على العقار، وبعدها لا يُتراجع عن التسليم
  update public.records set data = jsonb_set(data, '{moved,acc}', jsonb_build_object('org', tn, 'at', at)) where org_id = t.from_org and col = 'props' and id = t.prop_id;
  update private.prop_transfers set status = 'accepted', to_org = p_org, to_prop = np, done_at = now(), done_by = auth.uid() where id = t.id;
  insert into public.audit_log (org_id, user_id, action, table_name, row_key)
  values (p_org, auth.uid(), 'transfer_in', 'records.props', np), (t.from_org, null, 'transfer_out', 'records.props', t.prop_id);
  return jsonb_build_object('prop', np, 'files', nf);
end $$;

revoke execute on function private.doc_mime(text), private.doc_path(uuid, text), private.doc_files_guard(), private.xfer_file(uuid, jsonb) from public, anon, authenticated;


-- ############################################################################
-- من الملف: 042_member_path.sql
-- ############################################################################

-- 042: إدارة عضويات المنشأة بمسار خادمي واحد (الإصدار 0.63.0، النقطة 7). يُشغَّل بعد 041. آمن للتشغيل أكثر من مرة.
-- لا يغيّر أي عضوية أو دور موجود، ولا علاقة له بتسجيل الدخول. الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.
--
-- قبله: مدير المنشأة يعدّل الدور ويوقف ويزيل من المتصفح في جدول memberships مباشرة، بلا فحص للعقارات ولا حماية لآخر مدير.
-- بعده: كل إضافة أو تعديل أو إيقاف أو إزالة تمر بالدالة private.member_apply، والجدول للقراءة فقط من المتصفح.
-- السجل: الزناد audit_memberships (من 001) يكتب في audit_log من غيّر ومتى والصف قبل وبعد، ويشمل الآن اسم من أضاف.
--
-- للرجوع عنه (يعيد الكتابة المباشرة للمدير):
--   grant insert, update, delete on public.memberships to authenticated;
--   create policy memb_manage on public.memberships for all to authenticated
--     using (private.can_write(org_id, array['manager'])) with check (private.can_write(org_id, array['manager']));

-- القلب الواحد لكل العمليات. op: add أو update أو remove. من يطلب هو auth.uid() دائماً ولا يُؤخذ من الطلب
create or replace function private.member_apply(op text, p_org uuid, p_user uuid, p_role text, p_active boolean, p_props uuid[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); cur public.memberships; props uuid[] := '{}'; stay boolean; out_id uuid;
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  -- تغييرات المنشأة الواحدة تنتظر بعضها، فلا يزيل مديران أحدهما الآخر في اللحظة نفسها. والفحوص كلها بعد القفل
  perform 1 from public.organizations o where o.id = p_org for no key update;
  -- الإضافة وحدها متاحة أيضاً للدعم الفني، بإذن «تحكم كامل» ساري من المنشأة
  if private.my_role(p_org) is distinct from 'manager'
     and not (op = 'add' and coalesce(private.support_level(p_org) = 'full', false)) then
    raise exception 'هذا لمدير المنشأة فقط' using errcode = '42501';
  end if;
  if not private.org_writable(p_org) then raise exception 'الحساب للقراءة فقط، لا يمكن تغيير المستخدمين' using errcode = '42501'; end if;
  if exists (select 1 from public.profiles p where p.id = p_user and p.is_super_admin) then
    raise exception 'هذا حساب صاحب النظام، ولا يُضاف إلى منشأة ولا يُدار من داخلها' using errcode = '42501';
  end if;

  select * into cur from public.memberships m where m.org_id = p_org and m.user_id = p_user for update;
  if op = 'add' then
    if cur.id is not null then raise exception 'هذا المستخدم موجود في المنشأة' using errcode = '23505'; end if;
  elsif cur.id is null or cur.role = 'tenant' then
    raise exception 'المستخدم ليس في منشأتك';
  end if;

  if op <> 'remove' then
    if p_role is null or p_role not in ('manager','accountant','maint','guard','viewer') then raise exception 'اختر الدور'; end if;
    if p_active is null then raise exception 'اختر الحالة'; end if;
    -- العقارات للحارس والمندوب فقط، وكلها من عقارات المنشأة نفسها
    if p_role = 'guard' then
      select coalesce(array_agg(distinct x), '{}') into props from unnest(p_props) x where x is not null;
      if cardinality(props) = 0 then raise exception 'اختر عقاراً واحداً على الأقل للحارس أو المندوب'; end if;
      if exists (select 1 from unnest(props) x where not exists (
          select 1 from public.records r where r.org_id = p_org and r.col = 'props' and r.id = x::text)) then
        raise exception 'أحد العقارات المختارة ليس من عقارات منشأتك';
      end if;
    end if;
  end if;

  if op <> 'add' and cur.role = 'manager' then
    stay := op = 'update' and p_role = 'manager' and p_active;
    if not stay then
      if cur.active and not exists (select 1 from public.memberships m
          where m.org_id = p_org and m.role = 'manager' and m.active and m.id <> cur.id) then
        raise exception 'هذا آخر مدير في المنشأة، فلا يمكن إزالته أو إيقافه أو تغيير دوره. عيّن مديراً آخر أولاً';
      end if;
      if p_user = me then raise exception 'لا يمكنك إزالة نفسك أو إيقافها أو تغيير دورك. يفعلها مدير آخر'; end if;
    end if;
  end if;

  if op = 'add' then
    insert into public.memberships(org_id, user_id, role, active, prop_ids) values (p_org, p_user, p_role, p_active, props) returning id into out_id;
  elsif op = 'remove' then
    delete from public.memberships where id = cur.id returning id into out_id;
  -- الحفظ بلا تغيير لا يكتب سطراً في السجل
  elsif (cur.role, cur.active) is distinct from (p_role, p_active) or not (cur.prop_ids @> props and cur.prop_ids <@ props) then
    update public.memberships set role = p_role, active = p_active, prop_ids = props where id = cur.id returning id into out_id;
  end if;
  return out_id;
end $$;
revoke execute on function private.member_apply(text, uuid, uuid, text, boolean, uuid[]) from public, anon, authenticated;

-- تعديل الدور أو العقارات المخصصة، والإيقاف والتفعيل: يستدعيها المتصفح. تعيد «صح» إن تغيّر شيء
create or replace function public.member_update(p_org uuid, p_user uuid, p_role text, p_active boolean, p_props uuid[] default '{}') returns boolean
language sql security definer set search_path = '' as $$
  select private.member_apply('update', p_org, p_user, p_role, p_active, p_props) is not null $$;

-- الإزالة من المنشأة: يستدعيها المتصفح
create or replace function public.member_remove(p_org uuid, p_user uuid) returns boolean
language sql security definer set search_path = '' as $$
  select private.member_apply('remove', p_org, p_user, null, null, null) is not null $$;

-- الإضافة: تستدعيها دالة الخادم accounts وحدها بعد إنشاء حساب الدخول، وتمرّر من طلبها بعد التحقق من جلسته
create or replace function public.member_add(p_by uuid, p_org uuid, p_user uuid, p_role text, p_props uuid[] default '{}') returns uuid
language plpgsql security definer set search_path = '' as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(p_by::text, ''), true);
  return private.member_apply('add', p_org, p_user, p_role, true, p_props);
end $$;

revoke execute on function public.member_update(uuid, uuid, text, boolean, uuid[]), public.member_remove(uuid, uuid) from public, anon;
grant execute on function public.member_update(uuid, uuid, text, boolean, uuid[]), public.member_remove(uuid, uuid) to authenticated;
revoke execute on function public.member_add(uuid, uuid, uuid, text, uuid[]) from public, anon, authenticated;
grant execute on function public.member_add(uuid, uuid, uuid, text, uuid[]) to service_role;

-- إغلاق الكتابة المباشرة من المتصفح، حتى للمدير. القراءة (memb_read) كما هي
drop policy if exists memb_manage on public.memberships;
revoke insert, update, delete on public.memberships from anon, authenticated;

notify pgrst, 'reload schema';


-- ############################################################################
-- من الملف: 043_staff_scope.sql
-- ############################################################################

-- 043: نطاق كل موظف على الخادم (الإصدار 0.64.0، النقطة 8، الأمر الأول). يُشغَّل بعد 042، وآمن للتشغيل أكثر من مرة.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.
--
-- ما يفعله:
--   1) لكل موظف نطاق: «كل العقارات» أو عقارات محددة، للمحاسب والصيانة والمشاهد كما كان للحارس. الموظف الموجود يبقى على كل العقارات.
--   2) الحارس: مستأجرو عقود عقاراته وحدهم، وسندات قبض فقط. الصيانة: طلبات عقاراتها، وهاتف مستأجر الوحدة التي عليها طلب مفتوح فقط.
--   3) عقار السجل يحسبه الخادم من الوحدة أو العقد أو السند، ولا يُؤخذ بما يرسله المتصفح.
--   4) رقم هوية المستأجر ينتقل إلى جدول محمي، ويبقى في سجله آخر 4 أرقام. والكامل للمدير ولمن يمنحه المدير.
--   5) ملفات العقود والهويات والمستندات الموقّعة للمدير ولمن يمنحه المدير.
-- ما يغيّره في البيانات الموجودة: خانة civil في سجل المستأجر فقط (النقطة 4)، والرقم الكامل محفوظ في private.tenant_ids.
-- تغيير في واجهة الخادم: member_update وmember_add لهما خانتان جديدتان اختياريتان (p_all وp_perms)، وmaint_contacts تعيد أقل من قبل،
--   ودالتان جديدتان للقراءة: my_access وtenant_ids.
--
-- لإرجاع الأرقام كاملة إلى سجلات المستأجرين قبل الرجوع عن هذا الملف:
--   drop trigger tenant_id_seal on public.records;
--   update public.records r set data = jsonb_set(r.data, '{civil}', to_jsonb(t.civil)) from private.tenant_ids t
--     where r.col = 'tenants' and r.org_id = t.org_id and r.id = t.tenant_id;

-- ===== 1) نطاق العضوية وما مُنح لها =====
do $$ begin
  if not exists (select 1 from pg_attribute where attrelid = 'public.memberships'::regclass and attname = 'all_props' and not attisdropped) then
    alter table public.memberships add column all_props boolean not null default false;
    -- مرة واحدة: كل موظف موجود كان يرى كل العقارات، فيبقى كذلك حتى يحدد له المدير
    update public.memberships set all_props = true where role in ('manager','accountant','maint','viewer') and cardinality(prop_ids) = 0;
  end if;
end $$;
-- ما يمنحه المدير فوق دور الموظف: {"ids": true} رقم الهوية الكامل، {"docs": true} المستندات الموقّعة وملفات العقود والهويات
alter table public.memberships add column if not exists perms jsonb not null default '{}';

create or replace function private.perm_of(m public.memberships, k text) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(m.role = 'manager' or (m.role in ('accountant','viewer','guard') and m.perms -> k = 'true'), false)
$$;
create or replace function private.sees_all(m public.memberships) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(m.role = 'manager' or (m.role in ('accountant','maint','viewer') and m.all_props), false)
$$;
create or replace function private.sees_prop(m public.memberships, prop text) returns boolean
language sql immutable set search_path = '' as $$
  select private.sees_all(m) or coalesce(m.role in ('accountant','maint','viewer','guard') and prop = any(m.prop_ids::text[]), false)
$$;

-- ما يحتاجه التطبيق عن صلاحيتي الآن: يُسأل دورياً، فيسري تغيير المدير دون خروج ودخول
create or replace function public.my_access(p_org uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('role', m.role, 'all', private.sees_all(m), 'props', to_jsonb(m.prop_ids),
    'ids', private.perm_of(m, 'ids'), 'docs', private.perm_of(m, 'docs'))
  from private.my_membership(p_org) m where m.id is not null
$$;
revoke execute on function public.my_access(uuid) from public, anon;
grant execute on function public.my_access(uuid) to authenticated;

-- ===== 2) عقار السجل من الخادم =====
-- الوحدة تحدد عقار العقد والطلب، والعقد يحدد عقار السند، والعقد أو السند يحددان عقار مستندهما
create or replace function private.rec_prop(o uuid, c text, i text, d jsonb, was text) returns text
language plpgsql volatile security definer set search_path = '' as $$
declare u text := nullif(d ->> 'unitId', ''); p text; l text := nullif(d ->> 'leaseId', '');
begin
  if c = 'props' then return i; elsif c = 'tenants' then return null; end if;
  if c = 'docs' and d ->> 'src' in ('l','t') then
    select r.prop_id into p from public.records r where r.org_id = o and r.col = case d ->> 'src' when 'l' then 'leases' else 'txns' end and r.id = d ->> 'ref';
  elsif c = 'txns' and l is not null then
    select r.prop_id into p from public.records r where r.org_id = o and r.col = 'leases' and r.id = l;
  end if;
  if p is null and c <> 'units' and u is not null then
    select r.prop_id into p from public.records r where r.org_id = o and r.col = 'units' and r.id = u;
  end if;
  return coalesce(p, nullif(d ->> 'propId', ''), was);
end $$;
revoke execute on function private.rec_prop(uuid, text, text, jsonb, text) from public, anon, authenticated;

create or replace function private.rec_stamp() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and (new.org_id <> old.org_id or new.col <> old.col or new.id <> old.id) then
    raise exception 'record key cannot change';
  end if;
  new.updated_at := now(); new.updated_by := auth.uid();
  new.prop_id := private.rec_prop(new.org_id, new.col, new.id, new.data, new.prop_id);
  return new;
end $$;

-- ===== 3) القراءة =====
create or replace function private.rec_read(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.support_level(org) is not null or coalesce((select case
      when m.role = 'manager' then true
      when m.role in ('accountant','viewer') then private.sees_prop(m, prop)
      when m.role = 'maint' then c in ('props','units','maint','txns') and private.sees_prop(m, prop)
      when m.role = 'guard' then c <> 'tenants' and private.sees_prop(m, prop)
      else false end
    from private.my_membership(org) m), false)
$$;

-- منشآت يقرأ فيها كل شيء بلا استثناء: المدير وإذن الدعم
create or replace function private.read_all_orgs() returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(x.org), '{}') from (
    select m.org_id as org from public.memberships m where m.user_id = auth.uid() and private.my_role(m.org_id) = 'manager'
    union
    select g.org_id from public.support_grants g where private.is_super_admin() and private.support_level(g.org_id) is not null
  ) x
$$;
-- منشآت دوري فيها أحد الأدوار ونطاقي كل العقارات
create or replace function private.wide_orgs(roles text[]) returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(m.org_id), '{}') from public.memberships m join public.organizations o on o.id = m.org_id
  where m.user_id = auth.uid() and m.active and o.status <> 'suspended' and m.role = any(roles) and private.sees_all(m)
$$;
-- عقاراتي المسندة بصيغة «المنشأة/العقار» حيث دوري أحد الأدوار
create or replace function private.scope_props(roles text[]) returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(m.org_id::text || '/' || p), '{}') from public.memberships m join public.organizations o on o.id = m.org_id
  cross join unnest(m.prop_ids::text[]) p
  where m.user_id = auth.uid() and m.active and o.status <> 'suspended' and m.role = any(roles) and not private.sees_all(m)
$$;
-- منشآت مُنحت فيها رقم الهوية الكامل
create or replace function private.ids_orgs() returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(m.org_id), '{}') from public.memberships m join public.organizations o on o.id = m.org_id
  where m.user_id = auth.uid() and m.active and o.status <> 'suspended' and private.perm_of(m, 'ids')
$$;
-- مستأجرو عقود عقاراتي المسندة، «المنشأة/المستأجر»
create or replace function private.scope_tenants() returns setof text
language sql stable security definer set search_path = '' as $$
  select distinct l.org_id::text || '/' || (l.data ->> 'tenantId') from public.memberships m
  join public.organizations o on o.id = m.org_id and o.status <> 'suspended'
  join public.records l on l.org_id = m.org_id and l.col = 'leases' and l.prop_id = any(m.prop_ids::text[])
  where m.user_id = auth.uid() and m.active and m.role in ('accountant','viewer','guard') and not private.sees_all(m) and l.data ->> 'tenantId' <> ''
$$;
-- من له عقد في أي عقار بمنشآت نطاقي فيها محدود: المستأجر الذي أضفته يظهر لي حتى يصير له عقد، ثم يتبع عقاره
create or replace function private.leased_tenants() returns setof text
language sql stable security definer set search_path = '' as $$
  select distinct l.org_id::text || '/' || (l.data ->> 'tenantId') from public.memberships m
  join public.records l on l.org_id = m.org_id and l.col = 'leases'
  where m.user_id = auth.uid() and m.active and m.role = 'accountant' and not private.sees_all(m) and l.data ->> 'tenantId' <> ''
$$;
create or replace function private.new_orgs() returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(m.org_id), '{}') from public.memberships m join public.organizations o on o.id = m.org_id
  where m.user_id = auth.uid() and m.active and o.status <> 'suspended' and m.role = 'accountant'
$$;
revoke execute on function private.wide_orgs(text[]), private.scope_props(text[]), private.ids_orgs(), private.scope_tenants(), private.leased_tenants(), private.new_orgs() from public, anon;
grant execute on function private.wide_orgs(text[]), private.scope_props(text[]), private.ids_orgs(), private.scope_tenants(), private.leased_tenants(), private.new_orgs(), private.read_all_orgs() to authenticated;

-- كل (select …) يُحسب مرة واحدة في الطلب لا لكل سجل (013)
drop policy if exists rec_select on public.records;
create policy rec_select on public.records for select to authenticated using (
  org_id = any ((select private.read_all_orgs())::uuid[])
  -- المحاسب والمشاهد. النموذج الورقي نصه فيه رقم الهوية: لمن مُنح الهويات أو لمن أنشأه
  or (col <> 'tenants' and (org_id = any ((select private.wide_orgs('{accountant,viewer}'))::uuid[])
        or (org_id::text || '/' || prop_id) = any ((select private.scope_props('{accountant,viewer}'))::text[]))
      and (col <> 'docs' or not data ? 'paras' or org_id = any ((select private.ids_orgs())::uuid[]) or data -> 'created' ->> 'byId' = (select auth.uid())::text))
  -- الحارس: سندات القبض وما على عقد (رد التأمين)، ومستندات السندات فقط
  or ((org_id::text || '/' || prop_id) = any ((select private.scope_props('{guard}'))::text[])
      and (col in ('props','units','leases','maint') or (col = 'txns' and (data ->> 'kind' = 'in' or coalesce(data ->> 'leaseId', '') <> '')) or (col = 'docs' and data ->> 'src' = 't')))
  -- الصيانة
  or ((org_id = any ((select private.wide_orgs('{maint}'))::uuid[]) or (org_id::text || '/' || prop_id) = any ((select private.scope_props('{maint}'))::text[]))
      and (col in ('props','units','maint') or (col = 'txns' and data ->> 'kind' = 'out' and data ->> 'cat' = 'صيانة')))
  -- المستأجرون
  or (col = 'tenants' and (org_id = any ((select private.wide_orgs('{accountant,viewer}'))::uuid[])
      or (org_id::text || '/' || id) in (select private.scope_tenants())
      or (org_id = any ((select private.new_orgs())::uuid[]) and data -> 'created' ->> 'byId' = (select auth.uid())::text
          and (org_id::text || '/' || id) not in (select private.leased_tenants()))))
);

-- ===== 4) الكتابة =====
create or replace function private.rec_write(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) in ('edit','full'), false) or coalesce((select case
      when m.role = 'manager' then true
      when m.role = 'accountant' then c = 'tenants' or (c in ('leases','txns','maint','docs') and private.sees_prop(m, prop))
      when m.role = 'maint' then c in ('maint','txns') and private.sees_prop(m, prop)
      when m.role = 'guard' then c = 'tenants' or (c in ('txns','docs') and private.sees_prop(m, prop))
      else false end
    from private.my_membership(org) m), false))
$$;

-- شرط القراءة يُطبَّق مع التعديل أيضاً (سياسة rec_select)، فلا يُكرر هنا
drop policy if exists rec_update on public.records;
create policy rec_update on public.records for update to authenticated
  using (private.rec_write(org_id, col, prop_id)) with check (private.rec_write(org_id, col, prop_id));

-- هل المستأجر في نطاقي؟ p_new: ويُقبل من لا عقد له إن كان جديداً أو أضفته أنا (للمحاسب)
create or replace function private.tenant_ok(m public.memberships, tid text, p_new boolean) returns boolean
language sql volatile security definer set search_path = '' as $$
  select private.sees_all(m)
    or exists (select 1 from public.records l where l.org_id = m.org_id and l.col = 'leases' and l.data ->> 'tenantId' = tid and l.prop_id = any(m.prop_ids::text[]))
    or (p_new and m.role = 'accountant'
      and not exists (select 1 from public.records l where l.org_id = m.org_id and l.col = 'leases' and l.data ->> 'tenantId' = tid)
      and not exists (select 1 from public.records t where t.org_id = m.org_id and t.col = 'tenants' and t.id = tid and t.data -> 'created' ->> 'byId' is distinct from m.user_id::text))
$$;
revoke execute on function private.tenant_ok(public.memberships, text, boolean) from public, anon, authenticated;
create index if not exists records_lease_tenant on public.records (org_id, (data->>'tenantId')) where col = 'leases';

-- يمر عليه كل حفظ من موظف غير المدير، بعد rec_stamp (الأسماء تحدد الترتيب)، فالعقار هنا هو ما حسبه الخادم
create or replace function private.rec_scope_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare m public.memberships; d jsonb := new.data; k text; t text; lt text;
begin
  select * into m from private.my_membership(new.org_id);
  if m.id is null or m.role in ('manager','tenant') then return new; end if;
  if new.col = 'tenants' then
    if not private.tenant_ok(m, new.id, true) then raise exception 'هذا المستأجر ليس في عقاراتك المسندة' using errcode = '42501'; end if;
    return new;
  end if;
  -- من يرى كل العقارات تكفيه فحوص الروابط في 039 و040
  if private.sees_all(m) then return new; end if;
  -- الرابط يجب أن يكون موجوداً ليُعرف عقاره. الناقص رمزه 23503 فيعيد التطبيق إرساله بعد وصول السجل المرتبط
  foreach k in array case new.col when 'leases' then '{unitId}' when 'txns' then '{leaseId,unitId}' when 'maint' then '{unitId}' when 'docs' then '{ref,unitId}' else '{}' end::text[] loop
    t := nullif(d ->> k, '');
    if t is null or (k = 'ref' and coalesce(d ->> 'src', '') not in ('l','t')) then continue; end if;
    select r.prop_id into lt from public.records r where r.org_id = new.org_id and r.id = t
      and r.col = case k when 'unitId' then 'units' when 'leaseId' then 'leases' else case d ->> 'src' when 'l' then 'leases' else 'txns' end end;
    if not found then raise exception 'السجل المرتبط غير موجود' using errcode = '23503'; end if;
    if lt is distinct from new.prop_id then raise exception 'الوحدة أو العقد في عقار آخر غير عقار السجل' using errcode = '42501'; end if;
  end loop;
  if coalesce(d ->> 'propId', '') not in ('', coalesce(new.prop_id, '')) then
    raise exception 'العقار المكتوب ليس عقار الوحدة أو العقد' using errcode = '42501';
  end if;
  if not private.sees_prop(m, new.prop_id) then
    raise exception 'هذا السجل في عقار غير مسند إليك' using errcode = '42501';
  end if;
  t := nullif(d ->> 'tenantId', '');
  if t is not null and new.col in ('leases','txns','docs') then
    lt := null;
    if new.col = 'txns' and coalesce(d ->> 'leaseId', '') <> '' then
      select r.data ->> 'tenantId' into lt from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id = d ->> 'leaseId';
    end if;
    if t is distinct from lt and not private.tenant_ok(m, t, new.col = 'leases') then
      raise exception 'هذا المستأجر ليس في عقاراتك المسندة' using errcode = '42501';
    end if;
  end if;
  if m.role = 'guard' then
    if new.col = 'txns' and (d ->> 'kind' is distinct from 'in' or (tg_op = 'UPDATE' and old.data ->> 'kind' is distinct from 'in')) then
      raise exception 'الحارس يسجّل سندات القبض فقط، وسند الصرف للمدير أو المحاسب' using errcode = '42501';
    elsif new.col = 'docs' and d ->> 'src' is distinct from 't' then
      raise exception 'الحارس يرفع مستندات سندات القبض فقط' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;
revoke execute on function private.rec_scope_guard() from public, anon, authenticated;
drop trigger if exists rec_zscope on public.records;
create trigger rec_zscope before insert or update on public.records for each row when (current_user = 'authenticated') execute function private.rec_scope_guard();

-- ===== 5) رقم الهوية في جدول محمي =====
create table if not exists private.tenant_ids (
  org_id    uuid not null references public.organizations(id) on delete cascade,
  tenant_id text not null,
  civil     text not null check (length(civil) between 1 and 40),
  by_id     uuid,
  at        timestamptz not null default now(),
  primary key (org_id, tenant_id)
);
alter table private.tenant_ids enable row level security;
revoke all on private.tenant_ids from public, anon, authenticated;

-- آخر 4 أرقام. والجواز يبقى حرفه الأول ليُعرف أنه جواز
create or replace function private.id_mask(c text) returns text
language sql immutable set search_path = '' as $$
  select case when c ~ '^[A-Za-z]' then upper(left(c, 1)) else '' end || '••••' || case when length(c) > 5 then right(c, 4) else '' end
$$;

-- يعمل بعد فحوص الحفظ كلها. والمخفي الراجع كما هو لا يغيّر الرقم المحفوظ
create or replace function private.tenant_id_seal() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c text := coalesce(new.data ->> 'civil', ''); s text;
begin
  if jsonb_typeof(new.data) is distinct from 'object' then return new; end if;
  if strpos(c, '•') > 0 then
    select t.civil into s from private.tenant_ids t where t.org_id = new.org_id and t.tenant_id = new.id;
    new.data := case when s is null then new.data - 'civil' else new.data || jsonb_build_object('civil', private.id_mask(s)) end;
  elsif c = '' then
    delete from private.tenant_ids t where t.org_id = new.org_id and t.tenant_id = new.id;
  elsif length(c) <= 40 then
    insert into private.tenant_ids as t (org_id, tenant_id, civil, by_id) values (new.org_id, new.id, c, auth.uid())
      on conflict (org_id, tenant_id) do update set civil = excluded.civil, by_id = excluded.by_id, at = now() where t.civil <> excluded.civil;
    new.data := new.data || jsonb_build_object('civil', private.id_mask(c));
  end if;
  return new;
end $$;
drop trigger if exists tenant_id_seal on public.records;
create trigger tenant_id_seal before insert or update on public.records for each row when (new.col = 'tenants') execute function private.tenant_id_seal();

create or replace function private.tenant_id_drop() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from private.tenant_ids t where t.org_id = old.org_id and t.tenant_id = old.id; return null;
end $$;
drop trigger if exists tenant_id_drop on public.records;
create trigger tenant_id_drop after delete on public.records for each row when (old.col = 'tenants') execute function private.tenant_id_drop();
revoke execute on function private.tenant_id_seal(), private.tenant_id_drop(), private.id_mask(text) from public, anon, authenticated;

-- الأرقام الكاملة {المستأجر: الرقم} لمن يحق له، ولمستأجري نطاقه فقط. ولغيره قائمة فارغة
create or replace function public.tenant_ids(p_org uuid, p_ids text[] default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m public.memberships; r jsonb;
begin
  select * into m from private.my_membership(p_org);
  if not (private.perm_of(m, 'ids') or private.support_level(p_org) is not null) then return '{}'; end if;
  select jsonb_object_agg(t.tenant_id, t.civil) into r from private.tenant_ids t
    where t.org_id = p_org and (p_ids is null or t.tenant_id = any(p_ids))
      and (private.support_level(p_org) is not null or private.sees_all(m) or p_org::text || '/' || t.tenant_id in (select private.scope_tenants())
        or (m.role = 'accountant' and exists (select 1 from public.records x where x.org_id = p_org and x.col = 'tenants' and x.id = t.tenant_id and x.data -> 'created' ->> 'byId' = m.user_id::text)
          and p_org::text || '/' || t.tenant_id not in (select private.leased_tenants())));
  return coalesce(r, '{}');
end $$;
revoke execute on function public.tenant_ids(uuid, text[]) from public, anon;
grant execute on function public.tenant_ids(uuid, text[]) to authenticated;

-- نقل الأرقام الموجودة: الزناد أعلاه يحفظ الكامل ويترك المخفي
update public.records set data = data where col = 'tenants' and coalesce(data ->> 'civil', '') <> '' and strpos(data ->> 'civil', '•') = 0;

-- ===== 6) ملفات المستندات =====
-- المسار: المنشأة/العقار (أو _)/المستند أو السند/الملف. من غير صلاحية «docs»: صور الإيصالات، ومرفقات ما لم يُوقَّع من غير العقود والهويات، وما رفعه بنفسه حتى يُعتمد
create or replace function private.doc_file_read(p text, own boolean default false) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare a text[] := string_to_array(p, '/'); o uuid; m public.memberships; d jsonb;
begin
  if array_length(a, 1) < 4 or not pg_input_is_valid(a[1], 'uuid') then return false; end if;
  o := a[1]::uuid;
  if private.support_level(o) is not null then return true; end if;
  select * into m from private.my_membership(o);
  if m.id is null then return false; elsif m.role = 'manager' then return true; end if;
  if a[2] = '_' and a[3] = 'print' then return m.role <> 'tenant'; end if;  -- صور ترويسة الطباعة
  -- صور البيانات التجريبية واحدة لكل نوع مستند، واسم الملف هو النوع
  if a[2] = '_' and a[3] = 'demo' and m.role in ('accountant','viewer') then
    return private.perm_of(m, case when a[4] like 'id.%' then 'ids' else 'docs' end) or a[4] ~ '^(receipt|license|insurance|mcontract|municipal)\.';
  end if;
  if m.role not in ('accountant','viewer','guard') or not private.sees_prop(m, nullif(a[2], '_')) then return false; end if;
  select r.data into d from public.records r where r.org_id = o and r.col = 'docs' and r.id = a[3];
  if not found then
    return exists (select 1 from public.records r where r.org_id = o and r.col = 'txns' and r.id = a[3] and private.sees_prop(m, r.prop_id) and (m.role <> 'guard' or r.data ->> 'kind' = 'in'));
  end if;
  if m.role = 'guard' and d ->> 'src' is distinct from 't' then return false; end if;
  -- من رفع الملف يراجع وضوحه قبل اعتماده
  if own and coalesce(d -> 'signed', 'null') = 'null' then return true; end if;
  if d ->> 'type' = 'id' and not private.perm_of(m, 'ids') then return false; end if;
  return private.perm_of(m, 'docs') or (coalesce(d -> 'signed', 'null') = 'null'
    and (d ->> 'type' in ('receipt','voucher','license','insurance','mcontract','municipal') or (d ->> 'type' = 'other' and d -> 'created' ->> 'byId' = m.user_id::text)));
end $$;
revoke execute on function private.doc_file_read(text, boolean) from public, anon;
grant execute on function private.doc_file_read(text, boolean) to authenticated;
do $$ begin
  if to_regclass('storage.objects') is null then return; end if;
  execute 'drop policy if exists docs_read on storage.objects';
  execute $p$create policy docs_read on storage.objects for select to authenticated using (bucket_id = 'docs' and private.doc_file_read(name, owner_id = (select auth.uid())::text))$p$;
end $$;

-- ===== 7) هاتف المستأجر للصيانة: الوحدة التي عليها طلب مفتوح في عقاراته فقط =====
create or replace function public.maint_contacts(p_org uuid) returns table (unit_id text, name text, phone text)
language plpgsql stable security definer set search_path = '' as $$
declare d text := (now() at time zone 'Asia/Kuwait')::date::text; m public.memberships;
begin
  select * into m from private.my_membership(p_org);
  if m.role is distinct from 'maint' then raise exception 'not allowed' using errcode = '42501'; end if;
  return query
    with q as (select distinct x.data ->> 'unitId' as u from public.records x where x.org_id = p_org and x.col = 'maint' and private.sees_prop(m, x.prop_id)
      and coalesce(x.data ->> 'status', '') <> 'done' and coalesce(x.data -> 'void', 'null') = 'null' and x.data ->> 'unitId' <> '')
    select l.data ->> 'unitId', t.data ->> 'name', t.data ->> 'phone'
    from public.records l join public.records t on t.org_id = l.org_id and t.col = 'tenants' and t.id = l.data ->> 'tenantId'
    where l.org_id = p_org and l.col = 'leases' and coalesce(l.data -> 'void', 'null') = 'null'
      and l.data ->> 'start' <= d and (coalesce(l.data ->> 'end', '') = '' or l.data ->> 'end' >= d)
      -- عقد الوحدة نفسها، أو عقد الشقة الأم إن كان الطلب على وحدة فرعية
      and l.data ->> 'unitId' in (select q.u from q union select u.data ->> 'parentId' from public.records u join q on q.u = u.id where u.org_id = p_org and u.col = 'units');
end $$;

-- ===== 8) إشعارات الأجهزة: كل موظف لعقاراته فقط =====
create or replace function private.push_to(p_org uuid, p_kind text) returns table(user_id uuid, props text[], org_name text)
language sql stable set search_path = '' as $$
  select m.user_id, case when not private.sees_all(m) then m.prop_ids::text[] end,
    case when (select count(*) from public.memberships x where x.user_id = m.user_id and x.active) > 1 then o.name end
  from public.memberships m join public.organizations o on o.id = m.org_id and o.status <> 'suspended'
  where m.org_id = p_org and m.active
    and (m.role in ('manager','accountant','viewer') or (m.role = 'guard' and p_kind = 'late') or (m.role = 'maint' and p_kind = 'mnt'))
    and exists (select 1 from public.account_push a join auth.sessions s on s.id = a.session_id where a.user_id = m.user_id and p_kind = any(a.events))
$$;
create or replace function private.push_daily() returns void language plpgsql security definer set search_path = '' as $$
declare g record; today date := (now() at time zone 'Asia/Kuwait')::date;
begin
  for g in select distinct m.org_id org from public.memberships m join public.account_push a on a.user_id = m.user_id where m.active loop
    begin
      with x as materialized (select l.lease || ':' || l.due k, l.prop, private.push_unit(g.org, l.unit, l.prop) t from private.push_late(g.org, today - 9, today - 3) l where l.due is not null),
      y as (select u.user_id, u.org_name, x.k, x.t from private.push_to(g.org, 'late') u join x on u.props is null or x.prop = any(u.props)
        where not exists (select 1 from public.push_queue q where q.user_id = u.user_id and q.ref = 'late:' || x.k)),
      z as (select y.user_id, y.org_name, count(*)::int n, (array_agg(y.t order by y.t))[1:3] ts, min(y.k) k from y group by 1, 2),
      -- صفوف «مرسلة» لكل عقد حتى لا يتكرر، وصف واحد يُرسل
      i as (insert into public.push_queue(user_id, kind, title, ref, sent_at) select y.user_id, 'late', '', 'late:' || y.k, now() from y on conflict do nothing)
      insert into public.push_queue(user_id, kind, title, body, ref)
      select z.user_id, 'late', 'إيجار متأخر: ' || private.push_cnt(z.n, 'عقد واحد', 'عقدان', 'عقود', 'عقداً') || coalesce(' · ' || z.org_name, ''),
        array_to_string(z.ts, '، ') || case when z.n > 3 then ' و' || (z.n - 3) || ' غيرها' else '' end, 'day:late:' || g.org || ':' || today from z on conflict do nothing;

      with x as materialized (select r.id || ':' || (r.data->>'end') || case when e.d - today <= 7 then ':7' else ':30' end k, u.data->>'propId' prop, private.push_unit(g.org, r.data->>'unitId', u.data->>'propId') t
        from public.records r cross join lateral (select private.push_day(r.data->>'end') d) e
        join public.records u on u.org_id = g.org and u.col = 'units' and u.id = r.data->>'unitId'
        join public.records p on p.org_id = g.org and p.col = 'props' and p.id = u.data->>'propId' and coalesce(p.data->>'void', '') in ('', 'false') and coalesce(private.push_day(p.data->'moved'->>'date'), today + 1) > today
        where r.org_id = g.org and r.col = 'leases' and coalesce(r.data->>'void', '') in ('', 'false') and jsonb_typeof(r.data->'bk') is distinct from 'object'
          and coalesce(r.data->'moved'->>'sw', '') in ('', 'false') and (e.d between today and today + 7 or e.d between today + 24 and today + 30)),
      y as (select u.user_id, u.org_name, x.k, x.t from private.push_to(g.org, 'end') u join x on u.props is null or x.prop = any(u.props)
        where not exists (select 1 from public.push_queue q where q.user_id = u.user_id and q.ref = 'end:' || x.k)),
      z as (select y.user_id, y.org_name, count(*)::int n, (array_agg(y.t order by y.t))[1:3] ts from y group by 1, 2),
      i as (insert into public.push_queue(user_id, kind, title, ref, sent_at) select y.user_id, 'end', '', 'end:' || y.k, now() from y on conflict do nothing)
      insert into public.push_queue(user_id, kind, title, body, ref)
      select z.user_id, 'end', 'ينتهي قريباً: ' || private.push_cnt(z.n, 'عقد واحد', 'عقدان', 'عقود', 'عقداً') || coalesce(' · ' || z.org_name, ''),
        array_to_string(z.ts, '، ') || case when z.n > 3 then ' و' || (z.n - 3) || ' غيرها' else '' end, 'day:end:' || g.org || ':' || today from z on conflict do nothing;
    exception when others then raise warning 'push_daily %: %', g.org, sqlerrm; end;
  end loop;
end $$;
create or replace function private.push_maint() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from n where n.col = 'maint') then return null; end if;
  begin
    insert into public.push_queue(user_id, kind, title, body, ref)
    select g.user_id, 'mnt', case when g.c = 1 then 'طلب صيانة جديد' else 'صيانة: ' || private.push_cnt(g.c, '', 'طلبان جديدان', 'طلبات جديدة', 'طلباً جديداً') end || coalesce(' · ' || g.org_name, ''),
      case when g.c = 1 then concat_ws(' · ', nullif(g.title, ''), nullif(private.push_unit(g.org, g.uid, g.pid), '')) else '' end, 'mnt:' || g.org || ':' || g.id
    from (select o.org_id org, u.user_id, u.org_name, count(*)::int c, min(n.id) id, left(min(n.data->>'title'), 80) title, min(n.data->>'unitId') uid, min(n.prop_id) pid
      from (select distinct n.org_id from n where n.col = 'maint') o cross join lateral private.push_to(o.org_id, 'mnt') u
      join n on n.org_id = o.org_id and n.col = 'maint' and coalesce(n.data->>'status', '') <> 'done' and coalesce(n.data->>'void', '') in ('', 'false') and (u.props is null or n.prop_id = any(u.props))
      where u.user_id is distinct from auth.uid() group by 1, 2, 3) g on conflict do nothing;
  exception when others then raise warning 'push_maint: %', sqlerrm; end;
  return null;
end $$;

-- ===== 9) نقل العقار: المطابقة والنسخ بالرقم الكامل من الجدول المحمي =====
create or replace function private.tenant_full(r public.records) returns jsonb
language sql stable security definer set search_path = '' as $$
  select (r.data - 'civil') || coalesce((select jsonb_build_object('civil', t.civil) from private.tenant_ids t where t.org_id = r.org_id and t.tenant_id = r.id), '{}')
$$;
revoke execute on function private.tenant_full(public.records) from public, anon, authenticated;
-- كما في 017، والتغيير في المطابقة برقم الهوية فقط
create or replace function public.transfer_preview(p_org uuid, p_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; d text; o jsonb;
begin
  t := private.xfer_open(p_org, p_code);
  select r.data into p from public.records r where r.org_id = t.from_org and r.col = 'props' and r.id = t.prop_id;
  d := p->'moved'->>'date';
  select jsonb_build_object(
      'leases', count(*) filter (where not l.data ? 'bk'), 'bks', count(*) filter (where l.data ? 'bk'),
      'due', case when p->'moved'->>'arr' = 'new' then coalesce(sum(greatest((t.bal->>l.id)::numeric, 0)), 0) else 0 end,
      'pre', coalesce(sum(greatest(-(t.bal->>l.id)::numeric, 0)), 0),
      'dep', case when p->'moved'->>'dep' = 'new' then coalesce(sum(private.xfer_num(l.data->>'deposit')) filter (where coalesce(l.data->>'depAt', 'us') = 'us'), 0) else 0 end)
    into o from private.xfer_leases(t.from_org, t.prop_id, d) l;
  return o || jsonb_build_object('name', p->>'name', 'owner', p->>'owner', 'area', p->>'area', 'date', d, 'expires', t.expires_at,
    'from', (select g.name from public.organizations g where g.id = t.from_org),
    'units', (select count(*) from public.records r where r.org_id = t.from_org and r.col = 'units' and r.data->>'propId' = t.prop_id
        and coalesce(r.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(r.data->>'retired', '') in ('', 'false', '0')),
    'maint', (select count(*) from public.records r where r.org_id = t.from_org and r.col = 'maint' and r.data->>'propId' = t.prop_id
        and coalesce(r.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(r.data->>'status', '') <> 'done'),
    'docs', (select count(*) from private.xfer_docs(t.from_org, t.prop_id, d)),
    'linked', (select count(*) from public.records a where a.org_id = t.from_org and a.col = 'tenants'
        and a.id in (select l.data->>'tenantId' from private.xfer_leases(t.from_org, t.prop_id, d) l)
        and private.xfer_civil(private.tenant_full(a)) in (select private.xfer_civil(private.tenant_full(b)) from public.records b where b.org_id = p_org and b.col = 'tenants'
            and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb)));
end $$;
-- كما في 041، والتغيير في المطابقة برقم الهوية فقط
create or replace function public.transfer_accept(p_org uuid, p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; m jsonb; d text; np text := gen_random_uuid()::text; nm text := btrim(coalesce(p_name, ''));
  fo text; tn text; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  um jsonb := '{}'; tm jsonb := '{}'; lm jsonb := '{}'; r public.records; x jsonb; nid text; tid text; v numeric; n int; yr text; fs jsonb; f jsonb; nf int := 0; nx int; pt text; pf text;
begin
  t := private.xfer_open(p_org, p_code);
  select a.data into p from public.records a where a.org_id = t.from_org and a.col = 'props' and a.id = t.prop_id;
  m := p->'moved'; d := m->>'date';
  if nm = '' then nm := p->>'name'; end if;
  -- التطبيق يحذف البيانات التجريبية من المنشأة غير التجريبية، فلا تُستلم فيها
  if p ? 'demo' and not (select g.demo from public.organizations g where g.id = p_org) then raise exception 'xfer: demo'; end if;
  if exists (select 1 from public.records a where a.org_id = p_org and a.col = 'props' and btrim(a.data->>'name') = nm
      and coalesce(a.data->'void', 'null'::jsonb) = 'null'::jsonb and not a.data ? 'moved') then raise exception 'xfer: name exists'; end if;
  select g.name into fo from public.organizations g where g.id = t.from_org;
  select g.name into tn from public.organizations g where g.id = p_org;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  who := coalesce(who, '');

  -- العقار، ومعه تاريخ إدارته: من سلّمه ومتى
  insert into public.records (org_id, col, id, data) values (p_org, 'props', np,
    (p - array['id','moved','movedLog','note','notes','created','void','got']) || jsonb_build_object('id', np, 'name', nm,
      'got', jsonb_build_object('from', fo, 'date', d, 'by', who, 'at', at),
      'hist', coalesce(p->'hist', '[]'::jsonb) || jsonb_build_array(jsonb_build_object('org', fo, 'from', p->'got'->>'date', 'to', d))));

  -- الوحدات: كلها إلا المؤرشف وما أُلغي من التقسيم بلا عقد قائم
  for r in select u.* from public.records u where u.org_id = t.from_org and u.col = 'units' and u.data->>'propId' = t.prop_id
      and coalesce(u.data->'void', 'null'::jsonb) = 'null'::jsonb
      and (coalesce(u.data->>'retired', '') in ('', 'false', '0') or exists (select 1 from private.xfer_leases(t.from_org, t.prop_id, d) l where l.data->>'unitId' = u.id)) loop
    um := um || jsonb_build_object(r.id, gen_random_uuid()::text);
  end loop;
  insert into public.records (org_id, col, id, data)
  select p_org, 'units', um->>u.id,
    (u.data - array['id','propId','parentId','link','note','notes','created','dispute','disputes']) || jsonb_build_object('id', um->>u.id, 'propId', np)
      || case when um ? coalesce(u.data->>'parentId', '') then jsonb_build_object('parentId', um->>(u.data->>'parentId')) else '{}' end
      || case when um ? coalesce(u.data->>'link', '') then jsonb_build_object('link', um->>(u.data->>'link')) else '{}' end
      || case when jsonb_typeof(u.data->'dispute') = 'object' then jsonb_build_object('dispute', private.xfer_pick(u.data->'dispute', array['stage','since','caseNo','court','hearing'])) else '{}' end
  from public.records u where u.org_id = t.from_org and u.col = 'units' and um ? u.id;

  -- المستأجرون: من عنده الرقم المدني نفسه يُربط بسجله الموجود ولا تتغير بياناته
  for r in select a.* from public.records a where a.org_id = t.from_org and a.col = 'tenants'
      and a.id in (select l.data->>'tenantId' from private.xfer_leases(t.from_org, t.prop_id, d) l) loop
    tid := null;
    r.data := private.tenant_full(r);
    if private.xfer_civil(r.data) is not null then
      select b.id into tid from public.records b where b.org_id = p_org and b.col = 'tenants' and private.xfer_civil(private.tenant_full(b)) = private.xfer_civil(r.data)
        and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb order by b.updated_at limit 1;
    end if;
    if tid is null then
      tid := gen_random_uuid()::text;
      insert into public.records (org_id, col, id, data) values (p_org, 'tenants', tid,
        private.xfer_pick(r.data, array['name','civil','phone','nat','kind','work','email','guest','demo']) || jsonb_build_object('id', tid));
    end if;
    tm := tm || jsonb_build_object(r.id, tid);
  end loop;

  -- العقود والحجوزات بأرصدتها يوم التسليم. رقم العقد يبقى كما في الورق، والحجز يأخذ رقماً جديداً لأن أرقامه لا تتكرر
  for r in select l.* from private.xfer_leases(t.from_org, t.prop_id, d) l order by l.data->>'start', l.id loop
    nid := gen_random_uuid()::text; lm := lm || jsonb_build_object(r.id, nid); v := round((t.bal->>r.id)::numeric, 3);
    x := private.xfer_pick(r.data, array['no','start','end','per','rent','deposit','purpose','notes','costs','demo'])
      || jsonb_build_object('id', nid, 'unitId', um->>(r.data->>'unitId'), 'tenantId', coalesce(tm->>(r.data->>'tenantId'), ''), 'created', jsonb_build_object('by', who, 'byId', auth.uid(), 'at', at));
    -- ضريبة الإيجار: نسبتها وتاريخ بدايتها كما في العقد (0.50.0)
    if private.xfer_num(r.data->'tax'->>'r') between 0.01 and 100 then
      x := x || jsonb_build_object('tax', jsonb_build_object('r', private.xfer_num(r.data->'tax'->>'r'), 'from', coalesce(r.data->'tax'->>'from', r.data->>'start')));
    end if;
    -- أسطر الخصم والمبلغ الإضافي السارية (0.59.0)، بلا أسماء موظفي الجهة المسلِّمة
    if jsonb_typeof(r.data->'adj') = 'array' then
      x := x || jsonb_build_object('adj', coalesce((select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to'])) from jsonb_array_elements(r.data->'adj') e where not e ? 'void'), '[]'::jsonb));
    end if;
    if jsonb_typeof(r.data->'bk') = 'object' then x := x || jsonb_build_object('bk', private.xfer_pick(r.data->'bk', array['per','inT','outT'])); end if;
    -- الحجز المستلَم يأخذ حرف الجهة المستلمة ورقمها التالي
    if jsonb_typeof(r.data->'bk') = 'object' and r.data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]+/[0-9]{4}$' then
      yr := right(r.data->>'no', 4);
      perform pg_advisory_xact_lock(hashtextextended(p_org::text || '/bk/' || yr, 0));
      select coalesce(nullif(g.print_cfg->'no'->>'book', ''), 'ح') into pf from public.organizations g where g.id = p_org;
      if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then pf := 'ح'; end if;
      select coalesce(max(substring(b.data->>'no' from ' ([0-9]{1,8})/')::int), 0) + 1 into n from public.records b
        where b.org_id = p_org and b.col = 'leases' and b.data->>'no' ~ ('^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/' || yr || '$');
      x := x || jsonb_build_object('no', pf || ' ' || n || '/' || yr);
    end if;
    if r.data->>'start' < d then x := x || jsonb_build_object('mgFrom', d); end if;
    if v > 0 and m->>'arr' = 'new' then x := x || jsonb_build_object('prevDue', v); end if;
    if v < 0 then x := x || jsonb_build_object('prevPaid', -v); end if;
    if coalesce(r.data->>'depAt', 'us') <> 'us' then x := x || jsonb_build_object('depAt', r.data->>'depAt');
    elsif m->>'dep' is distinct from 'new' and private.xfer_num(r.data->>'deposit') > 0 then x := x || '{"depAt":"prev"}'; end if;
    -- مستحقات إضافية مؤرخة بعد يوم التسليم (ما قبله داخل الرصيد)
    select jsonb_agg(private.xfer_pick(e, array['id','date','amount','desc','src'])) into fs from jsonb_array_elements(case when jsonb_typeof(r.data->'extras') = 'array' then r.data->'extras' else '[]' end) e
      where e->>'date' > d and coalesce(e->'void', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb);
    if fs is not null then x := x || jsonb_build_object('extras', fs); end if;
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'leases', nid, np, x);
  end loop;

  insert into public.records (org_id, col, id, data)
  select p_org, 'maint', a.id, private.xfer_pick(a.data, array['title','cat','status','block','date','demo']) || jsonb_build_object('id', a.id, 'propId', np, 'unitId', coalesce(um->>(a.data->>'unitId'), ''))
  from (select gen_random_uuid()::text as id, b.data from public.records b
    where b.org_id = t.from_org and b.col = 'maint' and b.data->>'propId' = t.prop_id
      and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(b.data->>'status', '') <> 'done') a;

  -- النسخ الموقّعة: السجل الآن، وملفاته ينسخها التطبيق إلى مجلد المستلمة بعد القبول
  for r in select * from private.xfer_docs(t.from_org, t.prop_id, d) loop
    nid := 'l-' || (lm->>(r.data->>'ref')); fs := '[]'; nx := 0;
    for f in select e from jsonb_array_elements(coalesce(r.data->'files', '[]')) e where coalesce(e->'off', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb) loop
      -- 0.62.0: لا يُنسخ إلا ملف موجود فعلاً في مجلد المسلِّمة بالمخزن وصيغته صورة أو PDF. والمحتوى المكتوب داخل السجل لا ينتقل أبداً
      f := private.xfer_file(t.from_org, f);
      if f is null then nx := nx + 1; continue; end if;
      pt := p_org::text || '/' || np || '/' || nid || '/' || gen_random_uuid()::text || case f->>'type' when 'application/pdf' then '.pdf' when 'image/png' then '.png' when 'image/webp' then '.webp' else '.jpg' end;
      insert into private.transfer_files (org_id, prop_id, path_from, path_to) values (p_org, np, f->>'path', pt);
      nf := nf + 1; fs := fs || jsonb_build_array(f || jsonb_build_object('path', pt));
    end loop;
    select l.data into x from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = lm->>(r.data->>'ref');
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'docs', nid, np,
      private.xfer_pick(r.data, array['src','type','code','title','signed','printed','demo']) || jsonb_build_object('id', nid, 'ver', 1, 'ref', x->>'id', 'files', fs,
        'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId', 'created', jsonb_build_object('by', who, 'at', at),
        'snap', coalesce(r.data->'snap', '{}'::jsonb) || jsonb_build_object('no', coalesce(x->>'no', ''), 'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId'),
        'log', jsonb_build_array(jsonb_build_object('t', 'انتقل مع العقار', 'n', 'من ' || fo || case when nx > 0 then ' · ملفات لم تنتقل: ' || nx || ' (ليست صورة أو PDF في مخزن الملفات)' else '' end, 'by', who, 'at', at))));
  end loop;
  if not p ? 'demo' then
    update public.records set data = data - 'demo' where org_id = p_org and data ? 'demo' and (prop_id = np or (col = 'tenants' and id in (select e.value from jsonb_each_text(tm) e)));
  end if;
  if nf > 0 then update public.records set data = jsonb_set(data, '{got,files}', to_jsonb(nf)) where org_id = p_org and col = 'props' and id = np; end if;

  -- المسلِّمة: علامة الاستلام على العقار، وبعدها لا يُتراجع عن التسليم
  update public.records set data = jsonb_set(data, '{moved,acc}', jsonb_build_object('org', tn, 'at', at)) where org_id = t.from_org and col = 'props' and id = t.prop_id;
  update private.prop_transfers set status = 'accepted', to_org = p_org, to_prop = np, done_at = now(), done_by = auth.uid() where id = t.id;
  insert into public.audit_log (org_id, user_id, action, table_name, row_key)
  values (p_org, auth.uid(), 'transfer_in', 'records.props', np), (t.from_org, null, 'transfer_out', 'records.props', t.prop_id);
  return jsonb_build_object('prop', np, 'files', nf);
end $$;

-- ===== 10) إدارة العضوية: النطاق وما يُمنح. كما في 042 مع خانتي p_all وp_perms =====
drop function if exists public.member_update(uuid, uuid, text, boolean, uuid[]);
drop function if exists public.member_add(uuid, uuid, uuid, text, uuid[]);
drop function if exists private.member_apply(text, uuid, uuid, text, boolean, uuid[]);
create or replace function private.member_apply(op text, p_org uuid, p_user uuid, p_role text, p_active boolean, p_props uuid[], p_all boolean, p_perms jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); cur public.memberships; props uuid[] := '{}'; stay boolean; out_id uuid; alls boolean := false; pr jsonb := '{}';
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  -- تغييرات المنشأة الواحدة تنتظر بعضها، فلا يزيل مديران أحدهما الآخر في اللحظة نفسها. والفحوص كلها بعد القفل
  perform 1 from public.organizations o where o.id = p_org for no key update;
  -- الإضافة وحدها متاحة أيضاً للدعم الفني، بإذن «تحكم كامل» ساري من المنشأة
  if private.my_role(p_org) is distinct from 'manager'
     and not (op = 'add' and coalesce(private.support_level(p_org) = 'full', false)) then
    raise exception 'هذا لمدير المنشأة فقط' using errcode = '42501';
  end if;
  if not private.org_writable(p_org) then raise exception 'الحساب للقراءة فقط، لا يمكن تغيير المستخدمين' using errcode = '42501'; end if;
  if exists (select 1 from public.profiles p where p.id = p_user and p.is_super_admin) then
    raise exception 'هذا حساب صاحب النظام، ولا يُضاف إلى منشأة ولا يُدار من داخلها' using errcode = '42501';
  end if;

  select * into cur from public.memberships m where m.org_id = p_org and m.user_id = p_user for update;
  if op = 'add' then
    if cur.id is not null then raise exception 'هذا المستخدم موجود في المنشأة' using errcode = '23505'; end if;
  elsif cur.id is null or cur.role = 'tenant' then
    raise exception 'المستخدم ليس في منشأتك';
  end if;

  if op <> 'remove' then
    if p_role is null or p_role not in ('manager','accountant','maint','guard','viewer') then raise exception 'اختر الدور'; end if;
    if p_active is null then raise exception 'اختر الحالة'; end if;
    if p_role = 'manager' then alls := true;
    else
      -- نسخة قديمة من التطبيق لا ترسل النطاق ولا المنح: يبقيان كما هما، ولا يتسع النطاق من نفسه
      if p_all is null and p_role <> 'guard' and op = 'update' and cur.role <> 'guard' and cardinality(coalesce(p_props, '{}')) = 0 then
        alls := cur.role = 'manager' or cur.all_props; props := cur.prop_ids;
      else alls := coalesce(p_all, false) and p_role <> 'guard'; props := coalesce(p_props, '{}'); end if;
      if p_perms is null and op = 'update' then pr := cur.perms;
      elsif jsonb_typeof(p_perms) = 'object' then select coalesce(jsonb_object_agg(k, true), '{}') into pr from unnest(array['ids','docs']) k where p_perms -> k = 'true'; end if;
      if p_role = 'maint' then pr := '{}'; end if;
    end if;
    -- العقارات المحددة كلها من عقارات المنشأة نفسها
    if alls then props := '{}';
    else
      select coalesce(array_agg(distinct x), '{}') into props from unnest(props) x where x is not null;
      if cardinality(props) = 0 then raise exception '%', 'اختر عقاراً واحداً على الأقل' || case when p_role = 'guard' then ' للحارس أو المندوب' else '، أو «كل العقارات»' end; end if;
      if exists (select 1 from unnest(props) x where not exists (
          select 1 from public.records r where r.org_id = p_org and r.col = 'props' and r.id = x::text)) then
        raise exception 'أحد العقارات المختارة ليس من عقارات منشأتك';
      end if;
    end if;
  end if;

  if op <> 'add' and cur.role = 'manager' then
    stay := op = 'update' and p_role = 'manager' and p_active;
    if not stay then
      if cur.active and not exists (select 1 from public.memberships m
          where m.org_id = p_org and m.role = 'manager' and m.active and m.id <> cur.id) then
        raise exception 'هذا آخر مدير في المنشأة، فلا يمكن إزالته أو إيقافه أو تغيير دوره. عيّن مديراً آخر أولاً';
      end if;
      if p_user = me then raise exception 'لا يمكنك إزالة نفسك أو إيقافها أو تغيير دورك. يفعلها مدير آخر'; end if;
    end if;
  end if;

  if op = 'add' then
    insert into public.memberships(org_id, user_id, role, active, prop_ids, all_props, perms) values (p_org, p_user, p_role, p_active, props, alls, pr) returning id into out_id;
  elsif op = 'remove' then
    delete from public.memberships where id = cur.id returning id into out_id;
  -- الحفظ بلا تغيير لا يكتب سطراً في السجل
  elsif (cur.role, cur.active, cur.all_props, cur.perms) is distinct from (p_role, p_active, alls, pr) or not (cur.prop_ids @> props and cur.prop_ids <@ props) then
    update public.memberships set role = p_role, active = p_active, prop_ids = props, all_props = alls, perms = pr where id = cur.id returning id into out_id;
  end if;
  return out_id;
end $$;
create or replace function public.member_update(p_org uuid, p_user uuid, p_role text, p_active boolean, p_props uuid[] default '{}', p_all boolean default null, p_perms jsonb default null) returns boolean
language sql security definer set search_path = '' as $$
  select private.member_apply('update', p_org, p_user, p_role, p_active, p_props, p_all, p_perms) is not null $$;
create or replace function public.member_remove(p_org uuid, p_user uuid) returns boolean
language sql security definer set search_path = '' as $$
  select private.member_apply('remove', p_org, p_user, null, null, null, null, null) is not null $$;
create or replace function public.member_add(p_by uuid, p_org uuid, p_user uuid, p_role text, p_props uuid[] default '{}', p_all boolean default null, p_perms jsonb default null) returns uuid
language plpgsql security definer set search_path = '' as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(p_by::text, ''), true);
  return private.member_apply('add', p_org, p_user, p_role, true, p_props, p_all, p_perms);
end $$;
revoke execute on function private.member_apply(text, uuid, uuid, text, boolean, uuid[], boolean, jsonb) from public, anon, authenticated;
revoke execute on function public.member_update(uuid, uuid, text, boolean, uuid[], boolean, jsonb), public.member_remove(uuid, uuid) from public, anon;
grant execute on function public.member_update(uuid, uuid, text, boolean, uuid[], boolean, jsonb), public.member_remove(uuid, uuid) to authenticated;
revoke execute on function public.member_add(uuid, uuid, uuid, text, uuid[], boolean, jsonb) from public, anon, authenticated;
grant execute on function public.member_add(uuid, uuid, uuid, text, uuid[], boolean, jsonb) to service_role;

-- دوال لم تعد مستعملة بعد سياسة القراءة الجديدة
drop function if exists private.guard_orgs();
drop function if exists private.guard_props();
drop function if exists private.maint_orgs();

notify pgrst, 'reload schema';

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 043 بنجاح' as "النتيجة", (select count(*) from private.tenant_ids) as "أرقام هوية محفوظة", (select count(*) from public.memberships where all_props) as "مستخدمون على كل العقارات";


-- ############################################################################
-- من الملف: 044_permissions.sql
-- ############################################################################

-- 044: جدول صلاحيات لكل عملية وقسم (الإصدار 0.65.0، النقطة 8، الأمر الثاني). يُشغَّل بعد 043، وآمن للتشغيل أكثر من مرة.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.
--
-- ما يفعله:
--   1) لكل دور أصل ثابت (op_rule)، والمدير يمنح مستخدماً بعينه عملية أو يمنعها عنه. الاستثناءات في memberships.perms خانة ops.
--      الأقسام: props العقارات والوحدات، people المستأجرون والعقود، txns السندات، maint الصيانة، docs المستندات، settings الإعدادات.
--      العمليات: view عرض، create إنشاء، edit تعديل، void إلغاء وأرشفة، export تصدير.
--   2) كل حفظ من موظف يُفحص بعمليته هو: إنشاء أو تعديل أو إلغاء. والمنع يسري من أول طلب بعده بلا خروج ودخول.
--   3) التصدير يمر على الخادم أولاً (export_start): يرفض من لا يملكه، ويُسجَّل في سجل التدقيق.
--   4) إعدادات المنشأة (الاسم والشعار والطباعة) لمن مُنح «الإعدادات». والمستخدمون ونقل إدارة العقار للمدير وحده دائماً.
-- صلاحيات المدير كاملة ولا تُعدَّل، فلا يقفل المدير نفسه. وقاعدة «السند بعد يومه للمدير فقط» باقية كما هي.
-- لا يغيّر أي بيانات موجودة. ودالتان جديدتان: export_start، وخانة ops في my_access.

-- ===== 1) الأصل والاستثناء =====
create or replace function private.op_keys() returns text[]
language sql immutable set search_path = '' as $$
  select '{props.create,props.edit,props.void,props.export,people.create,people.edit,people.void,people.export,txns.create,txns.edit,txns.void,txns.export,maint.view,maint.create,maint.edit,maint.void,maint.export,docs.view,docs.create,docs.edit,docs.void,docs.export,settings.edit}'::text[]
$$;
-- on = للدور أصلاً ويمكن منعها، off = ليست له ويمكن منحها، فارغ = لا تُمنح لهذا الدور
create or replace function private.op_rule(r text, k text) returns text
language sql immutable set search_path = '' as $$
  select case
    when k <> all (private.op_keys()) then null
    when r = 'manager' then 'on'
    when r = 'accountant' then case when k in ('props.create','props.edit','props.void','people.void','maint.void','docs.void','settings.edit') then 'off' else 'on' end
    when r = 'viewer' then case when k like '%.view' or k like '%.export' then 'on' else 'off' end
    when r = 'maint' then case when k in ('maint.create','maint.edit') then 'on' when k in ('maint.void','maint.export') then 'off' end
    when r = 'guard' then case when k in ('txns.create','txns.edit','txns.void') then 'on' end
  end
$$;
create or replace function private.op_ok(m public.memberships, k text) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(case when m.role = 'manager' then private.op_rule('manager', k) = 'on'
    -- من لا يرى القسم لا يعمل فيه
    when m.role in ('accountant','viewer') and split_part(k, '.', 1) in ('maint','docs') and m.perms -> 'ops' -> (split_part(k, '.', 1) || '.view') = 'false' then false
    else case private.op_rule(m.role, k) when 'on' then m.perms -> 'ops' -> k is distinct from 'false' when 'off' then m.perms -> 'ops' -> k = 'true' end end, false)
$$;
-- هل لي هذه العملية في المنشأة؟ (والدعم الفني بإذن تعديل ساري كالمدير)
create or replace function private.can_op(org uuid, k text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select private.op_ok(m, k) from private.my_membership(org) m), false) or coalesce(private.support_level(org) in ('edit','full'), false)
$$;
create or replace function private.op_sec(c text) returns text
language sql immutable set search_path = '' as $$
  select case when c in ('props','units') then 'props' when c in ('tenants','leases') then 'people' else c end
$$;
-- أي عملية كتابة في القسم. الحارس: مستندات سنداته من السندات. والصيانة: سند تكلفة الطلب من الصيانة
create or replace function private.op_any(m public.memberships, c text) returns boolean
language plpgsql immutable set search_path = '' as $$
declare s text := case when m.role = 'guard' and c = 'docs' then 'txns' when m.role = 'maint' and c = 'txns' then 'maint' else private.op_sec(c) end;
begin
  return private.op_ok(m, s || '.edit') or private.op_ok(m, s || '.create') or private.op_ok(m, s || '.void');
end $$;
revoke execute on function private.op_keys(), private.op_rule(text, text), private.op_ok(public.memberships, text), private.can_op(uuid, text), private.op_sec(text), private.op_any(public.memberships, text) from public, anon, authenticated;

-- صلاحياتي الفعلية: يقرؤها التطبيق مع كل تحديث، فيظهر المنح والمنع دون خروج
create or replace function public.my_access(p_org uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('role', m.role, 'all', private.sees_all(m), 'props', to_jsonb(m.prop_ids),
    'ids', private.perm_of(m, 'ids'), 'docs', private.perm_of(m, 'docs'),
    'ops', (select jsonb_object_agg(k, private.op_ok(m, k)) from unnest(private.op_keys()) k))
  from private.my_membership(p_org) m where m.id is not null
$$;

-- ===== 2) القراءة: إخفاء الصيانة أو المستندات عن محاسب أو مشاهد =====
create or replace function private.hidden_cols() returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(m.org_id::text || '/' || c), '{}') from public.memberships m cross join unnest('{maint,docs}'::text[]) c
  where m.user_id = auth.uid() and m.active and m.role in ('accountant','viewer') and not private.op_ok(m, c || '.view')
$$;
revoke execute on function private.hidden_cols() from public, anon;
grant execute on function private.hidden_cols() to authenticated;
create or replace function private.new_orgs() returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(m.org_id), '{}') from public.memberships m join public.organizations o on o.id = m.org_id
  where m.user_id = auth.uid() and m.active and o.status <> 'suspended' and m.role in ('accountant','viewer')
$$;
drop policy if exists rec_select on public.records;
create policy rec_select on public.records for select to authenticated using (
  org_id = any ((select private.read_all_orgs())::uuid[])
  -- المحاسب والمشاهد. النموذج الورقي نصه فيه رقم الهوية: لمن مُنح الهويات أو لمن أنشأه
  or (col <> 'tenants' and (org_id = any ((select private.wide_orgs('{accountant,viewer}'))::uuid[])
        or (org_id::text || '/' || prop_id) = any ((select private.scope_props('{accountant,viewer}'))::text[]))
      and (col not in ('maint','docs') or (org_id::text || '/' || col) <> all ((select private.hidden_cols())::text[]))
      and (col <> 'docs' or not data ? 'paras' or org_id = any ((select private.ids_orgs())::uuid[]) or data -> 'created' ->> 'byId' = (select auth.uid())::text))
  -- الحارس: سندات القبض وما على عقد (رد التأمين)، ومستندات السندات فقط
  or ((org_id::text || '/' || prop_id) = any ((select private.scope_props('{guard}'))::text[])
      and (col in ('props','units','leases','maint') or (col = 'txns' and (data ->> 'kind' = 'in' or coalesce(data ->> 'leaseId', '') <> '')) or (col = 'docs' and data ->> 'src' = 't')))
  -- الصيانة
  or ((org_id = any ((select private.wide_orgs('{maint}'))::uuid[]) or (org_id::text || '/' || prop_id) = any ((select private.scope_props('{maint}'))::text[]))
      and (col in ('props','units','maint') or (col = 'txns' and data ->> 'kind' = 'out' and data ->> 'cat' = 'صيانة')))
  -- المستأجرون
  or (col = 'tenants' and (org_id = any ((select private.wide_orgs('{accountant,viewer}'))::uuid[])
      or (org_id::text || '/' || id) in (select private.scope_tenants())
      or (org_id = any ((select private.new_orgs())::uuid[]) and data -> 'created' ->> 'byId' = (select auth.uid())::text
          and (org_id::text || '/' || id) not in (select private.leased_tenants()))))
);
create or replace function private.rec_read(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.support_level(org) is not null or coalesce((select case
      when m.role = 'manager' then true
      when m.role in ('accountant','viewer') then private.sees_prop(m, prop) and (c not in ('maint','docs') or private.op_ok(m, c || '.view'))
      when m.role = 'maint' then c in ('props','units','maint','txns') and private.sees_prop(m, prop)
      when m.role = 'guard' then c <> 'tenants' and private.sees_prop(m, prop)
      else false end
    from private.my_membership(org) m), false)
$$;
create or replace function private.doc_file_read(p text, own boolean DEFAULT false)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a text[] := string_to_array(p, '/'); o uuid; m public.memberships; d jsonb;
begin
  if array_length(a, 1) < 4 or not pg_input_is_valid(a[1], 'uuid') then return false; end if;
  o := a[1]::uuid;
  if private.support_level(o) is not null then return true; end if;
  select * into m from private.my_membership(o);
  if m.id is null then return false; elsif m.role = 'manager' then return true; end if;
  if a[2] = '_' and a[3] = 'print' then return m.role <> 'tenant'; end if;  -- صور ترويسة الطباعة
  -- من أُخفيت عنه المستندات تبقى له صور إيصالات السندات وحدها
  if m.role in ('accountant','viewer') and not private.op_ok(m, 'docs.view')
    and (a[3] = 'demo' or exists (select 1 from public.records r where r.org_id = o and r.col = 'docs' and r.id = a[3])) then return false; end if;
  -- صور البيانات التجريبية واحدة لكل نوع مستند، واسم الملف هو النوع
  if a[2] = '_' and a[3] = 'demo' and m.role in ('accountant','viewer') then
    return private.perm_of(m, case when a[4] like 'id.%' then 'ids' else 'docs' end) or a[4] ~ '^(receipt|license|insurance|mcontract|municipal)\.';
  end if;
  if m.role not in ('accountant','viewer','guard') or not private.sees_prop(m, nullif(a[2], '_')) then return false; end if;
  select r.data into d from public.records r where r.org_id = o and r.col = 'docs' and r.id = a[3];
  if not found then
    return exists (select 1 from public.records r where r.org_id = o and r.col = 'txns' and r.id = a[3] and private.sees_prop(m, r.prop_id) and (m.role <> 'guard' or r.data ->> 'kind' = 'in'));
  end if;
  if m.role = 'guard' and d ->> 'src' is distinct from 't' then return false; end if;
  -- من رفع الملف يراجع وضوحه قبل اعتماده
  if own and coalesce(d -> 'signed', 'null') = 'null' then return true; end if;
  if d ->> 'type' = 'id' and not private.perm_of(m, 'ids') then return false; end if;
  return private.perm_of(m, 'docs') or (coalesce(d -> 'signed', 'null') = 'null'
    and (d ->> 'type' in ('receipt','voucher','license','insurance','mcontract','municipal') or (d ->> 'type' = 'other' and d -> 'created' ->> 'byId' = m.user_id::text)));
end $function$;
create or replace function private.push_to(p_org uuid, p_kind text)
 RETURNS TABLE(user_id uuid, props text[], org_name text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select m.user_id, case when not private.sees_all(m) then m.prop_ids::text[] end,
    case when (select count(*) from public.memberships x where x.user_id = m.user_id and x.active) > 1 then o.name end
  from public.memberships m join public.organizations o on o.id = m.org_id and o.status <> 'suspended'
  where m.org_id = p_org and m.active
    and ((m.role in ('manager','accountant','viewer') and (p_kind <> 'mnt' or private.op_ok(m, 'maint.view'))) or (m.role = 'guard' and p_kind = 'late') or (m.role = 'maint' and p_kind = 'mnt'))
    and exists (select 1 from public.account_push a join auth.sessions s on s.id = a.session_id where a.user_id = m.user_id and p_kind = any(a.events))
$function$;

-- ===== 3) الكتابة =====
-- السياسة: القسم ونطاق العقار. والعملية بعينها يفحصها الزناد rec_ops_guard أدناه
create or replace function private.rec_write(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) in ('edit','full'), false) or coalesce((select case
      when m.role = 'manager' then true
      when m.role in ('accountant','viewer','maint','guard') then private.op_any(m, c) and (c = 'tenants' or private.sees_prop(m, prop))
      else false end
    from private.my_membership(org) m), false))
$$;
-- الحذف للبيانات التجريبية وحدها (rec_no_delete)
create or replace function private.rec_delete(org uuid, c text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) = 'full', false) or coalesce((select case
      when m.role = 'manager' then true
      when m.role in ('accountant','viewer') then private.op_ok(m, private.op_sec(c) || '.void')
      else false end
    from private.my_membership(org) m), false))
$$;
-- رفع ملف: لمن يكتب المستندات، أو يصوّر إيصال سند
create or replace function private.file_add(p text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare a text[] := string_to_array(p, '/'); o uuid;
begin
  if array_length(a, 1) < 4 or not pg_input_is_valid(a[1], 'uuid') then return false; end if;
  o := a[1]::uuid;
  return private.rec_write(o, 'docs', nullif(a[2], '_'))
    or (coalesce(private.my_role(o), '') <> 'maint' and private.rec_write(o, 'txns', nullif(a[2], '_')));
end $$;
revoke execute on function private.file_add(text) from public, anon;
grant execute on function private.file_add(text) to authenticated;
do $$ begin
  if to_regclass('storage.objects') is null then return; end if;
  execute 'drop policy if exists docs_add on storage.objects';
  execute $p$create policy docs_add on storage.objects for insert to authenticated with check (bucket_id = 'docs' and private.file_add(name))$p$;
end $$;

create or replace function private.rec_ops_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare m public.memberships; s text; vk text[]; ks text[]; need text[] := '{}'; o text; nil constant jsonb := 'null';
begin
  select * into m from private.my_membership(new.org_id);
  if m.id is null or m.role in ('manager','tenant') then return new; end if;
  s := case when m.role = 'guard' and new.col = 'docs' then 'txns' when m.role = 'maint' and new.col = 'txns' then 'maint' else private.op_sec(new.col) end;
  vk := case when new.col = 'docs' then '{void,arch,next}'::text[] else '{void}'::text[] end;
  if tg_op = 'INSERT' then
    -- الحفظ upsert: السجل الموجود يُفحص تعديلاً لا إنشاءً
    if exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
    -- سند تكلفة الصيانة يُسجَّل عند إنهاء الطلب، فيكفي لدور الصيانة تعديله
    if not (m.role = 'maint' and new.col = 'txns' and private.op_ok(m, 'maint.edit')) then need := '{create}'; end if;
    if exists (select 1 from unnest(vk) k where coalesce(new.data -> k, nil) <> nil) then need := need || 'void'::text; end if;
  else
    select coalesce(array_agg(k), '{}') into ks from (select jsonb_object_keys(new.data) union select jsonb_object_keys(old.data)) x(k)
      where k <> 'created' and coalesce(nullif(new.data -> k, '""'), nil) is distinct from coalesce(nullif(old.data -> k, '""'), nil);
    if ks && vk then need := '{void}'; ks := array(select k from unnest(ks) k where k <> all (vk) and not (new.col = 'docs' and k in ('log','snap'))); end if;
    if ks <> '{}' then need := need || 'edit'::text; end if;
    if new.col = 'props' and ks && '{moved,movedLog,got,hist}' then
      raise exception 'نقل إدارة العقار واستلامه للمدير فقط' using errcode = '42501'; end if;
  end if;
  foreach o in array need loop
    if not private.op_ok(m, s || '.' || o) then
      raise exception '%', 'ليست لديك صلاحية ' || case o when 'create' then 'الإنشاء' when 'edit' then 'التعديل' else 'الإلغاء والأرشفة' end
        || ' في ' || case s when 'props' then 'العقارات والوحدات' when 'people' then 'المستأجرين والعقود' when 'txns' then 'السندات' when 'maint' then 'الصيانة' else 'المستندات' end using errcode = '42501';
    end if;
  end loop;
  return new;
end $$;
revoke execute on function private.rec_ops_guard() from public, anon, authenticated;
drop trigger if exists a4_rec_ops on public.records;
create trigger a4_rec_ops before insert or update on public.records for each row when (current_user = 'authenticated') execute function private.rec_ops_guard();

create or replace function private.tenant_ok(m memberships, tid text, p_new boolean)
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select private.sees_all(m)
    or exists (select 1 from public.records l where l.org_id = m.org_id and l.col = 'leases' and l.data ->> 'tenantId' = tid and l.prop_id = any(m.prop_ids::text[]))
    or (p_new and m.role in ('accountant','viewer')
      and not exists (select 1 from public.records l where l.org_id = m.org_id and l.col = 'leases' and l.data ->> 'tenantId' = tid)
      and not exists (select 1 from public.records t where t.org_id = m.org_id and t.col = 'tenants' and t.id = tid and t.data -> 'created' ->> 'byId' is distinct from m.user_id::text))
$function$;
-- الأحكام القائمة نفسها، وتقبل الآن من منحه المدير إلغاء العقود أو المستندات
create or replace function private.rec_state(p_op text, n records, od jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
#variable_conflict use_variable
declare d jsonb := n.data; mgr boolean; dv boolean; rl text; ks text[]; ad text; nil constant jsonb := 'null';
begin
  if jsonb_typeof(d) is distinct from 'object' then return null; end if;
  rl := coalesce(private.my_role(n.org_id), '');
  mgr := rl = 'manager' or coalesce(private.support_level(n.org_id) in ('edit','full'), false);
  dv := mgr or private.can_op(n.org_id, 'docs.void');
  if od is not null then
    select coalesce(array_agg(k order by k), '{}') into ks from (select jsonb_object_keys(d) union select jsonb_object_keys(od)) x(k)
      where coalesce(nullif(d -> k, '""'), nil) is distinct from coalesce(nullif(od -> k, '""'), nil);  -- الخانة الفارغة كأنها غير موجودة
  end if;

  if n.col = 'docs' then
    if p_op = 'INSERT' then
      if coalesce(d -> 'signed', nil) <> nil then return 'لا يُسجَّل مستند «موقّع» من البداية: ارفع النسخة الموقّعة ثم اعتمدها'; end if;
      if not dv and (coalesce(d -> 'void', nil) <> nil or coalesce(d -> 'arch', nil) <> nil or coalesce(d -> 'next', nil) <> nil or coalesce(d ->> 'prev', '') <> '') then
        return 'إلغاء المستند وأرشفته واستبداله للمدير أو من منحه صلاحيته'; end if;
      if not mgr and d ->> 'type' = 'addendum' then return 'إنشاء ملحق العقد للمدير فقط'; end if;
      return null;
    end if;
    if 'signed' = any(ks) and coalesce(od -> 'signed', nil) = nil then
      if jsonb_typeof(d -> 'signed') <> 'object' then return 'بيانات الاعتماد غير صحيحة'; end if;
      if rl = 'guard' and not mgr and d ->> 'src' is distinct from 't' then return 'الحارس يعتمد سندات عقاراته فقط'; end if;
      if coalesce(d -> 'void', nil) <> nil or coalesce(d -> 'next', nil) <> nil then return 'لا يُعتمد مستند ملغي أو مستبدَل'; end if;
      if not d ? 'demo' and not private.doc_has_file(n.org_id, d) then return 'لا يُعتمد المستند «موقّعاً» قبل رفع نسخته الموقّعة'; end if;
    end if;
    if coalesce(od -> 'signed', nil) <> nil and not ks <@ (array['cust','printed','log','next','arch','void','exp','created'] || case when coalesce(od -> 'snap', nil) = nil then array['snap'] else '{}' end) then
      return 'المستند موقّع ومقفل، ولا تتغير بياناته'; end if;
    return null;
  end if;

  if od is null then return null; end if;

  if n.col = 'leases' then
    if 'void' = any(ks) and not mgr and not private.can_op(n.org_id, 'people.void') then return 'إلغاء العقد للمدير أو من منحه صلاحيته'; end if;
    if 'adj' = any(ks) and not mgr then return 'الخصم والمبلغ الإضافي للمدير فقط'; end if;
    -- بنود العقد: كل خانة إلا ما يُسجَّل عليه أثناء سريانه (المستحقات والإخلاء والنقل والإلغاء)
    ks := array(select k from unnest(ks) k where k <> all ('{extras,evicted,moved,void,created,demo,bk,end}')
      union select 'bk' where coalesce(d -> 'bk', '{}') - '{cancel,secCut}'::text[] is distinct from coalesce(od -> 'bk', '{}') - '{cancel,secCut}'::text[]
      union select 'end' where 'end' = any(ks) and not 'moved' = any(ks)
        and not ('evicted' = any(ks) and d ->> 'end' is not distinct from d -> 'evicted' ->> 'date'));
    if ks <> '{}' then
      -- النسخة الموقّعة السارية تقفل العقد. والنسخة المحدّثة التي ينشئها المدير تفتحه حتى توقَّع
      select r.id into ad from public.records r where r.org_id = n.org_id and r.col = 'docs' and r.data ->> 'ref' = n.id and r.data ->> 'src' = 'l'
        and coalesce(r.data -> 'signed', nil) <> nil and coalesce(r.data -> 'next', nil) = nil limit 1;
      if ad is not null then
        select r.id into ad from public.records r where r.org_id = n.org_id and r.col = 'docs' and r.data ->> 'ref' = n.id and r.data ->> 'type' = 'addendum' and r.data ->> 'parent' = ad
          and coalesce(r.data -> 'void', nil) = nil and coalesce(r.data -> 'arch', nil) = nil and coalesce(r.data ->> 'prev', '') = ''
          and not exists (select 1 from private.lease_amends a where a.org_id = r.org_id and a.doc_id = r.id)
          order by r.data -> 'created' ->> 'at' limit 1;
        if ad is null then return 'العقد موقّع ومقفل: لا تتغير بنوده إلا بملحق أو نسخة محدّثة من صفحة المستند'; end if;
        insert into private.lease_amends(org_id, doc_id, lease_id, keys, by_id) values (n.org_id, ad, n.id, ks, auth.uid()) on conflict do nothing;
      end if;
    end if;
  elsif n.col = 'txns' and not mgr and not private.txn_today(od) then
    -- بعد يوم السند: الصورة ورقم الإيصال اليدوي والطباعة فقط، والباقي للمدير
    ks := array(select k from unnest(ks) k where k <> all ('{photo,photoPath,photoAt,manualNo,printed,nodet,created}') and not (k in ('for','vat') and coalesce(od -> k, nil) = nil));
    if ks <> '{}' then return 'السند بعد يوم تسجيله لا يعدّله أو يلغيه إلا المدير'; end if;
  elsif n.col = 'maint' and rl = 'maint' and ks && '{who,charge}' then
    return 'تحديد من يتحمل التكلفة واعتمادها للمدير أو المحاسب';
  end if;
  return null;
end $function$;
create or replace function private.rec_guard_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    foreach k in array array['amount','date','no','kind','cat','propId','unitId','leaseId','tenantId','payee','ck','by','byId','at','void','lift'] loop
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
     and not private.can_op(new.org_id, 'docs.void') then
    raise exception 'manager only' using errcode = '42501';
  end if;
  return new;
end $function$;
create or replace function public.next_doc_no(p_org uuid, p_prefix text, p_year text)
 RETURNS integer
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare n int;
begin
  if not (private.can_op(p_org, 'txns.create') or private.can_op(p_org, 'people.create') or private.can_op(p_org, 'maint.create') or private.can_op(p_org, 'maint.edit')) then raise exception 'not allowed'; end if;
  if length(p_prefix) > 10 or p_prefix !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' or p_year !~ '^[0-9]{4}$' then raise exception 'invalid number'; end if;
  select max(substring(r.data->>'no' from ' ([0-9]{1,8})/')::int) into n from public.records r
    where r.org_id = p_org and r.col in ('txns','leases','maint')
      and r.data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/[0-9]{4}$'
      and regexp_replace(r.data->>'no', ' [0-9]{1,8}/[0-9]{4}$', '') = p_prefix and right(r.data->>'no', 4) = p_year;
  return coalesce(n, 0) + 1;
end $function$;

-- ===== 4) الإعدادات والتصدير =====
create or replace function public.set_org_logo(p_org uuid, p_logo text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.can_op(p_org, 'settings.edit') and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_logo is not null and (length(p_logo) > 200000 or p_logo !~ '^data:image/(png|jpeg|webp);base64,') then raise exception 'invalid logo'; end if;
  update public.organizations set logo_url = p_logo where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_logo', 'organizations', p_org);
end $function$;
create or replace function public.set_org_letterhead(p_org uuid, p_img text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.can_op(p_org, 'settings.edit') and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_img is not null and (length(p_img) > 700000 or p_img !~ '^data:image/(png|jpeg|webp);base64,') then raise exception 'invalid image'; end if;
  update public.organizations set letterhead = p_img where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_letterhead', 'organizations', p_org);
end $function$;
create or replace function public.set_org_letterhead_a5(p_org uuid, p_img text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.can_op(p_org, 'settings.edit') and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_img is not null and (length(p_img) > 700000 or p_img !~ '^data:image/(png|jpeg|webp);base64,') then raise exception 'invalid image'; end if;
  update public.organizations set letterhead_a5 = p_img where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_letterhead_a5', 'organizations', p_org);
end $function$;
create or replace function public.set_org_print(p_org uuid, p_cfg jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.can_op(p_org, 'settings.edit') and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_cfg is not null and (jsonb_typeof(p_cfg) <> 'object' or length(p_cfg::text) > 20000) then raise exception 'invalid print settings'; end if;
  update public.organizations set print_cfg = p_cfg where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_print', 'organizations', p_org);
end $function$;
-- يسأله التطبيق قبل تصدير Excel والملف المضغوط والنسخة الاحتياطية. p_secs الأقسام التي في الملف
create or replace function public.export_start(p_org uuid, p_secs text[], p_what text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare s text;
begin
  if cardinality(coalesce(p_secs, '{}')) = 0 or not p_secs <@ '{props,people,txns,maint,docs}'::text[] then raise exception 'invalid export'; end if;
  foreach s in array p_secs loop
    if not private.can_op(p_org, s || '.export') and private.support_level(p_org) is null then
      raise exception '%', 'ليست لديك صلاحية التصدير من ' || case s when 'props' then 'العقارات والوحدات' when 'people' then 'المستأجرين والعقود' when 'txns' then 'السندات' when 'maint' then 'الصيانة' else 'المستندات' end using errcode = '42501';
    end if;
  end loop;
  insert into public.audit_log(org_id, user_id, action, table_name, row_key) values (p_org, auth.uid(), 'export', 'export.' || array_to_string(p_secs, ','), left(coalesce(p_what, ''), 120));
  return true;
end $$;
revoke execute on function public.export_start(uuid, text[], text) from public, anon;
grant execute on function public.export_start(uuid, text[], text) to authenticated;

-- ===== 5) حفظ الصلاحيات مع المستخدم =====
create or replace function private.member_apply(op text, p_org uuid, p_user uuid, p_role text, p_active boolean, p_props uuid[], p_all boolean, p_perms jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare me uuid := auth.uid(); cur public.memberships; props uuid[] := '{}'; stay boolean; out_id uuid; alls boolean := false; pr jsonb := '{}'; ops jsonb;
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  -- تغييرات المنشأة الواحدة تنتظر بعضها، فلا يزيل مديران أحدهما الآخر في اللحظة نفسها. والفحوص كلها بعد القفل
  perform 1 from public.organizations o where o.id = p_org for no key update;
  -- الإضافة وحدها متاحة أيضاً للدعم الفني، بإذن «تحكم كامل» ساري من المنشأة
  if private.my_role(p_org) is distinct from 'manager'
     and not (op = 'add' and coalesce(private.support_level(p_org) = 'full', false)) then
    raise exception 'هذا لمدير المنشأة فقط' using errcode = '42501';
  end if;
  if not private.org_writable(p_org) then raise exception 'الحساب للقراءة فقط، لا يمكن تغيير المستخدمين' using errcode = '42501'; end if;
  if exists (select 1 from public.profiles p where p.id = p_user and p.is_super_admin) then
    raise exception 'هذا حساب صاحب النظام، ولا يُضاف إلى منشأة ولا يُدار من داخلها' using errcode = '42501';
  end if;

  select * into cur from public.memberships m where m.org_id = p_org and m.user_id = p_user for update;
  if op = 'add' then
    if cur.id is not null then raise exception 'هذا المستخدم موجود في المنشأة' using errcode = '23505'; end if;
  elsif cur.id is null or cur.role = 'tenant' then
    raise exception 'المستخدم ليس في منشأتك';
  end if;

  if op <> 'remove' then
    if p_role is null or p_role not in ('manager','accountant','maint','guard','viewer') then raise exception 'اختر الدور'; end if;
    if p_active is null then raise exception 'اختر الحالة'; end if;
    if p_role = 'manager' then alls := true;
    else
      -- نسخة قديمة من التطبيق لا ترسل النطاق ولا المنح: يبقيان كما هما، ولا يتسع النطاق من نفسه
      if p_all is null and p_role <> 'guard' and op = 'update' and cur.role <> 'guard' and cardinality(coalesce(p_props, '{}')) = 0 then
        alls := cur.role = 'manager' or cur.all_props; props := cur.prop_ids;
      else alls := coalesce(p_all, false) and p_role <> 'guard'; props := coalesce(p_props, '{}'); end if;
      if p_perms is null and op = 'update' then pr := cur.perms;
      elsif jsonb_typeof(p_perms) = 'object' then select coalesce(jsonb_object_agg(k, true), '{}') into pr from unnest(array['ids','docs']) k where p_perms -> k = 'true'; end if;
      if p_role = 'maint' then pr := pr - '{ids,docs}'::text[]; end if;
      -- جدول الصلاحيات: ما لم يُرسل (نسخة قديمة من التطبيق) يبقى كما هو، ويُحفظ ما يختلف عن أصل الدور وفي حدوده فقط
      ops := case when jsonb_typeof(p_perms -> 'ops') = 'object' then p_perms -> 'ops' when op = 'update' then coalesce(cur.perms -> 'ops', '{}') else '{}' end;
      select coalesce(jsonb_object_agg(k, ops -> k), '{}') into ops from unnest(private.op_keys()) k
        where (private.op_rule(p_role, k) = 'on' and ops -> k = 'false') or (private.op_rule(p_role, k) = 'off' and ops -> k = 'true');
      pr := (pr - 'ops') || case when ops = '{}' then '{}' else jsonb_build_object('ops', ops) end;
    end if;
    -- العقارات المحددة كلها من عقارات المنشأة نفسها
    if alls then props := '{}';
    else
      select coalesce(array_agg(distinct x), '{}') into props from unnest(props) x where x is not null;
      if cardinality(props) = 0 then raise exception '%', 'اختر عقاراً واحداً على الأقل' || case when p_role = 'guard' then ' للحارس أو المندوب' else '، أو «كل العقارات»' end; end if;
      if exists (select 1 from unnest(props) x where not exists (
          select 1 from public.records r where r.org_id = p_org and r.col = 'props' and r.id = x::text)) then
        raise exception 'أحد العقارات المختارة ليس من عقارات منشأتك';
      end if;
    end if;
  end if;

  if op <> 'add' and cur.role = 'manager' then
    stay := op = 'update' and p_role = 'manager' and p_active;
    if not stay then
      if cur.active and not exists (select 1 from public.memberships m
          where m.org_id = p_org and m.role = 'manager' and m.active and m.id <> cur.id) then
        raise exception 'هذا آخر مدير في المنشأة، فلا يمكن إزالته أو إيقافه أو تغيير دوره. عيّن مديراً آخر أولاً';
      end if;
      if p_user = me then raise exception 'لا يمكنك إزالة نفسك أو إيقافها أو تغيير دورك. يفعلها مدير آخر'; end if;
    end if;
  end if;

  if op = 'add' then
    insert into public.memberships(org_id, user_id, role, active, prop_ids, all_props, perms) values (p_org, p_user, p_role, p_active, props, alls, pr) returning id into out_id;
  elsif op = 'remove' then
    delete from public.memberships where id = cur.id returning id into out_id;
  -- الحفظ بلا تغيير لا يكتب سطراً في السجل
  elsif (cur.role, cur.active, cur.all_props, cur.perms) is distinct from (p_role, p_active, alls, pr) or not (cur.prop_ids @> props and cur.prop_ids <@ props) then
    update public.memberships set role = p_role, active = p_active, prop_ids = props, all_props = alls, perms = pr where id = cur.id returning id into out_id;
  end if;
  return out_id;
end $function$;

notify pgrst, 'reload schema';

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 044 بنجاح' as "النتيجة", cardinality(private.op_keys()) as "عدد الصلاحيات", (select count(*) from public.memberships where perms ? 'ops') as "مستخدمون بصلاحيات معدّلة";


-- ############################################################################
-- من الملف: 045_lease_adjust_insert.sql
-- ############################################################################

-- 045 (0.65.1): الخصم والمبلغ الإضافي في العقد الجديد للمدير وحده في القاعدة أيضاً
-- كانت القاعدة تمنعه عند تعديل عقد قائم فقط، والشاشة وحدها تخفيه في العقد الجديد.
-- شغّله في SQL Editor بعد 044. لا يمس أي بيانات، وإعادة تشغيله لا تضر.
create or replace function private.rec_state(p_op text, n records, od jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
#variable_conflict use_variable
declare d jsonb := n.data; mgr boolean; dv boolean; rl text; ks text[]; ad text; nil constant jsonb := 'null';
begin
  if jsonb_typeof(d) is distinct from 'object' then return null; end if;
  rl := coalesce(private.my_role(n.org_id), '');
  mgr := rl = 'manager' or coalesce(private.support_level(n.org_id) in ('edit','full'), false);
  dv := mgr or private.can_op(n.org_id, 'docs.void');
  if od is not null then
    select coalesce(array_agg(k order by k), '{}') into ks from (select jsonb_object_keys(d) union select jsonb_object_keys(od)) x(k)
      where coalesce(nullif(d -> k, '""'), nil) is distinct from coalesce(nullif(od -> k, '""'), nil);  -- الخانة الفارغة كأنها غير موجودة
  end if;

  if n.col = 'docs' then
    if p_op = 'INSERT' then
      if coalesce(d -> 'signed', nil) <> nil then return 'لا يُسجَّل مستند «موقّع» من البداية: ارفع النسخة الموقّعة ثم اعتمدها'; end if;
      if not dv and (coalesce(d -> 'void', nil) <> nil or coalesce(d -> 'arch', nil) <> nil or coalesce(d -> 'next', nil) <> nil or coalesce(d ->> 'prev', '') <> '') then
        return 'إلغاء المستند وأرشفته واستبداله للمدير أو من منحه صلاحيته'; end if;
      if not mgr and d ->> 'type' = 'addendum' then return 'إنشاء ملحق العقد للمدير فقط'; end if;
      return null;
    end if;
    if 'signed' = any(ks) and coalesce(od -> 'signed', nil) = nil then
      if jsonb_typeof(d -> 'signed') <> 'object' then return 'بيانات الاعتماد غير صحيحة'; end if;
      if rl = 'guard' and not mgr and d ->> 'src' is distinct from 't' then return 'الحارس يعتمد سندات عقاراته فقط'; end if;
      if coalesce(d -> 'void', nil) <> nil or coalesce(d -> 'next', nil) <> nil then return 'لا يُعتمد مستند ملغي أو مستبدَل'; end if;
      if not d ? 'demo' and not private.doc_has_file(n.org_id, d) then return 'لا يُعتمد المستند «موقّعاً» قبل رفع نسخته الموقّعة'; end if;
    end if;
    if coalesce(od -> 'signed', nil) <> nil and not ks <@ (array['cust','printed','log','next','arch','void','exp','created'] || case when coalesce(od -> 'snap', nil) = nil then array['snap'] else '{}' end) then
      return 'المستند موقّع ومقفل، ولا تتغير بياناته'; end if;
    return null;
  end if;

  if od is null then
    -- العقد الجديد: الخصم والمبلغ الإضافي للمدير وحده، كما في التعديل. ويُقبل ما وافق عليه المدير من قبل
    -- حين ينتقل كما هو إلى عقد المستأجر نفسه الجديد (إلغاء تقسيم الشقة)
    if n.col = 'leases' and not mgr and coalesce(d -> 'adj', nil) not in (nil, '[]', '""')
       and not exists (select 1 from public.records r where r.org_id = n.org_id and r.col = 'leases' and r.id = d ->> 'from'
         and r.data ->> 'tenantId' = d ->> 'tenantId' and jsonb_typeof(r.data -> 'adj') = 'array' and jsonb_typeof(d -> 'adj') = 'array'
         -- بلا اسم المسجّل ووقته، فالخادم يختمهما من جديد في العقد الجديد
         and (select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to']) || jsonb_build_object('v', e ? 'void') order by i) from jsonb_array_elements(r.data -> 'adj') with ordinality x(e, i))
           = (select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to']) || jsonb_build_object('v', e ? 'void') order by i) from jsonb_array_elements(d -> 'adj') with ordinality x(e, i))) then
      return 'الخصم والمبلغ الإضافي للمدير فقط';
    end if;
    return null;
  end if;

  if n.col = 'leases' then
    if 'void' = any(ks) and not mgr and not private.can_op(n.org_id, 'people.void') then return 'إلغاء العقد للمدير أو من منحه صلاحيته'; end if;
    if 'adj' = any(ks) and not mgr then return 'الخصم والمبلغ الإضافي للمدير فقط'; end if;
    -- بنود العقد: كل خانة إلا ما يُسجَّل عليه أثناء سريانه (المستحقات والإخلاء والنقل والإلغاء)
    ks := array(select k from unnest(ks) k where k <> all ('{extras,evicted,moved,void,created,demo,bk,end}')
      union select 'bk' where coalesce(d -> 'bk', '{}') - '{cancel,secCut}'::text[] is distinct from coalesce(od -> 'bk', '{}') - '{cancel,secCut}'::text[]
      union select 'end' where 'end' = any(ks) and not 'moved' = any(ks)
        and not ('evicted' = any(ks) and d ->> 'end' is not distinct from d -> 'evicted' ->> 'date'));
    if ks <> '{}' then
      -- النسخة الموقّعة السارية تقفل العقد. والنسخة المحدّثة التي ينشئها المدير تفتحه حتى توقَّع
      select r.id into ad from public.records r where r.org_id = n.org_id and r.col = 'docs' and r.data ->> 'ref' = n.id and r.data ->> 'src' = 'l'
        and coalesce(r.data -> 'signed', nil) <> nil and coalesce(r.data -> 'next', nil) = nil limit 1;
      if ad is not null then
        select r.id into ad from public.records r where r.org_id = n.org_id and r.col = 'docs' and r.data ->> 'ref' = n.id and r.data ->> 'type' = 'addendum' and r.data ->> 'parent' = ad
          and coalesce(r.data -> 'void', nil) = nil and coalesce(r.data -> 'arch', nil) = nil and coalesce(r.data ->> 'prev', '') = ''
          and not exists (select 1 from private.lease_amends a where a.org_id = r.org_id and a.doc_id = r.id)
          order by r.data -> 'created' ->> 'at' limit 1;
        if ad is null then return 'العقد موقّع ومقفل: لا تتغير بنوده إلا بملحق أو نسخة محدّثة من صفحة المستند'; end if;
        insert into private.lease_amends(org_id, doc_id, lease_id, keys, by_id) values (n.org_id, ad, n.id, ks, auth.uid()) on conflict do nothing;
      end if;
    end if;
  elsif n.col = 'txns' and not mgr and not private.txn_today(od) then
    -- بعد يوم السند: الصورة ورقم الإيصال اليدوي والطباعة فقط، والباقي للمدير
    ks := array(select k from unnest(ks) k where k <> all ('{photo,photoPath,photoAt,manualNo,printed,nodet,created}') and not (k in ('for','vat') and coalesce(od -> k, nil) = nil));
    if ks <> '{}' then return 'السند بعد يوم تسجيله لا يعدّله أو يلغيه إلا المدير'; end if;
  elsif n.col = 'maint' and rl = 'maint' and ks && '{who,charge}' then
    return 'تحديد من يتحمل التكلفة واعتمادها للمدير أو المحاسب';
  end if;
  return null;
end $function$;

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 045 بنجاح' as "النتيجة", position('إلغاء تقسيم الشقة' in pg_get_functiondef('private.rec_state(text,public.records,jsonb)'::regprocedure)) > 0 as "القاعدة محدّثة";


-- ############################################################################
-- من الملف: 046_doc_numbers.sql
-- ############################################################################

-- 046 (0.66.0، 28-12-2026): رقم العقد والسند لا يتكرر أبداً، ويعطيه الخادم لحظة الحفظ (النقطة 9)
-- كان كل جهاز يحسب الرقم التالي من نسخته: السند المكرر ترفضه القاعدة، والعقد المكرر تقبله.
-- 1) عدّاد لكل منشأة ونوع وسنة (private.doc_seq). السجل الجديد يصل برقم «عقد ?/2026»، فيقفل الزناد سطر العدّاد
--    ويعطيه الرقم التالي داخل معاملة الحفظ نفسها. الجهاز الثاني ينتظر الأول، والحفظ المرفوض لا يستهلك رقماً.
-- 2) فهرس فريد على كل أرقام العقود والحجوزات والسندات وطلبات الصيانة، ومنها الملغي والقديم (ع-0001).
-- 3) العقد المنقول من شركة أخرى برقم مستعمل عند المستلمة يأخذ رقمها التالي، ويبقى رقم الورق في oldNo.
-- شغّله في SQL Editor بعد 045. لا يغيّر أي سجل ولا أي رقم قائم، وإعادة تشغيله لا تضر.

-- صورة الرقم عند المقارنة: أرقام عربية أو إنجليزية، ومسافات زائدة أو علامات اتجاه خفية، كلها رقم واحد
create or replace function private.no_key(t text) returns text
language sql immutable parallel safe set search_path = '' as $$
  select lower(btrim(regexp_replace(translate(coalesce(t, ''), '٠١٢٣٤٥٦٧٨٩' || U&'\200E\200F\202A\202B\202C\202D\202E\2066\2067\2068\2069', '0123456789'), U&'[\00A0[:space:]]+', ' ', 'g')))
$$;
revoke execute on function private.no_key(text) from public, anon;
grant execute on function private.no_key(text) to authenticated, service_role;

do $$
declare s text;
begin
  select string_agg(q.no || ' (' || q.n || ')', '، ') into s from (
    select min(r.data->>'no') no, count(*) n from public.records r
      where r.col in ('leases','txns','maint') and private.no_key(r.data->>'no') <> ''
      group by r.org_id, r.col, private.no_key(r.data->>'no') having count(*) > 1 limit 20) q;
  if s is not null then raise exception 'لم يُطبَّق الملف ولم يتغير شيء: توجد أرقام مكررة تحتاج قراراً أولاً: %', s; end if;
end $$;

create table if not exists private.doc_seq (
  org_id uuid not null references public.organizations(id) on delete cascade,
  kind text not null, yr text not null, last int not null default 0,
  primary key (org_id, kind, yr)
);
alter table private.doc_seq enable row level security;
revoke all on private.doc_seq from public, anon, authenticated;

drop index if exists public.records_doc_no;
create unique index records_doc_no on public.records (org_id, col, private.no_key(data->>'no'))
  where col in ('leases','txns','maint') and private.no_key(data->>'no') <> '';
-- أكبر رقم في السنة لكل نوع مهما تغيّر الحرف. شروط الاستعلام في الزناد مطابقة لهذا التعريف
create index if not exists records_doc_max on public.records
  (org_id, col, coalesce(data->>'kind', ''), (data ? 'bk'), right(data->>'no', 4), (substring(data->>'no' from ' ([0-9]{1,8})/')::int))
  where col in ('leases','txns') and data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/[0-9]{4}$';

-- هل الرقم مستعمل في المنشأة لسجل غير p_id؟ «void» لملغي، و«used» لغيره، وفارغ إن كان متاحاً
create or replace function private.no_used(p_org uuid, p_col text, p_no text, p_id text) returns text
language sql stable security definer set search_path = '' as $$
  select case when coalesce(r.data->'void', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb) then 'used' else 'void' end
  from public.records r where r.org_id = p_org and r.col = p_col and r.col in ('leases','txns','maint')
    and private.no_key(p_no) <> '' and private.no_key(r.data->>'no') <> ''
    and private.no_key(r.data->>'no') = private.no_key(p_no) and r.id <> coalesce(p_id, '') limit 1
$$;
revoke execute on function private.no_used(uuid, text, text, text) from public, anon, authenticated;

create or replace function private.doc_no_assign() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare v text := new.data->>'no'; k text := coalesce(new.data->>'kind', ''); b boolean := new.data ? 'bk'; pf text; y text; n int; m int; u text;
begin
  if coalesce(v, '') = '' or (tg_op = 'UPDATE' and v = old.data->>'no') then return new; end if;

  if v !~ ' \?/[0-9]{4}$' then
    -- رقم مكتوب: السند والحجز يمنعهما الفهرس الفريد، والعقد يُرفض هنا برسالة تُعرض كما هي
    if new.col = 'leases' and not b then
      u := private.no_used(new.org_id, 'leases', v, new.id);
      if u is not null then
        raise exception '%', 'رقم العقد «' || v || '» ' || case u when 'void' then 'لعقد ملغي، والرقم الملغي لا يُعاد استخدامه' else 'مستعمل لعقد آخر' end using errcode = '23505';
      end if;
    end if;
    return new;
  end if;

  -- رقم تلقائي. الإرسال المعاد لسجل محفوظ (ضاع رد الخادم) يبقى برقمه
  if tg_op = 'UPDATE' and coalesce(old.data->>'no', '') <> '' then
    new.data := jsonb_set(new.data, '{no}', old.data->'no'); return new;
  end if;
  pf := regexp_replace(v, ' \?/[0-9]{4}$', ''); y := right(v, 4);
  if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then raise exception 'حرف الترقيم غير صحيح' using errcode = '22023'; end if;
  -- ساعة جهاز خاطئة لا تفتح تسلسلاً لسنة بعيدة
  if abs(y::int - extract(year from now())::int) > 1 then y := to_char(now(), 'YYYY'); end if;
  -- قفل سطر العدّاد: من يحفظ بعده في اللحظة نفسها ينتظر حتى تنتهي هذه المعاملة
  insert into private.doc_seq as s (org_id, kind, yr) values (new.org_id, new.col || ':' || case when b then 'bk' else k end, y)
    on conflict (org_id, kind, yr) do update set last = s.last returning s.last into n;
  select r.data->>'no' into u from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id;
  if coalesce(u, '') <> '' then new.data := jsonb_set(new.data, '{no}', to_jsonb(u)); return new; end if;
  select max(substring(r.data->>'no' from ' ([0-9]{1,8})/')::int) into m from public.records r
    where r.org_id = new.org_id and r.col = new.col and r.col in ('leases','txns') and coalesce(r.data->>'kind', '') = k and (r.data ? 'bk') = b and right(r.data->>'no', 4) = y
      and r.data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/[0-9]{4}$';
  n := greatest(n, coalesce(m, 0));
  loop n := n + 1; v := pf || ' ' || n || '/' || y; exit when private.no_used(new.org_id, new.col, v, new.id) is null; end loop;
  update private.doc_seq s set last = n where s.org_id = new.org_id and s.kind = new.col || ':' || case when b then 'bk' else k end and s.yr = y;
  new.data := jsonb_set(new.data, '{no}', to_jsonb(v));
  return new;
end $$;
revoke execute on function private.doc_no_assign() from public, anon, authenticated;
-- آخر زناد قبل الحفظ (الأسماء بالترتيب الأبجدي)، فلا يُقفل العدّاد لسجل مرفوض
drop trigger if exists zz_doc_no on public.records;
create trigger zz_doc_no before insert or update on public.records for each row
  when (new.col in ('leases','txns')) execute function private.doc_no_assign();

-- فحص الرقم المكتوب يدوياً قبل حفظ العقد، والنموذج ما زال مفتوحاً. لا يكشف شيئاً غير أن الرقم مستعمل
create or replace function public.lease_no_used(p_org uuid, p_no text, p_id text) returns text
language plpgsql stable security definer set search_path = '' as $$
begin
  if not (private.can_op(p_org, 'people.create') or private.can_op(p_org, 'people.edit')) then raise exception 'not allowed' using errcode = '42501'; end if;
  return private.no_used(p_org, 'leases', p_no, p_id);
end $$;
revoke execute on function public.lease_no_used(uuid, text, text) from public, anon;
grant execute on function public.lease_no_used(uuid, text, text) to authenticated;

-- خانة جديدة: الرقم السابق للعقد المنقول
insert into private.rec_fields (col, path, title, kind, len) values ('leases','oldNo','الرقم السابق','text',120)
  on conflict do nothing;

-- كما في 043، والتغيير في رقم العقد المنقول إن كان مستعملاً
create or replace function public.transfer_accept(p_org uuid, p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; m jsonb; d text; np text := gen_random_uuid()::text; nm text := btrim(coalesce(p_name, ''));
  fo text; tn text; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  um jsonb := '{}'; tm jsonb := '{}'; lm jsonb := '{}'; r public.records; x jsonb; nid text; tid text; v numeric; n int; yr text; fs jsonb; f jsonb; nf int := 0; nx int; pt text; pf text; rn int := 0;
begin
  t := private.xfer_open(p_org, p_code);
  select a.data into p from public.records a where a.org_id = t.from_org and a.col = 'props' and a.id = t.prop_id;
  m := p->'moved'; d := m->>'date';
  if nm = '' then nm := p->>'name'; end if;
  -- التطبيق يحذف البيانات التجريبية من المنشأة غير التجريبية، فلا تُستلم فيها
  if p ? 'demo' and not (select g.demo from public.organizations g where g.id = p_org) then raise exception 'xfer: demo'; end if;
  if exists (select 1 from public.records a where a.org_id = p_org and a.col = 'props' and btrim(a.data->>'name') = nm
      and coalesce(a.data->'void', 'null'::jsonb) = 'null'::jsonb and not a.data ? 'moved') then raise exception 'xfer: name exists'; end if;
  select g.name into fo from public.organizations g where g.id = t.from_org;
  select g.name into tn from public.organizations g where g.id = p_org;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  who := coalesce(who, '');

  -- العقار، ومعه تاريخ إدارته: من سلّمه ومتى
  insert into public.records (org_id, col, id, data) values (p_org, 'props', np,
    (p - array['id','moved','movedLog','note','notes','created','void','got']) || jsonb_build_object('id', np, 'name', nm,
      'got', jsonb_build_object('from', fo, 'date', d, 'by', who, 'at', at),
      'hist', coalesce(p->'hist', '[]'::jsonb) || jsonb_build_array(jsonb_build_object('org', fo, 'from', p->'got'->>'date', 'to', d))));

  -- الوحدات: كلها إلا المؤرشف وما أُلغي من التقسيم بلا عقد قائم
  for r in select u.* from public.records u where u.org_id = t.from_org and u.col = 'units' and u.data->>'propId' = t.prop_id
      and coalesce(u.data->'void', 'null'::jsonb) = 'null'::jsonb
      and (coalesce(u.data->>'retired', '') in ('', 'false', '0') or exists (select 1 from private.xfer_leases(t.from_org, t.prop_id, d) l where l.data->>'unitId' = u.id)) loop
    um := um || jsonb_build_object(r.id, gen_random_uuid()::text);
  end loop;
  insert into public.records (org_id, col, id, data)
  select p_org, 'units', um->>u.id,
    (u.data - array['id','propId','parentId','link','note','notes','created','dispute','disputes']) || jsonb_build_object('id', um->>u.id, 'propId', np)
      || case when um ? coalesce(u.data->>'parentId', '') then jsonb_build_object('parentId', um->>(u.data->>'parentId')) else '{}' end
      || case when um ? coalesce(u.data->>'link', '') then jsonb_build_object('link', um->>(u.data->>'link')) else '{}' end
      || case when jsonb_typeof(u.data->'dispute') = 'object' then jsonb_build_object('dispute', private.xfer_pick(u.data->'dispute', array['stage','since','caseNo','court','hearing'])) else '{}' end
  from public.records u where u.org_id = t.from_org and u.col = 'units' and um ? u.id;

  -- المستأجرون: من عنده الرقم المدني نفسه يُربط بسجله الموجود ولا تتغير بياناته
  for r in select a.* from public.records a where a.org_id = t.from_org and a.col = 'tenants'
      and a.id in (select l.data->>'tenantId' from private.xfer_leases(t.from_org, t.prop_id, d) l) loop
    tid := null;
    r.data := private.tenant_full(r);
    if private.xfer_civil(r.data) is not null then
      select b.id into tid from public.records b where b.org_id = p_org and b.col = 'tenants' and private.xfer_civil(private.tenant_full(b)) = private.xfer_civil(r.data)
        and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb order by b.updated_at limit 1;
    end if;
    if tid is null then
      tid := gen_random_uuid()::text;
      insert into public.records (org_id, col, id, data) values (p_org, 'tenants', tid,
        private.xfer_pick(r.data, array['name','civil','phone','nat','kind','work','email','guest','demo']) || jsonb_build_object('id', tid));
    end if;
    tm := tm || jsonb_build_object(r.id, tid);
  end loop;

  -- العقود والحجوزات بأرصدتها يوم التسليم. رقم العقد يبقى كما في الورق إلا إن كان مستعملاً عند المستلمة، والحجز يأخذ رقماً جديداً
  for r in select l.* from private.xfer_leases(t.from_org, t.prop_id, d) l order by l.data->>'start', l.id loop
    nid := gen_random_uuid()::text; lm := lm || jsonb_build_object(r.id, nid); v := round((t.bal->>r.id)::numeric, 3);
    x := private.xfer_pick(r.data, array['no','oldNo','start','end','per','rent','deposit','purpose','notes','costs','demo'])
      || jsonb_build_object('id', nid, 'unitId', um->>(r.data->>'unitId'), 'tenantId', coalesce(tm->>(r.data->>'tenantId'), ''), 'created', jsonb_build_object('by', who, 'byId', auth.uid(), 'at', at));
    -- ضريبة الإيجار: نسبتها وتاريخ بدايتها كما في العقد (0.50.0)
    if private.xfer_num(r.data->'tax'->>'r') between 0.01 and 100 then
      x := x || jsonb_build_object('tax', jsonb_build_object('r', private.xfer_num(r.data->'tax'->>'r'), 'from', coalesce(r.data->'tax'->>'from', r.data->>'start')));
    end if;
    -- أسطر الخصم والمبلغ الإضافي السارية (0.59.0)، بلا أسماء موظفي الجهة المسلِّمة
    if jsonb_typeof(r.data->'adj') = 'array' then
      x := x || jsonb_build_object('adj', coalesce((select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to'])) from jsonb_array_elements(r.data->'adj') e where not e ? 'void'), '[]'::jsonb));
    end if;
    if jsonb_typeof(r.data->'bk') = 'object' then x := x || jsonb_build_object('bk', private.xfer_pick(r.data->'bk', array['per','inT','outT'])); end if;
    -- الحجز المستلَم يأخذ حرف الجهة المستلمة ورقمها التالي
    if jsonb_typeof(r.data->'bk') = 'object' and (r.data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]+/[0-9]{4}$' or private.no_used(p_org, 'leases', r.data->>'no', '') is not null) then
      yr := case when r.data->>'no' ~ ' [0-9]+/[0-9]{4}$' then right(r.data->>'no', 4) else to_char(now(), 'YYYY') end;
      perform pg_advisory_xact_lock(hashtextextended(p_org::text || '/bk/' || yr, 0));
      select coalesce(nullif(g.print_cfg->'no'->>'book', ''), 'ح') into pf from public.organizations g where g.id = p_org;
      if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then pf := 'ح'; end if;
      select coalesce(max(substring(b.data->>'no' from ' ([0-9]{1,8})/')::int), 0) + 1 into n from public.records b
        where b.org_id = p_org and b.col = 'leases' and b.data->>'no' ~ ('^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/' || yr || '$');
      x := x || jsonb_build_object('no', pf || ' ' || n || '/' || yr);
    -- 0.66.0: رقم العقد المستعمل عند المستلمة لا يتكرر: يأخذ العقد رقمها التالي (يعطيه زناد الترقيم) ويبقى رقم الورق في oldNo
    elsif jsonb_typeof(r.data->'bk') is distinct from 'object' and private.no_used(p_org, 'leases', r.data->>'no', '') is not null then
      select coalesce(nullif(g.print_cfg->'no'->>'lease', ''), 'ع') into pf from public.organizations g where g.id = p_org;
      if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then pf := 'ع'; end if;
      x := x || jsonb_build_object('no', pf || ' ?/' || to_char(now(), 'YYYY'), 'oldNo', left(concat_ws('، ', nullif(r.data->>'oldNo', ''), r.data->>'no'), 120));
      rn := rn + 1;
    end if;
    if r.data->>'start' < d then x := x || jsonb_build_object('mgFrom', d); end if;
    if v > 0 and m->>'arr' = 'new' then x := x || jsonb_build_object('prevDue', v); end if;
    if v < 0 then x := x || jsonb_build_object('prevPaid', -v); end if;
    if coalesce(r.data->>'depAt', 'us') <> 'us' then x := x || jsonb_build_object('depAt', r.data->>'depAt');
    elsif m->>'dep' is distinct from 'new' and private.xfer_num(r.data->>'deposit') > 0 then x := x || '{"depAt":"prev"}'; end if;
    -- مستحقات إضافية مؤرخة بعد يوم التسليم (ما قبله داخل الرصيد)
    select jsonb_agg(private.xfer_pick(e, array['id','date','amount','desc','src'])) into fs from jsonb_array_elements(case when jsonb_typeof(r.data->'extras') = 'array' then r.data->'extras' else '[]' end) e
      where e->>'date' > d and coalesce(e->'void', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb);
    if fs is not null then x := x || jsonb_build_object('extras', fs); end if;
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'leases', nid, np, x);
  end loop;

  insert into public.records (org_id, col, id, data)
  select p_org, 'maint', a.id, private.xfer_pick(a.data, array['title','cat','status','block','date','demo']) || jsonb_build_object('id', a.id, 'propId', np, 'unitId', coalesce(um->>(a.data->>'unitId'), ''))
  from (select gen_random_uuid()::text as id, b.data from public.records b
    where b.org_id = t.from_org and b.col = 'maint' and b.data->>'propId' = t.prop_id
      and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(b.data->>'status', '') <> 'done') a;

  -- النسخ الموقّعة: السجل الآن، وملفاته ينسخها التطبيق إلى مجلد المستلمة بعد القبول
  for r in select * from private.xfer_docs(t.from_org, t.prop_id, d) loop
    nid := 'l-' || (lm->>(r.data->>'ref')); fs := '[]'; nx := 0;
    for f in select e from jsonb_array_elements(coalesce(r.data->'files', '[]')) e where coalesce(e->'off', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb) loop
      -- 0.62.0: لا يُنسخ إلا ملف موجود فعلاً في مجلد المسلِّمة بالمخزن وصيغته صورة أو PDF. والمحتوى المكتوب داخل السجل لا ينتقل أبداً
      f := private.xfer_file(t.from_org, f);
      if f is null then nx := nx + 1; continue; end if;
      pt := p_org::text || '/' || np || '/' || nid || '/' || gen_random_uuid()::text || case f->>'type' when 'application/pdf' then '.pdf' when 'image/png' then '.png' when 'image/webp' then '.webp' else '.jpg' end;
      insert into private.transfer_files (org_id, prop_id, path_from, path_to) values (p_org, np, f->>'path', pt);
      nf := nf + 1; fs := fs || jsonb_build_array(f || jsonb_build_object('path', pt));
    end loop;
    select l.data into x from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = lm->>(r.data->>'ref');
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'docs', nid, np,
      private.xfer_pick(r.data, array['src','type','code','title','signed','printed','demo']) || jsonb_build_object('id', nid, 'ver', 1, 'ref', x->>'id', 'files', fs,
        'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId', 'created', jsonb_build_object('by', who, 'at', at),
        'snap', coalesce(r.data->'snap', '{}'::jsonb) || jsonb_build_object('no', coalesce(x->>'no', ''), 'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId'),
        'log', jsonb_build_array(jsonb_build_object('t', 'انتقل مع العقار', 'n', 'من ' || fo || case when nx > 0 then ' · ملفات لم تنتقل: ' || nx || ' (ليست صورة أو PDF في مخزن الملفات)' else '' end, 'by', who, 'at', at))));
  end loop;
  if not p ? 'demo' then
    update public.records set data = data - 'demo' where org_id = p_org and data ? 'demo' and (prop_id = np or (col = 'tenants' and id in (select e.value from jsonb_each_text(tm) e)));
  end if;
  if nf > 0 then update public.records set data = jsonb_set(data, '{got,files}', to_jsonb(nf)) where org_id = p_org and col = 'props' and id = np; end if;

  -- المسلِّمة: علامة الاستلام على العقار، وبعدها لا يُتراجع عن التسليم
  update public.records set data = jsonb_set(data, '{moved,acc}', jsonb_build_object('org', tn, 'at', at)) where org_id = t.from_org and col = 'props' and id = t.prop_id;
  update private.prop_transfers set status = 'accepted', to_org = p_org, to_prop = np, done_at = now(), done_by = auth.uid() where id = t.id;
  insert into public.audit_log (org_id, user_id, action, table_name, row_key)
  values (p_org, auth.uid(), 'transfer_in', 'records.props', np), (t.from_org, null, 'transfer_out', 'records.props', t.prop_id);
  return jsonb_build_object('prop', np, 'files', nf, 'renum', rn);
end $$;

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 046 بنجاح' as "النتيجة", exists (select 1 from pg_trigger where tgname = 'zz_doc_no') as "الترقيم من الخادم",
  (select count(*) from pg_indexes where indexname = 'records_doc_no' and indexdef like '%no_key%') = 1 as "منع التكرار";


-- ############################################################################
-- من الملف: 047_edit_guard.sql
-- ############################################################################

-- 047 (0.67.0، 28-12-2026): حماية التعديل المتزامن (النقطة 10)
-- كان السجل يُحفظ كاملاً، فلو عدّله موظفان معاً مسح الثاني تعديل الأول بصمت.
-- 1) لكل سجل رقم إصدار (rev) يزيده الخادم مع كل تعديل.
-- 2) التطبيق يرسل مع كل تعديل رقم الإصدار الذي فُتح عليه (base_rev). إن تغيّر السجل بعده يُرفض الحفظ بالرمز KT409،
--    ومعه من عدّل ومتى. والفحص داخل معاملة الحفظ نفسها بعد قفل السجل، فالثاني ينتظر الأول ثم يُرفض.
-- 3) wid بصمة ما أُرسل: إعادة إرسال الحفظ نفسه بعد انقطاع الاتصال ليست تعارضاً.
-- السجلات: العقارات والوحدات والمستأجرون والعقود والسندات وطلبات الصيانة، ومنها الأرشفة والإلغاء. المستندات خارجها.
-- شغّله في SQL Editor بعد 046 وقبل رفع الموقع 0.67.0. لا يغيّر أي سجل، وإعادة تشغيله لا تضر.
-- إيقاف الفحص وتشغيله (أو من لوحة صاحب النظام): select public.set_edit_guard(false);   select public.set_edit_guard(true);

alter table public.records add column if not exists rev int not null default 1;
alter table public.records add column if not exists base_rev int;   -- يصل مع الطلب ولا يُحفظ
alter table public.records add column if not exists wid text;

-- seen: وصل حفظ من إصدار يرسل base_rev. قبلها يُقبل حفظ الصفحات القديمة حتى لا يتوقف العمل بين تشغيل الملف ورفع الموقع،
-- وبعدها يُرفض حفظ أي صفحة قديمة ما زالت مفتوحة، لأنها لا تقول على أي إصدار عدّلت
create table if not exists private.edit_guard (
  one   boolean primary key default true check (one),
  on_   boolean not null default true,
  seen  boolean not null default false,
  at    timestamptz not null default now(),
  by_id uuid
);
alter table private.edit_guard enable row level security;
revoke all on private.edit_guard from public, anon, authenticated;
insert into private.edit_guard default values on conflict do nothing;

create or replace function public.edit_guard() returns boolean
language sql stable security definer set search_path = '' as $$ select g.on_ from private.edit_guard g $$;
revoke execute on function public.edit_guard() from public, anon;
grant execute on function public.edit_guard() to authenticated;

create or replace function public.set_edit_guard(p_on boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and private.is_super_admin() is not true then raise exception 'not allowed' using errcode = '42501'; end if;
  update private.edit_guard set on_ = coalesce(p_on, true), at = now(), by_id = auth.uid() where one;
  return coalesce(p_on, true);
end $$;
revoke execute on function public.set_edit_guard(boolean) from public, anon;
grant execute on function public.set_edit_guard(boolean) to authenticated;

-- اسم من عدّل: عضو في المنشأة، أو الدعم الفني، أو النظام (نقل عقار مثلاً). لا يُسأل عنه إلا في منشأة السائل
create or replace function private.editor_name(p_org uuid, p_uid uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when (select m.id from private.my_membership(p_org) m) is null and private.support_level(p_org) is null then null else coalesce(
    (select coalesce(nullif(btrim(p.full_name), ''), 'موظف آخر') from public.memberships m left join public.profiles p on p.id = m.user_id where m.org_id = p_org and m.user_id = p_uid limit 1),
    (select 'الدعم الفني' from public.profiles p where p.id = p_uid and p.is_super_admin),
    'النظام') end
$$;
revoke execute on function private.editor_name(uuid, uuid) from public, anon;
grant execute on function private.editor_name(uuid, uuid) to authenticated;

create or replace function private.rec_rev() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare api boolean := tg_argv[0] = 'api'; g private.edit_guard; me uuid := auth.uid();
begin
  if tg_op = 'INSERT' then
    -- الإرسال (upsert) يمر من هنا أولاً حتى للسجل الموجود، فتبقى قيمه كما هي لفحص التعديل
    if new.base_rev is not null and exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
    if api and new.base_rev is distinct from 0 and new.base_rev is not null and new.col <> 'docs' and (select x.on_ from private.edit_guard x) then
      raise exception 'حُذف هذا السجل بعد أن فتحته' using errcode = 'KT409', detail = '{"gone":true}';
    end if;
    new.rev := 1; new.base_rev := null; new.wid := case when api then left(new.wid, 64) end;
    return new;
  end if;

  if new is not distinct from old then return new; end if;
  -- من ليس عضواً ولا دعماً ترفضه سياسة الكتابة، فلا يُكشف له شيء عن السجل
  if api and new.col <> 'docs' and ((select m.id from private.my_membership(new.org_id) m) is not null or private.support_level(new.org_id) is not null) then
    select * into g from private.edit_guard;
    if new.base_rev is null then
      if g.on_ and g.seen then
        raise exception 'هذه الصفحة من إصدار قديم. حدّث الصفحة ثم أعد التعديل' using errcode = 'P0001';
      end if;
    else
      if not g.seen then update private.edit_guard set seen = true where one and not seen; end if;
      -- الحفظ نفسه وصل من قبل وضاع رده: يبقى السجل كما هو
      if new.base_rev = old.rev - 1 and new.wid = old.wid and old.updated_by = me then return old; end if;
      if g.on_ and new.base_rev <> old.rev then
        raise exception 'عُدّل هذا السجل بعد أن فتحته، فلم يُحفظ تعديلك' using errcode = 'KT409',
          detail = jsonb_build_object('rev', old.rev, 'wid', old.wid, 'me', coalesce(old.updated_by = me, false))::text;
      end if;
    end if;
  end if;
  new.rev := old.rev + 1;
  new.wid := case when api and new.base_rev is not null then left(new.wid, 64) end;
  new.base_rev := null;
  return new;
end $$;
revoke execute on function private.rec_rev() from public, anon, authenticated;
-- أول زناد قبل الحفظ (الأسماء بالترتيب الأبجدي)، فالتعارض يُعرف قبل أي فحص آخر
drop trigger if exists a0_rec_rev_api on public.records;
create trigger a0_rec_rev_api before insert or update on public.records for each row when (current_user = 'authenticated') execute function private.rec_rev('api');
drop trigger if exists a0_rec_rev on public.records;
create trigger a0_rec_rev before insert or update on public.records for each row when (current_user <> 'authenticated') execute function private.rec_rev('');

-- أسماء خانات النوع بالعربي، لجدول المقارنة في رسالة التعارض
create or replace function private.rec_titles(c text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_object_agg(f.path, f.title), '{}'::jsonb) from private.rec_fields f where f.col = c
$$;
revoke execute on function private.rec_titles(text) from public, anon;
grant execute on function private.rec_titles(text) to authenticated;

-- من عدّل ومتى، لما يراه السائل فقط (تعمل بصلاحيته، فسياسة القراءة تسري)
create or replace function public.rec_conflict_info(p_org uuid, p_col text, p_ids text[]) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object('titles', private.rec_titles(p_col), 'rows', coalesce((
    select jsonb_object_agg(r.id, jsonb_build_object('at', r.updated_at, 'me', coalesce(r.updated_by = auth.uid(), false), 'by', private.editor_name(r.org_id, r.updated_by)))
    from public.records r where r.org_id = p_org and r.col = p_col and r.id = any(p_ids[1:200])), '{}'::jsonb))
$$;
revoke execute on function public.rec_conflict_info(uuid, text, text[]) from public, anon;
grant execute on function public.rec_conflict_info(uuid, text, text[]) to authenticated;

notify pgrst, 'reload schema';

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 047 بنجاح' as "النتيجة", (select count(*) from pg_trigger where tgname in ('a0_rec_rev', 'a0_rec_rev_api')) = 2 as "حماية التعديل المتزامن", (select g.on_ from private.edit_guard g) as "الفحص يعمل";


-- ############################################################################
-- من الملف: 048_force_archive.sql
-- ############################################################################

-- 048 (0.68.0، 28-12-2026): الأرشفة القسرية للسجلات الخاطئة (النقطة 11)
-- كان العقار أو الوحدة أو المستأجر الذي أُدخل خطأً وعليه عقود أو حركات لا يُؤرشف أبداً.
-- 1) force_archive: المدير وحده يؤرشفه بسبب مكتوب، وتُؤرشف معه في المعاملة نفسها وحداته وعقوده وسنداته وطلبات صيانته.
--    لا يُحذف شيء: كل سجل يبقى برقمه وبياناته، ويحمل void.root = «النوع:المعرّف» للسجل الذي أُرشف معه.
-- 2) force_restore: يعيد السجل وما أُرشف معه وحده. ما كان ملغى أو مؤرشفاً قبله يبقى كما كان.
-- 3) archive_plan: يفحص الموانع ويعدّ ما سيختفي قبل نافذة التأكيد، ولا يغيّر شيئاً.
-- 4) الموظف غير المدير يرفضه الخادم: في الدوال، وفي الحفظ المباشر، وفي الاسترجاع.
-- 5) لا يُسجَّل عقد أو سند أو وحدة على سجل مؤرشف من جهاز لم يصله الخبر.
-- دمج المكرر (النقطة 12) يستدعي private.arch_apply نفسها من داخل دالته.
-- شغّله في SQL Editor بعد 047 وقبل رفع الموقع 0.68.0. لا يغيّر أي سجل، وإعادة تشغيله لا تضر.

insert into private.rec_fields(col, path, title, kind, len)
  select c, 'void.root', 'أُرشف مع', 'text', 80 from unnest(array['props','units','tenants','leases','txns','maint']) c
on conflict (col, path) do nothing;

create or replace function private.is_void(d jsonb) returns boolean
language sql immutable parallel safe set search_path = '' as $$
  select coalesce(d -> 'void', 'null'::jsonb) not in ('null'::jsonb, 'false'::jsonb)
$$;
-- مؤرشف (لا ملغى): الأرشفة تُسترجع والإلغاء نهائي
create or replace function private.is_arch(d jsonb) returns boolean
language sql immutable parallel safe set search_path = '' as $$
  select private.is_void(d) and coalesce(d -> 'void' ->> 'arch', '') not in ('', 'false', '0')
$$;

-- اسم السجل كما يعرفه المستخدم
create or replace function private.arch_name(p_org uuid, p_col text, d jsonb) returns text
language sql stable set search_path = '' as $$
  select case p_col
    when 'units' then 'الوحدة ' || coalesce(d ->> 'no', '') || coalesce(' في ' || (select p.data ->> 'name' from public.records p where p.org_id = p_org and p.col = 'props' and p.id = d ->> 'propId'), '')
    when 'props' then 'العقار ' || coalesce(d ->> 'name', '')
    when 'tenants' then 'المستأجر ' || coalesce(d ->> 'name', '')
    when 'leases' then case when d ? 'bk' then 'الحجز ' else 'العقد ' end || coalesce(d ->> 'no', '')
    else coalesce(d ->> 'no', '') end
$$;

-- السجل وكل ما يرتبط به مما هو قائم الآن
create or replace function private.arch_set(p_org uuid, p_col text, p_id text) returns table(col text, id text, data jsonb)
language sql stable set search_path = '' as $$
  with r as materialized (
    select x.col, x.id, x.data from public.records x where x.org_id = p_org and x.col in ('props','units','tenants','leases','txns','maint') and not private.is_void(x.data)
  ), u as (
    select r.* from r where r.col = 'units' and ((p_col = 'props' and r.data ->> 'propId' = p_id) or (p_col = 'units' and (r.id = p_id or r.data ->> 'parentId' = p_id)))
  ), l as (
    select r.* from r where r.col = 'leases' and (r.data ->> 'unitId' in (select u.id from u) or (p_col = 'tenants' and r.data ->> 'tenantId' = p_id))
  )
  select r.* from r where r.col = p_col and r.id = p_id and p_col <> 'units'
  union all select * from u
  union all select * from l
  union all select r.* from r where r.col = 'txns' and (r.data ->> 'leaseId' in (select l.id from l) or r.data ->> 'unitId' in (select u.id from u)
      or (p_col = 'props' and r.data ->> 'propId' = p_id) or (p_col = 'tenants' and r.data ->> 'tenantId' = p_id))
  union all select r.* from r where r.col = 'maint' and (r.data ->> 'unitId' in (select u.id from u) or (p_col = 'props' and r.data ->> 'propId' = p_id))
$$;

-- الأعداد والمبالغ، لنافذة التأكيد ولسجل التدقيق
create or replace function private.arch_count(p_rows jsonb) returns jsonb
language sql stable set search_path = '' as $$
  with r as (select x.col, x.data from jsonb_to_recordset(p_rows) x(col text, id text, data jsonb)), t as (select to_char(now() at time zone 'Asia/Kuwait', 'YYYY-MM-DD') as d)
  select jsonb_build_object(
    'units', count(*) filter (where r.col = 'units'),
    'leases', count(*) filter (where r.col = 'leases' and not r.data ? 'bk'),
    'live', count(*) filter (where r.col = 'leases' and not r.data ? 'bk' and r.data ->> 'start' <= t.d and coalesce(nullif(r.data ->> 'end', ''), '9999') >= t.d),
    'books', count(*) filter (where r.col = 'leases' and r.data ? 'bk'),
    'ins', count(*) filter (where r.col = 'txns' and r.data ->> 'kind' = 'in'),
    'inSum', coalesce(sum((r.data ->> 'amount')::numeric) filter (where r.col = 'txns' and r.data ->> 'kind' = 'in' and jsonb_typeof(r.data -> 'amount') = 'number'), 0),
    'outs', count(*) filter (where r.col = 'txns' and r.data ->> 'kind' = 'out'),
    'outSum', coalesce(sum((r.data ->> 'amount')::numeric) filter (where r.col = 'txns' and r.data ->> 'kind' = 'out' and jsonb_typeof(r.data -> 'amount') = 'number'), 0),
    'maint', count(*) filter (where r.col = 'maint'))
  from t left join r on true
$$;

-- مانع الأرشفة وبديله، وفارغ إن كانت متاحة
create or replace function private.arch_block(p_org uuid, p_col text, p_id text, p_rows jsonb) returns text
language plpgsql stable set search_path = '' as $$
declare d jsonb; s text;
begin
  select r.data into d from public.records r where r.org_id = p_org and r.col = p_col and r.id = p_id;
  if d is null then return 'السجل غير موجود. حدّث الصفحة'; end if;
  if private.is_void(d) then return 'السجل مؤرشف من قبل. تجده في الإعدادات ← العقارات ← المؤرشفات'; end if;
  if p_col = 'props' and coalesce(d -> 'moved', 'null') <> 'null' then
    return case when d -> 'moved' ? 'acc' then 'استلمت العقار إدارة أخرى، فيبقى سجله كما هو. وهو لا يظهر في قوائمك ولا في إجمالياتك'
      else 'العقار مسجَّل «منقولاً» إلى إدارة أخرى. تراجع عن النقل من صفحة العقار أولاً، ثم أرشفه' end;
  end if;
  if p_col = 'units' and coalesce(d ->> 'split', '') not in ('', 'false', '0') then
    return 'الوحدة مقسمة إلى وحدات فرعية. ألغِ التقسيم من بطاقة الوحدة أولاً، أو أرشف الوحدة الفرعية الخاطئة وحدها';
  end if;
  -- سجل على عقار منقول: كشف التسليم مبني عليه
  select p.data ->> 'name' into s from jsonb_to_recordset(p_rows) x(col text, id text, data jsonb)
    left join public.records u on u.org_id = p_org and u.col = 'units' and u.id = case x.col when 'units' then x.id else x.data ->> 'unitId' end
    join public.records p on p.org_id = p_org and p.col = 'props' and p.id = coalesce(u.data ->> 'propId', x.data ->> 'propId')
    where p_col <> 'props' and coalesce(p.data -> 'moved', 'null') <> 'null' limit 1;
  if found then return 'عليه عقد أو حركة في «' || s || '» المنقول إلى إدارة أخرى، وكشف التسليم مبني عليها. صحّح بياناته بالتعديل بدل الأرشفة'; end if;
  -- عقد انتقل رصيده إلى عقد خارج ما سيُؤرشف (عقد جديد بدل القديم، أو إلغاء تقسيم شقة): أرشفة أحدهما وحده تغيّر رصيد الآخر
  select private.arch_name(p_org, 'leases', x.data) || ' مرتبط بـ' || private.arch_name(p_org, 'leases', o.data) || ' على ' || private.arch_name(p_org, 'units', un.data) into s
    from jsonb_to_recordset(p_rows) x(col text, id text, data jsonb)
    join (select o.id, o.data, o.id as k from public.records o where o.org_id = p_org and o.col = 'leases'
          union all select o.id, o.data, o.data ->> 'from' from public.records o where o.org_id = p_org and o.col = 'leases' and o.data ? 'from'
          union all select o.id, o.data, o.data -> 'moved' ->> 'to' from public.records o where o.org_id = p_org and o.col = 'leases' and o.data -> 'moved' ? 'to') o
      on o.id <> x.id and ((o.k = o.id and o.k in (x.data ->> 'from', x.data -> 'moved' ->> 'to')) or (o.k <> o.id and o.k = x.id))
    join public.records un on un.org_id = p_org and un.col = 'units' and un.id = o.data ->> 'unitId'
    where x.col = 'leases' and not private.is_void(o.data) and not exists (select 1 from jsonb_to_recordset(p_rows) y(col text, id text) where y.col = 'leases' and y.id = o.id) limit 1;
  if found then return s || '، وأرشفة أحدهما وحده تغيّر رصيد الآخر. ألغِ العقد الأحدث أولاً، أو أرشف العقار كله إن كان هو الخطأ'; end if;
  return null;
end $$;

-- مانع الاسترجاع: يعود السجل وروابطه كما كانت أو لا يعود شيء
create or replace function private.unarch_block(p_org uuid, p_col text, p_id text, p_rows jsonb) returns text
language plpgsql stable set search_path = '' as $$
declare d jsonb; s text; lim int;
begin
  select r.data into d from public.records r where r.org_id = p_org and r.col = p_col and r.id = p_id;
  if d is null then return 'السجل غير موجود. حدّث الصفحة'; end if;
  if not private.is_void(d) then return 'السجل ليس في المؤرشفات. حدّث الصفحة'; end if;
  if d -> 'void' ->> 'root' is distinct from p_col || ':' || p_id then
    return 'أُرشف هذا السجل مع غيره، فاسترجع السجل الذي أُرشف معه'; end if;
  -- مرتبط بسجل آخر ما زال مؤرشفاً
  select private.arch_name(p_org, p.col, p.data) into s from jsonb_to_recordset(p_rows) x(col text, id text, data jsonb)
    cross join lateral (values ('props', x.data ->> 'propId'), ('units', x.data ->> 'unitId'), ('units', x.data ->> 'parentId'), ('tenants', x.data ->> 'tenantId'), ('leases', x.data ->> 'leaseId')) k(c, i)
    join public.records p on p.org_id = p_org and p.col = k.c and p.id = k.i and private.is_arch(p.data)
    where (p.col <> 'leases' or p.data -> 'void' ? 'root') and p.data -> 'void' ->> 'root' is distinct from p_col || ':' || p_id limit 1;
  if found then return s || ' ما زال مؤرشفاً، وعليه عقد أو حركة من هذا السجل. استرجعه أولاً ثم أعد المحاولة'; end if;
  select x.data ->> 'no' into s from jsonb_to_recordset(p_rows) x(col text, id text, data jsonb)
    join public.records u on u.org_id = p_org and u.col = 'units' and not private.is_void(u.data) and u.data ->> 'propId' = x.data ->> 'propId'
      and coalesce(u.data ->> 'bld', '') = coalesce(x.data ->> 'bld', '') and u.data ->> 'no' = x.data ->> 'no'
    where x.col = 'units' limit 1;
  if found then return 'توجد وحدة نشطة بالرقم نفسه (' || s || '). غيّر رقمها أولاً ثم استرجع'; end if;
  select private.arch_name(p_org, 'leases', x.data) || ' يتداخل مع ' || private.arch_name(p_org, 'leases', o.data) || ' على ' || private.arch_name(p_org, 'units', u.data) into s
    from jsonb_to_recordset(p_rows) x(col text, id text, data jsonb)
    join public.records u on u.org_id = p_org and u.col = 'units' and u.id = x.data ->> 'unitId'
    join public.records o on o.org_id = p_org and o.col = 'leases' and private.lease_live(o.data)
      and coalesce(o.data ->> 'start', '') <= coalesce(nullif(x.data ->> 'end', ''), '9999') and coalesce(nullif(o.data ->> 'end', ''), '9999') >= coalesce(x.data ->> 'start', '')
    join public.records v on v.org_id = p_org and v.col = 'units' and v.id = o.data ->> 'unitId'
      and (v.id = u.id or v.data ->> 'parentId' = u.id or u.data ->> 'parentId' = v.id)
    where x.col = 'leases' and private.lease_live(x.data - 'void') limit 1;
  if found then return s || '. أنهِ العقد الأحدث أو ألغه أولاً ثم استرجع'; end if;
  select o.units_limit into lim from public.organizations o where o.id = p_org;
  if lim is not null and exists (select 1 from jsonb_to_recordset(p_rows) x(col text) where x.col = 'units')
     and (select count(*) from public.records r where r.org_id = p_org and r.col = 'units' and not r.data ? 'void')
       + (select count(*) from jsonb_to_recordset(p_rows) x(col text) where x.col = 'units') > lim then
    return 'الاسترجاع يتجاوز حد الوحدات في باقتك (' || lim || ')'; end if;
  return null;
end $$;

-- الأرشفة نفسها، بلا فحص دور: يستدعيها force_archive، ودمج المكرر لاحقاً من داخل معاملته
create or replace function private.arch_apply(p_org uuid, p_col text, p_id text, p_reason text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare rows_ jsonb; b text; n jsonb; v jsonb; nm text; w text := btrim(coalesce(p_reason, ''));
begin
  if p_col is null or p_col not in ('props','units','tenants') then raise exception 'نوع السجل غير صحيح' using errcode = '22023'; end if;
  if length(w) < 3 then raise exception 'اكتب سبب الأرشفة' using errcode = '22023'; end if;
  -- من يحفظ عقداً أو سنداً في المنشأة الآن ينتهي أولاً، ومن يأتي بعد الأرشفة يراها (a5_rec_arch)
  perform pg_advisory_xact_lock(hashtextextended('arch/' || p_org::text, 0));
  select coalesce(jsonb_agg(to_jsonb(s)), '[]') into rows_ from private.arch_set(p_org, p_col, p_id) s;
  b := private.arch_block(p_org, p_col, p_id, rows_);
  if b is not null then raise exception '%', b using errcode = 'P0001'; end if;
  n := private.arch_count(rows_);
  select private.arch_name(p_org, p_col, r.data) into nm from public.records r where r.org_id = p_org and r.col = p_col and r.id = p_id;
  v := jsonb_build_object('reason', left(w, 500), 'arch', 1, 'root', p_col || ':' || p_id,
    'by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'byId', coalesce(auth.uid()::text, ''),
    'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  update public.records r set data = r.data || jsonb_build_object('void', v)
    from jsonb_to_recordset(rows_) x(col text, id text) where r.org_id = p_org and r.col = x.col and r.id = x.id;
  insert into public.audit_log(org_id, user_id, action, table_name, row_key, after)
    values (p_org, auth.uid(), 'force_archive', 'records.' || p_col, p_id, jsonb_build_object('name', nm, 'reason', v -> 'reason', 'by', v -> 'by', 'n', n));
  return jsonb_build_object('name', nm, 'n', n);
end $$;

create or replace function private.unarch_apply(p_org uuid, p_col text, p_id text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare rows_ jsonb; b text; n jsonb; nm text; rs text;
begin
  perform pg_advisory_xact_lock(hashtextextended('arch/' || p_org::text, 0));
  select coalesce(jsonb_agg(jsonb_build_object('col', r.col, 'id', r.id, 'data', r.data)), '[]') into rows_
    from public.records r where r.org_id = p_org and r.data -> 'void' ->> 'root' = p_col || ':' || p_id;
  b := private.unarch_block(p_org, p_col, p_id, rows_);
  if b is not null then raise exception '%', b using errcode = 'P0001'; end if;
  n := private.arch_count(rows_);
  select private.arch_name(p_org, p_col, r.data), r.data -> 'void' ->> 'reason' into nm, rs from public.records r where r.org_id = p_org and r.col = p_col and r.id = p_id;
  update public.records r set data = r.data - 'void'
    from jsonb_to_recordset(rows_) x(col text, id text) where r.org_id = p_org and r.col = x.col and r.id = x.id;
  insert into public.audit_log(org_id, user_id, action, table_name, row_key, after)
    values (p_org, auth.uid(), 'force_restore', 'records.' || p_col, p_id, jsonb_build_object('name', nm, 'reason', rs,
      'by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'n', n));
  return jsonb_build_object('name', nm, 'n', n);
end $$;
revoke execute on function private.is_void(jsonb), private.is_arch(jsonb), private.arch_name(uuid, text, jsonb), private.arch_set(uuid, text, text), private.arch_count(jsonb),
  private.arch_block(uuid, text, text, jsonb), private.unarch_block(uuid, text, text, jsonb), private.arch_apply(uuid, text, text, text), private.unarch_apply(uuid, text, text) from public, anon, authenticated;

-- المدير وحده، والحساب ليس للقراءة فقط
create or replace function private.arch_mgr(p_org uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or private.my_role(p_org) is distinct from 'manager' then raise exception 'الأرشفة القسرية والاسترجاع منها لمدير المنشأة فقط' using errcode = '42501'; end if;
  if not private.org_writable(p_org) then raise exception 'الحساب للقراءة فقط، فلا تتاح الأرشفة' using errcode = '42501'; end if;
end $$;
revoke execute on function private.arch_mgr(uuid) from public, anon, authenticated;

-- قبل نافذة التأكيد: المانع إن وُجد، وما سيختفي (أو ما سيرجع مع p_back). لا يغيّر شيئاً
create or replace function public.archive_plan(p_org uuid, p_col text, p_id text, p_back boolean default false) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare rows_ jsonb;
begin
  perform private.arch_mgr(p_org);
  if p_col is null or p_col not in ('props','units','tenants') then raise exception 'نوع السجل غير صحيح' using errcode = '22023'; end if;
  if p_back then
    select coalesce(jsonb_agg(jsonb_build_object('col', r.col, 'id', r.id, 'data', r.data)), '[]') into rows_ from public.records r where r.org_id = p_org and r.data -> 'void' ->> 'root' = p_col || ':' || p_id;
  else select coalesce(jsonb_agg(to_jsonb(s)), '[]') into rows_ from private.arch_set(p_org, p_col, p_id) s; end if;
  return jsonb_build_object('block', case when p_back then private.unarch_block(p_org, p_col, p_id, rows_) else private.arch_block(p_org, p_col, p_id, rows_) end,
    'n', private.arch_count(rows_),
    'signed', (select count(*) from jsonb_to_recordset(rows_) x(col text, id text) join public.records d on d.org_id = p_org and d.col = 'docs' and d.data ->> 'ref' = x.id
      and d.data ->> 'src' = case x.col when 'leases' then 'l' when 'txns' then 't' end and coalesce(d.data -> 'signed', 'null') <> 'null' and coalesce(d.data -> 'next', 'null') = 'null'));
end $$;
create or replace function public.force_archive(p_org uuid, p_col text, p_id text, p_reason text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin perform private.arch_mgr(p_org); return private.arch_apply(p_org, p_col, p_id, p_reason); end $$;
create or replace function public.force_restore(p_org uuid, p_col text, p_id text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin perform private.arch_mgr(p_org); return private.unarch_apply(p_org, p_col, p_id); end $$;
revoke execute on function public.archive_plan(uuid, text, text, boolean), public.force_archive(uuid, text, text, text), public.force_restore(uuid, text, text) from public, anon;
grant execute on function public.archive_plan(uuid, text, text, boolean), public.force_archive(uuid, text, text, text), public.force_restore(uuid, text, text) to authenticated;

-- الحفظ المباشر من التطبيق أو من غيره
create or replace function private.rec_arch_guard() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare o jsonb; nw boolean; mgr boolean; k text; i text; pc text; pd jsonb;
begin
  -- الحفظ (upsert) فوق سجل موجود يُفحص في UPDATE
  if tg_op = 'UPDATE' then o := old.data;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
  nw := private.is_void(new.data);
  if o is not null and coalesce(o -> 'void', 'null') is distinct from coalesce(new.data -> 'void', 'null') and (o -> 'void' ? 'root' or new.data -> 'void' ? 'root') then
    raise exception 'هذا السجل من الأرشفة القسرية، ولا يُسترجع إلا من المدير في الإعدادات ← العقارات ← المؤرشفات' using errcode = '42501';
  end if;
  mgr := coalesce(private.my_role(new.org_id) = 'manager', false) or coalesce(private.support_level(new.org_id) in ('edit','full'), false);
  -- سجل جديد يحمل العلامة: المدير يسترجع نسخة احتياطية
  if o is null and new.data -> 'void' ? 'root' and not mgr then raise exception 'الأرشفة القسرية لمدير المنشأة فقط' using errcode = '42501'; end if;
  if nw then
    -- أرشفة عادية لسجل عليه عقود أو حركات: الشاشة تمنعها، وهنا يُمنع الطلب المباشر
    if new.col in ('props','units','tenants') and not mgr and not private.is_void(coalesce(o, '{}'))
       and exists (select 1 from private.arch_set(new.org_id, new.col, new.id) a where a.col in ('leases','txns')) then
      raise exception 'عليه عقود أو حركات مالية، وأرشفته القسرية لمدير المنشأة فقط' using errcode = '42501';
    end if;
    return new;
  end if;
  if new.col = 'props' then return new; end if;
  -- لا يُسجَّل شيء قائم على سجل مؤرشف. الحفظ ينتظر أرشفة جارية ثم يراها
  perform pg_advisory_xact_lock_shared(hashtextextended('arch/' || new.org_id::text, 0));
  -- كل أصل بمفتاحه مباشرة، فلا يبطئ الحفظ مهما كثرت السجلات. ومن لم تتغير روابطه لا يُفحص
  foreach k in array array['propId','unitId','parentId','tenantId','leaseId'] loop
    i := new.data ->> k;
    continue when coalesce(i, '') = '' or (o is not null and not private.is_void(o) and o ->> k = i);
    pc := case k when 'propId' then 'props' when 'tenantId' then 'tenants' when 'leaseId' then 'leases' else 'units' end;
    select r.data into pd from public.records r where r.org_id = new.org_id and r.col = pc and r.id = i and r.data ? 'void';
    if found and private.is_arch(pd) then
      raise exception '%', private.arch_name(new.org_id, pc, pd) || ' مؤرشف، فلا يُسجَّل عليه شيء. حدّث الصفحة' using errcode = 'P0001';
    end if;
  end loop;
  return new;
end $$;
revoke execute on function private.rec_arch_guard() from public, anon, authenticated;
drop trigger if exists a5_rec_arch on public.records;
create trigger a5_rec_arch before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col in ('props','units','tenants','leases','txns','maint')) execute function private.rec_arch_guard();

-- منع تداخل العقود (015) كما هو، ومعه إصلاح: خانة «التقسيم» مجموعة خانات لا نعم/لا، فكان تأجير الشقة المقسمة كاملة يُرفض.
-- وزيادة: الراجع من الأرشفة القسرية فحصه unarch_block، فيعود كما كان ولو كان متداخلاً مع عقد آخر عاد معه
create or replace function private.lease_no_overlap() returns trigger
language plpgsql security definer set search_path = '' as $$
declare u text := new.data->>'unitId'; s text := coalesce(new.data->>'start', ''); e text := coalesce(nullif(new.data->>'end', ''), '9999');
  ud jsonb; root text; us text[];
begin
  if coalesce(u, '') = '' or not private.lease_live(new.data) then return new; end if;
  if tg_op = 'INSERT' then
    -- البيانات التجريبية تُحمَّل دفعة واحدة جاهزة. والسجل الموجود (upsert) يُفحص في UPDATE
    if new.data ? 'demo' or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id = new.id) then return new; end if;
  elsif old.data->'void' ? 'root' and new.data = old.data - 'void' then return new;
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
  if coalesce(ud->>'split', '') not in ('', 'false', '0') then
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

notify pgrst, 'reload schema';

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 048 بنجاح' as "النتيجة", (select count(*) from pg_trigger where tgname = 'a5_rec_arch') = 1 as "حماية المؤرشف",
  has_function_privilege('authenticated', 'public.force_archive(uuid,text,text,text)', 'execute') and not has_function_privilege('anon', 'public.force_archive(uuid,text,text,text)', 'execute') as "الأرشفة القسرية جاهزة";


-- ############################################################################
-- من الملف: 049_merge_duplicates.sql
-- ############################################################################

-- 049 (0.69.0، 28-12-2026): منع التكرار عند الإدخال ودمج المكرر (النقطة 12)
-- 1) قاعدة التشابه: private.sim_tenant وprivate.sim_prop، وهي نفسها assets/match.js في التطبيق (tools/test-match.mjs يقارن بينهما).
--    الدرجات: 3 تطابق مؤكد، 2 تشابه محتمل، 1 الاسم وحده.
-- 2) find_similar: يسأله التطبيق قبل الحفظ. من لا يرى السجل الموجود (خارج عقاراته) يعرف أنه مسجَّل فقط، بلا بياناته.
-- 3) زناد a6_rec_dup: مستأجر أو عقار مطابق مطابقة مؤكدة لا يُحفظ إلا بقرار مسجل (dupOk). يبدأ «تسجيلاً فقط» في القاعدة القائمة،
--    ويُفعَّل من لوحة صاحب النظام أو: select public.set_dup_guard(true). والقاعدة الجديدة تبدأ مفعَّلة.
-- 4) merge_plan وmerge_records وmerge_undo للمدير وحده: معاينة، ودمج، وتراجع. الأرقام لا تتغير، ولا يُحذف شيء.
--    الزائد يُؤرشف بـ private.arch_apply (048) ويحمل void.into = الأصل.
-- شغّله في SQL Editor بعد 048 وقبل رفع الموقع 0.69.0. لا يغيّر أي سجل، وإعادة تشغيله لا تضر.

insert into private.rec_fields(col, path, title, kind, len)
  select c, x.p, x.t, x.k, x.l from unnest(array['props','tenants']) c, (values ('dupOk','قرار الإنشاء رغم التشابه','obj',null::int), ('dupOk.of','السجلات المشابهة','arr',null),
    ('dupOk.reason','سبب الإنشاء رغم التشابه','text',500), ('dupOk.by','قرّره','text',120), ('dupOk.byId','معرّف من قرّره','id',64), ('dupOk.at','وقت القرار','stamp',null), ('void.into','دُمج في','id',64)) x(p, t, k, l)
  union all values ('tenants', 'imported', 'مستورد من Excel', 'flag', null::int)
on conflict (col, path) do nothing;

-- ===== 1) القاعدة =====
create or replace function private.dig(t text) returns text language sql immutable parallel safe set search_path = '' as $$
  select translate(coalesce(t, ''), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789') $$;
create or replace function private.nm_key(t text) returns text language sql immutable parallel safe set search_path = '' as $$
  select regexp_replace(translate(lower(private.dig(t)), 'أإآٱةىؤئ', 'ااااهيوي'), '[\u064B-\u065F\u0670\u0640\s\u00A0\u200B-\u200F\u202A-\u202E\u2066-\u2069.,،؛:_/\\()''"-]', '', 'g') $$;
create or replace function private.id_key(t text) returns text language sql immutable parallel safe set search_path = '' as $$
  select case when strpos(coalesce(t, ''), '•') > 0 then '' else regexp_replace(upper(private.dig(t)), '[^A-Z0-9]', '', 'g') end $$;
create or replace function private.tel_key(t text) returns text language sql immutable parallel safe set search_path = '' as $$
  select case when btrim(r) ~ '^(\+|00)' then regexp_replace(d, '^0+', '') when length(d) = 8 then '965' || d else regexp_replace(d, '^0+', '') end
  from (select private.dig(t) as r, regexp_replace(private.dig(t), '[^0-9]', '', 'g') as d) x $$;
create or replace function private.tel_same(a text, b text) returns boolean language sql immutable parallel safe set search_path = '' as $$
  select length(x) >= 7 and length(y) >= 7 and (x = y or (ba and right(y, length(x)) = x) or (bb and right(x, length(y)) = y))
  from (select private.tel_key(a) as x, private.tel_key(b) as y,
    btrim(private.dig(a)) !~ '^(\+|00)' and length(regexp_replace(private.dig(a), '[^0-9]', '', 'g')) <> 8 as ba,
    btrim(private.dig(b)) !~ '^(\+|00)' and length(regexp_replace(private.dig(b), '[^0-9]', '', 'g')) <> 8 as bb) k $$;
create or replace function private.id_diff(a text, b text) returns boolean language sql immutable parallel safe set search_path = '' as $$
  select coalesce(a, '') <> '' and coalesce(b, '') <> '' and (btrim(a) ~* '^[A-Z]') = (btrim(b) ~* '^[A-Z]') and case
    when private.id_key(a) <> '' and private.id_key(b) <> '' then private.id_key(a) <> private.id_key(b)
    else coalesce(upper(substring(btrim(private.dig(a)) from '([A-Za-z0-9]{4})$')) <> upper(substring(btrim(private.dig(b)) from '([A-Za-z0-9]{4})$')), false) end $$;
create or replace function private.sim_tenant(a jsonb, b jsonb) returns table(lvl int, why text[]) language sql immutable parallel safe set search_path = '' as $$
  select l, case when l = 0 then '{}' else array_remove(array[case when id then 'id' end, case when nm then 'name' end, case when tel then 'tel' end, case when l > 1 and df then 'idx' end], null) end
  from (select *, case when id or (nm and tel and not df) then 3 when tel then 2 when nm and not df then 1 else 0 end as l
    from (select private.id_key(a ->> 'civil') <> '' and private.id_key(a ->> 'civil') = private.id_key(b ->> 'civil') as id, private.tel_same(a ->> 'phone', b ->> 'phone') as tel,
      private.nm_key(a ->> 'name') <> '' and private.nm_key(a ->> 'name') = private.nm_key(b ->> 'name') as nm, private.id_diff(a ->> 'civil', b ->> 'civil') as df) x) y $$;
create or replace function private.sim_prop(a jsonb, b jsonb) returns table(lvl int, why text[]) language sql immutable parallel safe set search_path = '' as $$
  select l, case when l = 0 then '{}' else array_remove(array[case when pc then 'paci' end, case when nm then 'name' end, case when ad then 'addr' when nm and ar then 'area' end], null) end
  from (select *, case when pc or (nm and ar) then 3 when ad or nm then 2 else 0 end as l
    from (select *, ar and bp as ad from (select private.id_key(a ->> 'paci') <> '' and private.id_key(a ->> 'paci') = private.id_key(b ->> 'paci') as pc,
      private.nm_key(a ->> 'name') <> '' and private.nm_key(a ->> 'name') = private.nm_key(b ->> 'name') as nm, private.nm_key(a ->> 'area') <> '' and private.nm_key(a ->> 'area') = private.nm_key(b ->> 'area') as ar,
      private.nm_key(a ->> 'block') <> '' and private.nm_key(a ->> 'block') = private.nm_key(b ->> 'block') and private.nm_key(a ->> 'plot') <> '' and private.nm_key(a ->> 'plot') = private.nm_key(b ->> 'plot') as bp) x) z) y $$;
revoke execute on function private.dig(text), private.nm_key(text), private.id_key(text), private.tel_key(text), private.tel_same(text, text), private.id_diff(text, text), private.sim_tenant(jsonb, jsonb), private.sim_prop(jsonb, jsonb) from public, anon;
-- الفهارس تحسب المفتاح باسم من يحفظ
grant execute on function private.dig(text), private.nm_key(text), private.tel_key(text) to authenticated, service_role;
create index if not exists records_ten_name on public.records (org_id, private.nm_key(data ->> 'name')) where col = 'tenants';
create index if not exists records_ten_tel on public.records (org_id, right(private.tel_key(data ->> 'phone'), 7)) where col = 'tenants';
create index if not exists tenant_ids_key on private.tenant_ids (org_id, private.id_key(civil));

-- السجل برقم الهوية الكامل
create or replace function private.ten_full(p_org uuid, p_id text, d jsonb) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when strpos(coalesce(d ->> 'civil', ''), '•') > 0 then d || coalesce((select jsonb_build_object('civil', t.civil) from private.tenant_ids t where t.org_id = p_org and t.tenant_id = p_id), '{}') else d end $$;

-- المتشابهون القائمون مع سجل: الأقوى أولاً
create or replace function private.sim_find(p_org uuid, p_col text, p_id text, d jsonb) returns table(id text, lvl int, why text[], data jsonb)
language sql volatile security definer set search_path = '' as $$
  select c.id, s.lvl, s.why, c.data from (
      select r.id from public.records r where p_col = 'tenants' and r.org_id = p_org and r.col = 'tenants' and private.nm_key(r.data ->> 'name') = private.nm_key(d ->> 'name')
      union select r.id from public.records r where p_col = 'tenants' and length(private.tel_key(d ->> 'phone')) >= 7 and r.org_id = p_org and r.col = 'tenants' and right(private.tel_key(r.data ->> 'phone'), 7) = right(private.tel_key(d ->> 'phone'), 7)
      union select t.tenant_id from private.tenant_ids t where p_col = 'tenants' and private.id_key(d ->> 'civil') <> '' and t.org_id = p_org and private.id_key(t.civil) = private.id_key(d ->> 'civil')) k
    join public.records c on c.org_id = p_org and c.col = 'tenants' and c.id = k.id
    cross join lateral private.sim_tenant(d, private.ten_full(p_org, c.id, c.data)) s
    where p_col = 'tenants' and c.id <> coalesce(p_id, '') and not private.is_void(c.data) and s.lvl > 0
  union all
  select c.id, s.lvl, s.why, c.data from public.records c cross join lateral private.sim_prop(d, c.data) s
    where p_col = 'props' and c.org_id = p_org and c.col = 'props' and c.id <> coalesce(p_id, '') and not private.is_void(c.data) and coalesce(c.data -> 'moved', 'null') = 'null' and s.lvl > 0
  order by 2 desc, 1 $$;

-- هل يرى المستخدم هذا السجل
create or replace function private.sim_seen(p_org uuid, p_col text, p_id text, d jsonb) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare m public.memberships;
begin
  if private.support_level(p_org) is not null then return true; end if;
  select * into m from private.my_membership(p_org);
  if private.sees_all(m) then return true; end if;
  if p_col = 'props' then return private.sees_prop(m, p_id); end if;
  return p_org::text || '/' || p_id in (select private.scope_tenants()) or coalesce(d -> 'created' ->> 'byId' = m.user_id::text, false);
end $$;
revoke execute on function private.ten_full(uuid, text, jsonb), private.sim_find(uuid, text, text, jsonb), private.sim_seen(uuid, text, text, jsonb) from public, anon, authenticated;

create or replace function public.find_similar(p_org uuid, p_col text, p_rec jsonb, p_id text default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb;
begin
  if p_col is null or p_col not in ('props','tenants') then raise exception 'نوع السجل غير صحيح' using errcode = '22023'; end if;
  if not (private.can_op(p_org, case p_col when 'props' then 'props' else 'people' end || '.create') or private.can_op(p_org, case p_col when 'props' then 'props' else 'people' end || '.edit')
    or coalesce(private.support_level(p_org) in ('edit','full'), false)) then raise exception 'not allowed' using errcode = '42501'; end if;
  if p_col = 'tenants' and p_id is not null then p_rec := private.ten_full(p_org, p_id, p_rec); end if;
  select coalesce(jsonb_agg(case when q.seen then jsonb_build_object('id', q.id, 'lvl', q.lvl, 'why', q.why) else jsonb_build_object('lvl', q.lvl, 'why', q.why) end order by q.lvl desc), '[]') into r
    from (select s.id, s.lvl, s.why, private.sim_seen(p_org, p_col, s.id, s.data) as seen from (select * from private.sim_find(p_org, p_col, p_id, p_rec) limit 10) s) q;
  return r;
end $$;
revoke execute on function public.find_similar(uuid, text, jsonb, text) from public, anon;
grant execute on function public.find_similar(uuid, text, jsonb, text) to authenticated;

-- ===== 2) المنع في الخادم =====
create table if not exists private.dup_guard (
  one   boolean primary key default true check (one),
  on_   boolean not null,
  at    timestamptz not null default now(),
  by_id uuid
);
alter table private.dup_guard enable row level security;
revoke all on private.dup_guard from public, anon, authenticated;
insert into private.dup_guard(on_) select not exists (select 1 from public.records) on conflict do nothing;
create or replace function public.dup_guard() returns boolean language sql stable security definer set search_path = '' as $$ select g.on_ from private.dup_guard g $$;
create or replace function public.set_dup_guard(p_on boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and private.is_super_admin() is not true then raise exception 'not allowed' using errcode = '42501'; end if;
  update private.dup_guard set on_ = coalesce(p_on, true), at = now(), by_id = auth.uid() where one;
  return coalesce(p_on, true);
end $$;
revoke execute on function public.dup_guard(), public.set_dup_guard(boolean) from public, anon;
grant execute on function public.dup_guard(), public.set_dup_guard(boolean) to authenticated;

create or replace function private.rec_dup_guard() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare o jsonb; d jsonb := new.data; x record; ok boolean := jsonb_typeof(new.data -> 'dupOk') = 'object' and length(btrim(coalesce(new.data -> 'dupOk' ->> 'reason', ''))) >= 3; k text; st jsonb;
begin
  -- الحفظ (upsert) فوق سجل موجود يُفحص في UPDATE. والملغى والتجريبي والمستورد خارج الفحص، ومن ليس من المنشأة ترفضه سياسة الكتابة
  if jsonb_typeof(d) is distinct from 'object' then return new; end if;
  if tg_op = 'UPDATE' then o := old.data;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
  if private.my_role(new.org_id) is null and private.support_level(new.org_id) is null then return new; end if;
  -- القرار يختمه الخادم باسم صاحبه ووقته، ولا يتغير إلا بقرار جديد
  if d ? 'dupOk' then
    if not ok then new.data := d - 'dupOk'; d := new.data;
    elsif o is null or (o -> 'dupOk') is distinct from (d -> 'dupOk') then
      st := jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'byId', coalesce(auth.uid()::text, ''), 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
      if o is null or (o -> 'dupOk' -> 'of', o -> 'dupOk' -> 'reason') is distinct from (d -> 'dupOk' -> 'of', d -> 'dupOk' -> 'reason') then
        if not d ? 'demo' then
          new.data := jsonb_set(d, '{dupOk}', (d -> 'dupOk') || st); d := new.data;
          insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'dup_ok', 'records.' || new.col, new.id,
            jsonb_build_object('name', private.arch_name(new.org_id, new.col, d), 'reason', d -> 'dupOk' -> 'reason', 'of', d -> 'dupOk' -> 'of', 'by', st -> 'by'));
        end if;
      else new.data := jsonb_set(d, '{dupOk}', o -> 'dupOk'); d := new.data; end if;
    end if;
  end if;
  if private.is_void(d) or d ? 'demo' or d ? 'imported' or (new.col = 'props' and coalesce(d -> 'moved', 'null') <> 'null') then return new; end if;
  -- تعديل لا يمس ما تُبنى عليه المطابقة لا يُفحص
  if o is not null and not private.is_void(o) and (case new.col when 'tenants' then (d ->> 'name', d ->> 'phone', d ->> 'civil') is not distinct from (o ->> 'name', o ->> 'phone', o ->> 'civil')
      else (d ->> 'name', d ->> 'area', d ->> 'paci') is not distinct from (o ->> 'name', o ->> 'area', o ->> 'paci') end) then return new; end if;
  if o is not null and private.is_void(o) then return new; end if; -- استرجاع من المؤرشفات
  -- جهازان يسجّلان الشخص نفسه في اللحظة نفسها: الثاني ينتظر الأول ثم يراه
  perform pg_advisory_xact_lock(hashtextextended('dup/' || new.org_id::text, 0));
  if new.col = 'tenants' then d := private.ten_full(new.org_id, new.id, d); end if;
  for x in select s.id, s.why, s.data, private.sim_seen(new.org_id, new.col, s.id, s.data) as seen from private.sim_find(new.org_id, new.col, new.id, d) s where s.lvl = 3 loop
    continue when ok and jsonb_typeof(d -> 'dupOk' -> 'of') = 'array' and (d -> 'dupOk' -> 'of' ? x.id or (not x.seen and d -> 'dupOk' -> 'of' ? '?'));
    if not (select g.on_ from private.dup_guard g) then
      insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'dup_seen', 'records.' || new.col, new.id, jsonb_build_object('of', x.id, 'why', to_jsonb(x.why)));
      return new;
    end if;
    raise exception '%', case when new.col = 'props' then 'العقار مسجَّل من قبل' else 'المستأجر مسجَّل من قبل' end || case when x.seen then ' باسم «' || coalesce(x.data ->> 'name', '') || '»' else ' خارج نطاق عقاراتك' end || '. استخدم الموجود، أو أنشئه بقرار وسبب مكتوب'
      using errcode = 'KT410', detail = jsonb_build_object('id', case when x.seen then x.id end, 'why', to_jsonb(x.why))::text;
  end loop;
  return new;
end $$;
revoke execute on function private.rec_dup_guard() from public, anon, authenticated;
drop trigger if exists a6_rec_dup on public.records;
create trigger a6_rec_dup before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col in ('props','tenants')) execute function private.rec_dup_guard();

-- ===== 3) الدمج =====
create table if not exists private.merges (
  id      uuid primary key default gen_random_uuid(),
  org_id  uuid not null references public.organizations(id) on delete cascade,
  col     text not null,
  keep_id text not null,
  drop_id text not null,
  changes jsonb not null,           -- كل خانة تغيّرت: {c, i, k, o, n}
  members jsonb not null default '[]',
  n       jsonb not null default '{}',
  at      timestamptz not null default now(),
  by_id   uuid,
  undone_at timestamptz,
  undone_by uuid
);
create index if not exists merges_drop on private.merges (org_id, col, drop_id);
alter table private.merges enable row level security;
revoke all on private.merges from public, anon, authenticated;

create or replace function private.blank(j jsonb) returns boolean language sql immutable parallel safe set search_path = '' as $$
  select coalesce(j, 'null') in ('null', '""', '[]', '{}') $$;
-- تغيير خانة: o القيمة قبل الدمج (ناقصة = لم تكن موجودة) وn بعده
create or replace function private.ch(c text, i text, k text, o jsonb, n jsonb) returns jsonb language sql immutable parallel safe set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object('c', c, 'i', i, 'k', k)) || case when o is null then '{}' else jsonb_build_object('o', o) end || case when n is null then '{}' else jsonb_build_object('n', n) end $$;

-- ما سيتغير وموانعه، بلا أي كتابة. تقرؤه المعاينة ثم ينفذه الدمج نفسه، فلا يختلفان
create or replace function private.merge_calc(p_org uuid, p_col text, p_keep text, p_drop text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_variable
declare a jsonb; b jsonb; ch jsonb := '[]'; fill jsonb := '[]'; diff jsonb := '[]'; warn jsonb := '[]'; um jsonb := '{}'; bm jsonb := '{}'; bl jsonb; f record; x record; s text; keys text[]; rows_ jsonb; un jsonb := null; docs int; voided int;
begin
  if p_col is null or p_col not in ('props','tenants') then raise exception 'نوع السجل غير صحيح' using errcode = '22023'; end if;
  if p_keep = p_drop then return jsonb_build_object('block', 'اختر سجلين مختلفين'); end if;
  select r.data into a from public.records r where r.org_id = p_org and r.col = p_col and r.id = p_keep;
  select r.data into b from public.records r where r.org_id = p_org and r.col = p_col and r.id = p_drop;
  if a is null or b is null then return jsonb_build_object('block', 'السجل غير موجود. حدّث الصفحة'); end if;
  if private.is_void(a) then return jsonb_build_object('block', 'السجل الأصل مؤرشف. استرجعه أولاً أو اختر غيره'); end if;
  if private.is_void(b) then return jsonb_build_object('block', 'السجل الزائد مؤرشف من قبل. حدّث الصفحة'); end if;

  if p_col = 'tenants' then
    keys := array['civil','phone','nat','kind','work','email'];
    select coalesce(jsonb_agg(private.ch(r.col, r.id, 'tenantId', to_jsonb(p_drop), to_jsonb(p_keep))), '[]') into ch
      from public.records r where r.org_id = p_org and r.col in ('leases','txns','docs') and r.data ->> 'tenantId' = p_drop;
    -- من له عقد ليس ضيفاً فقط
    if a ? 'guest' and not b ? 'guest' then ch := ch || private.ch('tenants', p_keep, 'guest', a -> 'guest', null); end if;
    if private.id_diff(private.ten_full(p_org, p_keep, a) ->> 'civil', private.ten_full(p_org, p_drop, b) ->> 'civil') then
      warn := warn || to_jsonb('رقما الهوية مختلفان. تأكد أنهما شخص واحد قبل الدمج'::text); end if;
  else
    keys := array['paci','gov','area','block','street','avenue','plot','owner','costs','bkc','sharedParking'];
    if coalesce(a -> 'moved', 'null') <> 'null' or coalesce(b -> 'moved', 'null') <> 'null' then return jsonb_build_object('block', 'أحد العقارين منقول إلى إدارة أخرى، وكشف التسليم مبني على سجله، فلا يُدمج'); end if;
    if (jsonb_typeof(a -> 'blds') is not distinct from 'array') <> (jsonb_typeof(b -> 'blds') is not distinct from 'array') then return jsonb_build_object('block', 'أحدهما مجمع فيه عمارات والآخر عقار واحد، فلا يُدمجان'); end if;
    -- العمارات بأسمائها، والزائدة تُضاف إلى الأصل
    if jsonb_typeof(a -> 'blds') = 'array' then
      bl := a -> 'blds';
      for f in select e from jsonb_array_elements(b -> 'blds') e loop
        select e2 ->> 'id' into s from jsonb_array_elements(bl) e2 where private.nm_key(e2 ->> 'name') = private.nm_key(f.e ->> 'name') limit 1;
        if s is null then bl := bl || jsonb_build_array(f.e); s := f.e ->> 'id'; end if;
        bm := bm || jsonb_build_object(f.e ->> 'id', s);
      end loop;
      if bl <> a -> 'blds' then ch := ch || private.ch('props', p_keep, 'blds', a -> 'blds', bl); end if;
    end if;
    -- الوحدة 101 في الاثنين وحدة واحدة: تنتقل عقودها إلى وحدة الأصل
    select coalesce(jsonb_object_agg(d.id, k.id), '{}') into um from public.records d join lateral (select r.id from public.records r where r.org_id = p_org and r.col = 'units' and r.prop_id = p_keep and not private.is_void(r.data)
        and private.no_key(r.data ->> 'no') = private.no_key(d.data ->> 'no') and coalesce(r.data ->> 'bld', '') = coalesce(bm ->> (d.data ->> 'bld'), d.data ->> 'bld', '')
        and (coalesce(r.data ->> 'retired', '') = '') = (coalesce(d.data ->> 'retired', '') = '') order by r.id limit 1) k on true
      where d.org_id = p_org and d.col = 'units' and d.prop_id = p_drop and not private.is_void(d.data);
    select d.data ->> 'no' into s from jsonb_each_text(um) m join public.records d on d.org_id = p_org and d.col = 'units' and d.id = m.key join public.records k on k.org_id = p_org and k.col = 'units' and k.id = m.value
      where private.blank(d.data -> 'split') <> private.blank(k.data -> 'split') or coalesce(um ->> (d.data ->> 'parentId'), '') <> coalesce(k.data ->> 'parentId', '') limit 1;
    if s is not null then return jsonb_build_object('block', 'الوحدة ' || s || ' مقسمة إلى وحدات فرعية في أحد العقارين دون الآخر. وحّد تقسيمها أولاً ثم ادمج'); end if;
    -- عقدان في المدة نفسها على الوحدة نفسها بعد الدمج
    select private.arch_name(p_org, 'leases', l.data) || ' من ' || (l.data ->> 'start') || ' و' || private.arch_name(p_org, 'leases', o.data) || ' من ' || (o.data ->> 'start') || ' متداخلان على الوحدة ' || (u.data ->> 'no') into s
      from public.records u join public.records l on l.org_id = p_org and l.col = 'leases' and l.data ->> 'unitId' = u.id and private.lease_live(l.data)
      join public.records v on v.org_id = p_org and v.col = 'units' and v.prop_id = p_keep and (v.id in (coalesce(um ->> u.id, u.id), coalesce(um ->> (u.data ->> 'parentId'), '')) or v.data ->> 'parentId' = coalesce(um ->> u.id, u.id))
      join public.records o on o.org_id = p_org and o.col = 'leases' and o.data ->> 'unitId' = v.id and private.lease_live(o.data)
        and coalesce(o.data ->> 'start', '') <= coalesce(nullif(l.data ->> 'end', ''), '9999') and coalesce(nullif(o.data ->> 'end', ''), '9999') >= coalesce(l.data ->> 'start', '')
      where u.org_id = p_org and u.col = 'units' and u.prop_id = p_drop limit 1;
    if s is not null then return jsonb_build_object('block', s || '. إن كانا العقد نفسه فألغِ المكرر منهما، وإلا فصحّح التاريخ أو رقم الوحدة، ثم ادمج'); end if;

    -- الوحدات التي لا مقابل لها تنتقل كما هي
    for x in select r.id, r.data from public.records r where r.org_id = p_org and r.col = 'units' and r.prop_id = p_drop loop
      if um ? x.id then
        select r.data into s from public.records r where r.org_id = p_org and r.col = 'units' and r.id = um ->> x.id;
        for f in select k, v from jsonb_each(x.data) e(k, v) where k = any('{desc,rent,pwd,pwe,pwk,elec,notes,area,rooms,master,halls,baths,front,height,levels,kitchen,kitchenette,maid,balcony,mezzIn,loc,truck,power,wc,labor,ac,furn,dispute,disputes}')
          and not private.blank(v) and private.blank(s::jsonb -> k) loop
          ch := ch || private.ch('units', um ->> x.id, f.k, s::jsonb -> f.k, f.v);
        end loop;
      else
        ch := ch || private.ch('units', x.id, 'propId', x.data -> 'propId', to_jsonb(p_keep));
        if coalesce(bm ->> (x.data ->> 'bld'), x.data ->> 'bld') is distinct from x.data ->> 'bld' then ch := ch || private.ch('units', x.id, 'bld', x.data -> 'bld', bm -> (x.data ->> 'bld')); end if;
        if um ? coalesce(x.data ->> 'parentId', '') then ch := ch || private.ch('units', x.id, 'parentId', x.data -> 'parentId', um -> (x.data ->> 'parentId')); end if;
        if um ? coalesce(x.data ->> 'link', '') then ch := ch || private.ch('units', x.id, 'link', x.data -> 'link', um -> (x.data ->> 'link')); end if;
      end if;
    end loop;
    select ch || coalesce(jsonb_agg(private.ch(r.col, r.id, 'propId', r.data -> 'propId', to_jsonb(p_keep))), '[]') into ch
      from public.records r where r.org_id = p_org and r.col in ('txns','maint','docs') and r.data ->> 'propId' = p_drop;
    select ch || coalesce(jsonb_agg(private.ch(r.col, r.id, 'unitId', r.data -> 'unitId', um -> (r.data ->> 'unitId'))), '[]') into ch
      from public.records r where r.org_id = p_org and r.col in ('leases','txns','maint','docs') and um ? coalesce(r.data ->> 'unitId', '');
    select ch || coalesce(jsonb_agg(private.ch('leases', r.id, 'extras', r.data -> 'extras', q.n)), '[]') into ch
      from public.records r cross join lateral (select jsonb_agg(case when um ? coalesce(e ->> 'unitId', '') then e || jsonb_build_object('unitId', um -> (e ->> 'unitId')) else e end order by n) as n from jsonb_array_elements(r.data -> 'extras') with ordinality z(e, n)) q
      where r.org_id = p_org and r.col = 'leases' and jsonb_typeof(r.data -> 'extras') = 'array' and q.n is distinct from r.data -> 'extras';
    un := jsonb_build_object('same', (select count(*) from jsonb_object_keys(um)), 'moved', (select count(*) from public.records r where r.org_id = p_org and r.col = 'units' and r.prop_id = p_drop and not private.is_void(r.data) and not um ? r.id));
  end if;

  -- الخانة الفارغة في الأصل تُكمَّل من الزائد، والمختلفة يبقى فيها ما في الأصل
  for f in select k, (select t.title from private.rec_fields t where t.col = p_col and t.path = k) as t from unnest(keys) k loop
    if private.blank(b -> f.k) then continue; end if;
    if private.blank(a -> f.k) then
      ch := ch || private.ch(p_col, p_keep, f.k, a -> f.k, b -> f.k); fill := fill || jsonb_build_object('t', f.t, 'v', case when jsonb_typeof(b -> f.k) = 'string' then b -> f.k end);
    elsif jsonb_typeof(b -> f.k) = 'string' and (case f.k when 'phone' then not private.tel_same(a ->> 'phone', b ->> 'phone') else private.nm_key(a ->> f.k) <> private.nm_key(b ->> f.k) end) then
      diff := diff || jsonb_build_object('t', f.t, 'a', a -> f.k, 'b', b -> f.k);
    end if;
  end loop;
  if private.nm_key(a ->> 'name') <> private.nm_key(b ->> 'name') then diff := jsonb_build_array(jsonb_build_object('t', 'الاسم', 'a', a -> 'name', 'b', b -> 'name')) || diff; end if;
  if not private.blank(b -> 'notes') and strpos(coalesce(a ->> 'notes', ''), b ->> 'notes') = 0 then
    s := case when private.blank(a -> 'notes') then '' else (a ->> 'notes') || E'\n' end || (b ->> 'notes');
    if length(s) <= 2000 then ch := ch || private.ch(p_col, p_keep, 'notes', a -> 'notes', to_jsonb(s)); fill := fill || jsonb_build_object('t', 'ملاحظات', 'v', b -> 'notes');
    else warn := warn || to_jsonb('الملاحظات أطول من أن تُجمع، فتبقى ملاحظات الزائد في سجله المؤرشف'::text); end if;
  end if;

  select coalesce(jsonb_agg(to_jsonb(z)), '[]') into rows_ from private.arch_set(p_org, p_col, p_drop) z;
  select count(*) filter (where e ->> 'c' = 'docs'), count(*) filter (where e ->> 'c' in ('leases','txns') and private.is_void(r.data)) into docs, voided
    from (select distinct e ->> 'c' as c, e ->> 'i' as i from jsonb_array_elements(ch) e where e ->> 'k' in ('tenantId','unitId','propId')) q cross join lateral jsonb_build_object('c', q.c, 'i', q.i) e
    join public.records r on r.org_id = p_org and r.col = q.c and r.id = q.i;
  return jsonb_build_object('block', null, 'warn', warn, 'fill', fill, 'diff', diff, 'units', un, 'ch', ch, 'n', private.arch_count(rows_) || jsonb_build_object('docs', docs, 'voided', voided),
    'signed', (select count(*) from jsonb_array_elements(ch) e join public.records r on r.org_id = p_org and r.col = 'docs' and r.id = e ->> 'i' where e ->> 'c' = 'docs' and e ->> 'k' = case p_col when 'props' then 'propId' else 'tenantId' end and not private.blank(r.data -> 'signed') and private.blank(r.data -> 'next')),
    'staff', case when p_col = 'props' then (select count(*) from public.memberships m where m.org_id = p_org and p_drop = any(m.prop_ids::text[])) else 0 end);
end $$;

-- تطبيق خانات على السجلات، بترتيب يجعل عقار كل سجل يُحسب من أصله. p_back: يعيد القيم السابقة، وما تغيّر بعد الدمج يبقى كما هو
create or replace function private.merge_put(p_org uuid, p_ch jsonb, p_back boolean) returns int
language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_variable
declare c text; x record; d jsonb; skip int := 0; e jsonb; cur jsonb;
begin
  foreach c in array case when p_back then '{units,leases,txns,maint,docs,props,tenants}' else '{props,tenants,units,leases,txns,maint,docs}' end::text[] loop
    for x in select z ->> 'i' as i, jsonb_agg(z) as es from jsonb_array_elements(p_ch) z where z ->> 'c' = c group by 1 loop
      select r.data into d from public.records r where r.org_id = p_org and r.col = c and r.id = x.i for update;
      if d is null then skip := skip + 1; continue; end if;
      cur := d;
      for e in select y from jsonb_array_elements(x.es) y loop
        if not p_back then d := case when e ? 'n' then d || jsonb_build_object(e ->> 'k', e -> 'n') else d - (e ->> 'k') end;
        elsif (d -> (e ->> 'k')) is not distinct from (e -> 'n') then d := case when e ? 'o' then d || jsonb_build_object(e ->> 'k', e -> 'o') else d - (e ->> 'k') end;
        elsif e ->> 'k' = 'extras' and jsonb_typeof(d -> 'extras') = 'array' then
          -- أُضيفت مستحقات بعد الدمج: تعود وحدة المستحقات القديمة وحدها
          select jsonb_set(d, '{extras}', jsonb_agg(case when p.v is null then z.v else z.v || jsonb_build_object('unitId', p.v -> 'unitId') end order by z.n)) into d
            from jsonb_array_elements(d -> 'extras') with ordinality z(v, n) left join jsonb_array_elements(e -> 'o') p(v) on p.v ->> 'id' = z.v ->> 'id' and p.v ? 'unitId';
        else skip := skip + 1; end if;
      end loop;
      if d is distinct from cur then update public.records r set data = d where r.org_id = p_org and r.col = c and r.id = x.i; end if;
    end loop;
  end loop;
  return skip;
end $$;
revoke execute on function private.blank(jsonb), private.ch(text, text, text, jsonb, jsonb), private.merge_calc(uuid, text, text, text), private.merge_put(uuid, jsonb, boolean) from public, anon, authenticated;

create or replace function private.merge_mgr(p_org uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or private.my_role(p_org) is distinct from 'manager' then raise exception 'دمج المكرر والتراجع عنه لمدير المنشأة فقط' using errcode = '42501'; end if;
  if not private.org_writable(p_org) then raise exception 'الحساب للقراءة فقط، فلا يتاح الدمج' using errcode = '42501'; end if;
end $$;

create or replace function public.merge_plan(p_org uuid, p_col text, p_keep text, p_drop text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c jsonb;
begin
  perform private.merge_mgr(p_org); c := private.merge_calc(p_org, p_col, p_keep, p_drop);
  -- بصمة ما عُرض: إن تغيّر شيء قبل التأكيد يُطلب عرضه من جديد
  return (c - 'ch') || jsonb_build_object('sig', md5((c -> 'ch')::text || (c -> 'n')::text));
end $$;

create or replace function public.merge_records(p_org uuid, p_col text, p_keep text, p_drop text, p_sig text, p_note text default '') returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare c jsonb; kn text; dn text; mem jsonb := '[]'; ch jsonb; full_ text; ks text; mid uuid; w text;
begin
  perform private.merge_mgr(p_org);
  perform pg_advisory_xact_lock(hashtextextended('arch/' || p_org::text, 0));
  perform 1 from public.records r where r.org_id = p_org and r.col = p_col and r.id in (p_keep, p_drop) order by r.id for update;
  c := private.merge_calc(p_org, p_col, p_keep, p_drop); ch := c -> 'ch';
  if c ->> 'block' is not null then raise exception '%', c ->> 'block' using errcode = 'P0001'; end if;
  if p_sig is distinct from md5(ch::text || (c -> 'n')::text) then raise exception 'تغيّرت السجلات بعد المعاينة. راجع المعاينة الجديدة ثم أكّد' using errcode = 'KT411'; end if;
  select r.data ->> 'name' into kn from public.records r where r.org_id = p_org and r.col = p_col and r.id = p_keep;
  select r.data ->> 'name' into dn from public.records r where r.org_id = p_org and r.col = p_col and r.id = p_drop;
  begin
    perform private.merge_put(p_org, ch, false);
    if p_col = 'tenants' then
      -- رقم الهوية الكامل في جدوله المحمي، والسجل يحمل المخفي
      if exists (select 1 from jsonb_array_elements(ch) e where e ->> 'c' = 'tenants' and e ->> 'k' = 'civil') then
        select t.civil into full_ from private.tenant_ids t where t.org_id = p_org and t.tenant_id = p_drop;
        if full_ is not null then update public.records r set data = r.data || jsonb_build_object('civil', full_) where r.org_id = p_org and r.col = 'tenants' and r.id = p_keep; end if;
      end if;
    else
      -- عقار ما بقي (العقود لا تحمل عقارها في بياناتها) يُحسب من وحدته الجديدة
      foreach w in array '{leases,txns,maint,docs}'::text[] loop update public.records r set prop_id = p_keep where r.org_id = p_org and r.col = w and r.prop_id = p_drop; end loop;
      -- الموظف المحدد بالعقار الزائد يصير محدداً بالأصل
      select coalesce(jsonb_agg(jsonb_build_object('u', m.user_id, 'had', p_keep = any(m.prop_ids::text[]))), '[]') into mem from public.memberships m where m.org_id = p_org and p_drop = any(m.prop_ids::text[]);
      if mem <> '[]' then
        update public.memberships m set prop_ids = case when p_keep = any(m.prop_ids::text[]) then array_remove(m.prop_ids, p_drop::uuid) else array_replace(m.prop_ids, p_drop::uuid, p_keep::uuid) end
          where m.org_id = p_org and p_drop = any(m.prop_ids::text[]);
      end if;
    end if;
  exception when exclusion_violation then raise exception 'عقدان متداخلان على الوحدة نفسها بعد الدمج. صحّح أحدهما أولاً' using errcode = 'P0001';
  end;
  w := 'دُمج في «' || kn || '»' || case when btrim(coalesce(p_note, '')) <> '' then ': ' || left(btrim(p_note), 300) else '' end;
  perform private.arch_apply(p_org, p_col, p_drop, w);
  update public.records r set data = jsonb_set(r.data, '{void,into}', to_jsonb(p_keep)) where r.org_id = p_org and r.col = p_col and r.id = p_drop;
  insert into private.merges(org_id, col, keep_id, drop_id, changes, members, n, by_id) values (p_org, p_col, p_keep, p_drop, ch, mem, c -> 'n', auth.uid()) returning id into mid;
  insert into public.audit_log(org_id, user_id, action, table_name, row_key, row_id, after)
    values (p_org, auth.uid(), 'merge', 'records.' || p_col, p_drop, mid, jsonb_build_object('name', private.arch_name(p_org, p_col, jsonb_build_object('name', dn)), 'into', kn, 'intoId', p_keep, 'reason', w,
      'by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'n', c -> 'n', 'units', c -> 'units', 'ids', (select jsonb_object_agg(q.c, q.i) from (select e ->> 'c' as c, jsonb_agg(distinct e ->> 'i') as i from jsonb_array_elements(ch) e group by 1) q)));
  return jsonb_build_object('name', dn, 'into', kn, 'n', c -> 'n');
end $$;

-- التراجع: يعود ما نُقل إلى الزائد، ومعه ما سُجّل بعد الدمج على العقود والوحدات العائدة. وما سُجّل على الأصل نفسه يبقى له
create or replace function public.merge_undo(p_org uuid, p_col text, p_drop text, p_run boolean default false) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_variable
declare m private.merges; k jsonb; d jsonb; bl text[]; ub text[]; skip int; w text; b text; rows_ jsonb; fk text := case p_col when 'props' then 'propId' else 'tenantId' end; later int; g int;
begin
  perform private.merge_mgr(p_org);
  if p_run then perform pg_advisory_xact_lock(hashtextextended('arch/' || p_org::text, 0)); end if;
  select * into m from private.merges x where x.org_id = p_org and x.col = p_col and x.drop_id = p_drop and x.undone_at is null order by x.at desc limit 1;
  if m.id is null then raise exception 'لا يوجد دمج قائم لهذا السجل. حدّث الصفحة' using errcode = 'P0001'; end if;
  select r.data into k from public.records r where r.org_id = p_org and r.col = p_col and r.id = m.keep_id;
  select r.data into d from public.records r where r.org_id = p_org and r.col = p_col and r.id = p_drop;
  if private.is_void(k) then
    b := case when k -> 'void' ? 'into' then 'السجل الأصل نفسه دُمج بعد ذلك في سجل آخر. تراجع عن ذلك الدمج أولاً' else 'السجل الأصل مؤرشف. استرجعه أولاً ثم تراجع عن الدمج' end;
  elsif coalesce(k -> 'moved', 'null') <> 'null' then b := 'العقار الأصل منقول إلى إدارة أخرى، وكشف التسليم مبني عليه، فلا يمكن التراجع';
  elsif d -> 'void' ->> 'into' is distinct from m.keep_id then b := 'السجل الزائد لم يعد مؤرشفاً بهذا الدمج. حدّث الصفحة';
  else
    select coalesce(jsonb_agg(jsonb_build_object('col', r.col, 'id', r.id, 'data', r.data)), '[]') into rows_ from public.records r where r.org_id = p_org and r.data -> 'void' ->> 'root' = p_col || ':' || p_drop;
    b := private.unarch_block(p_org, p_col, p_drop, (select coalesce(jsonb_agg(case when e ->> 'id' = p_drop and e ->> 'col' = p_col then e #- '{data,void,into}' else e end), '[]') from jsonb_array_elements(rows_) e));
  end if;
  select count(*) into later from public.records r where r.org_id = p_org and r.col in ('leases','txns') and not private.is_void(r.data) and case p_col when 'props' then r.prop_id = m.keep_id else r.data ->> 'tenantId' = m.keep_id end
    and case when r.data -> 'created' ? 'at' then r.data -> 'created' ->> 'at' else r.data ->> 'at' end > to_char(m.at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  if not p_run then return jsonb_build_object('block', b, 'n', m.n, 'into', k ->> 'name', 'at', m.at, 'later', later); end if;
  if b is not null then raise exception '%', b using errcode = 'P0001'; end if;

  update public.records r set data = r.data #- '{void,into}' where r.org_id = p_org and r.col = p_col and r.id = p_drop;
  perform private.unarch_apply(p_org, p_col, p_drop);
  -- رقم الهوية المنقول يعود فارغاً إن لم يتغير بعد الدمج
  skip := private.merge_put(p_org, m.changes, true);
  select coalesce(array_agg(distinct r.id), '{}') into bl from public.records r join jsonb_array_elements(m.changes) e on e ->> 'c' = 'leases' and e ->> 'i' = r.id and e ->> 'k' in ('tenantId','unitId')
    where r.org_id = p_org and r.col = 'leases' and r.data -> (e ->> 'k') = e -> 'o';
  select coalesce(array_agg(r.id), '{}') into ub from public.records r where p_col = 'props' and r.org_id = p_org and r.col = 'units' and r.prop_id = p_drop;
  if p_col = 'tenants' then
    -- عقد جديد بدل عقد عائد (يحمل رصيده) يعود معه
    loop
      update public.records r set data = r.data || jsonb_build_object('tenantId', p_drop) where r.org_id = p_org and r.col = 'leases' and r.data ->> 'tenantId' = m.keep_id and r.data ->> 'from' = any(bl) returning r.id into w;
      get diagnostics g = row_count; exit when g = 0;
      select array_agg(r.id) into bl from public.records r where r.org_id = p_org and r.col = 'leases' and (r.id = any(bl) or (r.data ->> 'from' = any(bl) and r.data ->> 'tenantId' = p_drop));
    end loop;
    update public.records r set data = r.data || jsonb_build_object('tenantId', p_drop) where r.org_id = p_org and r.col = 'txns' and r.data ->> 'tenantId' = m.keep_id and r.data ->> 'leaseId' = any(bl);
    update public.records r set data = r.data || jsonb_build_object('tenantId', p_drop) where r.org_id = p_org and r.col = 'docs' and r.data ->> 'tenantId' = m.keep_id
      and ((r.data ->> 'src' = 'l' and r.data ->> 'ref' = any(bl)) or (r.data ->> 'src' = 't' and exists (select 1 from public.records t where t.org_id = p_org and t.col = 'txns' and t.id = r.data ->> 'ref' and t.data ->> 'leaseId' = any(bl))) or r.data ->> 'ref' = any(bl));
  else
    update public.records r set data = r.data || jsonb_build_object('propId', p_drop, 'unitId', l.data ->> 'unitId') from public.records l
      where r.org_id = p_org and r.col = 'txns' and l.org_id = p_org and l.col = 'leases' and l.id = r.data ->> 'leaseId' and l.id = any(bl) and l.data ->> 'unitId' = any(ub) and (r.data ->> 'unitId' is distinct from l.data ->> 'unitId' or r.data ->> 'propId' is distinct from p_drop);
    foreach w in array '{leases,txns,maint}'::text[] loop
      update public.records r set data = case when r.data ? 'propId' then r.data || jsonb_build_object('propId', p_drop) else r.data end, prop_id = p_drop where r.org_id = p_org and r.col = w and r.data ->> 'unitId' = any(ub) and (r.prop_id is distinct from p_drop or r.data ->> 'propId' = m.keep_id);
    end loop;
    update public.records r set data = r.data || jsonb_build_object('propId', p_drop, 'unitId', q.u) from (select l.id, l.data ->> 'unitId' as u from public.records l where l.org_id = p_org and l.col in ('leases','txns') and l.prop_id = p_drop) q
      where r.org_id = p_org and r.col = 'docs' and r.data ->> 'src' in ('l','t') and r.data ->> 'ref' = q.id and q.u <> '' and r.data ->> 'propId' = m.keep_id;
    update public.records r set data = case when r.data ->> 'propId' = m.keep_id then r.data || jsonb_build_object('propId', p_drop) else r.data end, prop_id = p_drop where r.org_id = p_org and r.col = 'docs' and r.prop_id is distinct from p_drop
      and (r.data ->> 'unitId' = any(ub) or r.data ->> 'propId' = p_drop);
    update public.memberships x set prop_ids = case when (e ->> 'had')::boolean or not m.keep_id = any(x.prop_ids::text[]) then x.prop_ids || p_drop::uuid else array_replace(x.prop_ids, m.keep_id::uuid, p_drop::uuid) end
      from jsonb_array_elements(m.members) e where x.org_id = p_org and x.user_id = (e ->> 'u')::uuid and not p_drop = any(x.prop_ids::text[]);
  end if;
  update private.merges x set undone_at = now(), undone_by = auth.uid() where x.id = m.id;
  insert into public.audit_log(org_id, user_id, action, table_name, row_key, row_id, after)
    values (p_org, auth.uid(), 'unmerge', 'records.' || p_col, p_drop, m.id, jsonb_build_object('name', private.arch_name(p_org, p_col, d), 'into', k ->> 'name', 'intoId', m.keep_id, 'reason', 'تراجع عن الدمج في «' || coalesce(k ->> 'name', '') || '»',
      'by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'n', m.n, 'skip', skip));
  return jsonb_build_object('name', d ->> 'name', 'into', k ->> 'name', 'n', m.n, 'skip', skip);
end $$;
revoke execute on function private.merge_mgr(uuid) from public, anon, authenticated;
revoke execute on function public.merge_plan(uuid, text, text, text), public.merge_records(uuid, text, text, text, text, text), public.merge_undo(uuid, text, text, boolean) from public, anon;
grant execute on function public.merge_plan(uuid, text, text, text), public.merge_records(uuid, text, text, text, text, text), public.merge_undo(uuid, text, text, boolean) to authenticated;

-- السجل المدموج لا يُسترجع وحده فارغاً: استرجاعه هو التراجع عن الدمج
create or replace function public.force_restore(p_org uuid, p_col text, p_id text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.arch_mgr(p_org);
  if exists (select 1 from public.records r where r.org_id = p_org and r.col = p_col and r.id = p_id and r.data -> 'void' ? 'into') then
    raise exception 'هذا السجل مدموج في غيره. استعمل «تراجع عن الدمج» من المؤرشفات حتى تعود عقوده وسنداته معه' using errcode = 'P0001'; end if;
  return private.unarch_apply(p_org, p_col, p_id);
end $$;

notify pgrst, 'reload schema';

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 049 بنجاح' as "النتيجة", (select count(*) from pg_trigger where tgname = 'a6_rec_dup') = 1 as "فحص التكرار",
  has_function_privilege('authenticated', 'public.merge_records(uuid,text,text,text,text,text)', 'execute') and not has_function_privilege('anon', 'public.merge_records(uuid,text,text,text,text,text)', 'execute') as "الدمج جاهز",
  case when (select g.on_ from private.dup_guard g) then 'مفعَّل' else 'تسجيل فقط' end as "منع المكرر";


-- ############################################################################
-- من الملف: 050_import_guard.sql
-- ############################################################################

-- 050 منع تكرار المستورد من Excel (0.70.0، النقطة 13)
-- كان السجل المستورد (imported) خارج منع التكرار في 049. ومنذ 0.70.0 يسأل التطبيق عن كل عقار موجود قبل استيراده ويربط المستأجر المطابق،
-- فصار الخادم يفحص المستورد كغيره: تطابق مؤكد بلا قرار مسجَّل (dupOk) يُرفض بالرمز KT410.
-- يُشغَّل بعد 049 وبعد رفع 0.70.0 على الموقع. لا يعدّل أي سجل، ويتغير فيه شرط واحد من دالة 049. قاعدة التشابه نفسها ومفتاح الإيقاف كما هما.
-- إعادة تشغيله آمنة. والرجوع عنه: تشغيل دالة private.rec_dup_guard من ملف 049.

create or replace function private.rec_dup_guard() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare o jsonb; d jsonb := new.data; x record; ok boolean := jsonb_typeof(new.data -> 'dupOk') = 'object' and length(btrim(coalesce(new.data -> 'dupOk' ->> 'reason', ''))) >= 3; k text; st jsonb;
begin
  -- الحفظ (upsert) فوق سجل موجود يُفحص في UPDATE. والملغى والتجريبي خارج الفحص، والمستورد يُفحص منذ 050، ومن ليس من المنشأة ترفضه سياسة الكتابة
  if jsonb_typeof(d) is distinct from 'object' then return new; end if;
  if tg_op = 'UPDATE' then o := old.data;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
  if private.my_role(new.org_id) is null and private.support_level(new.org_id) is null then return new; end if;
  -- القرار يختمه الخادم باسم صاحبه ووقته، ولا يتغير إلا بقرار جديد
  if d ? 'dupOk' then
    if not ok then new.data := d - 'dupOk'; d := new.data;
    elsif o is null or (o -> 'dupOk') is distinct from (d -> 'dupOk') then
      st := jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'byId', coalesce(auth.uid()::text, ''), 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
      if o is null or (o -> 'dupOk' -> 'of', o -> 'dupOk' -> 'reason') is distinct from (d -> 'dupOk' -> 'of', d -> 'dupOk' -> 'reason') then
        if not d ? 'demo' then
          new.data := jsonb_set(d, '{dupOk}', (d -> 'dupOk') || st); d := new.data;
          insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'dup_ok', 'records.' || new.col, new.id,
            jsonb_build_object('name', private.arch_name(new.org_id, new.col, d), 'reason', d -> 'dupOk' -> 'reason', 'of', d -> 'dupOk' -> 'of', 'by', st -> 'by'));
        end if;
      else new.data := jsonb_set(d, '{dupOk}', o -> 'dupOk'); d := new.data; end if;
    end if;
  end if;
  if private.is_void(d) or d ? 'demo' or (new.col = 'props' and coalesce(d -> 'moved', 'null') <> 'null') then return new; end if;
  -- تعديل لا يمس ما تُبنى عليه المطابقة لا يُفحص
  if o is not null and not private.is_void(o) and (case new.col when 'tenants' then (d ->> 'name', d ->> 'phone', d ->> 'civil') is not distinct from (o ->> 'name', o ->> 'phone', o ->> 'civil')
      else (d ->> 'name', d ->> 'area', d ->> 'paci') is not distinct from (o ->> 'name', o ->> 'area', o ->> 'paci') end) then return new; end if;
  if o is not null and private.is_void(o) then return new; end if; -- استرجاع من المؤرشفات
  -- جهازان يسجّلان الشخص نفسه في اللحظة نفسها: الثاني ينتظر الأول ثم يراه
  perform pg_advisory_xact_lock(hashtextextended('dup/' || new.org_id::text, 0));
  if new.col = 'tenants' then d := private.ten_full(new.org_id, new.id, d); end if;
  for x in select s.id, s.why, s.data, private.sim_seen(new.org_id, new.col, s.id, s.data) as seen from private.sim_find(new.org_id, new.col, new.id, d) s where s.lvl = 3 loop
    continue when ok and jsonb_typeof(d -> 'dupOk' -> 'of') = 'array' and (d -> 'dupOk' -> 'of' ? x.id or (not x.seen and d -> 'dupOk' -> 'of' ? '?'));
    if not (select g.on_ from private.dup_guard g) then
      insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'dup_seen', 'records.' || new.col, new.id, jsonb_build_object('of', x.id, 'why', to_jsonb(x.why)));
      return new;
    end if;
    raise exception '%', case when new.col = 'props' then 'العقار مسجَّل من قبل' else 'المستأجر مسجَّل من قبل' end || case when x.seen then ' باسم «' || coalesce(x.data ->> 'name', '') || '»' else ' خارج نطاق عقاراتك' end || '. استخدم الموجود، أو أنشئه بقرار وسبب مكتوب'
      using errcode = 'KT410', detail = jsonb_build_object('id', case when x.seen then x.id end, 'why', to_jsonb(x.why))::text;
  end loop;
  return new;
end $$;
revoke execute on function private.rec_dup_guard() from public, anon, authenticated;

select case when position('''imported''' in pg_get_functiondef('private.rec_dup_guard()'::regprocedure)) = 0
         and exists (select 1 from pg_trigger where tgrelid = 'public.records'::regclass and tgname = 'a6_rec_dup' and tgenabled <> 'D')
       then 'نجح: 050 مطبّق، والمستورد يُفحص كغيره' else 'لم يكتمل: شغّل 049 أولاً ثم أعد هذا الملف' end as "النتيجة",
  case when (select g.on_ from private.dup_guard g) then 'مفعَّل' else 'تسجيل فقط' end as "منع المكرر";


-- ############################################################################
-- من الملف: 051_odd_amounts.sql
-- ############################################################################

-- 051 (0.71.0، 28-12-2026): سجل «الحفظ كما هو» للمبلغ الغريب
-- التطبيق يحذّر من المبلغ البعيد عن المعتاد ولا يمنعه (assets/odd.js). فإن اختار المستخدم «الحفظ كما هو» حُفظ القرار في السجل نفسه (oddOk)،
-- وكتبه الخادم في سجل التدقيق: من حفظ، ومتى، والمبلغ، والمعتاد وقتها.
-- الاسم والوقت يختمهما الخادم، والقرار المسجَّل لا يتغير ولا يُكتب مرتين. والبيانات التجريبية لا تُكتب في السجل.
-- شغّله في SQL Editor بعد 049 وقبل رفع الموقع 0.71.0 (لا يشترط 050). لا يغيّر أي سجل، ولا يمنع أي حفظ، وإعادة تشغيله لا تضر.

insert into private.rec_fields(col, path, title, kind, vals, lo, hi, len)
  select c, x.p, x.t, x.k, x.v, x.lo, x.hi, x.l from unnest(array['units','leases','txns','maint']) c, (values
    ('oddOk', 'مبلغ حُفظ رغم التحذير', 'arr', null::text[], null::numeric, null::numeric, null::int),
    ('oddOk.id', 'معرّف القرار', 'text', null, null, null, 64), ('oddOk.k', 'خانة المبلغ', 'text', null, null, null, 40), ('oddOk.t', 'اسم الخانة', 'text', null, null, null, 120),
    ('oddOk.a', 'المبلغ المحفوظ', 'num', null, 0, 1000000000, null), ('oddOk.d', 'أقل أو أعلى', 'text', '{low,high}', null, null, null),
    ('oddOk.u', 'المعتاد وقتها', 'text', null, null, null, 500), ('oddOk.n', 'عدد الوحدات', 'num', null, 1, 100000, null),
    ('oddOk.by', 'حفظه', 'text', null, null, null, 120), ('oddOk.byId', 'معرّف من حفظه', 'id', null, null, null, 64), ('oddOk.at', 'وقت الحفظ', 'stamp', null, null, null, null)) x(p, t, k, v, lo, hi, l)
on conflict (col, path) do nothing;

create or replace function private.rec_odd_log() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare o jsonb := '[]'; e jsonb; s jsonb; res jsonb := '[]'; st jsonb; nm text; n int := 0;
begin
  -- الحفظ (upsert) فوق سجل موجود يُكتب في UPDATE وحده. ومن ليس من المنشأة ترفضه سياسة الكتابة
  if tg_op = 'UPDATE' then
    if new.data -> 'oddOk' is not distinct from old.data -> 'oddOk' then return new; end if;
    if jsonb_typeof(old.data -> 'oddOk') = 'array' then o := old.data -> 'oddOk'; end if;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
  if jsonb_typeof(new.data -> 'oddOk') is distinct from 'array' then
    -- القرار المسجَّل لا يُمحى بحفظ لاحق
    if o <> '[]' then new.data := jsonb_set(new.data, '{oddOk}', o); elsif new.data ? 'oddOk' then new.data := new.data - 'oddOk'; end if;
    return new;
  end if;
  if private.my_role(new.org_id) is null and private.support_level(new.org_id) is null then return new; end if;
  st := jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'byId', coalesce(auth.uid()::text, ''), 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  nm := case new.col when 'txns' then case when new.data ->> 'kind' = 'out' then 'سند صرف ' else 'سند قبض ' end || coalesce(new.data ->> 'no', '')
    when 'maint' then 'طلب صيانة ' || coalesce(new.data ->> 'no', '') else private.arch_name(new.org_id, new.col, new.data) end;
  res := o;
  for e in select x from jsonb_array_elements(new.data -> 'oddOk') x loop
    continue when jsonb_typeof(e) <> 'object' or jsonb_typeof(e -> 'a') is distinct from 'number';
    -- المسجَّل من قبل يُعرف بمعرّفه، فلا يُكتب مرتين
    if coalesce(e ->> 'id', '') = '' or exists (select 1 from jsonb_array_elements(res) y where y ->> 'id' = e ->> 'id') then continue; end if;
    n := n + 1; exit when n > 10; -- نموذج واحد لا يحمل أكثر من ذلك
    s := (e - '{by,byId,at}'::text[]) || st; res := res || jsonb_build_array(s);
    if not new.data ? 'demo' then
      insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'odd_ok', 'records.' || new.col, new.id,
        jsonb_build_object('name', btrim(nm), 't', left(e ->> 't', 120), 'k', left(e ->> 'k', 40), 'a', e -> 'a', 'd', e -> 'd', 'u', left(e ->> 'u', 500), 'n', e -> 'n', 'by', st -> 'by'));
    end if;
  end loop;
  new.data := jsonb_set(new.data, '{oddOk}', res);
  return new;
end $$;
revoke execute on function private.rec_odd_log() from public, anon, authenticated;
-- بعد zz_doc_no (046) حتى يُكتب رقم السند النهائي
drop trigger if exists zzz_rec_odd on public.records;
create trigger zzz_rec_odd before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col in ('units','leases','txns','maint')) execute function private.rec_odd_log();

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 051 بنجاح' as "النتيجة", (select count(*) from pg_trigger where tgname = 'zzz_rec_odd') = 1 as "سجل المبالغ",
  (select count(*) from private.rec_fields where path like 'oddOk%') = 44 as "الخانات";


-- ############################################################################
-- من الملف: 052_lease_stay.sql
-- ############################################################################

-- 052 (الإصدار 0.80.0، البند 181): العقد المنتهي والمستأجر ما زال في الوحدة
-- الحالة مشتقة من العقد نفسه، ولا خانة جديدة في السجلات: عقد مضت نهايته بلا تسليم مسجل ولا عقد لاحق على الوحدة.
-- يُشغَّل بعد 051. يعيد تعريف دوال فقط ولا يغيّر أي سجل، ويصلح تشغيله أكثر من مرة.

-- آخر يوم الوحدة فيه مشغولة: نهاية العقد، أو اليوم السابق للتسليم إن كان بعدها (يوم التسليم نفسه شاغرة)، أو '9999-12-31' لعقد مفتوح أو مستأجر ما زال في الوحدة.
-- ومثلها في التطبيق stay() وlEnd()
create or replace function private.lease_end(p_org uuid, p_id text, d jsonb) returns text
language plpgsql stable security definer set search_path = '' as $$
declare e text := coalesce(d ->> 'end', ''); ev text := coalesce(d -> 'evicted' ->> 'date', ''); mv text := coalesce(d -> 'moved' ->> 'date', '');
  big constant text := '9999-12-31'; o text := '9999-12-31'; u text := d ->> 'unitId'; ud jsonb; us text[]; nx text;
begin
  if e = '' then return big; end if;
  if jsonb_typeof(d -> 'bk') = 'object' then return e; end if;
  if jsonb_typeof(d -> 'evicted') = 'object' then
    if ev <= e or not pg_input_is_valid(ev, 'date') then return e; end if; o := (ev::date - 1)::text;
  elsif e >= (now() at time zone 'Asia/Kuwait')::date::text then return e; end if;
  if jsonb_typeof(d -> 'moved') = 'object' and pg_input_is_valid(mv, 'date') then o := least(o, (mv::date - 1)::text); end if;
  if ev = '' then
    select r.data into ud from public.records r where r.org_id = p_org and r.col = 'units' and r.id = u;
    if ud is null or coalesce(ud ->> 'retired', '') not in ('', 'false', '0') then return e; end if;
    us := array[u, coalesce(ud ->> 'parentId', '')];
    if coalesce(ud ->> 'split', '') not in ('', 'false', '0') then
      select us || coalesce(array_agg(r.id), '{}') into us from public.records r
      where r.org_id = p_org and r.col = 'units' and r.data ->> 'parentId' = u and coalesce(r.data ->> 'retired', '') in ('', 'false', '0'); end if;
    select min(r.data ->> 'start') into nx from public.records r where r.org_id = p_org and r.col = 'leases' and r.id <> p_id
      and r.data ->> 'unitId' = any(us) and r.data ->> 'unitId' <> '' and r.data ->> 'start' > e and private.lease_live(r.data);
    if pg_input_is_valid(nx, 'date') then o := least(o, (nx::date - 1)::text); end if;
  end if;
  return greatest(o, e);
end $$;
revoke execute on function private.lease_end(uuid, text, jsonb) from public, anon, authenticated;

-- ===== 1) منع تأجير الوحدة لغيره قبل تسجيل التسليم (كما في 048، والمقارنة بآخر يوم فعلي) =====
create or replace function private.lease_no_overlap() returns trigger
language plpgsql security definer set search_path = '' as $$
declare u text := new.data->>'unitId'; s text := coalesce(new.data->>'start', ''); e text := coalesce(nullif(new.data->>'end', ''), '9999');
  ud jsonb; root text; us text[];
begin
  if coalesce(u, '') = '' or not private.lease_live(new.data) then return new; end if;
  e := greatest(e, coalesce(new.data->'evicted'->>'date', ''));
  if tg_op = 'INSERT' then
    -- البيانات التجريبية تُحمَّل دفعة واحدة جاهزة. والسجل الموجود (upsert) يُفحص في UPDATE
    if new.data ? 'demo' or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id = new.id) then return new; end if;
  elsif old.data->'void' ? 'root' and new.data = old.data - 'void' then return new;
  -- تعديل لا يغيّر الوحدة ولا يوسّع المدة (مثل الإخلاء) لا يحتاج فحصاً
  elsif private.lease_live(old.data) and old.data->>'unitId' = u and s >= coalesce(old.data->>'start', '')
        and e <= greatest(coalesce(nullif(old.data->>'end', ''), '9999'), coalesce(old.data->'evicted'->>'date', '')) then return new;
  end if;
  select r.data into ud from public.records r where r.org_id = new.org_id and r.col = 'units' and r.id = u;
  root := coalesce(nullif(ud->>'parentId', ''), u);
  -- قفل على الشقة كلها حتى ينتهي الحفظ: الجهاز الثاني ينتظر ثم يرى عقد الأول
  perform pg_advisory_xact_lock(hashtextextended(new.org_id::text || '/' || root, 0));
  us := array[u];
  if root <> u then us := us || root; end if;
  if coalesce(ud->>'split', '') not in ('', 'false', '0') then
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

-- عقد منتهٍ والمستأجر باقٍ: لا يُؤجَّر لغيره قبل التسليم. والتجديد للمستأجر نفسه يُقبل ولو وصل قبل إقفال القديم.
-- يعمل على الحفظ من التطبيق فقط. أما الدمج ونقل العقار فينقلان عقوداً مسجلة، والعقد اللاحق فيها يُنهي بقاء السابق.
create or replace function private.lease_held_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare u text := new.data->>'unitId'; s text := coalesce(new.data->>'start', ''); ud jsonb; us text[];
begin
  if coalesce(u, '') = '' or new.data ? 'demo' or not private.lease_live(new.data) then return new; end if;
  if exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id = new.id and private.lease_live(r.data)
      and r.data->>'unitId' = u and coalesce(r.data->>'start', '') <= s) then return new; end if;
  select r.data into ud from public.records r where r.org_id = new.org_id and r.col = 'units' and r.id = u;
  us := array[u, coalesce(ud->>'parentId', '')];
  if coalesce(ud->>'split', '') not in ('', 'false', '0') then
    select us || coalesce(array_agg(r.id), '{}') into us from public.records r
    where r.org_id = new.org_id and r.col = 'units' and r.data->>'parentId' = u and coalesce(r.data->>'retired', '') in ('', 'false', '0');
  end if;
  if exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id <> new.id
      and r.data->>'unitId' = any(us) and r.data->>'unitId' <> '' and private.lease_live(r.data) and coalesce(r.data->>'end', '') <> '' and r.data->>'end' < s
      and r.id is distinct from new.data->>'from' and r.data->>'tenantId' is distinct from new.data->>'tenantId'
      and private.lease_end(new.org_id, r.id, r.data) >= s) then
    raise exception 'على الوحدة عقد انتهى والمستأجر ما زال فيها. سجّل التسليم أو التجديد أولاً' using errcode = '23P01';
  end if;
  return new;
end $$;
revoke execute on function private.lease_held_guard() from public, anon, authenticated;
drop trigger if exists lease_no_overlap_held on public.records;
create trigger lease_no_overlap_held before insert or update on public.records
  for each row when (new.col = 'leases' and current_user = 'authenticated') execute function private.lease_held_guard();

-- ===== 2) إشعار الإيجار المتأخر: شهور ما بعد نهاية العقد =====
-- p_end يوم التسليم، أو lease_end لمن لم يُسلِّم. وبعد نهاية العقد دفعة كل شهر، وللربعي وما فوق نصيب الشهر من الدفعة
drop function if exists private.push_charges(jsonb, date, date, int);
create or replace function private.push_charges(l jsonb, p_upto date, p_moved date, p_dec int, p_end date default null) returns table(day date, amount numeric)
language sql immutable set search_path = '' as $$
  with a as (select private.push_day(l->>'start') s, private.push_day(l->>'end') e, case l->>'per' when 'q' then 3 when 'h' then 6 when 'y' then 12 else 1 end n),
  m as (select a.*, k, (a.s + make_interval(months => k))::date d
    from a, lateral generate_series(0, least(1199, (extract(year from p_upto) - extract(year from a.s)) * 12 + extract(month from p_upto) - extract(month from a.s))::int) k),
  r as (select m.d, m.s, private.push_num(l->>'rent') v from m where m.k % m.n = 0 and m.d <= coalesce(m.e, p_upto)
    union all
    select m.d, m.s, round(private.push_num(l->>'rent') / m.n + 0.000000001, p_dec) from m
    where p_end is not null and m.e is not null and m.d > m.e and m.d <= p_end
      and m.k >= coalesce((select max(x.k) + x.n from m x where x.k % x.n = 0 and x.d <= x.e group by x.n), 0))
  select r.d, r.v + case when private.push_num(l->'tax'->>'r') > 0 and r.d >= coalesce(private.push_day(l->'tax'->>'from'), r.s)
      then round(r.v * private.push_num(l->'tax'->>'r') / 100 + 0.000000001, p_dec) else 0 end
  from r where r.d <= p_upto and (p_moved is null or r.d < p_moved) and r.d >= coalesce(private.push_day(l->>'mgFrom'), r.d)
$$;

-- رصيد العقد القديم والمتأخر (كما في 031، مع شهور ما بعد النهاية)
create or replace function private.push_credit(p_org uuid, p_old text, p_moved date, p_dec int, p_deep int default 0) returns numeric
language plpgsql stable set search_path = '' as $$
declare o jsonb; b numeric;
begin
  select data into o from public.records where org_id = p_org and col = 'leases' and id = p_old;
  if o is null or p_deep > 20 then return 0; end if;
  b := coalesce((select sum(amount) from private.push_charges(o, private.push_day(o->'moved'->>'date') - 1, p_moved, p_dec, private.push_day(greatest(private.lease_end(p_org, p_old, o), o->'evicted'->>'date')))), 0)
    + private.push_extras(p_org, p_old, o, date '9999-01-01', p_moved, p_dec, p_deep) - private.push_paid(p_org, p_old);
  return greatest(0, -b);
end $$;
create or replace function private.push_late(p_org uuid, p_from date default null, p_to date default null)
returns table(lease text, prop text, unit text, due date, amount numeric)
language plpgsql stable set search_path = '' as $$
declare today date := (now() at time zone 'Asia/Kuwait')::date; dec int := private.push_dec(p_org);
begin
  return query
  with pp as (select r.id, private.push_day(r.data->'moved'->>'date') mv from public.records r where r.org_id = p_org and r.col = 'props' and coalesce(r.data->>'void', '') in ('', 'false')),
  ls as (select r.id, r.data d, u.id uid, pp.id pid, pp.mv from public.records r
      join public.records u on u.org_id = p_org and u.col = 'units' and u.id = r.data->>'unitId'
      join pp on pp.id = u.data->>'propId' and (pp.mv is null or pp.mv > today)
    where r.org_id = p_org and r.col = 'leases' and coalesce(r.data->>'void', '') in ('', 'false') and jsonb_typeof(r.data->'bk') is distinct from 'object'),
  ch as (select ls.*, c.last, c.total from ls cross join lateral (select max(x.day) last, coalesce(sum(x.amount), 0) total from private.push_charges(ls.d, today, ls.mv, dec, private.push_day(greatest(private.lease_end(p_org, ls.id, ls.d), ls.d->'evicted'->>'date'))) x) c
    where (p_from is null or c.last >= p_from) and (p_to is null or c.last <= p_to)),
  pd as (select t.data->>'leaseId' lid, sum(case when t.data->>'kind' = 'in' then 1 else -1 end * private.push_num(t.data->>'amount')) s
    from public.records t where t.org_id = p_org and t.col = 'txns' and coalesce(t.data->>'leaseId', '') <> '' and coalesce(t.data->>'void', '') in ('', 'false')
      and case when t.data->>'kind' = 'in' then t.data->>'cat' in ('إيجار','عربون حجز','باقي الحجز','مستحقات إضافية') else t.data->>'cat' = 'رد عربون' end group by 1),
  al as (select ch.id, ch.pid, ch.uid, ch.last, ch.total + private.push_extras(p_org, ch.id, ch.d, today, ch.mv, dec)
      + case when coalesce(ch.d->'moved'->>'sw', '') not in ('', 'false') and private.push_day(ch.d->'moved'->>'date') <= today
          and exists (select 1 from public.records n where n.org_id = p_org and n.col = 'leases' and n.id = ch.d->'moved'->>'to' and coalesce(n.data->>'void', '') in ('', 'false'))
        then private.push_credit(p_org, ch.id, ch.mv, dec) else 0 end - coalesce(pd.s, 0) amt
    from ch left join pd on pd.lid = ch.id)
  select al.id, al.pid, al.uid, al.last, round(al.amt, 3) from al where al.amt > 0.5 / 10 ^ dec;
end $$;

-- ===== 3) هاتف المستأجر الباقي للصيانة (كما في 043) =====
create or replace function public.maint_contacts(p_org uuid) returns table (unit_id text, name text, phone text)
language plpgsql stable security definer set search_path = '' as $$
declare d text := (now() at time zone 'Asia/Kuwait')::date::text; m public.memberships;
begin
  select * into m from private.my_membership(p_org);
  if m.role is distinct from 'maint' then raise exception 'not allowed' using errcode = '42501'; end if;
  return query
    with q as (select distinct x.data ->> 'unitId' as u from public.records x where x.org_id = p_org and x.col = 'maint' and private.sees_prop(m, x.prop_id)
      and coalesce(x.data ->> 'status', '') <> 'done' and coalesce(x.data -> 'void', 'null') = 'null' and x.data ->> 'unitId' <> '')
    select l.data ->> 'unitId', t.data ->> 'name', t.data ->> 'phone'
    from public.records l join public.records t on t.org_id = l.org_id and t.col = 'tenants' and t.id = l.data ->> 'tenantId'
    where l.org_id = p_org and l.col = 'leases' and coalesce(l.data -> 'void', 'null') = 'null'
      and l.data ->> 'start' <= d and private.lease_end(p_org, l.id, l.data) >= d
      -- عقد الوحدة نفسها، أو عقد الشقة الأم إن كان الطلب على وحدة فرعية
      and l.data ->> 'unitId' in (select q.u from q union select u.data ->> 'parentId' from public.records u join q on q.u = u.id where u.org_id = p_org and u.col = 'units');
end $$;

-- ===== 4) نقل العقار: عقد المستأجر الباقي ينتقل كعقد قائم (كما في 017) =====
create or replace function private.xfer_leases(org uuid, pid text, d text) returns setof public.records
language sql stable security definer set search_path = '' as $$
  select l.* from public.records l
  join public.records u on u.org_id = org and u.col = 'units' and u.id = l.data->>'unitId' and u.data->>'propId' = pid
  where l.org_id = org and l.col = 'leases' and private.lease_live(l.data)
    and private.lease_end(org, l.id, l.data) >= d
    and coalesce(u.data->'void', 'null'::jsonb) = 'null'::jsonb
$$;

-- ===== 5) عدد العقود الجارية في نافذة الأرشفة (كما في 048) =====
create or replace function private.arch_count(p_rows jsonb) returns jsonb
language sql stable set search_path = '' as $$
  with r as (select x.col, x.data from jsonb_to_recordset(p_rows) x(col text, id text, data jsonb)), t as (select to_char(now() at time zone 'Asia/Kuwait', 'YYYY-MM-DD') as d)
  select jsonb_build_object(
    'units', count(*) filter (where r.col = 'units'),
    'leases', count(*) filter (where r.col = 'leases' and not r.data ? 'bk'),
    'live', count(*) filter (where r.col = 'leases' and not r.data ? 'bk' and r.data ->> 'start' <= t.d and (coalesce(nullif(r.data ->> 'end', ''), '9999') >= t.d or (not r.data ? 'evicted' and not r.data ? 'moved'
        and not exists (select 1 from jsonb_to_recordset(p_rows) y(col text, data jsonb) where y.col = 'leases' and y.data ->> 'unitId' = r.data ->> 'unitId' and y.data ->> 'start' > r.data ->> 'end')))),
    'books', count(*) filter (where r.col = 'leases' and r.data ? 'bk'),
    'ins', count(*) filter (where r.col = 'txns' and r.data ->> 'kind' = 'in'),
    'inSum', coalesce(sum((r.data ->> 'amount')::numeric) filter (where r.col = 'txns' and r.data ->> 'kind' = 'in' and jsonb_typeof(r.data -> 'amount') = 'number'), 0),
    'outs', count(*) filter (where r.col = 'txns' and r.data ->> 'kind' = 'out'),
    'outSum', coalesce(sum((r.data ->> 'amount')::numeric) filter (where r.col = 'txns' and r.data ->> 'kind' = 'out' and jsonb_typeof(r.data -> 'amount') = 'number'), 0),
    'maint', count(*) filter (where r.col = 'maint'))
  from t left join r on true
$$;

revoke execute on function private.push_charges(jsonb, date, date, int, date) from public, anon, authenticated;

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 052 بنجاح' as "النتيجة";


-- ############################################################################
-- من الملف: 053_state_land.sql
-- ############################################################################

-- 053 (0.81.0، 29-12-2026): طبيعة ملكية الشاليه، وقرار «أكمل رغم التنبيه» لشاليه أملاك الدولة (البند 183)
-- التطبيق ينبّه قبل الحجز أو التأجير ولا يمنعه. فإن أكمل المستخدم حُفظ قراره على العقد أو الحجز (landOk)،
-- وختمه الخادم (الاسم والوقت) وكتبه في سجل التدقيق. القرار المسجَّل لا يتغير ولا يُمحى ولا يُكتب مرتين.
-- شغّله في SQL Editor قبل رفع الموقع 0.81.0 (لا يشترط 052). لا يغيّر أي سجل، ولا يمنع أي حفظ، وإعادة تشغيله لا تضر.

insert into private.rec_fields(col, path, title, kind, vals, len) values
  ('units','land','طبيعة الملكية','text','{"ملك خاص","أملاك دولة"}',null),
  ('leases','landOk','أكمل رغم تنبيه أملاك الدولة','arr',null,null), ('leases','landOk.id','معرّف القرار','text',null,64),
  ('leases','landOk.u','الوحدة وقت القرار','id',null,64), ('leases','landOk.s','من تاريخ','date',null,null), ('leases','landOk.e','إلى تاريخ','date',null,null),
  ('leases','landOk.by','من أكمل','text',null,120), ('leases','landOk.byId','معرّف من أكمل','id',null,64), ('leases','landOk.at','وقت القرار','stamp',null,null)
on conflict (col, path) do nothing;

create or replace function private.rec_land_log() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare o jsonb := '[]'; e jsonb; s jsonb; res jsonb; st jsonb; n int := 0;
begin
  -- الحفظ (upsert) فوق سجل موجود يُكتب في UPDATE وحده
  if tg_op = 'UPDATE' then
    if new.data -> 'landOk' is not distinct from old.data -> 'landOk' then return new; end if;
    if jsonb_typeof(old.data -> 'landOk') = 'array' then o := old.data -> 'landOk'; end if;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
  if jsonb_typeof(new.data -> 'landOk') is distinct from 'array' then
    if o <> '[]' then new.data := jsonb_set(new.data, '{landOk}', o); else new.data := new.data - 'landOk'; end if;
    return new;
  end if;
  if private.my_role(new.org_id) is null and private.support_level(new.org_id) is null then return new; end if;
  st := jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'byId', coalesce(auth.uid()::text, ''), 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  res := o;
  for e in select x from jsonb_array_elements(new.data -> 'landOk') x loop
    continue when jsonb_typeof(e) <> 'object' or coalesce(e ->> 'id', '') = '' or exists (select 1 from jsonb_array_elements(res) y where y ->> 'id' = e ->> 'id');
    n := n + 1; exit when n > 5;
    s := (e - '{by,byId,at}'::text[]) || st; res := res || jsonb_build_array(s);
    if not new.data ? 'demo' then
      insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'land_ok', 'records.leases', new.id,
        jsonb_build_object('name', btrim(private.arch_name(new.org_id, new.col, new.data)), 'u', left(e ->> 'u', 64), 's', left(e ->> 's', 10), 'e', left(e ->> 'e', 10), 'by', st -> 'by'));
    end if;
  end loop;
  new.data := case when res = '[]' then new.data - 'landOk' else jsonb_set(new.data, '{landOk}', res) end;
  return new;
end $$;
revoke execute on function private.rec_land_log() from public, anon, authenticated;
-- بعد zz_doc_no (046) حتى يُكتب رقم العقد النهائي
drop trigger if exists zzz_rec_land on public.records;
create trigger zzz_rec_land before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col = 'leases') execute function private.rec_land_log();

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر وفيه t مرتين. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 053 بنجاح' as "النتيجة", (select count(*) from pg_trigger where tgname = 'zzz_rec_land') = 1 as "سجل القرارات",
  (select count(*) from private.rec_fields where path = 'land' or path like 'landOk%') = 9 as "الخانات";


-- ############################################################################
-- من الملف: 054_land_licence.sql
-- ############################################################################

-- 054 (0.82.0، 29-12-2026): تاريخ انتهاء ترخيص شاليه أملاك الدولة (البند 183)
-- خانة اختيارية على الوحدة (landTo) للتذكير بالتجديد. شغّله بعد 053 وقبل رفع الموقع 0.82.0. لا يغيّر أي سجل، وإعادة تشغيله لا تضر.
insert into private.rec_fields(col, path, title, kind) values ('units', 'landTo', 'تاريخ انتهاء ترخيص الشاليه', 'date')
on conflict (col, path) do nothing;

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر وفيه t
select 'تم تطبيق ملف 054 بنجاح' as "النتيجة", exists (select 1 from private.rec_fields where col = 'units' and path = 'landTo' and kind = 'date') as "الخانة";


-- ############################################################################
-- من الملف: 055_due_day_exit.sql
-- ############################################################################

-- 055 (0.83.0، 29-12-2026): يوم الاستحقاق ومهلة السماح، وحزمة الإخلاء، ومفتاح غرامة التأخير (النقطة 20)
-- 1) خانات جديدة على العقد: pay (يوم الاستحقاق والمهلة) وho (المفاتيح والعدادات والبراءة والإبراء)، وعلى المستند: رقم عقده.
-- 2) إشعار الإيجار المتأخر يُحسب من آخر موعد (الاستحقاق + المهلة) كما في الشاشات، ومع الخصم والإضافي ورفع الخصم.
-- 3) غرامة التأخير مغلقة ولا رقم لها. يفتحها ويغلقها مدير المنشأة وحده، وكل فتح وإغلاق في سجل التدقيق.
-- 4) العقار المنقول تنتقل معه مواعيد عقوده وقراءات السكن.
-- شغّله في SQL Editor بعد 054 وقبل رفع الموقع 0.83.0. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

-- ===== 1) الخانات =====
insert into private.rec_fields(col, path, title, kind, vals, lo, hi, len, link) values
  ('leases','pay','موعد الدفع','obj',null,null,null,null,null), ('leases','pay.d','يوم الاستحقاق','num',null,0,31,null,null), ('leases','pay.g','مهلة السماح بالأيام','num',null,0,90,null,null),
  ('leases','ho','حزمة الإخلاء','obj',null,null,null,null,null),
  ('leases','ho.in','التسليم عند السكن','obj',null,null,null,null,null), ('leases','ho.out','الاستلام عند الإخلاء','obj',null,null,null,null,null),
  ('leases','ho.util','براءة الكهرباء والماء','obj',null,null,null,null,null), ('leases','ho.rel','إبراء الذمة','obj',null,null,null,null,null),
  ('leases','ho.util.st','حالة الكهرباء والماء','text','{ok,due,na}',null,null,null,null), ('leases','ho.util.no','رقم شهادة البراءة','text',null,null,null,60,null),
  ('leases','ho.util.amount','المتبقي للكهرباء والماء','num',null,0,1000000000,null,null), ('leases','ho.rel.bal','المتبقي يوم الإبراء','num',null,-1000000000,1000000000,null,null),
  ('leases','extras.due','الدفعة المتأخرة','date',null,null,null,null,null),
  ('docs','leaseId','العقد','id',null,null,null,64,'leases')
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, len)
  select 'leases', 'ho.' || p || '.' || f.k, f.t, f.kind, f.len from unnest(array['in','out','util','rel']) p,
    (values ('date','التاريخ','date',null::int), ('note','ملاحظات','text',2000), ('doc','المستند','id',64), ('by','سجّله','text',120), ('byId','معرّف من سجّله','id',64), ('at','وقت التسجيل','stamp',null)) f(k, t, kind, len)
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, lo, hi)
  select 'leases', 'ho.' || p || '.' || f.k, f.t, 'num', 0, f.hi from unnest(array['in','out']) p, (values ('keys','عدد المفاتيح',1000), ('elec','قراءة عداد الكهرباء',1000000000), ('water','قراءة عداد الماء',1000000000)) f(k, t, hi)
on conflict (col, path) do nothing;
update private.rec_fields set vals = '{util,maint,common,late}' where col = 'leases' and path = 'extras.src';

-- كما في 039، وتُفحص خانات المستوى الثالث الموصوفة (أجزاء حزمة الإخلاء)
create or replace function private.rec_find(p_rows public.records[])
returns table(org_id uuid, col text, rec_id text, field text, rule text, title text, detail text, link_to text, demo boolean, by_id uuid)
language plpgsql stable set search_path = '' set jit = off as $$
#variable_conflict use_column
begin
  return query
  with r as materialized (
    select x.org_id, x.col, x.id, x.updated_by, x.data, octet_length(x.data::text) as bytes, z.max_bytes,
      x.data ? 'demo' as demo, jsonb_typeof(x.data) = 'object' as ok
    from unnest(p_rows) x join private.rec_sizes z on z.col = x.col
  ), top as (
    -- السجل الذي يتجاوز نصف ميغابايت يُسجَّل حجمه فقط ولا تُفحص خاناته حتى لا يبطئ الحفظ
    select r.org_id, r.col, r.id, e.key as path, e.value as v
    from r cross join lateral jsonb_each(case when r.ok and r.bytes <= 524288 then r.data else '{}'::jsonb end) e
  ), parents as (
    select distinct f.col, split_part(f.path, '.', 1) as path from private.rec_fields f where f.path like '%.%'
  ), deep as (
    select distinct f.col, substring(f.path from '^[^.]+\.[^.]+') as path from private.rec_fields f where f.path like '%.%.%'
  ), items as (
    select t.org_id, t.col, t.id, t.path, x.v
    from top t join parents p on p.col = t.col and p.path = t.path
    cross join lateral jsonb_array_elements(case jsonb_typeof(t.v) when 'array' then t.v when 'object' then jsonb_build_array(t.v) else '[]'::jsonb end) x(v)
  ), cells as (
    select * from top
    union all
    select i.org_id, i.col, i.id, i.path || '.' || e.key, e.value
    from items i cross join lateral jsonb_each(case when jsonb_typeof(i.v) = 'object' then i.v else '{}'::jsonb end) e
    union all
    -- المستوى الثالث لما وُصف منه فقط (مثل ho.in.keys)
    select i.org_id, i.col, i.id, i.path || '.' || e.key || '.' || h.key, h.value
    from items i cross join lateral jsonb_each(case when jsonb_typeof(i.v) = 'object' then i.v else '{}'::jsonb end) e
      join deep d on d.col = i.col and d.path = i.path || '.' || e.key
      cross join lateral jsonb_each(case when jsonb_typeof(e.value) = 'object' then e.value else '{}'::jsonb end) h
  ), c as materialized (
    select a.org_id, a.col, a.id, a.path, a.v, jsonb_typeof(a.v) as t, a.v #>> '{}' as s, f.title, f.kind, f.req, f.vals, f.lo, f.hi, f.len, f.link, f.path is not null as known
    from cells a left join private.rec_fields f on f.col = a.col and f.path = a.path
  ), found as (
    -- خانة واحدة = مخالفة واحدة: أول قاعدة تنطبق
    select c.org_id, c.col, c.id, c.path, q.rule, c.title, q.detail, null::text as link_to
    from c cross join lateral (select
      case
        when not c.known then 'unknown'
        when c.t = 'null' then null
        when c.s = '' and c.t = 'string' then case when c.req then 'missing' when c.kind = 'num' then 'empty' when c.kind in ('obj','arr','flag') then 'type' end
        when c.t <> all (case c.kind when 'num' then '{number}' when 'flag' then '{number,boolean}' when 'obj' then '{object}' when 'arr' then '{array}' else '{string}' end::text[]) then 'type'
        when c.kind = 'date' and not (c.s ~ '^\d{4}-\d{2}-\d{2}$' and pg_input_is_valid(c.s, 'date')) then 'date'
        when c.kind = 'stamp' and not (c.s ~ '^\d{4}-\d{2}-\d{2}(T|$)' and pg_input_is_valid(c.s, 'timestamptz')) then 'date'
        when c.kind = 'date' and left(c.s, 4)::int not between 1950 and 2150 then 'range'
        when c.kind = 'num' and ((c.v)::text::numeric < c.lo or (c.v)::text::numeric > c.hi) then 'range'
        when c.vals is not null and c.s <> all (c.vals) then 'value'
        when c.len is not null and length(c.s) > c.len then 'len'
      end) k(rule) cross join lateral (select k.rule, case k.rule
        when 'unknown' then 'خانة غير معروفة في المخطط'
        when 'missing' then 'خانة مطلوبة وهي فارغة'
        when 'empty' then 'خانة رقم فارغة محفوظة كنص فارغ'
        when 'type' then 'المتوقع ' || case c.kind when 'num' then 'رقم' when 'flag' then 'علامة' when 'obj' then 'مجموعة خانات' when 'arr' then 'قائمة' else 'نص' end
          || ' والمحفوظ ' || case c.t when 'string' then 'نص' when 'number' then 'رقم' when 'boolean' then 'نعم/لا' when 'array' then 'قائمة' else 'مجموعة خانات' end
          || case when c.kind = 'num' and c.t = 'string' then ': «' || left(c.s, 30) || '»' else '' end
        when 'date' then 'تاريخ غير صحيح: «' || left(c.s, 30) || '»'
        when 'range' then 'خارج الحد المسموح: ' || left(c.s, 30)
        when 'value' then 'قيمة غير معروفة: «' || left(c.s, 30) || '»'
        when 'len' then 'طول النص ' || length(c.s) || ' والمسموح ' || c.len
      end) q(rule, detail)
    where k.rule is not null
    union all
    -- خانة مطلوبة غير موجودة أصلاً
    select r.org_id, r.col, r.id, f.path, 'missing', f.title, 'خانة مطلوبة غير موجودة', null
    from r join private.rec_fields f on f.col = r.col and f.req
    where r.ok and coalesce(jsonb_typeof(r.data -> f.path), 'null') = 'null'
    union all
    select r.org_id, r.col, r.id, '-', 'type', 'السجل كله', 'محتوى السجل ليس مجموعة خانات', null from r where not r.ok
    union all
    select r.org_id, r.col, r.id, '-', 'size', 'السجل كله', 'الحجم ' || ceil(r.bytes / 1024.0) || ' كيلوبايت والمسموح ' || r.max_bytes / 1024, null from r where r.bytes > r.max_bytes
    union all
    select r.org_id, r.col, r.id, 'id', 'match', 'المعرّف', 'المعرّف داخل السجل يختلف عن مفتاحه', null from r where r.ok and r.data ->> 'id' <> r.id
    union all
    -- رابط إلى سجل غير موجود في المنشأة نفسها
    select c.org_id, c.col, c.id, c.path, 'link', c.title, 'السجل المشار إليه غير موجود: ' || z.title, c.link || ':' || left(c.s, 80)
    from c join private.rec_sizes z on z.col = c.link
    where c.link is not null and c.t = 'string' and c.s <> ''
      and not exists (select 1 from public.records y where y.org_id = c.org_id and y.col = c.link and y.id = c.s)
    union all
    select r.org_id, r.col, r.id, 'ref', 'link', 'العقد أو السند', 'السجل المشار إليه غير موجود: ' || case r.data ->> 'src' when 'l' then 'عقد' else 'سند' end,
      case r.data ->> 'src' when 'l' then 'leases' else 'txns' end || ':' || left(r.data ->> 'ref', 80)
    from r where r.col = 'docs' and r.data ->> 'src' in ('l','t') and coalesce(r.data ->> 'ref', '') <> ''
      and not exists (select 1 from public.records y where y.org_id = r.org_id and y.col = case r.data ->> 'src' when 'l' then 'leases' else 'txns' end and y.id = r.data ->> 'ref')
    union all
    -- العقد: النهاية قبل البداية
    select r.org_id, r.col, r.id, 'end', 'order', 'نهاية العقد', 'النهاية ' || left(r.data ->> 'end', 10) || ' قبل البداية ' || left(r.data ->> 'start', 10), null
    from r where r.col = 'leases' and r.data ->> 'end' ~ '^\d{4}-\d{2}-\d{2}$' and r.data ->> 'start' ~ '^\d{4}-\d{2}-\d{2}$' and r.data ->> 'end' < r.data ->> 'start'
    union all
    -- السند: التصنيف لا يناسب القبض أو الصرف
    select r.org_id, r.col, r.id, 'cat', 'match', 'التصنيف', 'تصنيف «' || left(r.data ->> 'cat', 30) || '» لا يناسب سند ' || case r.data ->> 'kind' when 'in' then 'قبض' else 'صرف' end, null
    from r where r.col = 'txns' and ((r.data ->> 'kind' = 'in' and r.data ->> 'cat' in ('صيانة','كهرباء وماء','رواتب عمال','نظافة','عمولة','رد تأمين','رد عربون','مصروفات إدارية'))
      or (r.data ->> 'kind' = 'out' and r.data ->> 'cat' in ('إيجار','عربون حجز','باقي الحجز','مستحقات إضافية','تأمين','رسوم خدمات')))
    union all
    -- السند: وحدته أو مستأجره يختلفان عن عقده
    select r.org_id, r.col, r.id, k.f, 'match', k.t, '«' || k.t || '» في السند ليس كما في العقد', null
    from r join public.records l on l.org_id = r.org_id and l.col = 'leases' and l.id = r.data ->> 'leaseId'
    cross join (values ('unitId','الوحدة'),('tenantId','المستأجر')) k(f, t)
    where r.col = 'txns' and coalesce(r.data ->> k.f, '') <> '' and r.data ->> k.f <> l.data ->> k.f
    union all
    -- السند والصيانة: العقار يختلف عن عقار الوحدة
    select r.org_id, r.col, r.id, 'propId', 'match', 'العقار', 'العقار يختلف عن عقار الوحدة', null
    from r join public.records u on u.org_id = r.org_id and u.col = 'units' and u.id = r.data ->> 'unitId'
    where r.col in ('txns','maint') and coalesce(r.data ->> 'propId', '') <> '' and r.data ->> 'propId' <> u.data ->> 'propId'
    union all
    -- الوحدة: عمارتها ليست من عمارات العقار
    select r.org_id, r.col, r.id, 'bld', 'link', 'العمارة', 'العمارة غير موجودة في العقار', null
    from r join public.records p on p.org_id = r.org_id and p.col = 'props' and p.id = r.data ->> 'propId'
    where r.col = 'units' and coalesce(r.data ->> 'bld', '') <> '' and not coalesce(p.data -> 'blds', '[]'::jsonb) @> jsonb_build_array(jsonb_build_object('id', r.data ->> 'bld'))
  ), one as (
    -- عناصر القائمة تُجمع: أول مثال وعددها، وحد أقصى 40 مخالفة للسجل
    select f.org_id, f.col, f.id, left(f.path, 80) as path, f.rule, min(coalesce(f.title, '')) as title,
      min(f.detail) || case when count(*) > 1 then ' (' || count(*) || ' مرات)' else '' end as detail, min(f.link_to) as link_to,
      row_number() over (partition by f.org_id, f.col, f.id order by left(f.path, 80), f.rule) as n
    from found f group by f.org_id, f.col, f.id, left(f.path, 80), f.rule
  )
  select o.org_id, o.col, o.id, o.path, o.rule, o.title, o.detail, o.link_to, r.demo, r.updated_by
  from one o join r on r.org_id = o.org_id and r.col = o.col and r.id = o.id where o.n <= 40;
end $$;

-- ===== 2) المواعيد: نظير assets/due.js =====
-- إعداد المكتب print_cfg.due = { d: يوم الاستحقاق (0 = يوم بداية العقد)، g: المهلة بالأيام }. وما على العقد نفسه يغلبه
create or replace function private.due_n(p jsonb, k text, hi int) returns int language sql immutable set search_path = '' as $$
  select case when p ->> k ~ '^\d{1,3}$' and (p ->> k)::int <= hi then (p ->> k)::int end $$;
create or replace function private.due_cfg(p_org uuid) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('d', coalesce(private.due_n(o.print_cfg -> 'due', 'd', 31), 0), 'g', coalesce(private.due_n(o.print_cfg -> 'due', 'g', 90), 0)) from public.organizations o where o.id = p_org $$;
create or replace function private.lease_pay(l jsonb, cfg jsonb) returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_build_object('d', coalesce(private.due_n(l -> 'pay', 'd', 31), private.due_n(cfg, 'd', 31), 0), 'g', coalesce(private.due_n(l -> 'pay', 'g', 90), private.due_n(cfg, 'g', 90), 0)) $$;
-- أول يوم رقمه n في بداية الفترة أو بعدها. والشهر الأقصر آخر يوم فيه
create or replace function private.due_day(p_day date, n int) returns date language sql immutable set search_path = '' as $$
  select case when coalesce(n, 0) = 0 then p_day when a.c >= p_day then a.c else a.m2 + least(n, extract(day from (a.m2 + interval '1 month - 1 day'))::int) - 1 end
  from (select m.m1 + least(n, extract(day from (m.m1 + interval '1 month - 1 day'))::int) - 1 c, (m.m1 + interval '1 month')::date m2
    from (select date_trunc('month', p_day::timestamp)::date m1) m) a $$;
create or replace function private.due_last(p_day date, p_pay jsonb) returns date language sql immutable set search_path = '' as $$
  select private.due_day(p_day, (p_pay ->> 'd')::int) + (p_pay ->> 'g')::int $$;

-- ===== 3) المتأخر في القاعدة =====
-- كما في 052، مع الخصم والمبلغ الإضافي (l.adj) كما تحسبهما dueParts وheldParts في app.js
create or replace function private.push_charges(l jsonb, p_upto date, p_moved date, p_dec int, p_end date default null) returns table(day date, amount numeric)
language sql immutable set search_path = '' as $$
  with a as (select private.push_day(l->>'start') s, private.push_day(l->>'end') e, case l->>'per' when 'q' then 3 when 'h' then 6 when 'y' then 12 else 1 end n),
  m as (select a.*, k, (a.s + make_interval(months => k))::date d
    from a, lateral generate_series(0, least(1199, (extract(year from p_upto) - extract(year from a.s)) * 12 + extract(month from p_upto) - extract(month from a.s))::int) k),
  r as (select m.d, m.s, m.e, m.n, m.k / m.n k, private.push_num(l->>'rent') v, 1 dv from m where m.k % m.n = 0 and m.d <= coalesce(m.e, p_upto)
    union all
    select m.d, m.s, m.e, m.n, m.k / m.n, round(private.push_num(l->>'rent') / m.n + 0.000000001, p_dec), m.n from m
    where p_end is not null and m.e is not null and m.d > m.e and m.d <= p_end
      and m.k >= coalesce((select max(x.k) + x.n from m x where x.k % x.n = 0 and x.d <= x.e group by x.n), 0)),
  j as (select private.push_num(x->>'a') a, private.push_num(x->>'sign') sg, private.push_day(x->>'from') f, private.push_day(x->>'to') t, private.push_num(x->>'n') c,
      (select min(m.k / m.n) from m where m.k % m.n = 0 and m.d >= private.push_day(x->>'from')) k0
    from jsonb_array_elements(case when jsonb_typeof(l->'adj') = 'array' then l->'adj' else '[]' end) x where coalesce(x->'void', 'null') in ('null', 'false')),
  q as (select r.d, r.s, r.v, coalesce(sum(z.a) filter (where j.sg < 0), 0) dc, coalesce(sum(z.a) filter (where j.sg >= 0), 0) ad
    from r left join j on r.d >= j.f and not (j.t is not null and r.d >= j.t) and not (j.c > 0 and r.k - coalesce(j.k0, r.k + 1) >= j.c)
      left join lateral (select case when r.dv = 1 or j.f > r.e then j.a else round(j.a / r.dv + 0.000000001, p_dec) end a) z on true
    group by r.d, r.s, r.v)
  select q.d, b.b + q.ad + case when private.push_num(l->'tax'->>'r') > 0 and q.d >= coalesce(private.push_day(l->'tax'->>'from'), q.s)
      then round(b.b * private.push_num(l->'tax'->>'r') / 100 + 0.000000001, p_dec) else 0 end
  from q, lateral (select q.v - least(q.dc, q.v) b) b
  where q.d <= p_upto and (p_moved is null or q.d < p_moved) and q.d >= coalesce(private.push_day(l->>'mgFrom'), q.d)
  order by 1
$$;

-- كما في 031، مع رفع الخصم المسجل على السندات (x.lift)
create or replace function private.push_extras(p_org uuid, p_id text, l jsonb, p_upto date, p_moved date, p_dec int, p_deep int default 0) returns numeric
language plpgsql stable set search_path = '' as $$
declare s numeric := 0; o jsonb; today date := (now() at time zone 'Asia/Kuwait')::date;
begin
  if jsonb_typeof(l->'extras') = 'array' then
    select coalesce(sum(private.push_num(x->>'amount')), 0) into s from jsonb_array_elements(l->'extras') x
    where coalesce(x->>'void', '') in ('', 'false') and private.push_day(x->>'date') <= p_upto; end if;
  s := s + coalesce((select sum(private.push_num(t.data->'lift'->>'a')) from public.records t where t.org_id = p_org and t.col = 'txns' and t.data->>'leaseId' = p_id and t.data->>'kind' = 'in'
    and coalesce(t.data->>'void', '') in ('', 'false') and private.push_num(t.data->'lift'->>'a') > 0 and private.push_day(t.data->'lift'->>'due') <= p_upto), 0);
  if coalesce(private.push_day(l->>'mgFrom'), private.push_day(l->>'start')) <= p_upto then
    s := s + greatest(0, private.push_num(l->>'prevDue')) - greatest(0, private.push_num(l->>'prevPaid')); end if;
  if coalesce(l->>'from', '') <> '' then
    select data into o from public.records where org_id = p_org and col = 'leases' and id = l->>'from';
    if o is not null and coalesce(o->>'void', '') in ('', 'false') and coalesce(o->'moved'->>'sw', '') not in ('', 'false') and o->'moved'->>'to' = p_id
       and private.push_day(o->'moved'->>'date') <= least(p_upto, today) then
      s := s - private.push_credit(p_org, l->>'from', p_moved, p_dec, p_deep + 1); end if;
  end if;
  return s;
end $$;

-- كما في 052، والمتأخر ما مضى آخر موعد له وحده. due: يوم آخر دفعة تأخرت، وp_from وp_to يحصران آخر موعد لها
create or replace function private.push_late(p_org uuid, p_from date default null, p_to date default null)
returns table(lease text, prop text, unit text, due date, amount numeric)
language plpgsql stable set search_path = '' as $$
declare today date := (now() at time zone 'Asia/Kuwait')::date; dec int := private.push_dec(p_org); cfg jsonb := private.due_cfg(p_org);
begin
  return query
  with pp as (select r.id, private.push_day(r.data->'moved'->>'date') mv from public.records r where r.org_id = p_org and r.col = 'props' and coalesce(r.data->>'void', '') in ('', 'false')),
  ls as (select r.id, r.data d, u.id uid, pp.id pid, pp.mv, private.lease_pay(r.data, cfg) py from public.records r
      join public.records u on u.org_id = p_org and u.col = 'units' and u.id = r.data->>'unitId'
      join pp on pp.id = u.data->>'propId' and (pp.mv is null or pp.mv > today)
    where r.org_id = p_org and r.col = 'leases' and coalesce(r.data->>'void', '') in ('', 'false') and jsonb_typeof(r.data->'bk') is distinct from 'object'),
  ch as (select ls.*, c.last, c.total from ls cross join lateral (select max(x.day) filter (where y.z < today) last, coalesce(sum(x.amount) filter (where y.z < today), 0) total
      from private.push_charges(ls.d, today, ls.mv, dec, private.push_day(greatest(private.lease_end(p_org, ls.id, ls.d), ls.d->'evicted'->>'date'))) x,
        lateral (select private.due_last(x.day, ls.py) z) y) c
    where (p_from is null or private.due_last(c.last, ls.py) >= p_from) and (p_to is null or private.due_last(c.last, ls.py) <= p_to)),
  pd as (select t.data->>'leaseId' lid, sum(case when t.data->>'kind' = 'in' then 1 else -1 end * private.push_num(t.data->>'amount')) s
    from public.records t where t.org_id = p_org and t.col = 'txns' and coalesce(t.data->>'leaseId', '') <> '' and coalesce(t.data->>'void', '') in ('', 'false')
      and case when t.data->>'kind' = 'in' then t.data->>'cat' in ('إيجار','عربون حجز','باقي الحجز','مستحقات إضافية') else t.data->>'cat' = 'رد عربون' end group by 1),
  al as (select ch.id, ch.pid, ch.uid, ch.last, ch.total + private.push_extras(p_org, ch.id, ch.d, today, ch.mv, dec)
      + case when coalesce(ch.d->'moved'->>'sw', '') not in ('', 'false') and private.push_day(ch.d->'moved'->>'date') <= today
          and exists (select 1 from public.records n where n.org_id = p_org and n.col = 'leases' and n.id = ch.d->'moved'->>'to' and coalesce(n.data->>'void', '') in ('', 'false'))
        then private.push_credit(p_org, ch.id, ch.mv, dec) else 0 end - coalesce(pd.s, 0) amt
    from ch left join pd on pd.lid = ch.id)
  select al.id, al.pid, al.uid, al.last, round(al.amt, 3) from al where al.amt > 0.5 / 10 ^ dec;
end $$;

create or replace function private.push_daily() returns void language plpgsql security definer set search_path = '' as $$
declare g record; today date := (now() at time zone 'Asia/Kuwait')::date;
begin
  for g in select distinct m.org_id org from public.memberships m join public.account_push a on a.user_id = m.user_id where m.active loop
    begin
      with x as materialized (select l.lease || ':' || l.due k, l.prop, private.push_unit(g.org, l.unit, l.prop) t from private.push_late(g.org, today - 7, today - 1) l where l.due is not null),
      y as (select u.user_id, u.org_name, x.k, x.t from private.push_to(g.org, 'late') u join x on u.props is null or x.prop = any(u.props)
        where not exists (select 1 from public.push_queue q where q.user_id = u.user_id and q.ref = 'late:' || x.k)),
      z as (select y.user_id, y.org_name, count(*)::int n, (array_agg(y.t order by y.t))[1:3] ts, min(y.k) k from y group by 1, 2),
      -- صفوف «مرسلة» لكل عقد حتى لا يتكرر، وصف واحد يُرسل
      i as (insert into public.push_queue(user_id, kind, title, ref, sent_at) select y.user_id, 'late', '', 'late:' || y.k, now() from y on conflict do nothing)
      insert into public.push_queue(user_id, kind, title, body, ref)
      select z.user_id, 'late', 'إيجار متأخر: ' || private.push_cnt(z.n, 'عقد واحد', 'عقدان', 'عقود', 'عقداً') || coalesce(' · ' || z.org_name, ''),
        array_to_string(z.ts, '، ') || case when z.n > 3 then ' و' || (z.n - 3) || ' غيرها' else '' end, 'day:late:' || g.org || ':' || today from z on conflict do nothing;

      with x as materialized (select r.id || ':' || (r.data->>'end') || case when e.d - today <= 7 then ':7' else ':30' end k, u.data->>'propId' prop, private.push_unit(g.org, r.data->>'unitId', u.data->>'propId') t
        from public.records r cross join lateral (select private.push_day(r.data->>'end') d) e
        join public.records u on u.org_id = g.org and u.col = 'units' and u.id = r.data->>'unitId'
        join public.records p on p.org_id = g.org and p.col = 'props' and p.id = u.data->>'propId' and coalesce(p.data->>'void', '') in ('', 'false') and coalesce(private.push_day(p.data->'moved'->>'date'), today + 1) > today
        where r.org_id = g.org and r.col = 'leases' and coalesce(r.data->>'void', '') in ('', 'false') and jsonb_typeof(r.data->'bk') is distinct from 'object'
          and coalesce(r.data->'moved'->>'sw', '') in ('', 'false') and (e.d between today and today + 7 or e.d between today + 24 and today + 30)),
      y as (select u.user_id, u.org_name, x.k, x.t from private.push_to(g.org, 'end') u join x on u.props is null or x.prop = any(u.props)
        where not exists (select 1 from public.push_queue q where q.user_id = u.user_id and q.ref = 'end:' || x.k)),
      z as (select y.user_id, y.org_name, count(*)::int n, (array_agg(y.t order by y.t))[1:3] ts from y group by 1, 2),
      i as (insert into public.push_queue(user_id, kind, title, ref, sent_at) select y.user_id, 'end', '', 'end:' || y.k, now() from y on conflict do nothing)
      insert into public.push_queue(user_id, kind, title, body, ref)
      select z.user_id, 'end', 'ينتهي قريباً: ' || private.push_cnt(z.n, 'عقد واحد', 'عقدان', 'عقود', 'عقداً') || coalesce(' · ' || z.org_name, ''),
        array_to_string(z.ts, '، ') || case when z.n > 3 then ' و' || (z.n - 3) || ' غيرها' else '' end, 'day:end:' || g.org || ':' || today from z on conflict do nothing;
    exception when others then raise warning 'push_daily %: %', g.org, sqlerrm; end;
  end loop;
end $$;

-- ===== 4) غرامة التأخير: مفتاح للمدير وحده =====
-- print_cfg.fee = { on, k: fix مبلغ | pct نسبة من الدفعة، v }. تُكتب من set_late_fee فقط، وحفظ باقي الإعدادات لا يمسها
create or replace function public.set_late_fee(p_org uuid, p_on boolean, p_kind text default null, p_val numeric default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare o jsonb; n jsonb; act text;
begin
  if private.my_role(p_org) is distinct from 'manager' then raise exception 'غرامة التأخير لمدير المنشأة فقط' using errcode = '42501'; end if;
  if not private.org_writable(p_org) then raise exception 'الحساب للقراءة فقط' using errcode = '42501'; end if;
  select coalesce(g.print_cfg -> 'fee', '{}') into o from public.organizations g where g.id = p_org for update;
  if coalesce(p_on, false) then
    if p_kind is null or p_kind not in ('fix','pct') then raise exception 'اختر نوع الغرامة: مبلغ أو نسبة' using errcode = '23514'; end if;
    if p_val is null or not (p_val > 0) or p_val > (case p_kind when 'pct' then 100 else 1000000000 end) or p_val <> round(p_val, 3) then raise exception 'اكتب قيمة الغرامة' using errcode = '23514'; end if;
    n := jsonb_build_object('on', true, 'k', p_kind, 'v', trim_scale(p_val));
  else n := '{"on":false}'; end if;
  if n = o or (coalesce(o ->> 'on', 'false') = 'false' and n ->> 'on' = 'false') then return n; end if;
  act := case when n ->> 'on' = 'false' then 'late_fee_off' when o ->> 'on' = 'true' then 'late_fee_set' else 'late_fee_on' end;
  update public.organizations set print_cfg = coalesce(print_cfg, '{}') || jsonb_build_object('fee', n) where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id, before, after) values (p_org, auth.uid(), act, 'organizations', p_org, o,
    n || jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), '')));
  return n;
end $$;
revoke execute on function public.set_late_fee(uuid, boolean, text, numeric) from public, anon;
grant execute on function public.set_late_fee(uuid, boolean, text, numeric) to authenticated;

-- كما في 044، والغرامة تبقى كما في القاعدة مهما أرسل المتصفح
create or replace function public.set_org_print(p_org uuid, p_cfg jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.can_op(p_org, 'settings.edit') and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_cfg is not null and (jsonb_typeof(p_cfg) <> 'object' or length(p_cfg::text) > 20000) then raise exception 'invalid print settings'; end if;
  update public.organizations set print_cfg = case when print_cfg ? 'fee' then coalesce(p_cfg, '{}') || jsonb_build_object('fee', print_cfg -> 'fee') else p_cfg - 'fee' end where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_print', 'organizations', p_org);
end $function$;

-- سبب رفض غرامة على العقد، أو فارغ
create or replace function private.fee_bad(p_org uuid, d jsonb, od jsonb) returns text
language plpgsql stable security definer set search_path = '' as $$
declare nx jsonb := case when jsonb_typeof(d -> 'extras') = 'array' then d -> 'extras' else '[]' end; ox jsonb := case when jsonb_typeof(od -> 'extras') = 'array' then od -> 'extras' else '[]' end;
  e jsonb; o jsonb; f jsonb; cfg jsonb; due date; amt numeric; today date := (now() at time zone 'Asia/Kuwait')::date; dec int;
begin
  if nx = ox or nx::text not like '%"late"%' then return null; end if;
  for e in select x from jsonb_array_elements(nx) x where x ->> 'src' = 'late' loop
    select x into o from jsonb_array_elements(ox) x where x ->> 'id' = e ->> 'id' limit 1;
    if o is not null then
      if o - 'void' is distinct from e - 'void' then return 'غرامة التأخير المسجلة لا تُعدَّل، تُلغى فقط'; end if;
      if coalesce(o -> 'void', 'null') <> 'null' and coalesce(e -> 'void', 'null') = 'null' then return 'غرامة التأخير الملغاة لا ترجع'; end if;
      continue;
    end if;
    if f is null then
      select coalesce(g.print_cfg -> 'fee', '{}') into f from public.organizations g where g.id = p_org;
      cfg := private.lease_pay(d, private.due_cfg(p_org)); dec := private.push_dec(p_org);
    end if;
    if f ->> 'on' is distinct from 'true' then return 'غرامة التأخير مغلقة. يفتحها المدير من الإعدادات'; end if;
    due := private.push_day(e ->> 'due');
    if due is null or not private.due_last(due, cfg) < today then return 'الغرامة لدفعة مضى آخر موعد لها فقط'; end if;
    if (select count(*) from jsonb_array_elements(nx) x where x ->> 'src' = 'late' and x ->> 'due' = e ->> 'due' and coalesce(x -> 'void', 'null') = 'null') > 1 then return 'على هذه الدفعة غرامة تأخير مسجلة'; end if;
    select c.amount into amt from private.push_charges(d, today, null, dec, today) c where c.day = due;
    if amt is null then return 'لا توجد دفعة تستحق في هذا اليوم'; end if;
    if private.push_num(e ->> 'amount') <= 0 or private.push_num(e ->> 'amount') > (case f ->> 'k' when 'pct' then round(amt * private.push_num(f ->> 'v') / 100 + 0.000000001, dec) else private.push_num(f ->> 'v') end) then
      return 'مبلغ الغرامة لا يطابق الإعدادات'; end if;
  end loop;
  return null;
end $$;

-- كما في 045، مع حزمة الإخلاء على العقد الموقّع، ومفتاح الغرامة
create or replace function private.rec_state(p_op text, n records, od jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
#variable_conflict use_variable
declare d jsonb := n.data; mgr boolean; dv boolean; rl text; ks text[]; ad text; nil constant jsonb := 'null';
begin
  if jsonb_typeof(d) is distinct from 'object' then return null; end if;
  rl := coalesce(private.my_role(n.org_id), '');
  mgr := rl = 'manager' or coalesce(private.support_level(n.org_id) in ('edit','full'), false);
  dv := mgr or private.can_op(n.org_id, 'docs.void');
  if od is not null then
    select coalesce(array_agg(k order by k), '{}') into ks from (select jsonb_object_keys(d) union select jsonb_object_keys(od)) x(k)
      where coalesce(nullif(d -> k, '""'), nil) is distinct from coalesce(nullif(od -> k, '""'), nil);  -- الخانة الفارغة كأنها غير موجودة
  end if;

  if n.col = 'docs' then
    if p_op = 'INSERT' then
      if coalesce(d -> 'signed', nil) <> nil then return 'لا يُسجَّل مستند «موقّع» من البداية: ارفع النسخة الموقّعة ثم اعتمدها'; end if;
      if not dv and (coalesce(d -> 'void', nil) <> nil or coalesce(d -> 'arch', nil) <> nil or coalesce(d -> 'next', nil) <> nil or coalesce(d ->> 'prev', '') <> '') then
        return 'إلغاء المستند وأرشفته واستبداله للمدير أو من منحه صلاحيته'; end if;
      if not mgr and d ->> 'type' = 'addendum' then return 'إنشاء ملحق العقد للمدير فقط'; end if;
      return null;
    end if;
    if 'signed' = any(ks) and coalesce(od -> 'signed', nil) = nil then
      if jsonb_typeof(d -> 'signed') <> 'object' then return 'بيانات الاعتماد غير صحيحة'; end if;
      if rl = 'guard' and not mgr and d ->> 'src' is distinct from 't' then return 'الحارس يعتمد سندات عقاراته فقط'; end if;
      if coalesce(d -> 'void', nil) <> nil or coalesce(d -> 'next', nil) <> nil then return 'لا يُعتمد مستند ملغي أو مستبدَل'; end if;
      if not d ? 'demo' and not private.doc_has_file(n.org_id, d) then return 'لا يُعتمد المستند «موقّعاً» قبل رفع نسخته الموقّعة'; end if;
    end if;
    if coalesce(od -> 'signed', nil) <> nil and not ks <@ (array['cust','printed','log','next','arch','void','exp','created'] || case when coalesce(od -> 'snap', nil) = nil then array['snap'] else '{}' end) then
      return 'المستند موقّع ومقفل، ولا تتغير بياناته'; end if;
    return null;
  end if;

  -- غرامة التأخير (055): لا تُضاف وخيارها مغلق، ولا بغير القيمة المضبوطة، ولا مرتين على الدفعة نفسها
  if n.col = 'leases' then ad := private.fee_bad(n.org_id, d, od); if ad is not null then return ad; end if; end if;

  if od is null then
    -- العقد الجديد: الخصم والمبلغ الإضافي للمدير وحده، كما في التعديل. ويُقبل ما وافق عليه المدير من قبل
    -- حين ينتقل كما هو إلى عقد المستأجر نفسه الجديد (إلغاء تقسيم الشقة)
    if n.col = 'leases' and not mgr and coalesce(d -> 'adj', nil) not in (nil, '[]', '""')
       and not exists (select 1 from public.records r where r.org_id = n.org_id and r.col = 'leases' and r.id = d ->> 'from'
         and r.data ->> 'tenantId' = d ->> 'tenantId' and jsonb_typeof(r.data -> 'adj') = 'array' and jsonb_typeof(d -> 'adj') = 'array'
         -- بلا اسم المسجّل ووقته، فالخادم يختمهما من جديد في العقد الجديد
         and (select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to']) || jsonb_build_object('v', e ? 'void') order by i) from jsonb_array_elements(r.data -> 'adj') with ordinality x(e, i))
           = (select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to']) || jsonb_build_object('v', e ? 'void') order by i) from jsonb_array_elements(d -> 'adj') with ordinality x(e, i))) then
      return 'الخصم والمبلغ الإضافي للمدير فقط';
    end if;
    return null;
  end if;

  if n.col = 'leases' then
    if 'void' = any(ks) and not mgr and not private.can_op(n.org_id, 'people.void') then return 'إلغاء العقد للمدير أو من منحه صلاحيته'; end if;
    if 'adj' = any(ks) and not mgr then return 'الخصم والمبلغ الإضافي للمدير فقط'; end if;
    -- بنود العقد: كل خانة إلا ما يُسجَّل عليه أثناء سريانه (المستحقات والإخلاء وحزمته والنقل والإلغاء)
    ks := array(select k from unnest(ks) k where k <> all ('{extras,evicted,moved,void,created,demo,bk,end,ho}')
      union select 'bk' where coalesce(d -> 'bk', '{}') - '{cancel,secCut}'::text[] is distinct from coalesce(od -> 'bk', '{}') - '{cancel,secCut}'::text[]
      union select 'end' where 'end' = any(ks) and not 'moved' = any(ks)
        and not ('evicted' = any(ks) and d ->> 'end' is not distinct from d -> 'evicted' ->> 'date'));
    if ks <> '{}' then
      -- النسخة الموقّعة السارية تقفل العقد. والنسخة المحدّثة التي ينشئها المدير تفتحه حتى توقَّع
      select r.id into ad from public.records r where r.org_id = n.org_id and r.col = 'docs' and r.data ->> 'ref' = n.id and r.data ->> 'src' = 'l'
        and coalesce(r.data -> 'signed', nil) <> nil and coalesce(r.data -> 'next', nil) = nil limit 1;
      if ad is not null then
        select r.id into ad from public.records r where r.org_id = n.org_id and r.col = 'docs' and r.data ->> 'ref' = n.id and r.data ->> 'type' = 'addendum' and r.data ->> 'parent' = ad
          and coalesce(r.data -> 'void', nil) = nil and coalesce(r.data -> 'arch', nil) = nil and coalesce(r.data ->> 'prev', '') = ''
          and not exists (select 1 from private.lease_amends a where a.org_id = r.org_id and a.doc_id = r.id)
          order by r.data -> 'created' ->> 'at' limit 1;
        if ad is null then return 'العقد موقّع ومقفل: لا تتغير بنوده إلا بملحق أو نسخة محدّثة من صفحة المستند'; end if;
        insert into private.lease_amends(org_id, doc_id, lease_id, keys, by_id) values (n.org_id, ad, n.id, ks, auth.uid()) on conflict do nothing;
      end if;
    end if;
  elsif n.col = 'txns' and not mgr and not private.txn_today(od) then
    -- بعد يوم السند: الصورة ورقم الإيصال اليدوي والطباعة فقط، والباقي للمدير
    ks := array(select k from unnest(ks) k where k <> all ('{photo,photoPath,photoAt,manualNo,printed,nodet,created}') and not (k in ('for','vat') and coalesce(od -> k, nil) = nil));
    if ks <> '{}' then return 'السند بعد يوم تسجيله لا يعدّله أو يلغيه إلا المدير'; end if;
  elsif n.col = 'maint' and rl = 'maint' and ks && '{who,charge}' then
    return 'تحديد من يتحمل التكلفة واعتمادها للمدير أو المحاسب';
  end if;
  return null;
end $function$;

-- ===== 5) نقل العقار: كما في 046، مع مواعيد الدفع وقراءات السكن =====
create or replace function public.transfer_accept(p_org uuid, p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; m jsonb; d text; np text := gen_random_uuid()::text; nm text := btrim(coalesce(p_name, ''));
  fo text; tn text; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  um jsonb := '{}'; tm jsonb := '{}'; lm jsonb := '{}'; r public.records; x jsonb; nid text; tid text; v numeric; n int; yr text; fs jsonb; f jsonb; nf int := 0; nx int; pt text; pf text; rn int := 0;
begin
  t := private.xfer_open(p_org, p_code);
  select a.data into p from public.records a where a.org_id = t.from_org and a.col = 'props' and a.id = t.prop_id;
  m := p->'moved'; d := m->>'date';
  if nm = '' then nm := p->>'name'; end if;
  -- التطبيق يحذف البيانات التجريبية من المنشأة غير التجريبية، فلا تُستلم فيها
  if p ? 'demo' and not (select g.demo from public.organizations g where g.id = p_org) then raise exception 'xfer: demo'; end if;
  if exists (select 1 from public.records a where a.org_id = p_org and a.col = 'props' and btrim(a.data->>'name') = nm
      and coalesce(a.data->'void', 'null'::jsonb) = 'null'::jsonb and not a.data ? 'moved') then raise exception 'xfer: name exists'; end if;
  select g.name into fo from public.organizations g where g.id = t.from_org;
  select g.name into tn from public.organizations g where g.id = p_org;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  who := coalesce(who, '');

  -- العقار، ومعه تاريخ إدارته: من سلّمه ومتى
  insert into public.records (org_id, col, id, data) values (p_org, 'props', np,
    (p - array['id','moved','movedLog','note','notes','created','void','got']) || jsonb_build_object('id', np, 'name', nm,
      'got', jsonb_build_object('from', fo, 'date', d, 'by', who, 'at', at),
      'hist', coalesce(p->'hist', '[]'::jsonb) || jsonb_build_array(jsonb_build_object('org', fo, 'from', p->'got'->>'date', 'to', d))));

  -- الوحدات: كلها إلا المؤرشف وما أُلغي من التقسيم بلا عقد قائم
  for r in select u.* from public.records u where u.org_id = t.from_org and u.col = 'units' and u.data->>'propId' = t.prop_id
      and coalesce(u.data->'void', 'null'::jsonb) = 'null'::jsonb
      and (coalesce(u.data->>'retired', '') in ('', 'false', '0') or exists (select 1 from private.xfer_leases(t.from_org, t.prop_id, d) l where l.data->>'unitId' = u.id)) loop
    um := um || jsonb_build_object(r.id, gen_random_uuid()::text);
  end loop;
  insert into public.records (org_id, col, id, data)
  select p_org, 'units', um->>u.id,
    (u.data - array['id','propId','parentId','link','note','notes','created','dispute','disputes']) || jsonb_build_object('id', um->>u.id, 'propId', np)
      || case when um ? coalesce(u.data->>'parentId', '') then jsonb_build_object('parentId', um->>(u.data->>'parentId')) else '{}' end
      || case when um ? coalesce(u.data->>'link', '') then jsonb_build_object('link', um->>(u.data->>'link')) else '{}' end
      || case when jsonb_typeof(u.data->'dispute') = 'object' then jsonb_build_object('dispute', private.xfer_pick(u.data->'dispute', array['stage','since','caseNo','court','hearing'])) else '{}' end
  from public.records u where u.org_id = t.from_org and u.col = 'units' and um ? u.id;

  -- المستأجرون: من عنده الرقم المدني نفسه يُربط بسجله الموجود ولا تتغير بياناته
  for r in select a.* from public.records a where a.org_id = t.from_org and a.col = 'tenants'
      and a.id in (select l.data->>'tenantId' from private.xfer_leases(t.from_org, t.prop_id, d) l) loop
    tid := null;
    r.data := private.tenant_full(r);
    if private.xfer_civil(r.data) is not null then
      select b.id into tid from public.records b where b.org_id = p_org and b.col = 'tenants' and private.xfer_civil(private.tenant_full(b)) = private.xfer_civil(r.data)
        and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb order by b.updated_at limit 1;
    end if;
    if tid is null then
      tid := gen_random_uuid()::text;
      insert into public.records (org_id, col, id, data) values (p_org, 'tenants', tid,
        private.xfer_pick(r.data, array['name','civil','phone','nat','kind','work','email','guest','demo']) || jsonb_build_object('id', tid));
    end if;
    tm := tm || jsonb_build_object(r.id, tid);
  end loop;

  -- العقود والحجوزات بأرصدتها يوم التسليم. رقم العقد يبقى كما في الورق إلا إن كان مستعملاً عند المستلمة، والحجز يأخذ رقماً جديداً
  for r in select l.* from private.xfer_leases(t.from_org, t.prop_id, d) l order by l.data->>'start', l.id loop
    nid := gen_random_uuid()::text; lm := lm || jsonb_build_object(r.id, nid); v := round((t.bal->>r.id)::numeric, 3);
    x := private.xfer_pick(r.data, array['no','oldNo','start','end','per','rent','deposit','purpose','notes','costs','demo'])
      || jsonb_build_object('id', nid, 'unitId', um->>(r.data->>'unitId'), 'tenantId', coalesce(tm->>(r.data->>'tenantId'), ''), 'created', jsonb_build_object('by', who, 'byId', auth.uid(), 'at', at));
    -- ضريبة الإيجار: نسبتها وتاريخ بدايتها كما في العقد (0.50.0)
    if private.xfer_num(r.data->'tax'->>'r') between 0.01 and 100 then
      x := x || jsonb_build_object('tax', jsonb_build_object('r', private.xfer_num(r.data->'tax'->>'r'), 'from', coalesce(r.data->'tax'->>'from', r.data->>'start')));
    end if;
    -- يوم الاستحقاق والمهلة كما كانا عند المسلِّمة، ولو من إعداد مكتبها. وقراءات السكن بلا أرقام مستنداتها (0.83.0)
    if jsonb_typeof(r.data->'bk') is distinct from 'object' then
      x := x || jsonb_build_object('pay', private.lease_pay(r.data, private.due_cfg(t.from_org)));
      if jsonb_typeof(r.data->'ho'->'in') = 'object' then x := x || jsonb_build_object('ho', jsonb_build_object('in', private.xfer_pick(r.data->'ho'->'in', array['date','keys','elec','water','note']))); end if;
    end if;
    -- أسطر الخصم والمبلغ الإضافي السارية (0.59.0)، بلا أسماء موظفي الجهة المسلِّمة
    if jsonb_typeof(r.data->'adj') = 'array' then
      x := x || jsonb_build_object('adj', coalesce((select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to'])) from jsonb_array_elements(r.data->'adj') e where not e ? 'void'), '[]'::jsonb));
    end if;
    if jsonb_typeof(r.data->'bk') = 'object' then x := x || jsonb_build_object('bk', private.xfer_pick(r.data->'bk', array['per','inT','outT'])); end if;
    -- الحجز المستلَم يأخذ حرف الجهة المستلمة ورقمها التالي
    if jsonb_typeof(r.data->'bk') = 'object' and (r.data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]+/[0-9]{4}$' or private.no_used(p_org, 'leases', r.data->>'no', '') is not null) then
      yr := case when r.data->>'no' ~ ' [0-9]+/[0-9]{4}$' then right(r.data->>'no', 4) else to_char(now(), 'YYYY') end;
      perform pg_advisory_xact_lock(hashtextextended(p_org::text || '/bk/' || yr, 0));
      select coalesce(nullif(g.print_cfg->'no'->>'book', ''), 'ح') into pf from public.organizations g where g.id = p_org;
      if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then pf := 'ح'; end if;
      select coalesce(max(substring(b.data->>'no' from ' ([0-9]{1,8})/')::int), 0) + 1 into n from public.records b
        where b.org_id = p_org and b.col = 'leases' and b.data->>'no' ~ ('^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/' || yr || '$');
      x := x || jsonb_build_object('no', pf || ' ' || n || '/' || yr);
    -- 0.66.0: رقم العقد المستعمل عند المستلمة لا يتكرر: يأخذ العقد رقمها التالي (يعطيه زناد الترقيم) ويبقى رقم الورق في oldNo
    elsif jsonb_typeof(r.data->'bk') is distinct from 'object' and private.no_used(p_org, 'leases', r.data->>'no', '') is not null then
      select coalesce(nullif(g.print_cfg->'no'->>'lease', ''), 'ع') into pf from public.organizations g where g.id = p_org;
      if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then pf := 'ع'; end if;
      x := x || jsonb_build_object('no', pf || ' ?/' || to_char(now(), 'YYYY'), 'oldNo', left(concat_ws('، ', nullif(r.data->>'oldNo', ''), r.data->>'no'), 120));
      rn := rn + 1;
    end if;
    if r.data->>'start' < d then x := x || jsonb_build_object('mgFrom', d); end if;
    if v > 0 and m->>'arr' = 'new' then x := x || jsonb_build_object('prevDue', v); end if;
    if v < 0 then x := x || jsonb_build_object('prevPaid', -v); end if;
    if coalesce(r.data->>'depAt', 'us') <> 'us' then x := x || jsonb_build_object('depAt', r.data->>'depAt');
    elsif m->>'dep' is distinct from 'new' and private.xfer_num(r.data->>'deposit') > 0 then x := x || '{"depAt":"prev"}'; end if;
    -- مستحقات إضافية مؤرخة بعد يوم التسليم (ما قبله داخل الرصيد)
    select jsonb_agg(private.xfer_pick(e, array['id','date','amount','desc','src'])) into fs from jsonb_array_elements(case when jsonb_typeof(r.data->'extras') = 'array' then r.data->'extras' else '[]' end) e
      where e->>'date' > d and coalesce(e->'void', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb);
    if fs is not null then x := x || jsonb_build_object('extras', fs); end if;
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'leases', nid, np, x);
  end loop;

  insert into public.records (org_id, col, id, data)
  select p_org, 'maint', a.id, private.xfer_pick(a.data, array['title','cat','status','block','date','demo']) || jsonb_build_object('id', a.id, 'propId', np, 'unitId', coalesce(um->>(a.data->>'unitId'), ''))
  from (select gen_random_uuid()::text as id, b.data from public.records b
    where b.org_id = t.from_org and b.col = 'maint' and b.data->>'propId' = t.prop_id
      and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(b.data->>'status', '') <> 'done') a;

  -- النسخ الموقّعة: السجل الآن، وملفاته ينسخها التطبيق إلى مجلد المستلمة بعد القبول
  for r in select * from private.xfer_docs(t.from_org, t.prop_id, d) loop
    nid := 'l-' || (lm->>(r.data->>'ref')); fs := '[]'; nx := 0;
    for f in select e from jsonb_array_elements(coalesce(r.data->'files', '[]')) e where coalesce(e->'off', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb) loop
      -- 0.62.0: لا يُنسخ إلا ملف موجود فعلاً في مجلد المسلِّمة بالمخزن وصيغته صورة أو PDF. والمحتوى المكتوب داخل السجل لا ينتقل أبداً
      f := private.xfer_file(t.from_org, f);
      if f is null then nx := nx + 1; continue; end if;
      pt := p_org::text || '/' || np || '/' || nid || '/' || gen_random_uuid()::text || case f->>'type' when 'application/pdf' then '.pdf' when 'image/png' then '.png' when 'image/webp' then '.webp' else '.jpg' end;
      insert into private.transfer_files (org_id, prop_id, path_from, path_to) values (p_org, np, f->>'path', pt);
      nf := nf + 1; fs := fs || jsonb_build_array(f || jsonb_build_object('path', pt));
    end loop;
    select l.data into x from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = lm->>(r.data->>'ref');
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'docs', nid, np,
      private.xfer_pick(r.data, array['src','type','code','title','signed','printed','demo']) || jsonb_build_object('id', nid, 'ver', 1, 'ref', x->>'id', 'files', fs,
        'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId', 'created', jsonb_build_object('by', who, 'at', at),
        'snap', coalesce(r.data->'snap', '{}'::jsonb) || jsonb_build_object('no', coalesce(x->>'no', ''), 'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId'),
        'log', jsonb_build_array(jsonb_build_object('t', 'انتقل مع العقار', 'n', 'من ' || fo || case when nx > 0 then ' · ملفات لم تنتقل: ' || nx || ' (ليست صورة أو PDF في مخزن الملفات)' else '' end, 'by', who, 'at', at))));
  end loop;
  if not p ? 'demo' then
    update public.records set data = data - 'demo' where org_id = p_org and data ? 'demo' and (prop_id = np or (col = 'tenants' and id in (select e.value from jsonb_each_text(tm) e)));
  end if;
  if nf > 0 then update public.records set data = jsonb_set(data, '{got,files}', to_jsonb(nf)) where org_id = p_org and col = 'props' and id = np; end if;

  -- المسلِّمة: علامة الاستلام على العقار، وبعدها لا يُتراجع عن التسليم
  update public.records set data = jsonb_set(data, '{moved,acc}', jsonb_build_object('org', tn, 'at', at)) where org_id = t.from_org and col = 'props' and id = t.prop_id;
  update private.prop_transfers set status = 'accepted', to_org = p_org, to_prop = np, done_at = now(), done_by = auth.uid() where id = t.id;
  insert into public.audit_log (org_id, user_id, action, table_name, row_key)
  values (p_org, auth.uid(), 'transfer_in', 'records.props', np), (t.from_org, null, 'transfer_out', 'records.props', t.prop_id);
  return jsonb_build_object('prop', np, 'files', nf, 'renum', rn);
end $$;

revoke execute on function private.due_n(jsonb, text, int), private.due_cfg(uuid), private.lease_pay(jsonb, jsonb), private.due_day(date, int), private.due_last(date, jsonb), private.push_charges(jsonb, date, date, int, date),
  private.push_extras(uuid, text, jsonb, date, date, int, int), private.push_late(uuid, date, date), private.push_daily(), private.fee_bad(uuid, jsonb, jsonb), private.rec_find(public.records[]), private.rec_state(text, public.records, jsonb) from public, anon, authenticated;

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر وفيه t ثلاث مرات. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 055 بنجاح' as "النتيجة", (select count(*) from private.rec_fields where (col = 'leases' and (path = 'pay' or path like 'pay.%' or path = 'ho' or path like 'ho.%' or path = 'extras.due')) or (col = 'docs' and path = 'leaseId')) = 44 as "الخانات",
  to_regprocedure('public.set_late_fee(uuid,boolean,text,numeric)') is not null as "مفتاح الغرامة", private.due_day(date '2027-02-28', 31) = date '2027-02-28' as "المواعيد";


-- ############################################################################
-- من الملف: 056_rent_cases.sql
-- ############################################################################

-- 056 (0.84.0، 29-12-2026): حالات الإيجار الخاصة: كسر الشهر، والأشهر المجانية، والإيجار المتدرج، وأقساط التأمين (النقطة 21)
-- 1) خانات جديدة اختيارية على العقد: pro وcal وfree وsteps وdepPlan.
-- 2) حساب المتأخر في القاعدة (إشعار الهاتف والغرامة) كما في assets/rent.js.
-- 3) الأشهر المجانية والإيجار المتدرج للمدير وحده، ولا يتغير مطلوب دفعة حلّت أو سُدد منها شيء، وكل تغيير في سجل التدقيق.
-- 4) العقار المنقول تنتقل معه هذه الخانات.
-- شغّله في SQL Editor بعد 055 وقبل رفع الموقع 0.84.0. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

-- ===== 1) الخانات =====
insert into private.rec_fields(col, path, title, kind, lo, hi) values
  ('leases','pro','كسر الشهر','num',0,1), ('leases','cal','الدفعات من أول الشهر','num',0,1),
  ('leases','free','الأشهر المجانية','arr',null,null), ('leases','free.from','بداية المجانية','date',null,null), ('leases','free.n','عدد الأشهر المجانية','num',1,120),
  ('leases','steps','الإيجار المتدرج','arr',null,null), ('leases','steps.from','بداية الإيجار الجديد','date',null,null), ('leases','steps.rent','الإيجار المتدرج','num',0,1000000000),
  ('leases','depPlan','أقساط التأمين','arr',null,null), ('leases','depPlan.d','تاريخ القسط','date',null,null), ('leases','depPlan.a','مبلغ القسط','num',0,1000000000)
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, len)
  select 'leases', p || '.' || f.k, f.t, f.kind, f.len from unnest(array['free','steps']) p,
    (values ('by','أضافه','text',120), ('byId','معرّف من أضافه','id',64), ('at','وقت الإضافة','stamp',null::int), ('void','إلغاء السطر','obj',null)) f(k, t, kind, len)
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, len)
  select 'leases', p || '.id', 'معرّف السطر', 'id', 64 from unnest(array['free','steps','depPlan']) p
on conflict (col, path) do nothing;

-- ===== 2) الدفعات المستحقة (نظير charges وdueParts وheldParts وrent.js) =====
-- تقريب كما يقرّبه المتصفح (Math.round بالفاصلة العائمة)، حتى لا يختلف الإشعار عن الشاشة بفلس
create or replace function private.mny(x float8, p_dec int) returns numeric language sql immutable set search_path = '' as $$
  select round((floor(x * (10 ^ p_dec)::float8 + 0.5) / (10 ^ p_dec)::float8)::numeric, p_dec) $$;

-- p_end: آخر يوم يبقى فيه المستأجر. أبعد من نهاية العقد = باقٍ، فشهر البقاء كامل ولا كسر
create or replace function private.push_charges(l jsonb, p_upto date, p_moved date, p_dec int, p_end date default null) returns table(day date, amount numeric)
language plpgsql immutable set search_path = '' as $$
declare s date := private.push_day(l->>'start'); e date := private.push_day(l->>'end'); mg date := private.push_day(l->>'mgFrom');
  n int := case l->>'per' when 'q' then 3 when 'h' then 6 when 'y' then 12 else 1 end; a date; st int := 0; held boolean; cut date;
  k int := 0; j int; i int; d date; lim date; fr int[] := '{}'; f jsonb; ss date; se date; ln int; used int; isfree boolean;
  full_ int; ffull int; pnum int; den int; fnum int; rn bigint; tn bigint; rd bigint; rent numeric; dsc numeric; ad numeric; full_rent numeric; base numeric; amt numeric; x jsonb; xa numeric; k0 int; sd date;
begin
  if s is null then return; end if;
  a := s;
  if private.push_num(l->>'cal') > 0 and extract(day from s) <> 1 then a := (date_trunc('month', s) + interval '1 month')::date; st := 1; end if;
  held := p_end is not null and e is not null and p_end > e;
  cut := case when private.push_num(l->>'pro') > 0 and e is not null and not held then e end;
  -- شهور العقد المجانية: الجزء الأول رقمه -1
  for f in select q from jsonb_array_elements(case when jsonb_typeof(l->'free') = 'array' then l->'free' else '[]' end) q where coalesce(q->'void', 'null') in ('null', 'false') loop
    sd := private.push_day(f->>'from'); if sd is null then continue; end if;
    if sd < a then i := -1; else i := 0; while i < 1200 and (a + make_interval(months => i + 1))::date <= sd loop i := i + 1; end loop; end if;
    for j in 0 .. least(120, greatest(1, floor(private.push_num(f->>'n'))::int)) - 1 loop fr := fr || (i + j); end loop;
  end loop;
  lim := least(coalesce(e, p_upto), p_upto);
  while k < 600 loop
    d := case when k < st then s else (a + make_interval(months => (k - st) * n))::date end;
    exit when d > lim or (p_moved is not null and d >= p_moved);
    if mg is null or d >= mg then
      full_ := 0; ffull := 0; pnum := 0; den := 1; fnum := 0;
      for j in 0 .. case when k < st then 0 else n - 1 end loop
        if k < st then i := -1; ss := s; se := a - 1; ln := se - date_trunc('month', s)::date + 1;
        else i := (k - st) * n + j; ss := (a + make_interval(months => i))::date; se := (a + make_interval(months => i + 1))::date - 1; ln := se - ss + 1; end if;
        used := greatest(0, case when cut is not null and cut < se then cut else se end - ss + 1);
        isfree := i = any(fr);
        if used = ln then full_ := full_ + 1; if not isfree then ffull := ffull + 1; end if;
        elsif used > 0 then pnum := used; den := ln; if not isfree then fnum := used; end if;
        end if;
      end loop;
      tn := full_::bigint * den + pnum; rn := ffull::bigint * den + fnum; rd := den::bigint * n;
      -- الإيجار المتدرج: آخر سطر بدأ
      full_rent := private.push_num(l->>'rent');
      select private.push_num(q->>'rent') into xa from jsonb_array_elements(case when jsonb_typeof(l->'steps') = 'array' then l->'steps' else '[]' end) with ordinality t(q, o)
        where coalesce(q->'void', 'null') in ('null', 'false') and private.push_day(q->>'from') <= d order by private.push_day(q->>'from') desc, o desc limit 1;
      if found then full_rent := xa; end if;
      -- أسطر الخصم والإضافي
      dsc := 0; ad := 0;
      for x in select q from jsonb_array_elements(case when jsonb_typeof(l->'adj') = 'array' then l->'adj' else '[]' end) q where coalesce(q->'void', 'null') in ('null', 'false') loop
        sd := private.push_day(x->>'from');
        continue when sd is null or d < sd or (private.push_day(x->>'to') is not null and d >= private.push_day(x->>'to'));
        if private.push_num(x->>'n') > 0 then
          k0 := 0; while k0 < 1200 and (case when k0 < st then s else (a + make_interval(months => (k0 - st) * n))::date end) < sd loop k0 := k0 + 1; end loop;
          continue when k - k0 >= private.push_num(x->>'n');
        end if;
        if private.push_num(x->>'sign') < 0 then dsc := dsc + private.push_num(x->>'a'); else ad := ad + private.push_num(x->>'a'); end if;
      end loop;
      rent := case when rn = rd then full_rent when rn = 0 then 0 else private.mny(full_rent::float8 * rn / rd, p_dec) end;
      dsc := least(dsc, full_rent);
      dsc := least(case when rn = rd then dsc when rn = 0 then 0 else private.mny(dsc::float8 * rn / rd, p_dec) end, rent);
      ad := case when tn = rd then ad when tn = 0 then 0 else private.mny(ad::float8 * tn / rd, p_dec) end;
      base := rent - dsc;
      amt := base + ad + case when private.push_num(l->'tax'->>'r') > 0 and d >= coalesce(private.push_day(l->'tax'->>'from'), s)
        then round(base * private.push_num(l->'tax'->>'r') / 100 + 0.000000001, p_dec) else 0 end;
      day := d; amount := amt; return next;
    end if;
    k := k + 1;
  end loop;
  if not held then return; end if;
  -- بعد نهاية العقد والمستأجر باقٍ: شهر كامل، ونصيبه من دفعة العقد
  for j in greatest(0, k - st) * n .. 1199 loop
    d := (a + make_interval(months => j))::date;
    exit when d > p_upto or d > p_end or (p_moved is not null and d >= p_moved);
    continue when d <= e or (mg is not null and d < mg);
    i := 0; while i < 1199 and (case when i + 1 < st then s else (a + make_interval(months => (i + 1 - st) * n))::date end) <= d loop i := i + 1; end loop;
    full_rent := private.push_num(l->>'rent');
    select private.push_num(q->>'rent') into xa from jsonb_array_elements(case when jsonb_typeof(l->'steps') = 'array' then l->'steps' else '[]' end) with ordinality t(q, o)
      where coalesce(q->'void', 'null') in ('null', 'false') and private.push_day(q->>'from') <= d order by private.push_day(q->>'from') desc, o desc limit 1;
    if found then full_rent := xa; end if;
    if n > 1 then full_rent := private.mny(full_rent::float8 / n, p_dec); end if;
    dsc := 0; ad := 0;
    for x in select q from jsonb_array_elements(case when jsonb_typeof(l->'adj') = 'array' then l->'adj' else '[]' end) q where coalesce(q->'void', 'null') in ('null', 'false') loop
      sd := private.push_day(x->>'from');
      continue when sd is null or d < sd or (private.push_day(x->>'to') is not null and d >= private.push_day(x->>'to'));
      if private.push_num(x->>'n') > 0 then
        k0 := 0; while k0 < 1200 and (case when k0 < st then s else (a + make_interval(months => (k0 - st) * n))::date end) < sd loop k0 := k0 + 1; end loop;
        continue when i - k0 >= private.push_num(x->>'n');
      end if;
      xa := private.push_num(x->>'a'); if n > 1 and sd <= e then xa := private.mny(xa::float8 / n, p_dec); end if;
      if private.push_num(x->>'sign') < 0 then dsc := dsc + xa; else ad := ad + xa; end if;
    end loop;
    base := full_rent - least(dsc, full_rent);
    day := d; amount := base + ad + case when private.push_num(l->'tax'->>'r') > 0 and d >= coalesce(private.push_day(l->'tax'->>'from'), s)
      then round(base * private.push_num(l->'tax'->>'r') / 100 + 0.000000001, p_dec) else 0 end;
    return next;
  end loop;
end $$;

-- ===== 3) حماية الأشهر المجانية والإيجار المتدرج =====
create or replace function private.rent_terms(d jsonb) returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_build_object(
    'free', coalesce((select jsonb_agg(jsonb_build_array(q->>'from', private.push_num(q->>'n')) order by q->>'from', private.push_num(q->>'n'))
      from jsonb_array_elements(case when jsonb_typeof(d->'free') = 'array' then d->'free' else '[]' end) q where coalesce(q->'void', 'null') in ('null', 'false')), '[]'),
    'steps', coalesce((select jsonb_agg(jsonb_build_array(q->>'from', private.push_num(q->>'rent')) order by q->>'from', private.push_num(q->>'rent'))
      from jsonb_array_elements(case when jsonb_typeof(d->'steps') = 'array' then d->'steps' else '[]' end) q where coalesce(q->'void', 'null') in ('null', 'false')), '[]')) $$;

create or replace function private.rent_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare mgr boolean; od jsonb; nt jsonb; ot jsonb; paid numeric; lk date; dec int; pe date; today date := (now() at time zone 'Asia/Kuwait')::date; who text;
begin
  mgr := coalesce(private.my_role(new.org_id), '') = 'manager' or coalesce(private.support_level(new.org_id) in ('edit','full'), false);
  if tg_op = 'INSERT' then
    if private.demo_new(new.org_id, new.data) or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id = new.id) then return new; end if;
    od := '{}';
  else
    od := old.data;
    if new.data->'free' is not distinct from od->'free' and new.data->'steps' is not distinct from od->'steps' then return new; end if;
  end if;
  nt := private.rent_terms(new.data); ot := private.rent_terms(od);
  if not mgr and (nt <> ot or (tg_op = 'UPDATE' and (new.data->'free' is distinct from od->'free' or new.data->'steps' is distinct from od->'steps'))) then
    raise exception 'الأشهر المجانية والإيجار المتدرج للمدير فقط' using errcode = '23514', detail = 'state';
  end if;
  if nt = ot then return new; end if;
  if tg_op = 'UPDATE' then
    paid := private.push_paid(new.org_id, new.id); dec := private.push_dec(new.org_id);
    if not (coalesce(paid, 0) = 0 and left(coalesce(od->'created'->>'at', ''), 10) = to_char(now() at time zone 'UTC', 'YYYY-MM-DD')) then
      pe := private.push_day(greatest(private.lease_end(new.org_id, new.id, od), od->'evicted'->>'date'));
      select greatest(today, coalesce(max(q.day) filter (where q.before < paid - 0.0001), today)) into lk
        from (select c.day, coalesce(sum(c.amount) over (order by c.day rows between unbounded preceding and 1 preceding), 0) before
              from private.push_charges(od, (today + interval '20 years')::date, null, dec, pe) c) q;
      if exists ((select c.day, c.amount from private.push_charges(od, lk, null, dec, pe) c except select c.day, c.amount from private.push_charges(new.data, lk, null, dec, pe) c)
        union all (select c.day, c.amount from private.push_charges(new.data, lk, null, dec, pe) c except select c.day, c.amount from private.push_charges(od, lk, null, dec, pe) c)) then
        raise exception 'لا يتغير مطلوب دفعة حلّت أو سُدد منها شيء. اختر تاريخاً بعد %', to_char(lk, 'DD-MM-YYYY') using errcode = '23514', detail = 'state';
      end if;
    end if;
  end if;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  insert into public.audit_log(org_id, user_id, action, table_name, row_key, before, after)
    values (new.org_id, auth.uid(), 'rent_terms', 'records.leases', new.id, ot, nt || jsonb_build_object('by', coalesce(who, '')));
  return new;
end $$;
drop trigger if exists a3_rent_guard on public.records;
create trigger a3_rent_guard before insert or update on public.records for each row when (new.col = 'leases' and current_user = 'authenticated') execute function private.rent_guard();

-- ===== 4) غرامة التأخير: كما في 055، ولا غرامة على شهر مجاني =====
create or replace function private.fee_bad(p_org uuid, d jsonb, od jsonb) returns text
language plpgsql stable security definer set search_path = '' as $$
declare nx jsonb := case when jsonb_typeof(d -> 'extras') = 'array' then d -> 'extras' else '[]' end; ox jsonb := case when jsonb_typeof(od -> 'extras') = 'array' then od -> 'extras' else '[]' end;
  e jsonb; o jsonb; f jsonb; cfg jsonb; due date; amt numeric; today date := (now() at time zone 'Asia/Kuwait')::date; dec int;
begin
  if nx = ox or nx::text not like '%"late"%' then return null; end if;
  for e in select x from jsonb_array_elements(nx) x where x ->> 'src' = 'late' loop
    select x into o from jsonb_array_elements(ox) x where x ->> 'id' = e ->> 'id' limit 1;
    if o is not null then
      if o - 'void' is distinct from e - 'void' then return 'غرامة التأخير المسجلة لا تُعدَّل، تُلغى فقط'; end if;
      if coalesce(o -> 'void', 'null') <> 'null' and coalesce(e -> 'void', 'null') = 'null' then return 'غرامة التأخير الملغاة لا ترجع'; end if;
      continue;
    end if;
    if f is null then
      select coalesce(g.print_cfg -> 'fee', '{}') into f from public.organizations g where g.id = p_org;
      cfg := private.lease_pay(d, private.due_cfg(p_org)); dec := private.push_dec(p_org);
    end if;
    if f ->> 'on' is distinct from 'true' then return 'غرامة التأخير مغلقة. يفتحها المدير من الإعدادات'; end if;
    due := private.push_day(e ->> 'due');
    if due is null or not private.due_last(due, cfg) < today then return 'الغرامة لدفعة مضى آخر موعد لها فقط'; end if;
    if (select count(*) from jsonb_array_elements(nx) x where x ->> 'src' = 'late' and x ->> 'due' = e ->> 'due' and coalesce(x -> 'void', 'null') = 'null') > 1 then return 'على هذه الدفعة غرامة تأخير مسجلة'; end if;
    select c.amount into amt from private.push_charges(d, today, null, dec, private.push_day(greatest(private.lease_end(p_org, d ->> 'id', d), d -> 'evicted' ->> 'date'))) c where c.day = due;
    if coalesce(amt, 0) <= 0 then return 'لا توجد دفعة تستحق في هذا اليوم'; end if;
    if private.push_num(e ->> 'amount') <= 0 or private.push_num(e ->> 'amount') > (case f ->> 'k' when 'pct' then round(amt * private.push_num(f ->> 'v') / 100 + 0.000000001, dec) else private.push_num(f ->> 'v') end) then
      return 'مبلغ الغرامة لا يطابق الإعدادات'; end if;
  end loop;
  return null;
end $$;

-- ===== 5) نقل العقار: كما في 055، ومعه الحالات الخاصة =====
create or replace function public.transfer_accept(p_org uuid, p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; m jsonb; d text; np text := gen_random_uuid()::text; nm text := btrim(coalesce(p_name, ''));
  fo text; tn text; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  um jsonb := '{}'; tm jsonb := '{}'; lm jsonb := '{}'; r public.records; x jsonb; nid text; tid text; v numeric; n int; yr text; fs jsonb; f jsonb; nf int := 0; nx int; pt text; pf text; rn int := 0;
begin
  t := private.xfer_open(p_org, p_code);
  select a.data into p from public.records a where a.org_id = t.from_org and a.col = 'props' and a.id = t.prop_id;
  m := p->'moved'; d := m->>'date';
  if nm = '' then nm := p->>'name'; end if;
  -- التطبيق يحذف البيانات التجريبية من المنشأة غير التجريبية، فلا تُستلم فيها
  if p ? 'demo' and not (select g.demo from public.organizations g where g.id = p_org) then raise exception 'xfer: demo'; end if;
  if exists (select 1 from public.records a where a.org_id = p_org and a.col = 'props' and btrim(a.data->>'name') = nm
      and coalesce(a.data->'void', 'null'::jsonb) = 'null'::jsonb and not a.data ? 'moved') then raise exception 'xfer: name exists'; end if;
  select g.name into fo from public.organizations g where g.id = t.from_org;
  select g.name into tn from public.organizations g where g.id = p_org;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  who := coalesce(who, '');

  -- العقار، ومعه تاريخ إدارته: من سلّمه ومتى
  insert into public.records (org_id, col, id, data) values (p_org, 'props', np,
    (p - array['id','moved','movedLog','note','notes','created','void','got']) || jsonb_build_object('id', np, 'name', nm,
      'got', jsonb_build_object('from', fo, 'date', d, 'by', who, 'at', at),
      'hist', coalesce(p->'hist', '[]'::jsonb) || jsonb_build_array(jsonb_build_object('org', fo, 'from', p->'got'->>'date', 'to', d))));

  -- الوحدات: كلها إلا المؤرشف وما أُلغي من التقسيم بلا عقد قائم
  for r in select u.* from public.records u where u.org_id = t.from_org and u.col = 'units' and u.data->>'propId' = t.prop_id
      and coalesce(u.data->'void', 'null'::jsonb) = 'null'::jsonb
      and (coalesce(u.data->>'retired', '') in ('', 'false', '0') or exists (select 1 from private.xfer_leases(t.from_org, t.prop_id, d) l where l.data->>'unitId' = u.id)) loop
    um := um || jsonb_build_object(r.id, gen_random_uuid()::text);
  end loop;
  insert into public.records (org_id, col, id, data)
  select p_org, 'units', um->>u.id,
    (u.data - array['id','propId','parentId','link','note','notes','created','dispute','disputes']) || jsonb_build_object('id', um->>u.id, 'propId', np)
      || case when um ? coalesce(u.data->>'parentId', '') then jsonb_build_object('parentId', um->>(u.data->>'parentId')) else '{}' end
      || case when um ? coalesce(u.data->>'link', '') then jsonb_build_object('link', um->>(u.data->>'link')) else '{}' end
      || case when jsonb_typeof(u.data->'dispute') = 'object' then jsonb_build_object('dispute', private.xfer_pick(u.data->'dispute', array['stage','since','caseNo','court','hearing'])) else '{}' end
  from public.records u where u.org_id = t.from_org and u.col = 'units' and um ? u.id;

  -- المستأجرون: من عنده الرقم المدني نفسه يُربط بسجله الموجود ولا تتغير بياناته
  for r in select a.* from public.records a where a.org_id = t.from_org and a.col = 'tenants'
      and a.id in (select l.data->>'tenantId' from private.xfer_leases(t.from_org, t.prop_id, d) l) loop
    tid := null;
    r.data := private.tenant_full(r);
    if private.xfer_civil(r.data) is not null then
      select b.id into tid from public.records b where b.org_id = p_org and b.col = 'tenants' and private.xfer_civil(private.tenant_full(b)) = private.xfer_civil(r.data)
        and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb order by b.updated_at limit 1;
    end if;
    if tid is null then
      tid := gen_random_uuid()::text;
      insert into public.records (org_id, col, id, data) values (p_org, 'tenants', tid,
        private.xfer_pick(r.data, array['name','civil','phone','nat','kind','work','email','guest','demo']) || jsonb_build_object('id', tid));
    end if;
    tm := tm || jsonb_build_object(r.id, tid);
  end loop;

  -- العقود والحجوزات بأرصدتها يوم التسليم. رقم العقد يبقى كما في الورق إلا إن كان مستعملاً عند المستلمة، والحجز يأخذ رقماً جديداً
  for r in select l.* from private.xfer_leases(t.from_org, t.prop_id, d) l order by l.data->>'start', l.id loop
    nid := gen_random_uuid()::text; lm := lm || jsonb_build_object(r.id, nid); v := round((t.bal->>r.id)::numeric, 3);
    x := private.xfer_pick(r.data, array['no','oldNo','start','end','per','rent','deposit','purpose','notes','costs','demo','pro','cal'])
      || jsonb_build_object('id', nid, 'unitId', um->>(r.data->>'unitId'), 'tenantId', coalesce(tm->>(r.data->>'tenantId'), ''), 'created', jsonb_build_object('by', who, 'byId', auth.uid(), 'at', at));
    -- ضريبة الإيجار: نسبتها وتاريخ بدايتها كما في العقد (0.50.0)
    if private.xfer_num(r.data->'tax'->>'r') between 0.01 and 100 then
      x := x || jsonb_build_object('tax', jsonb_build_object('r', private.xfer_num(r.data->'tax'->>'r'), 'from', coalesce(r.data->'tax'->>'from', r.data->>'start')));
    end if;
    -- يوم الاستحقاق والمهلة كما كانا عند المسلِّمة، ولو من إعداد مكتبها. وقراءات السكن بلا أرقام مستنداتها (0.83.0)
    if jsonb_typeof(r.data->'bk') is distinct from 'object' then
      x := x || jsonb_build_object('pay', private.lease_pay(r.data, private.due_cfg(t.from_org)));
      if jsonb_typeof(r.data->'ho'->'in') = 'object' then x := x || jsonb_build_object('ho', jsonb_build_object('in', private.xfer_pick(r.data->'ho'->'in', array['date','keys','elec','water','note']))); end if;
    end if;
    -- أسطر الخصم والمبلغ الإضافي السارية (0.59.0)، بلا أسماء موظفي الجهة المسلِّمة
    if jsonb_typeof(r.data->'adj') = 'array' then
      x := x || jsonb_build_object('adj', coalesce((select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to'])) from jsonb_array_elements(r.data->'adj') e where not e ? 'void'), '[]'::jsonb));
    end if;
    -- الأشهر المجانية والإيجار المتدرج الساريان وأقساط التأمين (0.84.0)، بلا أسماء موظفي الجهة المسلِّمة
    for pt in select unnest(array['free','steps','depPlan']) loop
      if jsonb_typeof(r.data->pt) = 'array' then
        x := x || jsonb_build_object(pt, coalesce((select jsonb_agg(private.xfer_pick(e, array['id','from','n','rent','d','a'])) from jsonb_array_elements(r.data->pt) e where not e ? 'void'), '[]'::jsonb));
      end if;
    end loop;
    if jsonb_typeof(r.data->'bk') = 'object' then x := x || jsonb_build_object('bk', private.xfer_pick(r.data->'bk', array['per','inT','outT'])); end if;
    -- الحجز المستلَم يأخذ حرف الجهة المستلمة ورقمها التالي
    if jsonb_typeof(r.data->'bk') = 'object' and (r.data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]+/[0-9]{4}$' or private.no_used(p_org, 'leases', r.data->>'no', '') is not null) then
      yr := case when r.data->>'no' ~ ' [0-9]+/[0-9]{4}$' then right(r.data->>'no', 4) else to_char(now(), 'YYYY') end;
      perform pg_advisory_xact_lock(hashtextextended(p_org::text || '/bk/' || yr, 0));
      select coalesce(nullif(g.print_cfg->'no'->>'book', ''), 'ح') into pf from public.organizations g where g.id = p_org;
      if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then pf := 'ح'; end if;
      select coalesce(max(substring(b.data->>'no' from ' ([0-9]{1,8})/')::int), 0) + 1 into n from public.records b
        where b.org_id = p_org and b.col = 'leases' and b.data->>'no' ~ ('^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/' || yr || '$');
      x := x || jsonb_build_object('no', pf || ' ' || n || '/' || yr);
    -- 0.66.0: رقم العقد المستعمل عند المستلمة لا يتكرر: يأخذ العقد رقمها التالي (يعطيه زناد الترقيم) ويبقى رقم الورق في oldNo
    elsif jsonb_typeof(r.data->'bk') is distinct from 'object' and private.no_used(p_org, 'leases', r.data->>'no', '') is not null then
      select coalesce(nullif(g.print_cfg->'no'->>'lease', ''), 'ع') into pf from public.organizations g where g.id = p_org;
      if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then pf := 'ع'; end if;
      x := x || jsonb_build_object('no', pf || ' ?/' || to_char(now(), 'YYYY'), 'oldNo', left(concat_ws('، ', nullif(r.data->>'oldNo', ''), r.data->>'no'), 120));
      rn := rn + 1;
    end if;
    if r.data->>'start' < d then x := x || jsonb_build_object('mgFrom', d); end if;
    if v > 0 and m->>'arr' = 'new' then x := x || jsonb_build_object('prevDue', v); end if;
    if v < 0 then x := x || jsonb_build_object('prevPaid', -v); end if;
    if coalesce(r.data->>'depAt', 'us') <> 'us' then x := x || jsonb_build_object('depAt', r.data->>'depAt');
    elsif m->>'dep' is distinct from 'new' and private.xfer_num(r.data->>'deposit') > 0 then x := x || '{"depAt":"prev"}'; end if;
    -- مستحقات إضافية مؤرخة بعد يوم التسليم (ما قبله داخل الرصيد)
    select jsonb_agg(private.xfer_pick(e, array['id','date','amount','desc','src'])) into fs from jsonb_array_elements(case when jsonb_typeof(r.data->'extras') = 'array' then r.data->'extras' else '[]' end) e
      where e->>'date' > d and coalesce(e->'void', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb);
    if fs is not null then x := x || jsonb_build_object('extras', fs); end if;
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'leases', nid, np, x);
  end loop;

  insert into public.records (org_id, col, id, data)
  select p_org, 'maint', a.id, private.xfer_pick(a.data, array['title','cat','status','block','date','demo']) || jsonb_build_object('id', a.id, 'propId', np, 'unitId', coalesce(um->>(a.data->>'unitId'), ''))
  from (select gen_random_uuid()::text as id, b.data from public.records b
    where b.org_id = t.from_org and b.col = 'maint' and b.data->>'propId' = t.prop_id
      and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(b.data->>'status', '') <> 'done') a;

  -- النسخ الموقّعة: السجل الآن، وملفاته ينسخها التطبيق إلى مجلد المستلمة بعد القبول
  for r in select * from private.xfer_docs(t.from_org, t.prop_id, d) loop
    nid := 'l-' || (lm->>(r.data->>'ref')); fs := '[]'; nx := 0;
    for f in select e from jsonb_array_elements(coalesce(r.data->'files', '[]')) e where coalesce(e->'off', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb) loop
      -- 0.62.0: لا يُنسخ إلا ملف موجود فعلاً في مجلد المسلِّمة بالمخزن وصيغته صورة أو PDF. والمحتوى المكتوب داخل السجل لا ينتقل أبداً
      f := private.xfer_file(t.from_org, f);
      if f is null then nx := nx + 1; continue; end if;
      pt := p_org::text || '/' || np || '/' || nid || '/' || gen_random_uuid()::text || case f->>'type' when 'application/pdf' then '.pdf' when 'image/png' then '.png' when 'image/webp' then '.webp' else '.jpg' end;
      insert into private.transfer_files (org_id, prop_id, path_from, path_to) values (p_org, np, f->>'path', pt);
      nf := nf + 1; fs := fs || jsonb_build_array(f || jsonb_build_object('path', pt));
    end loop;
    select l.data into x from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = lm->>(r.data->>'ref');
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'docs', nid, np,
      private.xfer_pick(r.data, array['src','type','code','title','signed','printed','demo']) || jsonb_build_object('id', nid, 'ver', 1, 'ref', x->>'id', 'files', fs,
        'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId', 'created', jsonb_build_object('by', who, 'at', at),
        'snap', coalesce(r.data->'snap', '{}'::jsonb) || jsonb_build_object('no', coalesce(x->>'no', ''), 'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId'),
        'log', jsonb_build_array(jsonb_build_object('t', 'انتقل مع العقار', 'n', 'من ' || fo || case when nx > 0 then ' · ملفات لم تنتقل: ' || nx || ' (ليست صورة أو PDF في مخزن الملفات)' else '' end, 'by', who, 'at', at))));
  end loop;
  if not p ? 'demo' then
    update public.records set data = data - 'demo' where org_id = p_org and data ? 'demo' and (prop_id = np or (col = 'tenants' and id in (select e.value from jsonb_each_text(tm) e)));
  end if;
  if nf > 0 then update public.records set data = jsonb_set(data, '{got,files}', to_jsonb(nf)) where org_id = p_org and col = 'props' and id = np; end if;

  -- المسلِّمة: علامة الاستلام على العقار، وبعدها لا يُتراجع عن التسليم
  update public.records set data = jsonb_set(data, '{moved,acc}', jsonb_build_object('org', tn, 'at', at)) where org_id = t.from_org and col = 'props' and id = t.prop_id;
  update private.prop_transfers set status = 'accepted', to_org = p_org, to_prop = np, done_at = now(), done_by = auth.uid() where id = t.id;
  insert into public.audit_log (org_id, user_id, action, table_name, row_key)
  values (p_org, auth.uid(), 'transfer_in', 'records.props', np), (t.from_org, null, 'transfer_out', 'records.props', t.prop_id);
  return jsonb_build_object('prop', np, 'files', nf, 'renum', rn);
end $$;

revoke execute on function private.push_charges(jsonb, date, date, int, date), private.rent_terms(jsonb), private.rent_guard(), private.mny(float8, int), private.fee_bad(uuid, jsonb, jsonb) from public, anon, authenticated;

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 056 بنجاح' as "النتيجة", (select count(*) from private.rec_fields where col = 'leases' and (path in ('pro','cal','free','steps','depPlan') or path like 'free.%' or path like 'steps.%' or path like 'depPlan.%')) = 22 as "الخانات",
  to_regprocedure('private.rent_guard()') is not null as "الحماية",
  (select sum(amount) from private.push_charges('{"start":"2027-01-15","end":"2027-02-28","per":"m","rent":300,"cal":1}', date '2027-02-28', null, 3)) = 464.516 as "كسر الشهر";


-- ############################################################################
-- من الملف: 057_final_settlement.sql
-- ############################################################################

-- 057 (0.87.0، 29-12-2026): المخالصة النهائية وتسوية التأمين (النقطة 22)
-- 1) خانات المخالصة: المسودة ho.fin، والمعتمدة fin، وسجل الملغاة finLog، وصنف «رد مدفوع مقدماً».
-- 2) دالتان: settle_lease تعتمد (سندات مرقمة + إقرار + قفل) دفعة واحدة، وsettle_cancel تلغي بسبب. للمدير وحده، وكلاهما في سجل التدقيق.
-- 3) المعتمدة لا تتعدل ولا لمدير: العقد وسنداتها وإقرارها مقفلة، والتصحيح بالإلغاء ثم إعادة الإصدار.
-- شغّله في SQL Editor بعد 056 وقبل رفع الموقع 0.87.0. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

-- ===== 1) الخانات =====
insert into private.rec_fields(col, path, title, kind) values
  ('leases','fin','المخالصة النهائية','obj'), ('leases','finLog','المخالصات الملغاة','arr'), ('leases','ho.fin','مسودة المخالصة','obj')
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, lo, hi, len)
  select 'leases', p || '.' || f.k, f.t, f.kind, f.lo, f.hi, f.len
  from unnest(array['fin','finLog','ho.fin']) p, (values
    ('id','معرّف المخالصة','id',null::numeric,null::numeric,64), ('date','تاريخ المخالصة','date',null,null,null), ('exit','تاريخ الإخلاء','date',null,null,null),
    ('util','فاتورة الخدمات','num',0,1000000000,null), ('utilRef','مرجع الفاتورة','text',null,null,200), ('utilNote','بيان الخدمات','text',null,null,500),
    ('damages','التلفيات','arr',null,null,null), ('method','طريقة الرد','text',null,null,40), ('note','ملاحظات المخالصة','text',null,null,2000),
    ('held','التأمين المحتفظ به','num',0,1000000000,null), ('applied','المخصوم من التأمين','num',0,1000000000,null), ('offset','رصيد مقدّم قوبل بالمطلوب','num',0,1000000000,null),
    ('refund','المعاد للمستأجر','num',0,1000000000,null), ('remain','المتبقي على المستأجر','num',0,1000000000,null), ('due','المطلوب','num',-1000000000,1000000000,null),
    ('doc','إقرار المخالصة','id',null,null,64), ('txns','سندات المخالصة','arr',null,null,null), ('prevRel','إبراء سابق','obj',null,null,null),
    ('by','اعتمدها','text',null,null,120), ('byId','معرّف المعتمد','id',null,null,64), ('at','وقت الاعتماد','stamp',null,null,null), ('void','الإلغاء','obj',null,null,null)
  ) f(k, t, kind, lo, hi, len)
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, len) values
  ('txns','fin','المخالصة','id',64), ('docs','fin','المخالصة','id',64)
on conflict (col, path) do nothing;
update private.rec_fields set vals = vals || array['رد مدفوع مقدماً'] where col = 'txns' and path = 'cat' and not 'رد مدفوع مقدماً' = any(vals);
update private.rec_fields set vals = vals || array['fin'] where col = 'leases' and path = 'extras.src' and not 'fin' = any(vals);

-- ===== 2) «رد مدفوع مقدماً» يُطرح من المدفوع في حساب القاعدة أيضاً (الإشعار والمتأخر)، كما في assets/ledger.js =====
do $$
declare f regprocedure; d text; o constant text := 't.data->>''cat'' = ''رد عربون''';
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'private' and p.proname in ('push_paid','push_late') loop
    d := pg_get_functiondef(f);
    if position('رد مدفوع مقدماً' in d) > 0 then continue; end if;
    if position(o in d) = 0 then raise exception '057: لم يُعثر على سطر المدفوع في %. لم يتغير شيء', f; end if;
    execute replace(d, o, 't.data->>''cat'' in (''رد عربون'',''رد مدفوع مقدماً'')');
  end loop;
end $$;

-- ===== 3) القفل: ما يصل من المتصفح أو API =====
create or replace function private.fin_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare od jsonb; nw jsonb := new.data; ks text[]; ph text[];
  lock_msg constant text := 'المخالصة معتمدة ولا تتعدل. للتصحيح: يلغيها المدير بسبب مكتوب ثم تُعتمد من جديد';
begin
  if jsonb_typeof(nw) is distinct from 'object' then return new; end if;
  if tg_op = 'UPDATE' then od := old.data;
  -- الحفظ فوق سجل موجود (upsert) يُفحص في UPDATE
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  if new.col = 'leases' then
    if (nw -> 'fin') is distinct from (od -> 'fin') or (nw -> 'finLog') is distinct from (od -> 'finLog') then
      raise exception '%', case when od ? 'fin' then lock_msg else 'المخالصة تُعتمد وتُلغى من شاشتها فقط' end using errcode = '23514', detail = 'state';
    end if;
    if od ? 'fin' and ((nw - array['ho','created']) is distinct from (od - array['ho','created']) or (nw -> 'ho' -> 'rel') is distinct from (od -> 'ho' -> 'rel') or (nw -> 'ho' -> 'fin') is distinct from (od -> 'ho' -> 'fin')) then
      raise exception '%', lock_msg using errcode = '23514', detail = 'state';
    end if;
    return new;
  end if;
  if od is not null then
    select coalesce(array_agg(k), '{}') into ks from (select jsonb_object_keys(nw) union select jsonb_object_keys(od)) x(k)
      where k <> 'created' and coalesce(nullif(nw -> k, '""'), 'null') is distinct from coalesce(nullif(od -> k, '""'), 'null');
  end if;
  if new.col = 'txns' then
    if od is null then
      if nw ? 'fin' then raise exception 'سندات المخالصة تصدر من اعتمادها فقط' using errcode = '23514', detail = 'state'; end if;
      if nw ->> 'cat' in ('تأمين','رد تأمين','رد عربون','رد مدفوع مقدماً') and exists (select 1 from public.records l where l.org_id = new.org_id and l.col = 'leases' and l.id = nw ->> 'leaseId' and l.data ? 'fin') then
        raise exception 'العقد منتهٍ بمخالصة: يُقبل عليه تحصيل المتبقي فقط' using errcode = '23514', detail = 'state';
      end if;
    elsif od ? 'fin' or nw ? 'fin' then
      -- صورة الإيصال ورقمه اليدوي والطباعة. ونص «وذلك عن» والضريبة يُثبَّتان مرة واحدة عند أول طباعة
      if exists (select 1 from unnest(ks) k where k <> all (array['photo','photoPath','photoAt','manualNo','printed']) and not (k = 'vat' and coalesce(od -> k, 'null') = 'null')) then
        raise exception '%', lock_msg using errcode = '23514', detail = 'state';
      end if;
    end if;
  elsif new.col = 'docs' then
    if od is null then
      if nw ? 'fin' then raise exception 'إقرار المخالصة يصدر من اعتمادها فقط' using errcode = '23514', detail = 'state'; end if;
    elsif od ? 'fin' or nw ? 'fin' then
      if exists (select 1 from unnest(ks) k where k <> all (array['files','signed','printed','log','cust','snap','exp'])) then raise exception '%', lock_msg using errcode = '23514', detail = 'state'; end if;
      -- صور التلفيات جزء من المخالصة، فلا تُستبعد ولا تُستبدل
      if exists (select 1 from jsonb_array_elements(case when jsonb_typeof(od -> 'files') = 'array' then od -> 'files' else '[]' end) f
          where f ->> 'id' in (select x ->> 'file' from public.records l, jsonb_array_elements(case when jsonb_typeof(l.data -> 'fin' -> 'damages') = 'array' then l.data -> 'fin' -> 'damages' else '[]' end) x
            where l.org_id = new.org_id and l.col = 'leases' and l.id = od ->> 'leaseId')
          and not exists (select 1 from jsonb_array_elements(case when jsonb_typeof(nw -> 'files') = 'array' then nw -> 'files' else '[]' end) g where g = f)) then
        raise exception '%', lock_msg using errcode = '23514', detail = 'state';
      end if;
    end if;
  end if;
  return new;
end $$;
revoke execute on function private.fin_guard() from public, anon, authenticated;
drop trigger if exists a2_rec_fin on public.records;
create trigger a2_rec_fin before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col in ('leases','txns','docs')) execute function private.fin_guard();

-- ===== 4) الاعتماد =====
create or replace function private.fin_mgr(p_org uuid) returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not (private.org_writable(p_org) and (coalesce(private.my_role(p_org), '') = 'manager' or coalesce(private.support_level(p_org) in ('edit','full'), false))) then
    raise exception 'المخالصة النهائية يعتمدها ويلغيها المدير فقط' using errcode = '42501';
  end if;
end $$;
revoke execute on function private.fin_mgr(uuid) from public, anon, authenticated;

-- تأمين العقد المحتفظ به، كما في depOf: المحصّل بسند − المردود + المستلم مع عقد الإدارة السابقة بلا سند
create or replace function private.fin_held(p_org uuid, p_lease text, d jsonb) returns numeric language sql stable set search_path = '' as $$
  select coalesce(sum(case when t.data->>'kind' = 'in' and t.data->>'cat' = 'تأمين' then private.push_num(t.data->>'amount') when t.data->>'kind' = 'out' and t.data->>'cat' = 'رد تأمين' then -private.push_num(t.data->>'amount') else 0 end), 0)
    + case when private.push_day(d->>'mgFrom') is not null and coalesce(d->>'depAt', 'us') = 'us' and private.push_num(d->>'deposit') > 0
        and not coalesce(bool_or(t.data->>'kind' = 'in' and t.data->>'cat' = 'تأمين'), false)
        and not exists (select 1 from public.records o where o.org_id = p_org and o.col = 'leases' and o.id = d->>'from' and o.data->'moved'->>'to' = p_lease and coalesce(o.data->'moved'->>'sw', '') not in ('', 'false'))
      then private.push_num(d->>'deposit') else 0 end
  from public.records t where t.org_id = p_org and t.col = 'txns' and t.data->>'leaseId' = p_lease and coalesce(t.data->>'void', '') in ('', 'false') $$;
revoke execute on function private.fin_held(uuid, text, jsonb) from public, anon, authenticated;

create or replace function public.settle_lease(p_org uuid, p_lease text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.records; d jsonb; today date := (now() at time zone 'Asia/Kuwait')::date; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  chain text[]; x jsonb; v jsonb; l jsonb; fid text := p->>'id'; util numeric := round(private.push_num(p->>'util'), 3); dmg numeric; dams jsonb;
  bal numeric; held numeric; after numeric; total numeric := 0; refund numeric; remain numeric; applied numeric := 0; off numeric := 0; theld numeric := 0; due numeric := 0;
  st jsonb; ex jsonb := '[]'; ho jsonb; fin jsonb; doc jsonb; paras text; ids text[] := '{}'; nos jsonb := '{}'; n text; pf text; u jsonb; old_rel jsonb; f jsonb; tx jsonb;
begin
  perform private.fin_mgr(p_org);
  if coalesce(fid, '') !~ '^[A-Za-z0-9-]{4,64}$' then raise exception 'بيانات المخالصة ناقصة' using errcode = '22023'; end if;
  select * into r from public.records where org_id = p_org and col = 'leases' and id = p_lease for update;
  if r.id is null or coalesce(r.data->>'void', '') not in ('', 'false') or r.data ? 'bk' then raise exception 'العقد غير موجود أو لا تُعمل له مخالصة' using errcode = '22023'; end if;
  d := r.data;
  -- الإرسال المعاد بعد ضياع رد الخادم
  if d->'fin'->>'id' = fid then return jsonb_build_object('ok', true); end if;
  if d ? 'fin' then raise exception 'على هذا العقد مخالصة معتمدة' using errcode = '23505'; end if;
  if private.push_day(d->'evicted'->>'date') is null or private.push_day(d->'evicted'->>'date') > today then raise exception 'سجّل الإخلاء (بتاريخ لا يتجاوز اليوم) قبل المخالصة' using errcode = '22023'; end if;
  if coalesce(d->'moved'->>'sw', '') not in ('', 'false') then raise exception 'حلّ محل هذا العقد عقد آخر، والمخالصة على العقد الأخير' using errcode = '22023'; end if;

  -- سلسلة عقود المستأجر نفسه في الوحدة نفسها (التجديدات)
  with recursive c(id, data, n) as (
    select r.id, d, 0
    union all
    select q.id, q.data, c.n + 1 from c join public.records q on q.org_id = p_org and q.col = 'leases' and q.id = c.data->>'from'
      where c.n < 50 and q.data->>'tenantId' = d->>'tenantId' and q.data->>'unitId' = d->>'unitId' and coalesce(q.data->>'void', '') in ('', 'false'))
  select array_agg(c.id) into chain from c;
  if (select count(*) from jsonb_array_elements(p->'leases') e) <> cardinality(chain) or exists (select 1 from unnest(chain) c where not exists (select 1 from jsonb_array_elements(p->'leases') e where e->>'id' = c)) then
    raise exception 'تغيّرت عقود المستأجر. حدّث الصفحة ثم اعتمد' using errcode = '40001';
  end if;

  dams := case when jsonb_typeof(p->'damages') = 'array' then p->'damages' else '[]' end;
  if exists (select 1 from jsonb_array_elements(dams) e where not (private.push_num(e->>'amount') > 0 and btrim(coalesce(e->>'desc', '')) <> '' and coalesce(e->>'file', '') <> '')) then
    raise exception 'كل تلفية تحتاج وصفاً ومبلغاً وصورة' using errcode = '22023';
  end if;
  if util < 0 or (util > 0 and btrim(coalesce(p->>'utilRef', '')) = '') then raise exception 'اكتب مرجع فاتورة الخدمات' using errcode = '22023'; end if;
  select coalesce(round(sum(private.push_num(e->>'amount')), 3), 0) into dmg from jsonb_array_elements(dams) e;
  refund := round(private.push_num(p->>'refund'), 3); remain := round(private.push_num(p->>'remain'), 3);
  if refund < 0 or remain < 0 or (refund > 0 and remain > 0) then raise exception 'نتيجة المخالصة غير صحيحة' using errcode = '22023'; end if;
  if exists (select 1 from jsonb_array_elements(p->'vouchers') e where not (
      private.push_num(e->>'amount') > 0 and e->>'leaseId' = any(chain) and coalesce(e->>'id', '') ~ '^[A-Za-z0-9-]{4,64}$'
      and ((e->>'kind' = 'out' and e->>'cat' in ('رد تأمين','رد مدفوع مقدماً') and coalesce(e->>'by', '') in ('', 'مقاصة من التأمين', 'مقاصة رصيد'))
        or (e->>'kind' = 'in' and e->>'cat' in ('إيجار','مستحقات إضافية') and e->>'by' in ('مقاصة من التأمين', 'مقاصة رصيد'))))) then
    raise exception 'سند غير صحيح في المخالصة' using errcode = '22023';
  end if;

  -- كل عقد: المدفوع لم يتغير منذ العرض، والتأمين كله مسوّى، وما بقي من رصيده هو المتبقي
  for x in select e from jsonb_array_elements(p->'leases') e loop
    select q.data into l from public.records q where q.org_id = p_org and q.col = 'leases' and q.id = x->>'id';
    if abs(coalesce(private.push_paid(p_org, x->>'id'), 0) - private.push_num(x->>'paid')) > 0.0005 then raise exception 'تغيّرت السندات منذ عرض المخالصة. حدّث الصفحة ثم اعتمد' using errcode = '40001'; end if;
    held := greatest(0, round(private.fin_held(p_org, x->>'id', l), 3));
    if abs(held - private.push_num(x->>'held')) > 0.0005 then raise exception 'تغيّر التأمين المحتفظ به منذ عرض المخالصة. حدّث الصفحة ثم اعتمد' using errcode = '40001'; end if;
    if abs(held - coalesce((select sum(private.push_num(e->>'amount')) from jsonb_array_elements(p->'vouchers') e where e->>'leaseId' = x->>'id' and e->>'cat' = 'رد تأمين'), 0)) > 0.0005 then
      raise exception 'سندات التأمين لا تساوي التأمين المحتفظ به' using errcode = '22023';
    end if;
    bal := round(private.push_num(x->>'bal'), 3) + case when x->>'id' = p_lease then util + dmg else 0 end;
    after := bal - coalesce((select sum(case when e->>'kind' = 'in' then 1 else -1 end * private.push_num(e->>'amount')) from jsonb_array_elements(p->'vouchers') e
      where e->>'leaseId' = x->>'id' and e->>'cat' <> 'رد تأمين'), 0);
    if after < -0.0005 then raise exception 'السندات أكبر من المطلوب على أحد العقود' using errcode = '22023'; end if;
    total := total + after; theld := theld + held; due := due + bal;
  end loop;
  if abs(total - remain) > 0.0005 then raise exception 'المتبقي لا يطابق السندات' using errcode = '22023'; end if;
  if abs(coalesce((select sum(case when e->>'kind' = 'in' then 1 else -1 end * private.push_num(e->>'amount')) from jsonb_array_elements(p->'vouchers') e where coalesce(e->>'by', '') <> ''), 0)) > 0.0005 then
    raise exception 'المقاصة غير متوازنة' using errcode = '22023';
  end if;
  if abs(refund - coalesce((select sum(private.push_num(e->>'amount')) from jsonb_array_elements(p->'vouchers') e where coalesce(e->>'by', '') = ''), 0)) > 0.0005 then
    raise exception 'المبلغ المعاد لا يطابق السندات' using errcode = '22023';
  end if;
  select coalesce(sum(private.push_num(e->>'amount')), 0) into applied from jsonb_array_elements(p->'vouchers') e where e->>'kind' = 'out' and e->>'cat' = 'رد تأمين' and e->>'by' = 'مقاصة من التأمين';
  select coalesce(sum(private.push_num(e->>'amount')), 0) into off from jsonb_array_elements(p->'vouchers') e where e->>'kind' = 'in' and e->>'by' = 'مقاصة رصيد';

  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  st := jsonb_build_object('by', coalesce(who, ''), 'byId', auth.uid(), 'at', at);
  select q.data into u from public.records q where q.org_id = p_org and q.col = 'units' and q.id = d->>'unitId';

  -- ملفات الإقرار (صور التلفيات): من مخزن هذه المنشأة وصوراً أو PDF
  doc := p->'doc';
  if coalesce(doc->>'id', '') !~ '^[A-Za-z0-9-]{4,64}$' or jsonb_typeof(doc->'paras') <> 'array' then raise exception 'إقرار المخالصة ناقص' using errcode = '22023'; end if;
  for f in select e from jsonb_array_elements(coalesce(doc->'files', '[]')) e loop
    if not private.doc_path(p_org, f->>'path') or coalesce(f->'data', 'null') <> 'null' or not private.doc_mime(f->>'type') then raise exception 'صورة التلفية غير مقبولة' using errcode = '22023'; end if;
  end loop;
  if exists (select 1 from jsonb_array_elements(dams) e where not exists (select 1 from jsonb_array_elements(coalesce(doc->'files', '[]')) g where g->>'id' = e->>'file')) then
    raise exception 'كل تلفية تحتاج وصفاً ومبلغاً وصورة' using errcode = '22023';
  end if;

  -- السندات: رقمها من الخادم (046)
  for v in select e from jsonb_array_elements(p->'vouchers') e loop
    select q.data into l from public.records q where q.org_id = p_org and q.col = 'leases' and q.id = v->>'leaseId';
    pf := coalesce(nullif(p->'prefix'->>(v->>'kind'), ''), case v->>'kind' when 'in' then 'ق' else 'ص' end);
    tx := jsonb_build_object('id', v->>'id', 'kind', v->>'kind', 'cat', v->>'cat', 'amount', round(private.push_num(v->>'amount'), 3), 'date', to_char(today, 'YYYY-MM-DD'),
        'method', coalesce(nullif(v->>'by', ''), nullif(p->>'method', ''), 'نقدي'), 'unitId', d->>'unitId', 'propId', coalesce(r.prop_id, u->>'propId', ''),
        'leaseId', v->>'leaseId', 'tenantId', d->>'tenantId', 'fin', fid, 'for', 'مخالصة نهائية للعقد ' || coalesce(l->>'no', '') || ': ' || (v->>'cat'),
        'note', 'مخالصة نهائية', 'no', pf || ' ?/' || to_char(today, 'YYYY')) || st
      || case when v->>'kind' = 'out' then jsonb_build_object('payee', coalesce((select q.data->>'name' from public.records q where q.org_id = p_org and q.col = 'tenants' and q.id = d->>'tenantId'), '')) else '{}' end
      || case when d ? 'demo' then jsonb_build_object('demo', d->'demo') else '{}' end;
    insert into public.records(org_id, col, id, prop_id, data) values (p_org, 'txns', v->>'id', r.prop_id, tx) returning data->>'no' into n;
    ids := ids || (v->>'id'); nos := nos || jsonb_build_object(v->>'id', n);
  end loop;

  -- ما يُضاف على العقد: فاتورة الخدمات والتلفيات
  if util > 0 then ex := ex || jsonb_build_array(jsonb_build_object('id', fid || '-u', 'date', to_char(today, 'YYYY-MM-DD'), 'amount', util, 'src', 'fin', 'ref', fid, 'unitId', d->>'unitId',
    'desc', left('فاتورة خدمات' || coalesce(' - ' || nullif(p->>'utilNote', ''), '') || ' (مرجع ' || (p->>'utilRef') || ')', 500)) || st); end if;
  select ex || coalesce(jsonb_agg(jsonb_build_object('id', fid || '-' || i, 'date', to_char(today, 'YYYY-MM-DD'), 'amount', round(private.push_num(e->>'amount'), 3), 'src', 'fin', 'ref', fid, 'unitId', d->>'unitId',
    'desc', left('تلفية: ' || (e->>'desc'), 500)) || st order by i), '[]') into ex from jsonb_array_elements(dams) with ordinality q(e, i);

  -- الإقرار: أرقام السندات مكان ⟦معرّفها⟧
  paras := (doc->'paras')::text;
  for n in select unnest(ids) loop paras := replace(paras, '⟦' || n || '⟧', nos->>n); end loop;
  doc := (doc - array['signed','void','arch','next','prev']) || jsonb_build_object('paras', paras::jsonb, 'type', 'evict', 'form', 'release', 'src', '', 'leaseId', p_lease, 'fin', fid,
    'tenantId', d->>'tenantId', 'unitId', d->>'unitId', 'propId', coalesce(r.prop_id, u->>'propId', ''), 'created', st, 'log', jsonb_build_array(jsonb_build_object('t', 'إنشاء', 'by', st->>'by', 'at', at, 'n', 'اعتماد المخالصة النهائية')))
    || case when d ? 'demo' then jsonb_build_object('demo', d->'demo') else '{}' end;
  insert into public.records(org_id, col, id, prop_id, data) values (p_org, 'docs', doc->>'id', r.prop_id, doc);

  ho := case when jsonb_typeof(d->'ho') = 'object' then d->'ho' else '{}' end;
  old_rel := ho->'rel';
  -- إبراء الحزمة السابق (إن وُجد) يصير مستبدَلاً بالإقرار الجديد
  if old_rel->>'doc' is not null then update public.records set data = data || jsonb_build_object('next', doc->>'id') where org_id = p_org and col = 'docs' and id = old_rel->>'doc' and not data ? 'next'; end if;
  ho := (ho - 'fin') || jsonb_build_object('rel', jsonb_build_object('date', to_char(today, 'YYYY-MM-DD'), 'bal', case when remain > 0 then remain else 0 end, 'doc', doc->>'id') || st);
  fin := jsonb_strip_nulls(jsonb_build_object('id', fid, 'date', to_char(today, 'YYYY-MM-DD'), 'exit', d->'evicted'->>'date', 'util', util, 'utilRef', nullif(p->>'utilRef', ''), 'utilNote', nullif(p->>'utilNote', ''),
    'damages', dams, 'method', nullif(p->>'method', ''), 'note', nullif(p->>'note', ''), 'held', theld, 'applied', applied, 'offset', off, 'refund', refund, 'remain', remain, 'due', due,
    'doc', doc->>'id', 'txns', to_jsonb(ids), 'prevRel', old_rel) || st);
  update public.records set data = d || jsonb_build_object('ho', ho, 'fin', fin, 'extras', case when jsonb_typeof(d->'extras') = 'array' then d->'extras' else '[]' end || ex)
    where org_id = p_org and col = 'leases' and id = p_lease;

  insert into public.audit_log(org_id, user_id, action, table_name, row_key, before, after)
    values (p_org, auth.uid(), 'settle', 'records.leases', p_lease, null, jsonb_build_object('fin', fin, 'nos', nos, 'by', who));
  return jsonb_build_object('ok', true, 'nos', nos);
end $$;
revoke execute on function public.settle_lease(uuid, text, jsonb) from public, anon;
grant execute on function public.settle_lease(uuid, text, jsonb) to authenticated;

-- ===== 5) الإلغاء الموثق: يُلغي سندات المخالصة وإقرارها ومستحقاتها، ويعيد المسودة للتصحيح =====
create or replace function public.settle_cancel(p_org uuid, p_lease text, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.records; d jsonb; fin jsonb; fin2 jsonb; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'); vd jsonb; ho jsonb; why text := btrim(coalesce(p_reason, ''));
begin
  perform private.fin_mgr(p_org);
  if why = '' then raise exception 'اكتب سبب الإلغاء' using errcode = '22023'; end if;
  select * into r from public.records where org_id = p_org and col = 'leases' and id = p_lease for update;
  d := r.data; fin := d->'fin';
  if fin is null then raise exception 'لا توجد مخالصة معتمدة على هذا العقد' using errcode = '22023'; end if;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  vd := jsonb_build_object('reason', left(why, 500), 'by', coalesce(who, ''), 'byId', auth.uid(), 'at', at);
  update public.records set data = data || jsonb_build_object('void', vd) where org_id = p_org and col = 'txns' and data->>'fin' = fin->>'id' and coalesce(data->>'void', '') in ('', 'false');
  update public.records set data = data || jsonb_build_object('void', vd) where org_id = p_org and col = 'docs' and id = fin->>'doc';
  if fin->'prevRel'->>'doc' is not null then update public.records set data = data - 'next' where org_id = p_org and col = 'docs' and id = fin->'prevRel'->>'doc' and data->>'next' = fin->>'doc'; end if;
  ho := case when jsonb_typeof(d->'ho') = 'object' then d->'ho' else '{}' end;
  -- المسودة تعود بصور تلفياتها كاملة: من ملفات الإقرار الملغى
  select fin || jsonb_build_object('damages', coalesce(jsonb_agg(e || jsonb_build_object('file', coalesce((select g from public.records q, jsonb_array_elements(case when jsonb_typeof(q.data->'files') = 'array' then q.data->'files' else '[]' end) g
      where q.org_id = p_org and q.col = 'docs' and q.id = fin->>'doc' and g->>'id' = e->>'file' limit 1), e->'file')) order by i), '[]')) into fin2
    from jsonb_array_elements(case when jsonb_typeof(fin->'damages') = 'array' then fin->'damages' else '[]' end) with ordinality w(e, i);
  ho := (ho - 'rel') || case when fin ? 'prevRel' then jsonb_build_object('rel', fin->'prevRel') else '{}' end
    || jsonb_build_object('fin', jsonb_strip_nulls(jsonb_build_object('util', fin->'util', 'utilRef', fin->'utilRef', 'utilNote', fin->'utilNote', 'damages', fin2->'damages', 'method', fin->'method', 'note', fin->'note', 'by', coalesce(who, ''), 'byId', auth.uid(), 'at', at)));
  update public.records set data = (d - 'fin') || jsonb_build_object('ho', ho,
      'finLog', case when jsonb_typeof(d->'finLog') = 'array' then d->'finLog' else '[]' end || jsonb_build_array(fin || jsonb_build_object('void', vd)),
      'extras', coalesce((select jsonb_agg(case when e->>'ref' = fin->>'id' and e->>'src' = 'fin' and not e ? 'void' then e || jsonb_build_object('void', vd) else e end order by i)
        from jsonb_array_elements(case when jsonb_typeof(d->'extras') = 'array' then d->'extras' else '[]' end) with ordinality q(e, i)), '[]'))
    where org_id = p_org and col = 'leases' and id = p_lease;
  insert into public.audit_log(org_id, user_id, action, table_name, row_key, before, after)
    values (p_org, auth.uid(), 'settle_cancel', 'records.leases', p_lease, fin, vd);
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function public.settle_cancel(uuid, text, text) from public, anon;
grant execute on function public.settle_cancel(uuid, text, text) to authenticated;

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 057 بنجاح' as "النتيجة", exists (select 1 from pg_trigger where tgname = 'a2_rec_fin') as "القفل",
  (select count(*) from pg_proc where proname in ('settle_lease','settle_cancel')) = 2 as "الاعتماد والإلغاء";


-- ############################################################################
-- من الملف: 058_exit_notice.sql
-- ############################################################################

-- 058 (0.88.0، 29-12-2026): حساب آخر شهر عند الإخلاء، وشهر عدم الإبلاغ بالإخلاء (تكملة النقطة 22)
-- 1) خانات: l.ntc يوم الإبلاغ في العقد، evicted.nd/oe تاريخ الإبلاغ ونهاية العقد الأصلية، ونتيجة ذلك في المخالصة.
-- 2) دالتا المخالصة تحسبان شهر عدم الإبلاغ وتفحصانه.
-- 3) حساب آخر شهر بعد الإخلاء، وإعفاء شهر عدم الإبلاغ، للمدير وحده.
-- شغّله في SQL Editor بعد 057 وقبل رفع الموقع 0.88.0. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.

-- ===== 1) الخانات =====
insert into private.rec_fields(col, path, title, kind, lo, hi) values ('leases','ntc','آخر يوم للإبلاغ بالإخلاء','num',1,31)
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind) values
  ('leases','evicted.nd','تاريخ إبلاغ المستأجر','date'), ('leases','evicted.oe','نهاية العقد قبل الإخلاء','date')
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, lo, hi, len)
  select 'leases', p || '.' || f.k, f.t, f.kind, f.lo, f.hi, f.len
  from unnest(array['fin','finLog','ho.fin']) p, (values
    ('nd','تاريخ إبلاغ المستأجر','date',null::numeric,null::numeric,null::int), ('ntcAmt','شهر عدم الإبلاغ','num',0,1000000000,null), ('ntcw','سبب الإعفاء من شهر الإبلاغ','text',null,null,300)
  ) f(k, t, kind, lo, hi, len)
on conflict (col, path) do nothing;
-- خانة اليوم تنتقل مع العقد عند نقل الإدارة
do $$
declare f regprocedure; d text; o constant text := '''demo'',''pro'',''cal''';
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('private','public') and p.prokind = 'f' and position(o in p.prosrc) > 0 loop
    d := pg_get_functiondef(f);
    if position('''ntc''' in d) = 0 then execute replace(d, o, o || ',''ntc'''); end if;
  end loop;
end $$;

-- ===== 2) الاعتماد والإلغاء =====
create or replace function public.settle_lease(p_org uuid, p_lease text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.records; d jsonb; today date := (now() at time zone 'Asia/Kuwait')::date; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  chain text[]; x jsonb; v jsonb; l jsonb; fid text := p->>'id'; util numeric := round(private.push_num(p->>'util'), 3); dmg numeric; dams jsonb;
  bal numeric; held numeric; after numeric; total numeric := 0; refund numeric; remain numeric; applied numeric := 0; off numeric := 0; theld numeric := 0; due numeric := 0;
  st jsonb; ex jsonb := '[]'; ho jsonb; fin jsonb; doc jsonb; paras text; ids text[] := '{}'; nos jsonb := '{}'; n text; pf text; u jsonb; old_rel jsonb; f jsonb; tx jsonb;
  ntc numeric := round(private.push_num(p->>'ntc'), 3); ntcw text := left(btrim(coalesce(p->>'ntcw', '')), 300); nd date; ex_d date; nfrom date; late boolean := false;
begin
  perform private.fin_mgr(p_org);
  if coalesce(fid, '') !~ '^[A-Za-z0-9-]{4,64}$' then raise exception 'بيانات المخالصة ناقصة' using errcode = '22023'; end if;
  select * into r from public.records where org_id = p_org and col = 'leases' and id = p_lease for update;
  if r.id is null or coalesce(r.data->>'void', '') not in ('', 'false') or r.data ? 'bk' then raise exception 'العقد غير موجود أو لا تُعمل له مخالصة' using errcode = '22023'; end if;
  d := r.data;
  -- الإرسال المعاد بعد ضياع رد الخادم
  if d->'fin'->>'id' = fid then return jsonb_build_object('ok', true); end if;
  if d ? 'fin' then raise exception 'على هذا العقد مخالصة معتمدة' using errcode = '23505'; end if;
  if private.push_day(d->'evicted'->>'date') is null or private.push_day(d->'evicted'->>'date') > today then raise exception 'سجّل الإخلاء (بتاريخ لا يتجاوز اليوم) قبل المخالصة' using errcode = '22023'; end if;
  if coalesce(d->'moved'->>'sw', '') not in ('', 'false') then raise exception 'حلّ محل هذا العقد عقد آخر، والمخالصة على العقد الأخير' using errcode = '22023'; end if;

  -- شهر عدم الإبلاغ (058): متأخر = أُبلغ بعد يوم d.ntc من شهر الإخلاء، والعقد يمتد إلى الشهر التالي
  ex_d := private.push_day(d->'evicted'->>'date');
  nd := coalesce(private.push_day(p->>'nd'), private.push_day(d->'evicted'->>'nd'), ex_d);
  nfrom := (date_trunc('month', ex_d) + interval '1 month')::date;
  if private.push_num(d->>'ntc') > 0 then
    if nd > ex_d then raise exception 'تاريخ الإبلاغ لا يكون بعد تاريخ الإخلاء' using errcode = '22023'; end if;
    late := nd > date_trunc('month', ex_d)::date + (least(private.push_num(d->>'ntc')::int, extract(day from nfrom - 1)::int) - 1)
      and (private.push_day(d->'evicted'->>'oe') is null or private.push_day(d->'evicted'->>'oe') >= nfrom);
  end if;
  if ntc < 0 or (ntc > 0 and (not late or ntcw <> '')) or (late and ntc = 0 and ntcw = '' and not d ? 'free') then
    raise exception 'شهر عدم الإبلاغ لا يطابق تاريخ الإبلاغ. حدّث الصفحة ثم اعتمد' using errcode = '40001';
  end if;

  -- سلسلة عقود المستأجر نفسه في الوحدة نفسها (التجديدات)
  with recursive c(id, data, n) as (
    select r.id, d, 0
    union all
    select q.id, q.data, c.n + 1 from c join public.records q on q.org_id = p_org and q.col = 'leases' and q.id = c.data->>'from'
      where c.n < 50 and q.data->>'tenantId' = d->>'tenantId' and q.data->>'unitId' = d->>'unitId' and coalesce(q.data->>'void', '') in ('', 'false'))
  select array_agg(c.id) into chain from c;
  if (select count(*) from jsonb_array_elements(p->'leases') e) <> cardinality(chain) or exists (select 1 from unnest(chain) c where not exists (select 1 from jsonb_array_elements(p->'leases') e where e->>'id' = c)) then
    raise exception 'تغيّرت عقود المستأجر. حدّث الصفحة ثم اعتمد' using errcode = '40001';
  end if;

  dams := case when jsonb_typeof(p->'damages') = 'array' then p->'damages' else '[]' end;
  if exists (select 1 from jsonb_array_elements(dams) e where not (private.push_num(e->>'amount') > 0 and btrim(coalesce(e->>'desc', '')) <> '' and coalesce(e->>'file', '') <> '')) then
    raise exception 'كل تلفية تحتاج وصفاً ومبلغاً وصورة' using errcode = '22023';
  end if;
  if util < 0 or (util > 0 and btrim(coalesce(p->>'utilRef', '')) = '') then raise exception 'اكتب مرجع فاتورة الخدمات' using errcode = '22023'; end if;
  select coalesce(round(sum(private.push_num(e->>'amount')), 3), 0) into dmg from jsonb_array_elements(dams) e;
  refund := round(private.push_num(p->>'refund'), 3); remain := round(private.push_num(p->>'remain'), 3);
  if refund < 0 or remain < 0 or (refund > 0 and remain > 0) then raise exception 'نتيجة المخالصة غير صحيحة' using errcode = '22023'; end if;
  if exists (select 1 from jsonb_array_elements(p->'vouchers') e where not (
      private.push_num(e->>'amount') > 0 and e->>'leaseId' = any(chain) and coalesce(e->>'id', '') ~ '^[A-Za-z0-9-]{4,64}$'
      and ((e->>'kind' = 'out' and e->>'cat' in ('رد تأمين','رد مدفوع مقدماً') and coalesce(e->>'by', '') in ('', 'مقاصة من التأمين', 'مقاصة رصيد'))
        or (e->>'kind' = 'in' and e->>'cat' in ('إيجار','مستحقات إضافية') and e->>'by' in ('مقاصة من التأمين', 'مقاصة رصيد'))))) then
    raise exception 'سند غير صحيح في المخالصة' using errcode = '22023';
  end if;

  -- كل عقد: المدفوع لم يتغير منذ العرض، والتأمين كله مسوّى، وما بقي من رصيده هو المتبقي
  for x in select e from jsonb_array_elements(p->'leases') e loop
    select q.data into l from public.records q where q.org_id = p_org and q.col = 'leases' and q.id = x->>'id';
    if abs(coalesce(private.push_paid(p_org, x->>'id'), 0) - private.push_num(x->>'paid')) > 0.0005 then raise exception 'تغيّرت السندات منذ عرض المخالصة. حدّث الصفحة ثم اعتمد' using errcode = '40001'; end if;
    held := greatest(0, round(private.fin_held(p_org, x->>'id', l), 3));
    if abs(held - private.push_num(x->>'held')) > 0.0005 then raise exception 'تغيّر التأمين المحتفظ به منذ عرض المخالصة. حدّث الصفحة ثم اعتمد' using errcode = '40001'; end if;
    if abs(held - coalesce((select sum(private.push_num(e->>'amount')) from jsonb_array_elements(p->'vouchers') e where e->>'leaseId' = x->>'id' and e->>'cat' = 'رد تأمين'), 0)) > 0.0005 then
      raise exception 'سندات التأمين لا تساوي التأمين المحتفظ به' using errcode = '22023';
    end if;
    bal := round(private.push_num(x->>'bal'), 3) + case when x->>'id' = p_lease then util + dmg + ntc else 0 end;
    after := bal - coalesce((select sum(case when e->>'kind' = 'in' then 1 else -1 end * private.push_num(e->>'amount')) from jsonb_array_elements(p->'vouchers') e
      where e->>'leaseId' = x->>'id' and e->>'cat' <> 'رد تأمين'), 0);
    if after < -0.0005 then raise exception 'السندات أكبر من المطلوب على أحد العقود' using errcode = '22023'; end if;
    total := total + after; theld := theld + held; due := due + bal;
  end loop;
  if abs(total - remain) > 0.0005 then raise exception 'المتبقي لا يطابق السندات' using errcode = '22023'; end if;
  if abs(coalesce((select sum(case when e->>'kind' = 'in' then 1 else -1 end * private.push_num(e->>'amount')) from jsonb_array_elements(p->'vouchers') e where coalesce(e->>'by', '') <> ''), 0)) > 0.0005 then
    raise exception 'المقاصة غير متوازنة' using errcode = '22023';
  end if;
  if abs(refund - coalesce((select sum(private.push_num(e->>'amount')) from jsonb_array_elements(p->'vouchers') e where coalesce(e->>'by', '') = ''), 0)) > 0.0005 then
    raise exception 'المبلغ المعاد لا يطابق السندات' using errcode = '22023';
  end if;
  select coalesce(sum(private.push_num(e->>'amount')), 0) into applied from jsonb_array_elements(p->'vouchers') e where e->>'kind' = 'out' and e->>'cat' = 'رد تأمين' and e->>'by' = 'مقاصة من التأمين';
  select coalesce(sum(private.push_num(e->>'amount')), 0) into off from jsonb_array_elements(p->'vouchers') e where e->>'kind' = 'in' and e->>'by' = 'مقاصة رصيد';

  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  st := jsonb_build_object('by', coalesce(who, ''), 'byId', auth.uid(), 'at', at);
  select q.data into u from public.records q where q.org_id = p_org and q.col = 'units' and q.id = d->>'unitId';

  -- ملفات الإقرار (صور التلفيات): من مخزن هذه المنشأة وصوراً أو PDF
  doc := p->'doc';
  if coalesce(doc->>'id', '') !~ '^[A-Za-z0-9-]{4,64}$' or jsonb_typeof(doc->'paras') <> 'array' then raise exception 'إقرار المخالصة ناقص' using errcode = '22023'; end if;
  for f in select e from jsonb_array_elements(coalesce(doc->'files', '[]')) e loop
    if not private.doc_path(p_org, f->>'path') or coalesce(f->'data', 'null') <> 'null' or not private.doc_mime(f->>'type') then raise exception 'صورة التلفية غير مقبولة' using errcode = '22023'; end if;
  end loop;
  if exists (select 1 from jsonb_array_elements(dams) e where not exists (select 1 from jsonb_array_elements(coalesce(doc->'files', '[]')) g where g->>'id' = e->>'file')) then
    raise exception 'كل تلفية تحتاج وصفاً ومبلغاً وصورة' using errcode = '22023';
  end if;

  -- السندات: رقمها من الخادم (046)
  for v in select e from jsonb_array_elements(p->'vouchers') e loop
    select q.data into l from public.records q where q.org_id = p_org and q.col = 'leases' and q.id = v->>'leaseId';
    pf := coalesce(nullif(p->'prefix'->>(v->>'kind'), ''), case v->>'kind' when 'in' then 'ق' else 'ص' end);
    tx := jsonb_build_object('id', v->>'id', 'kind', v->>'kind', 'cat', v->>'cat', 'amount', round(private.push_num(v->>'amount'), 3), 'date', to_char(today, 'YYYY-MM-DD'),
        'method', coalesce(nullif(v->>'by', ''), nullif(p->>'method', ''), 'نقدي'), 'unitId', d->>'unitId', 'propId', coalesce(r.prop_id, u->>'propId', ''),
        'leaseId', v->>'leaseId', 'tenantId', d->>'tenantId', 'fin', fid, 'for', 'مخالصة نهائية للعقد ' || coalesce(l->>'no', '') || ': ' || (v->>'cat'),
        'note', 'مخالصة نهائية', 'no', pf || ' ?/' || to_char(today, 'YYYY')) || st
      || case when v->>'kind' = 'out' then jsonb_build_object('payee', coalesce((select q.data->>'name' from public.records q where q.org_id = p_org and q.col = 'tenants' and q.id = d->>'tenantId'), '')) else '{}' end
      || case when d ? 'demo' then jsonb_build_object('demo', d->'demo') else '{}' end;
    insert into public.records(org_id, col, id, prop_id, data) values (p_org, 'txns', v->>'id', r.prop_id, tx) returning data->>'no' into n;
    ids := ids || (v->>'id'); nos := nos || jsonb_build_object(v->>'id', n);
  end loop;

  -- ما يُضاف على العقد: فاتورة الخدمات والتلفيات
  if util > 0 then ex := ex || jsonb_build_array(jsonb_build_object('id', fid || '-u', 'date', to_char(today, 'YYYY-MM-DD'), 'amount', util, 'src', 'fin', 'ref', fid, 'unitId', d->>'unitId',
    'desc', left('فاتورة خدمات' || coalesce(' - ' || nullif(p->>'utilNote', ''), '') || ' (مرجع ' || (p->>'utilRef') || ')', 500)) || st); end if;
  select ex || coalesce(jsonb_agg(jsonb_build_object('id', fid || '-' || i, 'date', to_char(today, 'YYYY-MM-DD'), 'amount', round(private.push_num(e->>'amount'), 3), 'src', 'fin', 'ref', fid, 'unitId', d->>'unitId',
    'desc', left('تلفية: ' || (e->>'desc'), 500)) || st order by i), '[]') into ex from jsonb_array_elements(dams) with ordinality q(e, i);

  if ntc > 0 then ex := ex || jsonb_build_array(jsonb_build_object('id', fid || '-n', 'date', to_char(today, 'YYYY-MM-DD'), 'amount', ntc, 'src', 'fin', 'ref', fid, 'unitId', d->>'unitId',
    'desc', 'إيجار شهر ' || to_char(nfrom, 'FMMM-YYYY') || ' لعدم الإبلاغ بالإخلاء في موعده') || st); end if;

  -- الإقرار: أرقام السندات مكان ⟦معرّفها⟧
  paras := (doc->'paras')::text;
  for n in select unnest(ids) loop paras := replace(paras, '⟦' || n || '⟧', nos->>n); end loop;
  doc := (doc - array['signed','void','arch','next','prev']) || jsonb_build_object('paras', paras::jsonb, 'type', 'evict', 'form', 'release', 'src', '', 'leaseId', p_lease, 'fin', fid,
    'tenantId', d->>'tenantId', 'unitId', d->>'unitId', 'propId', coalesce(r.prop_id, u->>'propId', ''), 'created', st, 'log', jsonb_build_array(jsonb_build_object('t', 'إنشاء', 'by', st->>'by', 'at', at, 'n', 'اعتماد المخالصة النهائية')))
    || case when d ? 'demo' then jsonb_build_object('demo', d->'demo') else '{}' end;
  insert into public.records(org_id, col, id, prop_id, data) values (p_org, 'docs', doc->>'id', r.prop_id, doc);

  ho := case when jsonb_typeof(d->'ho') = 'object' then d->'ho' else '{}' end;
  old_rel := ho->'rel';
  -- إبراء الحزمة السابق (إن وُجد) يصير مستبدَلاً بالإقرار الجديد
  if old_rel->>'doc' is not null then update public.records set data = data || jsonb_build_object('next', doc->>'id') where org_id = p_org and col = 'docs' and id = old_rel->>'doc' and not data ? 'next'; end if;
  ho := (ho - 'fin') || jsonb_build_object('rel', jsonb_build_object('date', to_char(today, 'YYYY-MM-DD'), 'bal', case when remain > 0 then remain else 0 end, 'doc', doc->>'id') || st);
  fin := jsonb_strip_nulls(jsonb_build_object('id', fid, 'date', to_char(today, 'YYYY-MM-DD'), 'exit', d->'evicted'->>'date', 'util', util, 'utilRef', nullif(p->>'utilRef', ''), 'utilNote', nullif(p->>'utilNote', ''),
    'damages', dams, 'method', nullif(p->>'method', ''), 'note', nullif(p->>'note', ''), 'held', theld, 'applied', applied, 'offset', off, 'refund', refund, 'remain', remain, 'due', due,
    'doc', doc->>'id', 'txns', to_jsonb(ids), 'prevRel', old_rel,
    'nd', case when private.push_num(d->>'ntc') > 0 then to_char(nd, 'YYYY-MM-DD') end, 'ntcAmt', nullif(ntc, 0), 'ntcw', case when late then nullif(ntcw, '') end) || st);
  update public.records set data = d || jsonb_build_object('ho', ho, 'fin', fin, 'extras', case when jsonb_typeof(d->'extras') = 'array' then d->'extras' else '[]' end || ex)
    where org_id = p_org and col = 'leases' and id = p_lease;

  insert into public.audit_log(org_id, user_id, action, table_name, row_key, before, after)
    values (p_org, auth.uid(), 'settle', 'records.leases', p_lease, null, jsonb_build_object('fin', fin, 'nos', nos, 'by', who));
  return jsonb_build_object('ok', true, 'nos', nos);
end $$;
create or replace function public.settle_cancel(p_org uuid, p_lease text, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.records; d jsonb; fin jsonb; fin2 jsonb; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'); vd jsonb; ho jsonb; why text := btrim(coalesce(p_reason, ''));
begin
  perform private.fin_mgr(p_org);
  if why = '' then raise exception 'اكتب سبب الإلغاء' using errcode = '22023'; end if;
  select * into r from public.records where org_id = p_org and col = 'leases' and id = p_lease for update;
  d := r.data; fin := d->'fin';
  if fin is null then raise exception 'لا توجد مخالصة معتمدة على هذا العقد' using errcode = '22023'; end if;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  vd := jsonb_build_object('reason', left(why, 500), 'by', coalesce(who, ''), 'byId', auth.uid(), 'at', at);
  update public.records set data = data || jsonb_build_object('void', vd) where org_id = p_org and col = 'txns' and data->>'fin' = fin->>'id' and coalesce(data->>'void', '') in ('', 'false');
  update public.records set data = data || jsonb_build_object('void', vd) where org_id = p_org and col = 'docs' and id = fin->>'doc';
  if fin->'prevRel'->>'doc' is not null then update public.records set data = data - 'next' where org_id = p_org and col = 'docs' and id = fin->'prevRel'->>'doc' and data->>'next' = fin->>'doc'; end if;
  ho := case when jsonb_typeof(d->'ho') = 'object' then d->'ho' else '{}' end;
  -- المسودة تعود بصور تلفياتها كاملة: من ملفات الإقرار الملغى
  select fin || jsonb_build_object('damages', coalesce(jsonb_agg(e || jsonb_build_object('file', coalesce((select g from public.records q, jsonb_array_elements(case when jsonb_typeof(q.data->'files') = 'array' then q.data->'files' else '[]' end) g
      where q.org_id = p_org and q.col = 'docs' and q.id = fin->>'doc' and g->>'id' = e->>'file' limit 1), e->'file')) order by i), '[]')) into fin2
    from jsonb_array_elements(case when jsonb_typeof(fin->'damages') = 'array' then fin->'damages' else '[]' end) with ordinality w(e, i);
  ho := (ho - 'rel') || case when fin ? 'prevRel' then jsonb_build_object('rel', fin->'prevRel') else '{}' end
    || jsonb_build_object('fin', jsonb_strip_nulls(jsonb_build_object('util', fin->'util', 'utilRef', fin->'utilRef', 'utilNote', fin->'utilNote', 'damages', fin2->'damages', 'method', fin->'method', 'note', fin->'note', 'nd', fin->'nd', 'ntcw', fin->'ntcw', 'by', coalesce(who, ''), 'byId', auth.uid(), 'at', at)));
  update public.records set data = (d - 'fin') || jsonb_build_object('ho', ho,
      'finLog', case when jsonb_typeof(d->'finLog') = 'array' then d->'finLog' else '[]' end || jsonb_build_array(fin || jsonb_build_object('void', vd)),
      'extras', coalesce((select jsonb_agg(case when e->>'ref' = fin->>'id' and e->>'src' = 'fin' and not e ? 'void' then e || jsonb_build_object('void', vd) else e end order by i)
        from jsonb_array_elements(case when jsonb_typeof(d->'extras') = 'array' then d->'extras' else '[]' end) with ordinality q(e, i)), '[]'))
    where org_id = p_org and col = 'leases' and id = p_lease;
  insert into public.audit_log(org_id, user_id, action, table_name, row_key, before, after)
    values (p_org, auth.uid(), 'settle_cancel', 'records.leases', p_lease, fin, vd);
  return jsonb_build_object('ok', true);
end $$;
-- ===== 3) للمدير وحده =====
create or replace function private.fin_exit_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare mgr boolean := coalesce(private.my_role(new.org_id), '') = 'manager' or coalesce(private.support_level(new.org_id) in ('edit','full'), false);
begin
  if mgr then return new; end if;
  if (old.data ? 'evicted' or new.data ? 'evicted') and old.data->'pro' is distinct from new.data->'pro' then
    raise exception 'حساب آخر شهر عند الإخلاء يغيّره المدير فقط' using errcode = '23514', detail = 'state';
  end if;
  if coalesce(old.data->'ho'->'fin'->>'ntcw', '') <> coalesce(new.data->'ho'->'fin'->>'ntcw', '') then
    raise exception 'الإعفاء من شهر عدم الإبلاغ للمدير فقط' using errcode = '23514', detail = 'state';
  end if;
  return new;
end $$;
revoke execute on function private.fin_exit_guard() from public, anon, authenticated;
drop trigger if exists a4_fin_exit on public.records;
create trigger a4_fin_exit before update on public.records for each row
  when (current_user = 'authenticated' and new.col = 'leases') execute function private.fin_exit_guard();

-- ===== 4) حساب آخر شهر يغيّره المدير عند الإخلاء ولو كان العقد موقّعاً =====
do $$
declare f constant regprocedure := 'private.rec_state(text, public.records, jsonb)'; d text; o constant text := '    if ks <> ''{}'' then' || chr(10) || '      -- النسخة الموقّعة';
begin
  d := pg_get_functiondef(f);
  if position('array_remove(ks, ''pro'')' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception '058: لم يُعثر على قفل العقد الموقّع. لم يتغير شيء'; end if;
  execute replace(d, o, '    if mgr and d ? ''evicted'' then ks := array_remove(ks, ''pro''); end if;' || chr(10) || o);
end $$;

-- ===== 5) تعديل الإخلاء أو إلغاؤه قبل اعتماد المخالصة، للمدير وحده =====
-- p: date تاريخ الإخلاء الجديد (فارغ = إلغاؤه)، oe نهاية العقد الأصلية (فارغة = مفتوح)، reason السبب
create or replace function public.evict_fix(p_org uuid, p_lease text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.records; d jsonb; nw jsonb; ev jsonb; nd date; oe date; fin_end date; chk date; who text; why text := btrim(coalesce(p->>'reason', ''));
  at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
begin
  perform private.fin_mgr(p_org);
  if why = '' then raise exception 'اكتب السبب' using errcode = '22023'; end if;
  select * into r from public.records where org_id = p_org and col = 'leases' and id = p_lease for update;
  d := r.data;
  if r.id is null or coalesce(d->>'void', '') not in ('', 'false') or d ? 'bk' or not d ? 'evicted' then raise exception 'لا يوجد إخلاء مسجل على هذا العقد' using errcode = '22023'; end if;
  if d ? 'fin' then raise exception 'المخالصة معتمدة: ألغها أولاً' using errcode = '23514', detail = 'state'; end if;
  if d ? 'moved' then raise exception 'حلّ محل هذا العقد عقد آخر' using errcode = '22023'; end if;
  nd := private.push_day(p->>'date'); oe := coalesce(private.push_day(d->'evicted'->>'oe'), private.push_day(p->>'oe'));
  if nd < private.push_day(d->>'start') then raise exception 'تاريخ الإخلاء قبل بداية العقد' using errcode = '22023'; end if;
  fin_end := case when nd is null then oe when oe is null or nd <= oe then nd else oe end;
  chk := case when nd is null then oe else nd end;
  if exists (select 1 from public.records q where q.org_id = p_org and q.col = 'leases' and q.id <> p_lease and q.data->>'unitId' = d->>'unitId' and coalesce(q.data->>'void', '') in ('', 'false')
      and private.push_day(q.data->>'start') <= coalesce(chk, 'infinity'::date) and coalesce(private.push_day(q.data->>'end'), 'infinity'::date) >= private.push_day(d->>'start')) then
    raise exception 'يوجد عقد آخر على نفس الوحدة في هذه الفترة' using errcode = '23505';
  end if;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  nw := d || jsonb_build_object('end', coalesce(to_char(fin_end, 'YYYY-MM-DD'), ''));
  if nd is null then
    nw := nw - 'evicted';
    if jsonb_typeof(nw->'ho'->'fin') = 'object' then nw := jsonb_set(nw, '{ho,fin}', (nw->'ho'->'fin') - 'nd' - 'ntcw'); end if;
  else
    ev := (d->'evicted') || jsonb_build_object('date', to_char(nd, 'YYYY-MM-DD'), 'by', who, 'byId', auth.uid(), 'at', at);
    if oe is not null then ev := ev || jsonb_build_object('oe', to_char(oe, 'YYYY-MM-DD')); end if;
    if private.push_day(ev->>'nd') > nd then ev := ev || jsonb_build_object('nd', to_char(nd, 'YYYY-MM-DD')); end if;
    nw := nw || jsonb_build_object('evicted', ev);
  end if;
  update public.records set data = nw where org_id = p_org and col = 'leases' and id = p_lease;
  insert into public.audit_log(org_id, user_id, action, table_name, row_key, before, after)
    values (p_org, auth.uid(), 'evict_fix', 'records.leases', p_lease, jsonb_build_object('end', d->>'end', 'evicted', d->'evicted'),
      jsonb_build_object('end', nw->>'end', 'evicted', nw->'evicted', 'reason', left(why, 500), 'by', who));
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function public.evict_fix(uuid, text, jsonb) from public, anon;
grant execute on function public.evict_fix(uuid, text, jsonb) to authenticated;

select 'تم تطبيق ملف 058 بنجاح' as "النتيجة", exists (select 1 from pg_trigger where tgname = 'a4_fin_exit') as "الحماية",
  (select count(*) from private.rec_fields where col = 'leases' and path in ('ntc','evicted.nd','evicted.oe')) = 3 as "الخانات";


-- ############################################################################
-- من الملف: 059_settle_early.sql
-- ############################################################################

-- 059 (0.90.0، 29-12-2026): اعتماد المخالصة من وقت تسجيل الإخلاء، ولو كان تاريخه قادماً (بطلب المستخدم)
-- يزيل شرط «تاريخ لا يتجاوز اليوم» من settle_lease. الصلاحية (للمدير) والإلغاء بسبب وسجل التدقيق كما هي.
-- شغّله في SQL Editor بعد 058 وقبل رفع الموقع 0.90.0. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
do $$
declare f constant regprocedure := 'public.settle_lease(uuid, text, jsonb)'; d text;
  o constant text := 'private.push_day(d->''evicted''->>''date'') is null or private.push_day(d->''evicted''->>''date'') > today then raise exception ''سجّل الإخلاء (بتاريخ لا يتجاوز اليوم) قبل المخالصة''';
  n constant text := 'private.push_day(d->''evicted''->>''date'') is null then raise exception ''سجّل الإخلاء قبل المخالصة''';
begin
  d := pg_get_functiondef(f);
  if position(n in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception '059: لم يُعثر على شرط تاريخ الإخلاء. لم يتغير شيء'; end if;
  execute replace(d, o, n);
end $$;

select 'تم تطبيق ملف 059 بنجاح' as "النتيجة", position('لا يتجاوز اليوم' in pg_get_functiondef('public.settle_lease(uuid, text, jsonb)'::regprocedure)) = 0 as "الاعتماد المبكر";


-- ############################################################################
-- من الملف: 060_aging_cheques.sql
-- ############################################################################

-- 060 (0.91.0، 29-12-2026): شيكات الإيجار المؤجلة، والمتأخر من توزيع السندات (النقطة 23)
-- 1) خانات: l.chqs على العقد، وx.chq على سند تحصيل الشيك، ومستحق «رسوم ارتجاع». وسند واحد للشيك.
-- 2) الشيكات ليست من بنود العقد الموقّع. ورسوم الارتجاع بقيمة المدير وحدها، وهو وحده يغيّرها.
-- 3) إشعار الإيجار المتأخر يحسب كالشاشة: توزيع السندات على المستحقات، والشيك لم تمضِ مهلته لا يُعد متأخراً.
-- شغّله في SQL Editor بعد 059 وقبل رفع الموقع 0.91.0. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

-- ===== 1) الخانات =====
insert into private.rec_fields(col, path, title, kind) values ('leases','chqs','شيكات الإيجار','arr') on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, lo, hi, len)
  select 'leases', 'chqs.' || f.k, f.t, f.kind, f.lo, f.hi, f.len from (values
    ('id','معرّف الشيك','id',null::numeric,null::numeric,64), ('no','رقم الشيك','text',null,null,60), ('bank','بنك الشيك','text',null,null,120),
    ('amount','قيمة الشيك','num',0,1000000000,null), ('due','استحقاق الشيك','date',null,null,null), ('note','ملاحظة الشيك','text',null,null,500),
    ('of','بدل الشيك','id',null,null,64), ('bd','تاريخ الارتجاع','date',null,null,null), ('why','سبب الارتجاع','text',null,null,500), ('pic','صورة الشيك','text',null,null,300),
    ('by','سجّله','text',null,null,120), ('byId','معرّف المسجّل','id',null,null,64), ('at','وقت التسجيل','stamp',null,null,null), ('void','إلغاء الشيك','obj',null,null,null)
  ) f(k, t, kind, lo, hi, len)
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, len) values ('txns','chq','الشيك المحصّل','id',64) on conflict (col, path) do nothing;
update private.rec_fields set vals = vals || array['chq'] where col = 'leases' and path = 'extras.src' and not 'chq' = any(vals);

create unique index if not exists records_txn_chq on public.records (org_id, (data->>'chq'))
  where col = 'txns' and coalesce(data->>'chq', '') <> '' and coalesce(data->>'void', '') in ('', 'false');

-- ===== 2) الشيكات تُسجَّل على العقد الموقّع دون ملحق =====
do $$
declare d text; o constant text := '{extras,evicted,moved,void,created,demo,bk,end,ho}';
begin
  d := pg_get_functiondef('private.rec_state(text,public.records,jsonb)'::regprocedure);
  if position('ho,chqs}' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception '060: لم يُعثر على قائمة بنود العقد في rec_state. لم يتغير شيء'; end if;
  execute replace(d, o, '{extras,evicted,moved,void,created,demo,bk,end,ho,chqs}');
end $$;

create or replace function private.chq_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare od jsonb := '{}'; nw jsonb := new.data; fee numeric; e jsonb; c jsonb; l jsonb;
begin
  if jsonb_typeof(nw) is distinct from 'object' then return new; end if;
  if tg_op = 'UPDATE' then od := old.data;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  if nw ? 'demo' then return new; end if;
  if new.col = 'txns' then
    if coalesce(nw->>'chq', '') = '' or (tg_op = 'UPDATE' and nw->>'chq' is not distinct from od->>'chq' and nw->>'amount' is not distinct from od->>'amount') then return new; end if;
    select r.data into l from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id = nw->>'leaseId';
    select q into c from jsonb_array_elements(case when jsonb_typeof(l->'chqs') = 'array' then l->'chqs' else '[]' end) q where q->>'id' = nw->>'chq' and coalesce(q->'void', 'null') = 'null';
    if c is null or coalesce(c->>'bd', '') <> '' or nw->>'kind' is distinct from 'in' or private.push_num(nw->>'amount') <> private.push_num(c->>'amount') then
      raise exception 'سند تحصيل الشيك لا يطابق الشيك المسجل على العقد. حدّث الصفحة' using errcode = '23514', detail = 'state'; end if;
    if private.push_day(c->>'due') > (now() at time zone 'Asia/Kuwait')::date then raise exception 'لم يحل موعد الشيك' using errcode = '23514', detail = 'state'; end if;
    return new;
  end if;
  -- رسوم الارتجاع: بقيمة إعداد المدير، مرة واحدة لشيك مرتجع
  if nw->'extras' is not distinct from od->'extras' then return new; end if;
  select private.push_num(o.print_cfg->>'chqFee') into fee from public.organizations o where o.id = new.org_id;
  for e in select q from jsonb_array_elements(case when jsonb_typeof(nw->'extras') = 'array' then nw->'extras' else '[]' end) q
      where q->>'src' = 'chq' and coalesce(q->'void', 'null') = 'null'
        and not exists (select 1 from jsonb_array_elements(case when jsonb_typeof(od->'extras') = 'array' then od->'extras' else '[]' end) p where p->>'id' = q->>'id') loop
    if coalesce(fee, 0) <= 0 or private.push_num(e->>'amount') <> fee then raise exception 'رسوم الارتجاع تُضاف بالقيمة التي كتبها المدير فقط' using errcode = '23514', detail = 'state'; end if;
    if not exists (select 1 from jsonb_array_elements(case when jsonb_typeof(nw->'chqs') = 'array' then nw->'chqs' else '[]' end) q where q->>'id' = e->>'ref' and coalesce(q->>'bd', '') <> '')
       or (select count(*) from jsonb_array_elements(nw->'extras') q where q->>'src' = 'chq' and q->>'ref' = e->>'ref' and coalesce(q->'void', 'null') = 'null') > 1 then
      raise exception 'رسوم الارتجاع مرة واحدة لشيك مرتجع' using errcode = '23514', detail = 'state'; end if;
  end loop;
  return new;
end $$;
revoke execute on function private.chq_guard() from public, anon, authenticated;
drop trigger if exists a3_rec_chq on public.records;
create trigger a3_rec_chq before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col in ('leases','txns')) execute function private.chq_guard();

-- رسوم الارتجاع (print_cfg.chqFee) لا يغيّرها غير المدير. وباقي الإعدادات كما كانت
create or replace function public.set_org_print(p_org uuid, p_cfg jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare boss boolean := coalesce(private.my_role(p_org), '') = 'manager' or coalesce(private.support_level(p_org) in ('edit','full'), false);
begin
  if not private.can_op(p_org, 'settings.edit') and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_cfg is not null and (jsonb_typeof(p_cfg) <> 'object' or length(p_cfg::text) > 20000) then raise exception 'invalid print settings'; end if;
  update public.organizations set print_cfg = nullif(
      (coalesce(p_cfg, '{}') - 'fee' - case when boss then '' else 'chqFee' end)
      || case when print_cfg ? 'fee' then jsonb_build_object('fee', print_cfg -> 'fee') else '{}' end
      || case when not boss and print_cfg ? 'chqFee' then jsonb_build_object('chqFee', print_cfg -> 'chqFee') else '{}' end, '{}')
    where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_print', 'organizations', p_org);
end $$;

-- صورة الشيك (chq-*.jpg تحت العقد) يراها من يرى العقار
do $$
declare d text; o constant text := 'return exists (select 1 from public.records r where r.org_id = o and r.col = ''txns''';
begin
  d := pg_get_functiondef('private.doc_file_read(text,boolean)'::regprocedure);
  if position('chq-%' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception '060: لم يُعثر على قراءة صور السندات. لم يتغير شيء'; end if;
  execute replace(d, o, 'if m.role <> ''guard'' and a[4] like ''chq-%'' and exists (select 1 from public.records r where r.org_id = o and r.col = ''leases'' and r.id = a[3] and private.sees_prop(m, r.prop_id)) then return true; end if;
    ' || o);
end $$;

-- ===== 3) المتأخر في القاعدة: نظير LED.split وLED.aging في assets/ledger.js =====
-- يوزّع مبلغاً على المستحقات بالترتيب المعطى، ويرجع الباقي على كل مستحق
create or replace function private.aging_fill(p_rem numeric[], p_amt numeric, p_order int[]) returns numeric[] language plpgsql immutable set search_path = '' as $$
declare i int; g numeric;
begin
  foreach i in array p_order loop
    exit when p_amt <= 0;
    g := least(p_rem[i], p_amt);
    if g > 0 then p_rem[i] := p_rem[i] - g; p_amt := p_amt - g; end if;
  end loop;
  return p_rem;
end $$;

-- متأخر عقد واحد: مجموع ما مضى آخر موعده ولم يُسدَّد ولا يغطيه شيك، ويوم آخر دفعة منه
create or replace function private.lease_late(p_org uuid, p_id text, l jsonb, p_moved date, p_dec int, p_py jsonb, p_deep int default 0, out amount numeric, out due date)
language plpgsql stable set search_path = '' as $$
declare today date := (now() at time zone 'Asia/Kuwait')::date; upto date := today + 400; o jsonb; cr numeric; x record; c jsonb; i int;
  ds date[]; am numeric[]; oth boolean[]; now_ boolean[]; rem numeric[]; cov numeric[]; a_all int[]; a_rent int[]; a_oth int[]; rv int[];
  n int := 0; paid numeric := 0; back numeric; g numeric; left_ numeric; before numeric[];
begin
  amount := 0;
  select coalesce(array_agg(q.day order by q.day, q.k), '{}'), coalesce(array_agg(q.amt order by q.day, q.k), '{}'),
      coalesce(array_agg(q.o order by q.day, q.k), '{}'), coalesce(array_agg(q.nw order by q.day, q.k), '{}')
    into ds, am, oth, now_
  from (
    -- دفعات الإيجار
    select p.day, p.amount amt, false o, false nw, 1 k from private.push_charges(l, upto, p_moved, p_dec, private.push_day(greatest(private.lease_end(p_org, p_id, l), l->'evicted'->>'date'))) p
    union all
    -- المستحقات الإضافية، ورفع الخصم، وما نُقل من إدارة أو عقد سابق
    select private.push_day(e->>'date'), private.push_num(e->>'amount'), coalesce(e->>'src', '') <> '', true, 2
      from jsonb_array_elements(case when jsonb_typeof(l->'extras') = 'array' then l->'extras' else '[]' end) e where coalesce(e->>'void', '') in ('', 'false') and private.push_day(e->>'date') <= today
    union all
    select private.push_day(t.data->'lift'->>'due'), private.push_num(t.data->'lift'->>'a'), false, true, 3 from public.records t where t.org_id = p_org and t.col = 'txns' and t.data->>'leaseId' = p_id
      and t.data->>'kind' = 'in' and coalesce(t.data->>'void', '') in ('', 'false') and private.push_num(t.data->'lift'->>'a') > 0 and private.push_day(t.data->'lift'->>'due') <= today
    union all
    select coalesce(private.push_day(l->>'mgFrom'), private.push_day(l->>'start')), v.a, false, true, 4 from (values (greatest(0, private.push_num(l->>'prevDue'))), (-greatest(0, private.push_num(l->>'prevPaid')))) v(a)
      where v.a <> 0 and coalesce(private.push_day(l->>'mgFrom'), private.push_day(l->>'start')) <= today
  ) q where q.day is not null;
  -- رصيد مقدّم من العقد السابق، أو المنقول إلى العقد الجديد
  if coalesce(l->>'from', '') <> '' then
    select data into o from public.records where org_id = p_org and col = 'leases' and id = l->>'from';
    if o is not null and coalesce(o->>'void', '') in ('', 'false') and coalesce(o->'moved'->>'sw', '') not in ('', 'false') and o->'moved'->>'to' = p_id and private.push_day(o->'moved'->>'date') <= today then
      cr := private.push_credit(p_org, l->>'from', p_moved, p_dec, p_deep + 1);
      if cr > 0 then ds := ds || private.push_day(o->'moved'->>'date'); am := am || -cr; oth := oth || false; now_ := now_ || true; end if;
    end if;
  end if;
  if coalesce(l->'moved'->>'sw', '') not in ('', 'false') and private.push_day(l->'moved'->>'date') <= today
      and exists (select 1 from public.records q where q.org_id = p_org and q.col = 'leases' and q.id = l->'moved'->>'to' and coalesce(q.data->>'void', '') in ('', 'false')) then
    cr := private.push_credit(p_org, p_id, p_moved, p_dec);
    if cr > 0 then ds := ds || private.push_day(l->'moved'->>'date'); am := am || cr; oth := oth || false; now_ := now_ || true; end if;
  end if;
  n := coalesce(array_length(ds, 1), 0); if n = 0 then return; end if;

  -- الترتيب بالتاريخ مع ما أُضيف آخراً
  select array_agg(i2 order by ds[i2], i2) into a_all from generate_subscripts(ds, 1) i2;
  ds := (select array_agg(ds[q.i] order by q.o) from unnest(a_all) with ordinality q(i, o)); am := (select array_agg(am[q.i] order by q.o) from unnest(a_all) with ordinality q(i, o));
  oth := (select array_agg(oth[q.i] order by q.o) from unnest(a_all) with ordinality q(i, o)); now_ := (select array_agg(now_[q.i] order by q.o) from unnest(a_all) with ordinality q(i, o));
  select array_agg(g2), coalesce(array_agg(g2 order by g2) filter (where not oth[g2]), '{}'), coalesce(array_agg(g2 order by g2) filter (where oth[g2]), '{}'), array_agg(g2 order by g2 desc)
    into a_all, a_rent, a_oth, rv from generate_series(1, n) g2;
  rem := (select array_agg(greatest(0, v) order by o2) from unnest(am) with ordinality q(v, o2));

  -- الأرصدة السالبة (مدفوع مقدماً ونحوه) ثم السندات. قبل 29-12-2026 19:30 بالأقدم
  rem := private.aging_fill(rem, coalesce((select sum(-v) from unnest(am) v where v < 0), 0), a_all);
  for x in select private.push_num(t.data->>'amount') amt, coalesce(t.data->>'at', '') at, t.data->>'cat' cat from public.records t
      where t.org_id = p_org and t.col = 'txns' and t.data->>'leaseId' = p_id and t.data->>'kind' = 'in' and t.data->>'cat' in ('إيجار','عربون حجز','باقي الحجز','مستحقات إضافية') and coalesce(t.data->>'void', '') in ('', 'false')
      order by coalesce(t.data->>'date', '') collate "C", coalesce(t.data->>'at', '') collate "C", coalesce(t.data->>'no', '') collate "C" loop
    paid := paid + x.amt;
    rem := private.aging_fill(rem, x.amt, case when (x.at collate "C") < '2026-12-29T19:30' then a_all when x.cat = 'مستحقات إضافية' then a_oth || a_rent else a_rent || a_oth end);
  end loop;
  back := coalesce((select sum(private.push_num(t.data->>'amount')) from public.records t where t.org_id = p_org and t.col = 'txns' and t.data->>'leaseId' = p_id and t.data->>'kind' = 'out'
    and t.data->>'cat' in ('رد عربون','رد مدفوع مقدماً') and coalesce(t.data->>'void', '') in ('', 'false')), 0);
  -- ما دُفع زيادة على كل المستحقات يُردّ منه أولاً
  back := greatest(0, back - greatest(0, paid + (select coalesce(sum(greatest(0, -v) - greatest(0, v)), 0) from unnest(am) v) + (select coalesce(sum(v), 0) from unnest(rem) v)));
  foreach i in array rv loop
    exit when back <= 0;
    g := least(back, greatest(0, am[i]) - rem[i]);
    if g > 0 then rem[i] := rem[i] + g; back := back - g; end if;
  end loop;

  -- الشيكات التي لم تمضِ مهلتها: تغطي الإيجار المستحق حتى تاريخها، الأحدث أولاً
  cov := array_fill(0::numeric, array[n]);
  for c in select q from jsonb_array_elements(case when jsonb_typeof(l->'chqs') = 'array' then l->'chqs' else '[]' end) q
      where coalesce(q->'void', 'null') = 'null' and coalesce(q->>'bd', '') = '' and private.push_day(q->>'due') is not null
        and private.due_last(private.push_day(q->>'due'), p_py) >= today
        and not exists (select 1 from jsonb_array_elements(l->'chqs') z where z->>'of' = q->>'id' and coalesce(z->'void', 'null') = 'null')
        and not exists (select 1 from public.records t where t.org_id = p_org and t.col = 'txns' and t.data->>'chq' = q->>'id' and coalesce(t.data->>'void', '') in ('', 'false'))
      order by q->>'due' collate "C" loop
    left_ := private.push_num(c->>'amount');
    foreach i in array (select coalesce(array_agg(r2 order by oth[r2], r2 desc), '{}') from unnest(rv) r2) loop
      exit when left_ <= 0;
      continue when ds[i] > private.push_day(c->>'due');
      g := least(rem[i] - cov[i], left_);
      if g > 0 then cov[i] := cov[i] + g; left_ := left_ - g; end if;
    end loop;
  end loop;

  for i in 1 .. n loop
    continue when ds[i] > today or rem[i] - cov[i] <= 0;
    if oth[i] or now_[i] or private.due_last(ds[i], p_py) < today then
      amount := amount + rem[i] - cov[i]; due := greatest(due, ds[i]);
    end if;
  end loop;
end $$;

create or replace function private.push_late(p_org uuid, p_from date default null, p_to date default null)
returns table(lease text, prop text, unit text, due date, amount numeric)
language plpgsql stable set search_path = '' as $$
declare today date := (now() at time zone 'Asia/Kuwait')::date; dec int := private.push_dec(p_org); cfg jsonb := private.due_cfg(p_org);
begin
  return query
  with pp as (select r.id, private.push_day(r.data->'moved'->>'date') mv from public.records r where r.org_id = p_org and r.col = 'props' and coalesce(r.data->>'void', '') in ('', 'false')),
  ls as (select r.id, r.data d, u.id uid, pp.id pid, pp.mv, private.lease_pay(r.data, cfg) py from public.records r
      join public.records u on u.org_id = p_org and u.col = 'units' and u.id = r.data->>'unitId'
      join pp on pp.id = u.data->>'propId' and (pp.mv is null or pp.mv > today)
    where r.org_id = p_org and r.col = 'leases' and coalesce(r.data->>'void', '') in ('', 'false') and jsonb_typeof(r.data->'bk') is distinct from 'object'),
  al as (select ls.id, ls.pid, ls.uid, ls.py, q.due last, q.amount amt from ls cross join lateral private.lease_late(p_org, ls.id, ls.d, ls.mv, dec, ls.py) q)
  select al.id, al.pid, al.uid, al.last, round(al.amt, 3) from al where al.amt > 0.5 / 10 ^ dec
    and (p_from is null or private.due_last(al.last, al.py) >= p_from) and (p_to is null or private.due_last(al.last, al.py) <= p_to);
end $$;
revoke execute on function private.aging_fill(numeric[], numeric, int[]), private.lease_late(uuid, text, jsonb, date, int, jsonb, int), private.push_late(uuid, date, date) from public, anon, authenticated;

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر وفيه t ثلاث مرات. إن لم يظهر فالملف لم يعمل
select exists (select 1 from pg_indexes where indexname = 'records_txn_chq') as index_ok,
  exists (select 1 from pg_trigger where tgname = 'a3_rec_chq') as guard_ok,
  position('ho,chqs}' in pg_get_functiondef('private.rec_state(text,public.records,jsonb)'::regprocedure)) > 0 as signed_ok;


-- ############################################################################
-- من الملف: 061_owner_statements.sql
-- ############################################################################

-- 061 (0.93.0، 30-12-2026): كشف المالك الشهري (النقطة 25)
-- 1) جدول owner_statements: نسخة مؤرشفة من كشف كل مالك لكل شهر. تُضاف فقط: لا تعديل ولا حذف، وإعادة الإصدار نسخة جديدة بسبب.
-- 2) دالة owner_statement_issue: الإصدار للمدير وحده، ويُكتب في سجل التدقيق.
-- 3) نسبة عمولة المكتب print_cfg.own لا يغيّرها غير المدير.
-- شغّله في SQL Editor بعد 060. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

create table if not exists public.owner_statements (
  org_id uuid not null references public.organizations(id) on delete cascade,
  id text not null check (id ~ '^[A-Za-z0-9-]{4,64}$'),
  owner_key text not null check (length(owner_key) <= 200),
  owner_name text not null check (length(owner_name) between 1 and 200),
  month text not null check (month ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'),
  ver int not null check (ver between 1 and 1000),
  reason text not null default '' check (length(reason) <= 500),
  data jsonb not null check (jsonb_typeof(data) = 'object' and length(data::text) <= 1000000),
  by_id uuid,
  by_name text not null default '',
  at timestamptz not null default now(),
  primary key (org_id, id),
  unique (org_id, owner_key, month, ver)
);
alter table public.owner_statements enable row level security;
revoke all on public.owner_statements from public, anon, authenticated;
grant select on public.owner_statements to authenticated;

-- يقرأها من يرى كل العقارات: المدير، والمحاسب والمشاهد غير المحدَّدين بعقارات
drop policy if exists ownst_select on public.owner_statements;
create policy ownst_select on public.owner_statements for select to authenticated using (
  org_id = any ((select private.read_all_orgs())::uuid[])
  or org_id = any ((select private.wide_orgs('{accountant,viewer}'))::uuid[])
);

create or replace function public.owner_statement_issue(p_org uuid, p_id text, p_key text, p_owner text, p_month text, p_ver int, p_data jsonb, p_reason text) returns int
language plpgsql security definer set search_path = '' as $$
declare v int; r text := btrim(coalesce(p_reason, ''));
begin
  if not (private.org_writable(p_org) and (coalesce(private.my_role(p_org), '') = 'manager' or coalesce(private.support_level(p_org) in ('edit','full'), false))) then
    raise exception 'كشف المالك يصدره المدير فقط' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('ownst:' || p_org::text || ':' || coalesce(p_key, '') || ':' || coalesce(p_month, ''), 0));
  -- الإرسال المعاد بعد ضياع رد الخادم
  select s.ver into v from public.owner_statements s where s.org_id = p_org and s.id = p_id;
  if v is not null then return v; end if;
  select coalesce(max(s.ver), 0) + 1 into v from public.owner_statements s where s.org_id = p_org and s.owner_key = p_key and s.month = p_month;
  if p_ver is distinct from v then raise exception 'صدرت نسخة أخرى من جهاز آخر. حدّث الصفحة ثم أعد المحاولة' using errcode = '40001'; end if;
  if v > 1 and r = '' then raise exception 'اكتب سبب إعادة الإصدار' using errcode = '22023'; end if;
  insert into public.owner_statements(org_id, id, owner_key, owner_name, month, ver, reason, data, by_id, by_name)
    values (p_org, p_id, p_key, p_owner, p_month, v, r, p_data, auth.uid(), coalesce((select full_name from public.profiles where id = auth.uid()), ''));
  insert into public.audit_log(org_id, user_id, action, table_name) values (p_org, auth.uid(), case when v > 1 then 'owner_statement_reissue' else 'owner_statement_issue' end, 'owner_statements');
  return v;
end $$;
revoke execute on function public.owner_statement_issue(uuid, text, text, text, text, int, jsonb, text) from public, anon;
grant execute on function public.owner_statement_issue(uuid, text, text, text, text, int, jsonb, text) to authenticated;

-- نسبة العمولة (print_cfg.own) ورسوم الارتجاع (chqFee) لا يغيّرهما غير المدير، وغرامة التأخير من دالتها. وباقي الإعدادات كما كانت
create or replace function public.set_org_print(p_org uuid, p_cfg jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare boss boolean := coalesce(private.my_role(p_org), '') = 'manager' or coalesce(private.support_level(p_org) in ('edit','full'), false);
begin
  if not private.can_op(p_org, 'settings.edit') and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_cfg is not null and (jsonb_typeof(p_cfg) <> 'object' or length(p_cfg::text) > 20000) then raise exception 'invalid print settings'; end if;
  update public.organizations set print_cfg = nullif(
      (coalesce(p_cfg, '{}') - 'fee' - case when boss then '' else 'chqFee' end - case when boss then '' else 'own' end)
      || case when print_cfg ? 'fee' then jsonb_build_object('fee', print_cfg -> 'fee') else '{}' end
      || case when not boss and print_cfg ? 'chqFee' then jsonb_build_object('chqFee', print_cfg -> 'chqFee') else '{}' end
      || case when not boss and print_cfg ? 'own' then jsonb_build_object('own', print_cfg -> 'own') else '{}' end, '{}')
    where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_print', 'organizations', p_org);
end $$;

select 'تم تطبيق ملف 061 بنجاح' as "النتيجة",
  (select relrowsecurity from pg_class where oid = 'public.owner_statements'::regclass) as "rls_ok",
  not has_table_privilege('authenticated', 'public.owner_statements', 'insert') and not has_table_privilege('authenticated', 'public.owner_statements', 'update') and not has_table_privilege('authenticated', 'public.owner_statements', 'delete') as "append_only_ok";


-- ############################################################################
-- من الملف: 062_vendors_approvals.sql
-- ############################################################################

-- 062 (0.99.0، 30-12-2026): سجل الموردين واعتماد المصروفات (النقطة 26، الأمر الأول)
-- 1) نوعان جديدان من السجلات: vendors (مورد أو منفذ) وapr (طلب اعتماد مصروف). وخانة المورد في السند وطلب الصيانة.
-- 2) علامة «المالك» على حساب مدير واحد (يحددها صاحب النظام)، وحد الاعتماد لحساب الإدارة (يغيّره المالك وحده).
-- 3) فوق الحد لا يُسجَّل سند صرف إلا بطلب معتمد. ومن يطلب لا يعتمد طلبه، وطلب المدير يعتمده المالك، وطلب المالك «اعتماد ذاتي» في سجل التدقيق.
-- 4) منع التجزئة: سندات المورد نفسه في اليوم نفسه تُجمع في حساب الحد.
-- شغّله في SQL Editor بعد 061 وقبل رفع الموقع 0.99.0. لا يغيّر أي سجل ولا أي مبلغ، والحد يبدأ متوقفاً. وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

-- ===== 1) النوعان وخاناتهما =====
alter table public.records drop constraint if exists records_col_check;
alter table public.records add constraint records_col_check check (col in ('props','units','tenants','leases','txns','maint','docs','vendors','apr'));
insert into private.rec_sizes values ('vendors','مورد',10240), ('apr','طلب اعتماد',10240) on conflict (col) do update set title = excluded.title, max_bytes = excluded.max_bytes;
insert into private.rec_modes(col, ord, mode) values ('vendors', 8, 'reject'), ('apr', 9, 'reject') on conflict (col) do nothing;

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link)
  select c.col, f.path, f.title, f.kind, f.req, f.vals, f.lo, f.hi, f.len, f.link
  from unnest('{vendors,apr}'::text[]) c(col) join private.rec_fields f on f.col = 'tenants' and (f.path in ('id','demo') or f.path like 'created%' or f.path like 'void%')
on conflict (col, path) do nothing;

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link) values
 ('vendors','name','اسم المورد','text',true,null,null,null,160,null),
 ('vendors','activity','النشاط أو الحرفة','text',false,null,null,null,120,null),
 ('vendors','phone','الجوال','text',false,null,null,null,30,null),
 ('vendors','pay','بيانات الدفع','text',false,null,null,null,500,null),
 ('vendors','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('vendors','aliases','أسماء قديمة','arr',false,null,null,null,null,null),
 ('vendors','void.into','دُمج في','id',false,null,null,null,64,'vendors'),
 ('apr','status','حالة الطلب','text',true,'{pending,approved,rejected,cancelled}',null,null,null,null),
 ('apr','date','التاريخ','date',true,null,null,null,null,null),
 ('apr','amount','المبلغ','num',true,null,0,1000000000,null,null),
 ('apr','method','طريقة الدفع','text',false,null,null,null,40,null),
 ('apr','propId','العقار','id',true,null,null,null,64,'props'),
 ('apr','unitId','الوحدة','id',false,null,null,null,64,'units'),
 ('apr','leaseId','العقد','id',false,null,null,null,64,'leases'),
 ('apr','tenantId','المستأجر','id',false,null,null,null,64,'tenants'),
 ('apr','vendorId','المورد','id',false,null,null,null,64,'vendors'),
 ('apr','payee','المستفيد','text',false,null,null,null,160,null),
 ('apr','note','البيان','text',false,null,null,null,2000,null),
 ('apr','ref','المرجع أو رقم الشيك','text',false,null,null,null,80,null),
 ('apr','bank','البنك','text',false,null,null,null,80,null),
 ('apr','ck','مفتاح منع التكرار','text',false,null,null,null,200,null),
 ('apr','maintId','طلب الصيانة','id',false,null,null,null,64,null),
 ('apr','reason','سبب الرفض','text',false,null,null,null,500,null),
 ('apr','self','اعتماد ذاتي','flag',false,null,null,null,null,null),
 ('apr','reqRole','دور الطالب','text',false,null,null,null,20,null),
 ('apr','dec','القرار','obj',false,null,null,null,null,null),
 ('apr','dec.by','صاحب القرار','text',false,null,null,null,120,null),
 ('apr','dec.byId','معرّف صاحب القرار','id',false,null,null,null,64,null),
 ('apr','dec.at','وقت القرار','stamp',false,null,null,null,null,null),
 ('txns','vendorId','المورد','id',false,null,null,null,64,'vendors'),
 ('txns','apr','طلب الاعتماد','id',false,null,null,null,64,'apr'),
 ('maint','vendorId','المورد','id',false,null,null,null,64,'vendors')
on conflict (col, path) do nothing;
-- تصنيف الطلب بقيم السند نفسها، وتأكيدات المبلغ الغريب تنتقل مع الطلب إلى سنده
insert into private.rec_fields(col, path, title, kind, req, vals) select 'apr', 'cat', 'التصنيف', 'text', true, f.vals from private.rec_fields f where f.col = 'txns' and f.path = 'cat'
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link)
  select 'apr', f.path, f.title, f.kind, f.req, f.vals, f.lo, f.hi, f.len, f.link from private.rec_fields f where f.col = 'txns' and f.path like 'oddOk%'
on conflict (col, path) do nothing;

create unique index if not exists records_txn_apr on public.records (org_id, (data->>'apr'))
  where col = 'txns' and coalesce(data->>'apr', '') <> '' and coalesce(data->>'void', '') in ('', 'false');
create index if not exists records_txn_vendor on public.records (org_id, (data->>'vendorId')) where col in ('txns','apr');

-- ===== 2) المالك والحد =====
alter table public.memberships add column if not exists is_owner boolean not null default false;
create unique index if not exists memberships_one_owner on public.memberships (org_id) where is_owner;
alter table public.organizations add column if not exists apr_limit numeric check (apr_limit is null or apr_limit > 0);

-- المالك: صاحب العلامة وهو مدير مفعّل، وإلا المدير الوحيد
create or replace function private.org_owner(p_org uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select m.user_id from public.memberships m where m.org_id = p_org and m.is_owner and m.active and m.role = 'manager'),
    (select min(m.user_id::text)::uuid from public.memberships m where m.org_id = p_org and m.active and m.role = 'manager' having count(*) = 1))
$$;
revoke execute on function private.org_owner(uuid) from public, anon, authenticated;

create or replace function public.apr_cfg(p_org uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when (select m.id from private.my_membership(p_org) m) is null and private.support_level(p_org) is null then null else
    (select jsonb_build_object('limit', o.apr_limit, 'owner', private.org_owner(o.id),
       'ownerName', (select p.full_name from public.profiles p where p.id = private.org_owner(o.id))) from public.organizations o where o.id = p_org) end
$$;
revoke execute on function public.apr_cfg(uuid) from public, anon;
grant execute on function public.apr_cfg(uuid) to authenticated;

create or replace function public.set_apr_limit(p_org uuid, p_limit numeric) returns numeric
language plpgsql security definer set search_path = '' as $$
declare w uuid := private.org_owner(p_org); v numeric := round(p_limit, 3);
begin
  if auth.uid() is not null and private.is_super_admin() is not true and (w is distinct from auth.uid() or not private.org_writable(p_org)) then
    raise exception 'حد الاعتماد يغيّره مالك حساب الإدارة وحده' using errcode = '42501'; end if;
  if v is not null and (v <= 0 or v > 1000000000) then raise exception 'اكتب مبلغاً أكبر من صفر، أو اتركه فارغاً لإيقاف الاعتماد' using errcode = '22023'; end if;
  -- المالك الضمني (المدير الوحيد) يُثبَّت، فلا ينتقل لمدير يُضاف بعده
  if w is not null then update public.memberships set is_owner = true where org_id = p_org and user_id = w and not is_owner
    and not exists (select 1 from public.memberships x where x.org_id = p_org and x.is_owner); end if;
  update public.organizations set apr_limit = v where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_apr_limit', 'organizations', p_org);
  return v;
end $$;
revoke execute on function public.set_apr_limit(uuid, numeric) from public, anon;
grant execute on function public.set_apr_limit(uuid, numeric) to authenticated;

-- لصاحب النظام عند الاسترداد: مدراء الحساب ومن منهم المالك
create or replace function public.org_managers(p_org uuid) returns table(user_id uuid, name text, active boolean, owner boolean)
language sql stable security definer set search_path = '' as $$
  select m.user_id, coalesce(p.full_name, ''), m.active, coalesce(m.user_id = private.org_owner(p_org), false)
  from public.memberships m left join public.profiles p on p.id = m.user_id
  where m.org_id = p_org and m.role = 'manager' and private.is_super_admin() order by 2
$$;
revoke execute on function public.org_managers(uuid) from public, anon;
grant execute on function public.org_managers(uuid) to authenticated;

-- النقل بيد المالك الحالي وحده. وصاحب النظام يعيّن فقط إن لم يبقَ مالك مفعّل
create or replace function public.set_org_owner(p_org uuid, p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare w uuid;
begin
  perform 1 from public.organizations o where o.id = p_org for no key update;
  w := private.org_owner(p_org);
  if auth.uid() is not null and w is distinct from auth.uid() and not (w is null and private.is_super_admin() is true) then
    raise exception 'ملكية حساب الإدارة ينقلها مالكه الحالي وحده' using errcode = '42501'; end if;
  if not exists (select 1 from public.memberships m where m.org_id = p_org and m.user_id = p_user and m.active and m.role = 'manager') then
    raise exception 'المالك حساب مدير مفعّل في حساب الإدارة هذا' using errcode = '22023'; end if;
  update public.memberships set is_owner = false where org_id = p_org and is_owner and user_id <> p_user;
  update public.memberships set is_owner = true where org_id = p_org and user_id = p_user;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_org_owner', 'memberships', p_user);
end $$;
revoke execute on function public.set_org_owner(uuid, uuid) from public, anon;
grant execute on function public.set_org_owner(uuid, uuid) to authenticated;

create or replace function public.orgs_no_owner() returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(o.id), '{}') from public.organizations o
  where private.is_super_admin() and private.org_owner(o.id) is null
    and exists (select 1 from public.memberships m where m.org_id = o.id and m.active and m.role = 'manager')
$$;
revoke execute on function public.orgs_no_owner() from public, anon;
grant execute on function public.orgs_no_owner() to authenticated;

-- المدير الوحيد مالك تلقائياً وتبقى العلامة معه
create or replace function private.owner_fix() returns trigger
language plpgsql security definer set search_path = '' as $$
declare o uuid := case when tg_op = 'DELETE' then old.org_id else new.org_id end; only_one uuid;
begin
  if not exists (select 1 from public.organizations g where g.id = o)
     or exists (select 1 from public.memberships m where m.org_id = o and m.is_owner and m.active and m.role = 'manager') then return null; end if;
  select min(m.user_id::text)::uuid into only_one from public.memberships m where m.org_id = o and m.active and m.role = 'manager' having count(*) = 1;
  if only_one is null then return null; end if;
  update public.memberships set is_owner = false where org_id = o and is_owner;
  update public.memberships set is_owner = true where org_id = o and user_id = only_one;
  return null;
end $$;
revoke execute on function private.owner_fix() from public, anon, authenticated;
drop trigger if exists owner_fix on public.memberships;
create trigger owner_fix after insert or update or delete on public.memberships for each row execute function private.owner_fix();

-- الحسابات القائمة: أقدم مدير مفعّل
update public.memberships set is_owner = true where id in (
  select distinct on (m.org_id) m.id from public.memberships m
  where m.active and m.role = 'manager' and not exists (select 1 from public.memberships x where x.org_id = m.org_id and x.is_owner)
  order by m.org_id, m.created_at, m.user_id);

-- مدير آخر لا يغيّر دور المالك ولا يوقفه ولا يزيله، وإلا صار هو المالك وتخطى الاعتماد
create or replace function private.owner_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.is_owner and old.active and old.role = 'manager' and auth.uid() is not null and auth.uid() <> old.user_id and private.is_super_admin() is not true
     and (tg_op = 'DELETE' or new.role <> old.role or new.active is distinct from old.active or not new.is_owner) then
    -- حذف حساب الإدارة أو المستخدم كله ليس من هذا الباب
    if exists (select 1 from public.organizations o where o.id = old.org_id) then
      raise exception 'مالك حساب الإدارة لا يغيّر دوره ولا يوقفه ولا يزيله مدير آخر' using errcode = '42501'; end if;
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
revoke execute on function private.owner_guard() from public, anon, authenticated;
drop trigger if exists owner_guard on public.memberships;
create trigger owner_guard before update or delete on public.memberships for each row execute function private.owner_guard();

-- ===== 3) من يرى ومن يكتب =====
create or replace function private.role_orgs(roles text[]) returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(m.org_id), '{}') from public.memberships m join public.organizations o on o.id = m.org_id
  where m.user_id = auth.uid() and m.active and o.status <> 'suspended' and m.role = any(roles)
$$;
revoke execute on function private.role_orgs(text[]) from public, anon;
grant execute on function private.role_orgs(text[]) to authenticated;

-- الموردون سجل حساب الإدارة كلها (بلا عقار). وطلب الاعتماد يتبع عقاره، ودور الصيانة يرى طلباته هو
drop policy if exists rec_select_vendor on public.records;
create policy rec_select_vendor on public.records for select to authenticated using (
  (col = 'vendors' and org_id = any ((select private.role_orgs('{accountant,viewer,maint}'))::uuid[]))
  or (col = 'apr' and org_id = any ((select private.role_orgs('{maint}'))::uuid[]) and data -> 'created' ->> 'byId' = (select auth.uid())::text)
);
create or replace function private.rec_read(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.support_level(org) is not null or coalesce((select case
      when m.role = 'manager' then true
      when c = 'vendors' then m.role in ('accountant','viewer','maint')
      when m.role in ('accountant','viewer') then private.sees_prop(m, prop) and (c not in ('maint','docs') or private.op_ok(m, c || '.view'))
      when m.role = 'maint' then c in ('props','units','maint','txns','apr') and private.sees_prop(m, prop)
      when m.role = 'guard' then c not in ('tenants','apr') and private.sees_prop(m, prop)
      else false end
    from private.my_membership(org) m), false)
$$;

-- الموردون وطلبات الاعتماد من قسم السندات في جدول الصلاحيات، ولدور الصيانة من الصيانة
create or replace function private.op_sec(c text) returns text
language sql immutable set search_path = '' as $$
  select case when c in ('props','units') then 'props' when c in ('tenants','leases') then 'people' when c in ('vendors','apr') then 'txns' else c end
$$;
create or replace function private.op_any(m public.memberships, c text) returns boolean
language plpgsql immutable set search_path = '' as $$
declare s text := case when m.role = 'guard' and c = 'docs' then 'txns' when m.role = 'maint' and c in ('txns','vendors','apr') then 'maint' else private.op_sec(c) end;
begin
  return private.op_ok(m, s || '.edit') or private.op_ok(m, s || '.create') or private.op_ok(m, s || '.void');
end $$;
do $$
declare d text; o constant text := 'case when m.role = ''guard'' and new.col = ''docs'' then ''txns'' when m.role = ''maint'' and new.col = ''txns'' then ''maint''';
begin
  d := pg_get_functiondef('private.rec_ops_guard()'::regprocedure);
  if position('new.col in (''txns'',''vendors'',''apr'')' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception '062: لم يُعثر على قسم الصيانة في rec_ops_guard. لم يتغير شيء'; end if;
  execute replace(d, o, 'case when m.role = ''guard'' and new.col = ''docs'' then ''txns'' when m.role = ''maint'' and new.col in (''txns'',''vendors'',''apr'') then ''maint''');
end $$;

create or replace function private.rec_write(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) in ('edit','full'), false) or coalesce((select case
      when m.role = 'manager' then true
      when m.role in ('accountant','viewer','maint') and c = 'vendors' then private.op_any(m, c)
      when m.role in ('accountant','viewer','maint','guard') then c <> 'vendors' and not (m.role = 'guard' and c = 'apr') and private.op_any(m, c) and (c = 'tenants' or private.sees_prop(m, prop))
      else false end
    from private.my_membership(org) m), false))
$$;
do $$
declare d text; o constant text := '-- من يرى كل العقارات تكفيه فحوص الروابط';
begin
  d := pg_get_functiondef('private.rec_scope_guard()'::regprocedure);
  if position('new.col = ''vendors''' in d) > 0 then return; end if;
  if position(o in d) = 0 or position('when ''maint'' then ''{unitId}''' in d) = 0 then raise exception '062: لم يُعثر على مواضع rec_scope_guard. لم يتغير شيء'; end if;
  d := replace(d, o, 'if new.col = ''vendors'' then return new; end if;' || chr(10) || '  ' || o);
  execute replace(d, 'when ''maint'' then ''{unitId}''', 'when ''maint'' then ''{unitId}'' when ''apr'' then ''{unitId}''');
end $$;

-- ===== 4) طلب الاعتماد وسند الصرف =====
create or replace function private.apr_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare nw jsonb := new.data; od jsonb; me uuid := auth.uid(); w uuid; rl text; rq text; st jsonb;
begin
  if jsonb_typeof(nw) is distinct from 'object' then return new; end if;
  if tg_op = 'UPDATE' then od := old.data; if nw = od then return new; end if;
  elsif private.demo_new(new.org_id, nw) or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  w := private.org_owner(new.org_id);
  rl := coalesce(private.my_role(new.org_id), '');
  st := jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = me), ''), 'byId', me::text,
    'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  if coalesce(nw -> 'void', 'null') <> 'null' and not coalesce(od ? 'demo', false) then raise exception 'طلب الاعتماد لا يُحذف: يُلغى أو يُرفض' using errcode = '42501'; end if;

  if tg_op = 'INSERT' then
    if coalesce(private.push_num(nw->>'amount'), 0) <= 0 then raise exception 'مبلغ الطلب أكبر من صفر' using errcode = '23514'; end if;
    nw := (nw - '{dec,self,reason}'::text[]) || jsonb_build_object('reqRole', rl);
    if nw->>'status' = 'approved' then
      if me is null or me is distinct from w then raise exception 'من يطلب لا يعتمد طلبه' using errcode = '42501'; end if;
      nw := nw || jsonb_build_object('self', 1, 'dec', st);
      insert into public.audit_log(org_id, user_id, action, table_name) values (new.org_id, me, 'apr_self_approve', 'apr');
    elsif nw->>'status' is distinct from 'pending' then
      raise exception 'الطلب الجديد يبدأ بانتظار الاعتماد' using errcode = '23514';
    end if;
    new.data := nw; return new;
  end if;

  if od ? 'demo' then return new; end if;
  if od->>'status' <> 'pending' then raise exception 'صدر القرار في هذا الطلب ولا يتغير' using errcode = '42501'; end if;
  if (nw - '{status,reason,dec,self}'::text[]) is distinct from (od - '{status,reason,dec,self}'::text[]) then
    raise exception 'بيانات الطلب لا تُعدَّل: ألغه وأرسل طلباً جديداً' using errcode = '42501'; end if;
  rq := od -> 'created' ->> 'byId';
  if nw->>'status' = 'cancelled' then
    if me::text is distinct from rq and rl <> 'manager' then raise exception 'يلغي الطلب صاحبه أو المدير' using errcode = '42501'; end if;
  elsif nw->>'status' in ('approved','rejected') then
    if rl <> 'manager' then raise exception 'الاعتماد والرفض للمدير أو المالك' using errcode = '42501'; end if;
    if me is distinct from w then
      if me::text = rq then raise exception 'من يطلب لا يعتمد طلبه' using errcode = '42501'; end if;
      if exists (select 1 from public.memberships m where m.org_id = new.org_id and m.user_id::text = rq and m.role = 'manager') or od->>'reqRole' = 'manager' then
        raise exception 'طلب المدير ينتظر المالك' using errcode = '42501'; end if;
    end if;
    if nw->>'status' = 'rejected' and btrim(coalesce(nw->>'reason', '')) = '' then raise exception 'اكتب سبب الرفض' using errcode = '23514'; end if;
  else
    raise exception 'حالة غير معروفة' using errcode = '23514';
  end if;
  nw := (nw - 'self') || jsonb_build_object('dec', st) || case when nw->>'status' = 'approved' and me::text = rq then '{"self":1}'::jsonb else '{}' end;
  insert into public.audit_log(org_id, user_id, action, table_name) values (new.org_id, me,
    case when nw ? 'self' then 'apr_self_approve' else 'apr_' || (nw->>'status') end, 'apr');
  new.data := nw; return new;
end $$;
revoke execute on function private.apr_guard() from public, anon, authenticated;
drop trigger if exists a5_rec_apr on public.records;
create trigger a5_rec_apr before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col = 'apr') execute function private.apr_guard();

-- ما صُرف للمورد في اليوم نفسه بلا اعتماد، مع طلباته المنتظرة. «اليوم نفسه» = تاريخ السند أو يوم تسجيله
create or replace function private.apr_day(p_org uuid, p_vendor text, p_payee text, p_date text, p_skip text) returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(private.push_num(r.data->>'amount')), 0) from public.records r
  where r.org_id = p_org and r.col in ('txns','apr') and r.id <> coalesce(p_skip, '')
    and coalesce(r.data->>'void', '') in ('', 'false') and not r.data ? 'demo'
    and case when r.col = 'apr' then r.data->>'status' = 'pending'
          else r.data->>'kind' = 'out' and coalesce(r.data->>'apr', '') = '' and not (r.data->>'cat' in ('رد تأمين','رد عربون','رد مدفوع مقدماً') and coalesce(r.data->>'leaseId', '') <> '') end
    and case when coalesce(p_vendor, '') <> '' then r.data->>'vendorId' = p_vendor
          else coalesce(r.data->>'vendorId', '') = '' and btrim(coalesce(r.data->>'payee', '')) = btrim(coalesce(p_payee, '')) and btrim(coalesce(p_payee, '')) <> '' end
    and (r.data->>'date' = p_date
      or case when pg_input_is_valid(r.data->'created'->>'at', 'timestamptz') then ((r.data->'created'->>'at')::timestamptz at time zone 'Asia/Kuwait')::date = (now() at time zone 'Asia/Kuwait')::date else false end)
$$;
revoke execute on function private.apr_day(uuid, text, text, text, text) from public, anon, authenticated;

create or replace function public.apr_day_total(p_org uuid, p_vendor text, p_payee text, p_date text) returns numeric
language sql stable security definer set search_path = '' as $$
  select case when private.can_op(p_org, 'txns.create') or private.can_op(p_org, 'maint.edit') then private.apr_day(p_org, p_vendor, p_payee, p_date, '') end
$$;
revoke execute on function public.apr_day_total(uuid, text, text, text) from public, anon;
grant execute on function public.apr_day_total(uuid, text, text, text) to authenticated;

create or replace function private.spend_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare nw jsonb := new.data; od jsonb; lim numeric; a numeric; q jsonb; k text;
begin
  if jsonb_typeof(nw) is distinct from 'object' or nw->>'kind' is distinct from 'out' or coalesce(nw->>'void', '') not in ('', 'false') then return new; end if;
  if tg_op = 'UPDATE' then
    od := old.data;
    -- لا يُفحص إلا ما يغيّر الحساب: المبلغ والنوع والتصنيف والمورد والمستفيد والتاريخ والاعتماد وإرجاع الملغى
    if (select bool_and(nw->>f is not distinct from od->>f) from unnest('{kind,amount,cat,vendorId,payee,date,leaseId,apr,void}'::text[]) f) then return new; end if;
    if od ? 'demo' then return new; end if;
  elsif private.demo_new(new.org_id, nw) or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  a := coalesce(private.push_num(nw->>'amount'), 0);
  k := coalesce(nw->>'apr', '');
  if k <> '' then
    select r.data into q from public.records r where r.org_id = new.org_id and r.col = 'apr' and r.id = k;
    if q is null or q->>'status' <> 'approved' or private.push_num(q->>'amount') <> a or coalesce(q->>'vendorId', '') <> coalesce(nw->>'vendorId', '')
       or q->>'cat' is distinct from nw->>'cat' or q->>'propId' is distinct from nw->>'propId' then
      raise exception 'سند الصرف لا يطابق طلباً معتمداً' using errcode = '23514', detail = 'state'; end if;
    return new;
  end if;
  if tg_op = 'UPDATE' and coalesce(od->>'apr', '') <> '' then raise exception 'سند معتمد لا يُفصل عن طلبه' using errcode = '23514', detail = 'state'; end if;
  select o.apr_limit into lim from public.organizations o where o.id = new.org_id;
  if lim is null then return new; end if;
  -- رد المبالغ للمستأجر على عقده ليس مصروفاً
  if nw->>'cat' in ('رد تأمين','رد عربون','رد مدفوع مقدماً') and exists (select 1 from public.records l where l.org_id = new.org_id and l.col = 'leases' and l.id = nw->>'leaseId') then return new; end if;
  if coalesce(nw->>'vendorId', '') = '' and nw->>'cat' is distinct from 'عمولة' then
    raise exception 'مع تشغيل حد الاعتماد يُختار المورد من السجل. حدّث الصفحة' using errcode = '23514', detail = 'state'; end if;
  perform pg_advisory_xact_lock(hashtextextended('spend:' || new.org_id::text || ':' || coalesce(nullif(nw->>'vendorId', ''), nw->>'payee', ''), 0));
  if a + private.apr_day(new.org_id, nw->>'vendorId', nw->>'payee', nw->>'date', new.id) > lim then
    raise exception 'المبلغ (مع ما سُجل لهذا المورد اليوم) فوق حد الاعتماد: يلزم طلب اعتماد' using errcode = '23514', detail = 'state'; end if;
  return new;
end $$;
revoke execute on function private.spend_guard() from public, anon, authenticated;
drop trigger if exists a5_rec_spend on public.records;
create trigger a5_rec_spend before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col = 'txns') execute function private.spend_guard();

-- ===== 5) إشعار المعتمِدين بطلب جديد =====
alter table public.account_push alter column events set default array['late','end','mnt','apr'];
update public.account_push a set events = a.events || array['apr']
  where not 'apr' = any(a.events) and a.events <> '{}' and exists (select 1 from public.memberships m where m.user_id = a.user_id and m.role = 'manager');

create or replace function private.push_apr() returns trigger language plpgsql security definer set search_path = '' as $$
declare g record;
begin
  if not exists (select 1 from n where n.col = 'apr') then return null; end if;
  begin
    for g in select n.org_id org, n.id, n.data d, n.prop_id pid, private.org_owner(n.org_id) w from n where n.col = 'apr' and n.data->>'status' = 'pending' loop
      insert into public.push_queue(user_id, kind, title, body, ref)
      select m.user_id, 'apr', 'طلب اعتماد مصروف', concat_ws(' · ', nullif(g.d->>'payee', ''), nullif(g.d->>'cat', ''), (select p.data->>'name' from public.records p where p.org_id = g.org and p.col = 'props' and p.id = g.pid)), 'apr:' || g.org || ':' || g.id
      from public.memberships m
      where m.org_id = g.org and m.active and m.role = 'manager' and m.user_id::text is distinct from g.d->'created'->>'byId'
        and (m.user_id = g.w or g.d->>'reqRole' is distinct from 'manager')
        and exists (select 1 from public.account_push a join auth.sessions s on s.id = a.session_id where a.user_id = m.user_id and 'apr' = any(a.events))
      on conflict do nothing;
    end loop;
  exception when others then raise warning 'push_apr: %', sqlerrm; end;
  return null;
end $$;
revoke execute on function private.push_apr() from public, anon, authenticated;
drop trigger if exists push_apr_t on public.records;
create trigger push_apr_t after insert on public.records referencing new table as n for each statement execute function private.push_apr();

notify pgrst, 'reload schema';

select 'تم تطبيق ملف 062 بنجاح' as "النتيجة",
  (select count(*) from pg_trigger where tgname in ('a5_rec_apr','a5_rec_spend','push_apr_t','owner_guard','owner_fix')) = 5 as "الحماية",
  (select count(*) from private.rec_fields where col in ('vendors','apr')) > 30 as "الخانات",
  (select count(*) from public.organizations where apr_limit is not null) = 0 as "الحد متوقف";


-- ############################################################################
-- من الملف: 063_apr_payee.sql
-- ############################################################################

-- 063 (0.101.2، 31-12-2026): سند الصرف المعتمد يذهب إلى المستفيد المذكور في الطلب نفسه
-- كان السند يُطابَق مع طلبه بالمبلغ والمورد والتصنيف والعقار، ولا يُقارن اسم المستفيد،
-- فيمكن (بطلب مباشر للقاعدة، لا من الشاشة) اعتماد صرف لشخص ثم تسجيل سنده باسم غيره.
-- شغّله في SQL Editor بعد 062. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

create or replace function private.spend_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare nw jsonb := new.data; od jsonb; lim numeric; a numeric; q jsonb; k text;
begin
  if jsonb_typeof(nw) is distinct from 'object' or nw->>'kind' is distinct from 'out' or coalesce(nw->>'void', '') not in ('', 'false') then return new; end if;
  if tg_op = 'UPDATE' then
    od := old.data;
    -- لا يُفحص إلا ما يغيّر الحساب: المبلغ والنوع والتصنيف والمورد والمستفيد والتاريخ والاعتماد وإرجاع الملغى
    if (select bool_and(nw->>f is not distinct from od->>f) from unnest('{kind,amount,cat,vendorId,payee,date,leaseId,apr,void}'::text[]) f) then return new; end if;
    if od ? 'demo' then return new; end if;
  elsif private.demo_new(new.org_id, nw) or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  a := coalesce(private.push_num(nw->>'amount'), 0);
  k := coalesce(nw->>'apr', '');
  if k <> '' then
    select r.data into q from public.records r where r.org_id = new.org_id and r.col = 'apr' and r.id = k;
    if q is null or q->>'status' <> 'approved' or private.push_num(q->>'amount') <> a or coalesce(q->>'vendorId', '') <> coalesce(nw->>'vendorId', '')
       or q->>'cat' is distinct from nw->>'cat' or q->>'propId' is distinct from nw->>'propId'
       or btrim(coalesce(q->>'payee', '')) <> btrim(coalesce(nw->>'payee', '')) then
      raise exception 'سند الصرف لا يطابق طلباً معتمداً' using errcode = '23514', detail = 'state'; end if;
    return new;
  end if;
  if tg_op = 'UPDATE' and coalesce(od->>'apr', '') <> '' then raise exception 'سند معتمد لا يُفصل عن طلبه' using errcode = '23514', detail = 'state'; end if;
  select o.apr_limit into lim from public.organizations o where o.id = new.org_id;
  if lim is null then return new; end if;
  -- رد المبالغ للمستأجر على عقده ليس مصروفاً
  if nw->>'cat' in ('رد تأمين','رد عربون','رد مدفوع مقدماً') and exists (select 1 from public.records l where l.org_id = new.org_id and l.col = 'leases' and l.id = nw->>'leaseId') then return new; end if;
  if coalesce(nw->>'vendorId', '') = '' and nw->>'cat' is distinct from 'عمولة' then
    raise exception 'مع تشغيل حد الاعتماد يُختار المورد من السجل. حدّث الصفحة' using errcode = '23514', detail = 'state'; end if;
  perform pg_advisory_xact_lock(hashtextextended('spend:' || new.org_id::text || ':' || coalesce(nullif(nw->>'vendorId', ''), nw->>'payee', ''), 0));
  if a + private.apr_day(new.org_id, nw->>'vendorId', nw->>'payee', nw->>'date', new.id) > lim then
    raise exception 'المبلغ (مع ما سُجل لهذا المورد اليوم) فوق حد الاعتماد: يلزم طلب اعتماد' using errcode = '23514', detail = 'state'; end if;
  return new;
end $$;
revoke execute on function private.spend_guard() from public, anon, authenticated;

select 'تم تطبيق ملف 063 بنجاح' as "النتيجة",
  position('q->>''payee''' in pg_get_functiondef('private.spend_guard()'::regprocedure)) > 0 as "مطابقة المستفيد";


-- ############################################################################
-- من الملف: 064_maint_full.sql
-- ############################################################################

-- 064 (0.109.0، 31-12-2026): طلبات الصيانة كاملة (النقطة 27): أولوية وموعد مستهدف ومسؤول وصور قبل وبعد.
-- شغّله في SQL Editor بعد 063. لا يعدّل أي سجل موجود، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

-- ===== 1) الخانات الجديدة في مخطط السجلات =====
insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link) values
 ('maint','pri','الأولوية','text',false,'{urgent,high,normal,low}',null,null,null,null),
 ('maint','due','الموعد المستهدف','date',false,null,null,null,null,null),
 ('maint','asg','الموظف المسؤول','id',false,null,null,null,64,null),
 ('maint','asgName','اسم المسؤول','text',false,null,null,null,120,null),
 ('maint','photos','صور الطلب','arr',false,null,null,null,null,null),
 ('maint','chkAfter','أُغلق وصورة «بعد» متاحة','flag',false,null,null,null,null,null)
on conflict (col, path) do nothing;
update private.rec_sizes set max_bytes = 20480 where col = 'maint';

-- ===== 2) الصور في مخزن الملفات فقط، صور لا غير، والمسؤول موظف يرى العقار =====
create or replace function private.maint_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare fs jsonb := new.data -> 'photos'; o jsonb := '[]'; od jsonb := '{}'; f jsonb; a text := coalesce(new.data ->> 'asg', ''); m public.memberships; np text := coalesce(new.data ->> 'propId', '');
begin
  if jsonb_typeof(new.data) is distinct from 'object' then return new; end if;
  if tg_op = 'UPDATE' then od := old.data;
  -- الحفظ upsert: السجل الموجود يُفحص تعديلاً بالمقارنة مع المحفوظ
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  if jsonb_typeof(od -> 'photos') = 'array' then o := od -> 'photos'; end if;
  if coalesce(fs, 'null') = 'null' then fs := '[]'; end if;
  if fs is distinct from o then
    if jsonb_typeof(fs) <> 'array' or exists (select 1 from jsonb_array_elements(fs) e where jsonb_typeof(e) <> 'object') then
      raise exception 'صور الطلب: القائمة غير صحيحة' using errcode = '23514', detail = 'file'; end if;
    -- الإزالة تخفي الصورة (off) ولا تمسحها من السجل
    if exists (select 1 from jsonb_array_elements(o) x where not exists (select 1 from jsonb_array_elements(fs) e where e ->> 'path' = x ->> 'path')) then
      raise exception 'صور الطلب لا تُمسح من السجل، بل تُخفى' using errcode = '23514', detail = 'file'; end if;
    for f in select e from jsonb_array_elements(fs) e loop
      continue when exists (select 1 from jsonb_array_elements(o) x where x ->> 'path' = f ->> 'path' and x -> 'type' is not distinct from f -> 'type' and x -> 'data' is not distinct from f -> 'data' and x -> 'stage' is not distinct from f -> 'stage');
      if coalesce(f -> 'data', 'null') <> 'null' then raise exception 'صور الطلب: الصورة لا تُحفظ داخل السجل' using errcode = '23514', detail = 'file'; end if;
      if not private.doc_path(new.org_id, f ->> 'path') or split_part(f ->> 'path', '/', 3) <> new.id or split_part(f ->> 'path', '/', 4) !~ '^mnt-[A-Za-z0-9_-]+\.(jpg|jpeg|png|webp)$' then
        raise exception 'صور الطلب: مكان الملف ليس في مجلد هذا الطلب' using errcode = '23514', detail = 'file'; end if;
      if coalesce(f ->> 'type', '') not in ('image/jpeg','image/png','image/webp') then raise exception 'صور الطلب: المقبول صور فقط' using errcode = '23514', detail = 'file'; end if;
      if coalesce(f ->> 'stage', '') not in ('before','after') then raise exception 'صور الطلب: نوع الصورة قبل أو بعد' using errcode = '23514', detail = 'file'; end if;
    end loop;
    if exists (select 1 from jsonb_array_elements(fs) e where coalesce(e -> 'off', 'null') in ('null', 'false', '0') group by e ->> 'stage' having count(*) > 5) then
      raise exception 'صور الطلب: أقصى عدد 5 صور قبل و5 بعد' using errcode = '23514', detail = 'file'; end if;
  end if;
  if a <> '' and a is distinct from od ->> 'asg' then
    select * into m from public.memberships x where x.org_id = new.org_id and x.user_id::text = a and x.active and x.role in ('manager','accountant','maint');
    if m.id is null or not (m.role = 'manager' or private.sees_prop(m, np)) then
      raise exception 'المسؤول المختار لا يعمل على هذا العقار' using errcode = '23514', detail = 'ref'; end if;
  end if;
  return new;
end $$;
revoke execute on function private.maint_guard() from public, anon, authenticated;
drop trigger if exists a3_maint_guard on public.records;
create trigger a3_maint_guard before insert or update on public.records for each row when (current_user = 'authenticated' and new.col = 'maint') execute function private.maint_guard();

-- ===== 3) رفع صور الطلب وقراءتها لمن يعمل على الصيانة في العقار (ومنهم دور الصيانة، ولا يرى غيرها من الملفات) =====
create or replace function private.file_add(p text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare a text[] := string_to_array(p, '/'); o uuid;
begin
  if array_length(a, 1) < 4 or not pg_input_is_valid(a[1], 'uuid') then return false; end if;
  o := a[1]::uuid;
  if a[4] like 'mnt-%' then return private.rec_write(o, 'maint', nullif(a[2], '_')); end if;
  return private.rec_write(o, 'docs', nullif(a[2], '_'))
    or (coalesce(private.my_role(o), '') <> 'maint' and private.rec_write(o, 'txns', nullif(a[2], '_')));
end $$;
do $$
declare d text; o constant text := '-- من أُخفيت عنه المستندات';
begin
  d := pg_get_functiondef('private.doc_file_read(text,boolean)'::regprocedure);
  if position('''mnt-%''' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception 'doc_file_read: لم أجد موضع التعديل'; end if;
  execute replace(d, o, 'if a[4] like ''mnt-%'' then return private.sees_prop(m, nullif(a[2], ''_'')) and (own or m.role = ''maint'' or (m.role in (''accountant'',''viewer'') and private.op_ok(m, ''maint.view''))); end if;' || chr(10) || '  ' || o);
end $$;

-- ===== 4) أسماء من يمكن إسناد الطلب إليهم (غير المدير لا يقرأ قائمة الموظفين) =====
create or replace function public.maint_staff(p_org uuid) returns table (user_id uuid, name text, all_props boolean, prop_ids text[])
language plpgsql stable security definer set search_path = '' as $$
declare me public.memberships;
begin
  select * into me from private.my_membership(p_org);
  if private.support_level(p_org) is null and coalesce(me.role in ('manager','accountant','maint','viewer'), false) is not true then
    raise exception 'not allowed' using errcode = '42501'; end if;
  return query
    select m.user_id, coalesce(nullif(p.full_name, ''), 'موظف'), private.sees_all(m),
      -- لا يظهر للمحدود من عقارات غيره إلا ما يشاركه فيه
      array(select x::text from unnest(m.prop_ids) x where me.id is null or private.sees_prop(me, x::text))
    from public.memberships m left join public.profiles p on p.id = m.user_id
    where m.org_id = p_org and m.active and m.role in ('manager','accountant','maint') order by 2;
end $$;
revoke execute on function public.maint_staff(uuid) from public, anon;
grant execute on function public.maint_staff(uuid) to authenticated;

-- ===== 5) إلغاء طلب الصيانة أو أرشفته يلغي طلب اعتماد مصروفه المنتظر =====
create or replace function private.maint_apr_cancel() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.records set data = data || '{"status":"cancelled"}'
    where org_id = new.org_id and col = 'apr' and data ->> 'maintId' = new.id and data ->> 'status' = 'pending';
  return null;
end $$;
revoke execute on function private.maint_apr_cancel() from public, anon, authenticated;
drop trigger if exists maint_apr_cancel on public.records;
create trigger maint_apr_cancel after update on public.records for each row
  when (new.col = 'maint' and coalesce(new.data -> 'void', 'null') <> 'null' and coalesce(old.data -> 'void', 'null') = 'null')
  execute function private.maint_apr_cancel();

-- ===== 6) نقل العقار: الأولوية والموعد ينتقلان مع الطلب المفتوح (لا الصور ولا المسؤول) =====
do $$
declare d text; o constant text := 'array[''title'',''cat'',''status'',''block'',''date'',''demo'']';
begin
  d := pg_get_functiondef('public.transfer_accept(uuid,text,text)'::regprocedure);
  if position('''block'',''date'',''pri''' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception 'transfer_accept: لم أجد موضع التعديل'; end if;
  execute replace(d, o, 'array[''title'',''cat'',''status'',''block'',''date'',''pri'',''due'',''demo'']');
end $$;

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 064 بنجاح' as "النتيجة",
  (select count(*) from pg_trigger where tgname in ('a3_maint_guard','maint_apr_cancel')) = 2 as "الحماية",
  (select count(*) from private.rec_fields where col = 'maint' and path in ('pri','due','asg','asgName','photos','chkAfter')) = 6 as "الخانات",
  position('mnt-' in pg_get_functiondef('private.doc_file_read(text,boolean)'::regprocedure)) > 0 as "قراءة الصور";


-- ############################################################################
-- من الملف: 065_maint_contracts.sql
-- ############################################################################

-- 065 (0.110.0، 1-1-2027): عقود الصيانة بأنواعها وسجل الأصول (النقطة 28).
-- 1) ثلاثة أنواع جديدة من السجلات: assets (أصل في عقار: اسم ونوع) وmctr (عقد صيانة لفترة) وmtypes (أنواع يضيفها المكتب).
-- 2) خانة ربط العقد mcId في طلب الصيانة والمستند وطلب الاعتماد والسند، وخانة الأصل assetId في طلب الصيانة، ورقم القسط mcInst في السند.
-- 3) دور الصيانة يرى العقود وزياراتها بلا قيمتها (دالة mctr_public). الحارس لا يرى العقود.
-- 4) قيمة العقد كلها تُعتمد مرة واحدة إن تجاوزت حد الاعتماد، قبل سند أي قسط. ومجموع أقساطه لا يزيد عن قيمته، وكل قسط سند واحد.
-- شغّله في SQL Editor بعد 064 وقبل رفع الموقع 0.110.0. لا يعدّل أي سجل موجود ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

-- ===== 1) الأنواع وخاناتها =====
alter table public.records drop constraint if exists records_col_check;
alter table public.records add constraint records_col_check check (col in ('props','units','tenants','leases','txns','maint','docs','vendors','apr','assets','mctr','mtypes'));
insert into private.rec_sizes values ('assets','أصل',10240), ('mctr','عقد صيانة',20480), ('mtypes','نوع صيانة',2048) on conflict (col) do update set title = excluded.title, max_bytes = excluded.max_bytes;
insert into private.rec_modes(col, ord, mode) values ('assets', 10, 'reject'), ('mctr', 11, 'reject'), ('mtypes', 12, 'reject') on conflict (col) do nothing;

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link)
  select c.col, f.path, f.title, f.kind, f.req, f.vals, f.lo, f.hi, f.len, f.link
  from unnest('{assets,mctr,mtypes}'::text[]) c(col) join private.rec_fields f on f.col = 'tenants' and (f.path in ('id','demo') or f.path like 'created%' or f.path like 'void%')
on conflict (col, path) do nothing;

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link) values
 ('mtypes','name','اسم النوع','text',true,null,null,null,60,null),
 ('assets','propId','العقار','id',true,null,null,null,64,'props'),
 ('assets','name','اسم الأصل','text',true,null,null,null,120,null),
 ('assets','type','نوع الأصل','text',true,null,null,null,64,null),
 ('mctr','propId','العقار','id',true,null,null,null,64,'props'),
 ('mctr','type','نوع العقد','text',true,null,null,null,64,null),
 ('mctr','vendorId','المورد','id',true,null,null,null,64,'vendors'),
 ('mctr','vendor','اسم المورد','text',false,null,null,null,160,null),
 ('mctr','amount','قيمة العقد','num',true,null,0,1000000000,null,null),
 ('mctr','start','بداية العقد','date',true,null,null,null,null,null),
 ('mctr','end','نهاية العقد','date',true,null,null,null,null,null),
 ('mctr','visits','الزيارات المشمولة','num',false,null,0,10000,null,null),
 ('mctr','incl','ما يشمله','text',false,null,null,null,2000,null),
 ('mctr','excl','ما لا يشمله','text',false,null,null,null,2000,null),
 ('mctr','pay','طريقة الدفع','text',true,'{once,m,q,h}',null,null,null,null),
 ('mctr','warn','التنبيه قبل الانتهاء (يوم)','num',false,null,0,365,null,null),
 ('mctr','assetIds','الأصول المشمولة','arr',false,null,null,null,null,null),
 ('mctr','prevId','الفترة السابقة','id',false,null,null,null,64,'mctr'),
 ('mctr','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('maint','mcId','عقد الصيانة','id',false,null,null,null,64,'mctr'),
 ('maint','assetId','الأصل','id',false,null,null,null,64,'assets'),
 ('docs','mcId','عقد الصيانة','id',false,null,null,null,64,'mctr'),
 ('apr','mcId','عقد الصيانة','id',false,null,null,null,64,'mctr'),
 ('apr','mcInst','رقم قسط العقد','num',false,null,1,600,null,null),
 ('txns','mcId','عقد الصيانة','id',false,null,null,null,64,'mctr'),
 ('txns','mcInst','رقم قسط العقد','num',false,null,1,600,null,null)
on conflict (col, path) do nothing;

-- قسط واحد = سند واحد قائم، والفترة تُجدَّد مرة واحدة
create unique index if not exists records_txn_mc on public.records (org_id, (data->>'mcId'), (data->>'mcInst'))
  where col = 'txns' and coalesce(data->>'mcInst', '') <> '' and coalesce(data->>'void', '') in ('', 'false');
create unique index if not exists records_mctr_prev on public.records (org_id, (data->>'prevId'))
  where col = 'mctr' and coalesce(data->>'prevId', '') <> '' and coalesce(data->>'void', '') in ('', 'false');
create index if not exists records_mc_link on public.records (org_id, (data->>'mcId')) where col in ('txns','apr','maint');

-- ===== 2) القراءة والكتابة =====
drop policy if exists rec_select_mc on public.records;
create policy rec_select_mc on public.records for select to authenticated using (
  (col = 'mtypes' and org_id = any ((select private.role_orgs('{accountant,viewer,maint,guard}'))::uuid[]))
  or (col = 'assets' and (org_id = any ((select private.wide_orgs('{maint}'))::uuid[]) or (org_id::text || '/' || prop_id) = any ((select private.scope_props('{maint}'))::text[])))
);
-- من أُخفيت عنه الصيانة لا يرى عقودها ولا أصولها
drop policy if exists rec_hide_mc on public.records;
create policy rec_hide_mc on public.records as restrictive for select to authenticated using (
  col not in ('assets','mctr') or (org_id::text || '/maint') <> all ((select private.hidden_cols())::text[])
);

create or replace function private.rec_read(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.support_level(org) is not null or coalesce((select case
      when m.role = 'manager' then true
      when c = 'vendors' then m.role in ('accountant','viewer','maint')
      when c = 'mtypes' then m.role in ('accountant','viewer','maint','guard')
      when m.role in ('accountant','viewer') then private.sees_prop(m, prop) and (c not in ('maint','docs','assets','mctr') or private.op_ok(m, case when c = 'docs' then 'docs' else 'maint' end || '.view'))
      when m.role = 'maint' then c in ('props','units','maint','txns','apr','assets') and private.sees_prop(m, prop)
      when m.role = 'guard' then c not in ('tenants','apr','assets','mctr') and private.sees_prop(m, prop)
      else false end
    from private.my_membership(org) m), false)
$$;

create or replace function private.op_sec(c text) returns text
language sql immutable set search_path = '' as $$
  select case when c in ('props','units') then 'props' when c in ('tenants','leases') then 'people' when c in ('vendors','apr') then 'txns' when c in ('assets','mctr','mtypes') then 'maint' else c end
$$;

create or replace function private.rec_write(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) in ('edit','full'), false) or coalesce((select case
      when m.role = 'manager' then true
      when m.role in ('accountant','viewer','maint') and c = 'vendors' then private.op_any(m, c)
      when c = 'mtypes' then m.role = 'accountant' and private.op_any(m, c)
      when c = 'mctr' then m.role = 'accountant' and private.op_any(m, c) and private.sees_prop(m, prop)
      when c = 'assets' then m.role in ('accountant','maint') and private.op_any(m, c) and private.sees_prop(m, prop)
      when m.role in ('accountant','viewer','maint','guard') then c <> 'vendors' and not (m.role = 'guard' and c = 'apr') and private.op_any(m, c) and (c = 'tenants' or private.sees_prop(m, prop))
      else false end
    from private.my_membership(org) m), false))
$$;
do $$
declare d text;
begin
  d := pg_get_functiondef('private.rec_scope_guard()'::regprocedure);
  if position('''vendors'',''mtypes''' in d) > 0 then return; end if;
  if position('if new.col = ''vendors'' then return new; end if;' in d) = 0 then raise exception '065: لم يُعثر على موضع rec_scope_guard. لم يتغير شيء'; end if;
  execute replace(d, 'if new.col = ''vendors'' then return new; end if;', 'if new.col in (''vendors'',''mtypes'') then return new; end if;');
end $$;

-- دمج العقار المكرر: أصوله وعقود صيانته تنتقل معه
do $$
declare d text; o constant text := 'r.col in (''txns'',''maint'',''docs'') and r.data ->> ''propId'' = p_drop';
begin
  d := pg_get_functiondef('private.merge_calc(uuid,text,text,text)'::regprocedure);
  if position('''assets'',''mctr''' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception '065: لم يُعثر على موضع merge_calc. لم يتغير شيء'; end if;
  execute replace(d, o, 'r.col in (''txns'',''maint'',''docs'',''assets'',''mctr'',''apr'') and r.data ->> ''propId'' = p_drop');
end $$;

-- عقود العقارات بلا قيمتها، لدور الصيانة وحده
create or replace function public.mctr_public(p_org uuid) returns table (id text, data jsonb)
language plpgsql stable security definer set search_path = '' as $$
declare m public.memberships;
begin
  select * into m from private.my_membership(p_org);
  if m.id is null or m.role <> 'maint' then raise exception 'not allowed' using errcode = '42501'; end if;
  return query select r.id, r.data - '{amount,pay,vendorId,created}'::text[] from public.records r
    where r.org_id = p_org and r.col = 'mctr' and private.sees_prop(m, r.prop_id);
end $$;
revoke execute on function public.mctr_public(uuid) from public, anon;
grant execute on function public.mctr_public(uuid) to authenticated;

-- المستند الموقّع مقفل، وربطه بعقد الصيانة لا يغيّر شيئاً من نصه ولا ملفاته
do $$
declare d text; o constant text := '''exp'',''created''] ||';
begin
  d := pg_get_functiondef('private.rec_state(text,public.records,jsonb)'::regprocedure);
  if position('''mcId''' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception '065: لم يُعثر على موضع rec_state. لم يتغير شيء'; end if;
  execute replace(d, o, '''exp'',''mcId'',''created''] ||');
end $$;

-- ===== 3) فحص الروابط =====
create or replace function private.mc_paid(p_org uuid, p_mc text, p_skip text) returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(private.push_num(r.data->>'amount')), 0) from public.records r
  where r.org_id = p_org and r.col = 'txns' and r.id <> coalesce(p_skip, '') and r.data->>'mcId' = p_mc and coalesce(r.data->>'void', '') in ('', 'false')
$$;
revoke execute on function private.mc_paid(uuid, text, text) from public, anon, authenticated;

create or replace function private.mc_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare nw jsonb := new.data; od jsonb := '{}'; c jsonb; a jsonb; k text;
begin
  if jsonb_typeof(nw) is distinct from 'object' then return new; end if;
  if tg_op = 'UPDATE' then od := old.data; if nw = od or od ? 'demo' then return new; end if;
  elsif private.demo_new(new.org_id, nw) or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;

  if new.col = 'assets' then
    -- الأصل يبقى في عقاره، فلا تنكسر روابطه
    if tg_op = 'UPDATE' and nw->>'propId' is distinct from od->>'propId' and coalesce(od->>'propId', '') <> ''
       and exists (select 1 from public.records r where r.org_id = new.org_id and ((r.col = 'maint' and r.data->>'assetId' = new.id) or (r.col = 'mctr' and r.data->'assetIds' ? new.id))) then
      raise exception 'الأصل مرتبط بعقد أو طلب، فلا يُنقل لعقار آخر' using errcode = '23514', detail = 'state'; end if;
    return new;
  end if;

  if new.col = 'mctr' then
    if nw->>'end' < nw->>'start' then raise exception 'نهاية العقد قبل بدايته' using errcode = '23514', detail = 'order:end'; end if;
    if coalesce(private.push_num(nw->>'amount'), 0) <= 0 then raise exception 'قيمة العقد أكبر من صفر' using errcode = '23514', detail = 'range:amount'; end if;
    for k in select e from jsonb_array_elements_text(case jsonb_typeof(nw->'assetIds') when 'array' then nw->'assetIds' else '[]' end) e loop
      continue when coalesce(od->'assetIds' ? k, false);
      select r.data into a from public.records r where r.org_id = new.org_id and r.col = 'assets' and r.id = k;
      if not found then raise exception 'الأصل غير موجود' using errcode = '23503'; end if;
      if a->>'propId' is distinct from nw->>'propId' then raise exception 'الأصل في عقار آخر' using errcode = '23514', detail = 'ref'; end if;
    end loop;
    if nw->>'prevId' is distinct from od->>'prevId' and coalesce(nw->>'prevId', '') <> '' then
      select r.data into c from public.records r where r.org_id = new.org_id and r.col = 'mctr' and r.id = nw->>'prevId';
      if not found then raise exception 'الفترة السابقة غير موجودة' using errcode = '23503'; end if;
      if c->>'propId' is distinct from nw->>'propId' then raise exception 'التجديد للعقار نفسه' using errcode = '23514', detail = 'ref'; end if;
    end if;
    if tg_op = 'UPDATE' then
      if (nw->>'propId' is distinct from od->>'propId' or nw->>'vendorId' is distinct from od->>'vendorId')
         and exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'txns' and r.data->>'mcId' = new.id and coalesce(r.data->>'void', '') in ('', 'false')) then
        raise exception 'على العقد سندات صرف، فلا يتغير عقاره ولا مورده' using errcode = '23514', detail = 'state'; end if;
      if nw->>'amount' is distinct from od->>'amount' and private.push_num(nw->>'amount') + 0.0001 < private.mc_paid(new.org_id, new.id, '') then
        raise exception 'قيمة العقد أقل مما صُرف عليه' using errcode = '23514', detail = 'range:amount'; end if;
    end if;
    return new;
  end if;

  -- الطلب والسند والمستند وطلب الاعتماد: رابط العقد يُفحص حين يُكتب أو يتغير
  if new.col = 'maint' and coalesce(nw->>'assetId', '') <> '' and (nw->>'assetId' is distinct from od->>'assetId' or nw->>'propId' is distinct from od->>'propId') then
    select r.data into a from public.records r where r.org_id = new.org_id and r.col = 'assets' and r.id = nw->>'assetId';
    if not found then raise exception 'الأصل غير موجود' using errcode = '23503'; end if;
    if a->>'propId' is distinct from nw->>'propId' then raise exception 'الأصل في عقار آخر' using errcode = '23514', detail = 'ref'; end if;
  end if;
  if coalesce(nw->>'mcId', '') = '' then
    if new.col in ('txns','apr') and coalesce(od->>'mcId', '') <> '' then raise exception 'سند العقد لا يُفصل عن عقده' using errcode = '23514', detail = 'state'; end if;
    return new;
  end if;
  if nw->>'mcId' is not distinct from od->>'mcId' and nw->>'propId' is not distinct from od->>'propId' and (new.col <> 'txns' or nw->>'vendorId' is not distinct from od->>'vendorId') then return new; end if;
  select r.data into c from public.records r where r.org_id = new.org_id and r.col = 'mctr' and r.id = nw->>'mcId';
  if not found then raise exception 'عقد الصيانة غير موجود' using errcode = '23503'; end if;
  if coalesce(nw->>'propId', '') <> coalesce(c->>'propId', '') then raise exception 'عقد الصيانة لعقار آخر' using errcode = '23514', detail = 'ref'; end if;
  if new.col in ('txns','apr') and nw->>'vendorId' is distinct from c->>'vendorId' then raise exception 'المورد ليس مورد العقد' using errcode = '23514', detail = 'ref'; end if;
  if new.col = 'apr' and coalesce(nw->>'mcInst', '') = '' and private.push_num(nw->>'amount') is distinct from private.push_num(c->>'amount') then
    raise exception 'طلب اعتماد العقد يكون بقيمة العقد كلها' using errcode = '23514', detail = 'state'; end if;
  return new;
end $$;
revoke execute on function private.mc_guard() from public, anon, authenticated;
drop trigger if exists a3_mc_guard on public.records;
create trigger a3_mc_guard before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col in ('assets','mctr','maint','txns','docs','apr')) execute function private.mc_guard();

-- إلغاء العقد يلغي طلب اعتماده المنتظر
create or replace function private.mc_apr_cancel() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.records set data = data || '{"status":"cancelled"}'
    where org_id = new.org_id and col = 'apr' and data ->> 'mcId' = new.id and data ->> 'status' = 'pending';
  return null;
end $$;
revoke execute on function private.mc_apr_cancel() from public, anon, authenticated;
drop trigger if exists mc_apr_cancel on public.records;
create trigger mc_apr_cancel after update on public.records for each row
  when (new.col = 'mctr' and coalesce(new.data -> 'void', 'null') <> 'null' and coalesce(old.data -> 'void', 'null') = 'null')
  execute function private.mc_apr_cancel();

-- ===== 4) الاعتماد: قيمة العقد كلها مرة واحدة =====
-- عقد معتمد: له طلب معتمد بقيمة لا تقل عن قيمته اليوم ولمورده
create or replace function private.mc_approved(p_org uuid, p_mc text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.records c join public.records q on q.org_id = c.org_id and q.col = 'apr' and q.data->>'mcId' = c.id
    where c.org_id = p_org and c.col = 'mctr' and c.id = p_mc and q.data->>'status' = 'approved' and coalesce(q.data->>'mcInst', '') = '' and q.data->>'vendorId' = c.data->>'vendorId'
      and private.push_num(q.data->>'amount') + 0.0001 >= private.push_num(c.data->>'amount'))
$$;
revoke execute on function private.mc_approved(uuid, text) from public, anon, authenticated;

-- أقساط العقد المعتمد وطلب اعتماد العقد لا تُحسب في حد اليوم للمورد
create or replace function private.apr_day(p_org uuid, p_vendor text, p_payee text, p_date text, p_skip text) returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(private.push_num(r.data->>'amount')), 0) from public.records r
  where r.org_id = p_org and r.col in ('txns','apr') and r.id <> coalesce(p_skip, '')
    and coalesce(r.data->>'void', '') in ('', 'false') and not r.data ? 'demo'
    and case when r.col = 'apr' then r.data->>'status' = 'pending' and not (coalesce(r.data->>'mcId', '') <> '' and coalesce(r.data->>'mcInst', '') = '')
          else r.data->>'kind' = 'out' and coalesce(r.data->>'apr', '') = '' and not (r.data->>'cat' in ('رد تأمين','رد عربون','رد مدفوع مقدماً') and coalesce(r.data->>'leaseId', '') <> '')
            and not (coalesce(r.data->>'mcId', '') <> '' and private.mc_approved(p_org, r.data->>'mcId')) end
    and case when coalesce(p_vendor, '') <> '' then r.data->>'vendorId' = p_vendor
          else coalesce(r.data->>'vendorId', '') = '' and btrim(coalesce(r.data->>'payee', '')) = btrim(coalesce(p_payee, '')) and btrim(coalesce(p_payee, '')) <> '' end
    and (r.data->>'date' = p_date
      or case when pg_input_is_valid(r.data->'created'->>'at', 'timestamptz') then ((r.data->'created'->>'at')::timestamptz at time zone 'Asia/Kuwait')::date = (now() at time zone 'Asia/Kuwait')::date else false end)
$$;

create or replace function private.spend_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare nw jsonb := new.data; od jsonb; lim numeric; a numeric; q jsonb; k text; mc text; total numeric;
begin
  if jsonb_typeof(nw) is distinct from 'object' or nw->>'kind' is distinct from 'out' or coalesce(nw->>'void', '') not in ('', 'false') then return new; end if;
  if tg_op = 'UPDATE' then
    od := old.data;
    -- لا يُفحص إلا ما يغيّر الحساب: المبلغ والنوع والتصنيف والمورد والمستفيد والتاريخ والاعتماد والعقد وإرجاع الملغى
    if (select bool_and(nw->>f is not distinct from od->>f) from unnest('{kind,amount,cat,vendorId,payee,date,leaseId,apr,void,mcId}'::text[]) f) then return new; end if;
    if od ? 'demo' then return new; end if;
  elsif private.demo_new(new.org_id, nw) or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  a := coalesce(private.push_num(nw->>'amount'), 0);
  k := coalesce(nw->>'apr', '');
  mc := coalesce(nw->>'mcId', '');
  select o.apr_limit into lim from public.organizations o where o.id = new.org_id;
  -- قسط من عقد صيانة: لا يزيد مجموع الأقساط على قيمة العقد، والعقد فوق الحد يُعتمد كله قبل أي قسط
  if mc <> '' then
    perform pg_advisory_xact_lock(hashtextextended('mc:' || new.org_id::text || ':' || mc, 0));
    select private.push_num(r.data->>'amount') into total from public.records r where r.org_id = new.org_id and r.col = 'mctr' and r.id = mc and coalesce(r.data->>'void', '') in ('', 'false');
    if total is null then raise exception 'عقد الصيانة ملغى أو غير موجود' using errcode = '23514', detail = 'state'; end if;
    if a + private.mc_paid(new.org_id, mc, new.id) > total + 0.0001 then
      raise exception 'مجموع ما يُصرف على العقد يزيد على قيمته' using errcode = '23514', detail = 'state'; end if;
    if lim is not null and total > lim then
      if not private.mc_approved(new.org_id, mc) then raise exception 'قيمة العقد فوق حد الاعتماد: يُعتمد العقد قبل صرف أي قسط' using errcode = '23514', detail = 'state'; end if;
      return new;
    end if;
  end if;
  if k <> '' then
    select r.data into q from public.records r where r.org_id = new.org_id and r.col = 'apr' and r.id = k;
    if q is null or q->>'status' <> 'approved' or private.push_num(q->>'amount') <> a or coalesce(q->>'vendorId', '') <> coalesce(nw->>'vendorId', '')
       or q->>'cat' is distinct from nw->>'cat' or q->>'propId' is distinct from nw->>'propId'
       or btrim(coalesce(q->>'payee', '')) <> btrim(coalesce(nw->>'payee', '')) then
      raise exception 'سند الصرف لا يطابق طلباً معتمداً' using errcode = '23514', detail = 'state'; end if;
    return new;
  end if;
  if tg_op = 'UPDATE' and coalesce(od->>'apr', '') <> '' then raise exception 'سند معتمد لا يُفصل عن طلبه' using errcode = '23514', detail = 'state'; end if;
  if lim is null then return new; end if;
  -- رد المبالغ للمستأجر على عقده ليس مصروفاً
  if nw->>'cat' in ('رد تأمين','رد عربون','رد مدفوع مقدماً') and exists (select 1 from public.records l where l.org_id = new.org_id and l.col = 'leases' and l.id = nw->>'leaseId') then return new; end if;
  if coalesce(nw->>'vendorId', '') = '' and nw->>'cat' is distinct from 'عمولة' then
    raise exception 'مع تشغيل حد الاعتماد يُختار المورد من السجل. حدّث الصفحة' using errcode = '23514', detail = 'state'; end if;
  perform pg_advisory_xact_lock(hashtextextended('spend:' || new.org_id::text || ':' || coalesce(nullif(nw->>'vendorId', ''), nw->>'payee', ''), 0));
  if a + private.apr_day(new.org_id, nw->>'vendorId', nw->>'payee', nw->>'date', new.id) > lim then
    raise exception 'المبلغ (مع ما سُجل لهذا المورد اليوم) فوق حد الاعتماد: يلزم طلب اعتماد' using errcode = '23514', detail = 'state'; end if;
  return new;
end $$;
revoke execute on function private.spend_guard() from public, anon, authenticated;

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 065 بنجاح' as "النتيجة",
  (select count(*) from pg_trigger where tgname in ('a3_mc_guard','mc_apr_cancel')) = 2 as "الحماية",
  (select count(*) from private.rec_fields where col in ('assets','mctr','mtypes')) > 40 as "الخانات",
  position('mcId' in pg_get_functiondef('private.spend_guard()'::regprocedure)) > 0 as "اعتماد العقد";


-- ############################################################################
-- من الملف: 066_missing_data.sql
-- ############################################################################

-- 066 (0.112.0، 1-1-2027): البيانات الناقصة (النقطة 29، الأمر الأول).
-- 1) نوعان جديدان: owners (ملف المالك: فرد/شركة/ورثة/وكيل) وgrnt (ضامن العقد).
-- 2) خانات أوراق المستأجر على المستند (paper وrv)، وخانتا التجاوز والاستيراد على العقد (ovr وimp). كلها اختيارية.
-- 3) عقد جديد وأوراق المستأجر ناقصة: يُسجَّل في سجل المخالفات، وبعد التفعيل يُرفض إلا بتجاوز المدير بسبب مكتوب.
--    يبدأ «تسجيل فقط». للتفعيل: select public.set_rec_mode('gate','reject');  وللإيقاف: select public.set_rec_mode('gate','log');
-- التجاوز للمدير وحده ويُكتب في سجل التدقيق ولا يتغير بعد ذلك، أياً كان المفتاح.
-- شغّله بعد 065 وقبل رفع الموقع 0.112.0. لا يعدّل أي سجل موجود ولا أي مبلغ، وإعادة تشغيله لا تضر.

-- ===== 1) الأنواع وخاناتها =====
alter table public.records drop constraint if exists records_col_check;
alter table public.records add constraint records_col_check check (col in ('props','units','tenants','leases','txns','maint','docs','vendors','apr','assets','mctr','mtypes','owners','grnt'));
insert into private.rec_sizes values ('owners','ملف مالك',10240), ('grnt','ضامن',10240), ('gate','أوراق المستأجر قبل العقد',1)
  on conflict (col) do update set title = excluded.title, max_bytes = excluded.max_bytes;
insert into private.rec_modes(col, ord, mode) values ('owners', 13, 'reject'), ('grnt', 14, 'reject'), ('gate', 15, 'log') on conflict (col) do nothing;

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link)
  select c.col, f.path, f.title, f.kind, f.req, f.vals, f.lo, f.hi, f.len, f.link
  from unnest('{owners,grnt}'::text[]) c(col) join private.rec_fields f on f.col = 'tenants' and (f.path in ('id','demo') or f.path like 'created%' or f.path like 'void%')
on conflict (col, path) do nothing;

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link) values
 ('owners','name','اسم المالك','text',true,null,null,null,120,null),
 ('owners','kind','نوع المالك','text',true,'{person,company,heirs,agent}',null,null,null,null),
 ('owners','phone','الهاتف','text',false,null,null,null,40,null),
 ('owners','civil','رقم الهوية','text',false,null,null,null,40,null),
 ('owners','cr','السجل التجاري','text',false,null,null,null,60,null),
 ('owners','signer','المفوّض بالتوقيع','text',false,null,null,null,120,null),
 ('owners','deed','حصر الورثة','text',false,null,null,null,80,null),
 ('owners','heirs','أسماء الورثة','text',false,null,null,null,2000,null),
 ('owners','rep','ممثل الورثة','text',false,null,null,null,120,null),
 ('owners','agent','اسم الوكيل','text',false,null,null,null,120,null),
 ('owners','agentCivil','هوية الوكيل','text',false,null,null,null,40,null),
 ('owners','agentPhone','هاتف الوكيل','text',false,null,null,null,40,null),
 ('owners','poaNo','رقم الوكالة','text',false,null,null,null,80,null),
 ('owners','poaFrom','بداية الوكالة','date',false,null,null,null,null,null),
 ('owners','poaTo','نهاية الوكالة','date',false,null,null,null,null,null),
 ('owners','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('grnt','leaseId','العقد','id',true,null,null,null,64,'leases'),
 ('grnt','propId','العقار','id',false,null,null,null,64,'props'),
 ('grnt','name','اسم الضامن','text',true,null,null,null,160,null),
 ('grnt','civil','رقم الهوية','text',false,null,null,null,40,null),
 ('grnt','phone','الهاتف','text',false,null,null,null,40,null),
 ('grnt','rel','علاقته بالمستأجر','text',false,null,null,null,80,null),
 ('grnt','work','جهة العمل','text',false,null,null,null,160,null),
 ('grnt','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('docs','paper','ورقة المستأجر','text',false,null,null,null,40,null),
 ('docs','party','صاحب المستند','text',false,'{grnt}',null,null,null,null),
 ('docs','rv','مراجعة الورقة','obj',false,null,null,null,null,null),
 ('docs','rv.st','حالة المراجعة','text',false,'{review,ok,rej}',null,null,null,null),
 ('docs','rv.why','سبب الرفض','text',false,null,null,null,500,null),
 ('docs','rv.by','راجعها','text',false,null,null,null,120,null),
 ('docs','rv.byId','معرّف من راجعها','id',false,null,null,null,64,null),
 ('docs','rv.at','وقت المراجعة','stamp',false,null,null,null,null,null),
 ('leases','imp','مستورد من Excel','flag',false,null,null,null,null,null),
 ('leases','ovr','تجاوز نقص الأوراق','obj',false,null,null,null,null,null),
 ('leases','ovr.reason','سبب التجاوز','text',false,null,null,null,500,null),
 ('leases','ovr.miss','الأوراق الناقصة','arr',false,null,null,null,null,null),
 ('leases','ovr.by','تجاوزه','text',false,null,null,null,120,null),
 ('leases','ovr.byId','معرّف من تجاوز','id',false,null,null,null,64,null),
 ('leases','ovr.at','وقت التجاوز','stamp',false,null,null,null,null,null)
on conflict (col, path) do nothing;

create index if not exists records_paper on public.records (org_id, (data->>'tenantId')) where col = 'docs' and data ? 'paper';
create unique index if not exists records_grnt_lease on public.records (org_id, (data->>'leaseId'))
  where col = 'grnt' and coalesce(data->>'void', '') in ('', 'false');

-- ===== 2) القراءة والكتابة =====
create or replace function private.op_sec(c text) returns text
language sql immutable set search_path = '' as $$
  select case when c in ('props','units','owners') then 'props' when c in ('tenants','leases','grnt') then 'people' when c in ('vendors','apr') then 'txns' when c in ('assets','mctr','mtypes') then 'maint' else c end
$$;

create or replace function private.rec_read(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.support_level(org) is not null or coalesce((select case
      when m.role = 'manager' then true
      when c = 'vendors' then m.role in ('accountant','viewer','maint')
      when c = 'mtypes' then m.role in ('accountant','viewer','maint','guard')
      when m.role in ('accountant','viewer') then private.sees_prop(m, prop) and (c not in ('maint','docs','assets','mctr') or private.op_ok(m, case when c = 'docs' then 'docs' else 'maint' end || '.view'))
      when m.role = 'maint' then c in ('props','units','maint','txns','apr','assets') and private.sees_prop(m, prop)
      when m.role = 'guard' then c not in ('tenants','apr','assets','mctr','owners','grnt') and private.sees_prop(m, prop)
      else false end
    from private.my_membership(org) m), false)
$$;

create or replace function private.rec_write(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) in ('edit','full'), false) or coalesce((select case
      when m.role = 'manager' then true
      when c = 'owners' then false
      when c = 'grnt' then m.role = 'accountant' and private.op_any(m, c) and private.sees_prop(m, prop)
      when m.role in ('accountant','viewer','maint') and c = 'vendors' then private.op_any(m, c)
      when c = 'mtypes' then m.role = 'accountant' and private.op_any(m, c)
      when c = 'mctr' then m.role = 'accountant' and private.op_any(m, c) and private.sees_prop(m, prop)
      when c = 'assets' then m.role in ('accountant','maint') and private.op_any(m, c) and private.sees_prop(m, prop)
      when m.role in ('accountant','viewer','maint','guard') then c <> 'vendors' and not (m.role = 'guard' and c = 'apr') and private.op_any(m, c) and (c = 'tenants' or private.sees_prop(m, prop))
      else false end
    from private.my_membership(org) m), false))
$$;

-- دمج العقار المكرر: ضامنو عقوده ينتقلون معه
do $$
declare d text; o constant text := '''assets'',''mctr'',''apr'')';
begin
  d := pg_get_functiondef('private.merge_calc(uuid,text,text,text)'::regprocedure);
  if position('''grnt''' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception '066: لم يُعثر على موضع merge_calc. لم يتغير شيء'; end if;
  execute replace(d, o, '''assets'',''mctr'',''apr'',''grnt'')');
end $$;

-- ===== 3) أوراق المستأجر =====
-- المطلوب: ما ضبطه المكتب في الإعدادات (print_cfg.papers)، وإلا الافتراضي. نظيره AqarPapers.required في assets/papers.js
create or replace function private.papers_req(p_org uuid, p_co boolean) returns table(k text, t text)
language sql stable security definer set search_path = '' as $$
  with c as (select o.print_cfg -> 'papers' -> case when p_co then 'c' else 'p' end v from public.organizations o where o.id = p_org)
  select e ->> 'k', e ->> 't' from c, jsonb_array_elements(case when jsonb_typeof(c.v) = 'array' then c.v
    when p_co then '[{"k":"cr","t":"السجل التجاري"},{"k":"sig","t":"اعتماد التوقيع"}]'::jsonb
    else '[{"k":"id","t":"البطاقة المدنية أو الإقامة"},{"k":"pay","t":"شهادة الراتب أو عقد العمل"}]'::jsonb end) e
$$;
revoke execute on function private.papers_req(uuid, boolean) from public, anon, authenticated;

-- الناقص لتفعيل العقد: لا ملف، أو مرفوضة، أو منتهية. المرفوعة وقيد المراجعة تكفي
create or replace function private.papers_missing(p_org uuid, p_tenant text) returns text[]
language plpgsql stable security definer set search_path = '' as $$
declare t jsonb; today text := to_char(now() at time zone 'Asia/Kuwait', 'YYYY-MM-DD');
begin
  select r.data into t from public.records r where r.org_id = p_org and r.col = 'tenants' and r.id = p_tenant;
  return coalesce((select array_agg(q.t) from private.papers_req(p_org, coalesce(t ->> 'kind', '') = 'شركة') q
    where not exists (select 1 from public.records d where d.org_id = p_org and d.col = 'docs' and d.data ->> 'tenantId' = p_tenant and d.data ->> 'paper' = q.k
      and coalesce(d.data ->> 'void', '') in ('', 'false') and coalesce(d.data ->> 'arch', '') in ('', 'false') and coalesce(d.data ->> 'next', '') = '' and coalesce(d.data ->> 'status', '') <> 'cancelled'
      and jsonb_typeof(d.data -> 'files') = 'array' and jsonb_array_length(d.data -> 'files') > 0
      and coalesce(d.data -> 'rv' ->> 'st', '') <> 'rej' and coalesce(nullif(d.data ->> 'exp', ''), today) >= today)), '{}');
end $$;
revoke execute on function private.papers_missing(uuid, text) from public, anon, authenticated;

create or replace function private.lease_gate() returns trigger
language plpgsql security definer set search_path = '' as $$
declare nw jsonb := new.data; od jsonb; mgr boolean; miss text[]; ovr jsonb;
begin
  if jsonb_typeof(nw) is distinct from 'object' then return new; end if;
  mgr := coalesce(private.my_role(new.org_id), '') = 'manager' or coalesce(private.support_level(new.org_id) in ('edit','full'), false);
  -- الحفظ upsert: السجل القائم يُقارن بالمحفوظ
  select r.data into od from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id;
  if od is not null then
    -- الخادم يختم التجاوز بوقته ومعرّف صاحبه، فنسخة الجهاز قد تختلف عنه: المحفوظ يبقى كما هو دون رفض
    new.data := (new.data - 'ovr' - 'imp')
      || case when od ? 'ovr' then jsonb_build_object('ovr', od -> 'ovr') else '{}'::jsonb end
      || case when od ? 'imp' then jsonb_build_object('imp', od -> 'imp') else '{}'::jsonb end;
    return new;
  end if;
  if private.demo_new(new.org_id, nw) then return new; end if;
  ovr := nw -> 'ovr';
  if coalesce(ovr, 'null') <> 'null' then
    if not mgr then raise exception 'تجاوز نقص الأوراق للمدير فقط' using errcode = '42501'; end if;
    if jsonb_typeof(ovr) <> 'object' or btrim(coalesce(ovr ->> 'reason', '')) = '' then
      raise exception 'التجاوز يحتاج سبباً مكتوباً' using errcode = '23514', detail = 'missing:ovr'; end if;
    new.data := jsonb_set(new.data, '{ovr}', ovr || jsonb_build_object('byId', auth.uid()::text, 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')));
  end if;
  if coalesce(nw ->> 'imp', '') not in ('', 'false') then
    if not mgr then raise exception 'استيراد العقود للمدير فقط' using errcode = '42501'; end if;
    return new;
  end if;
  -- الحجوزات والتجديد والعقد البديل لا تتأثر
  if jsonb_typeof(nw -> 'bk') = 'object' or coalesce(nw ->> 'from', '') <> '' or coalesce(nw ->> 'void', '') not in ('', 'false') then return new; end if;
  if exists (select 1 from public.records l where l.org_id = new.org_id and l.col = 'leases' and l.id <> new.id
      and l.data ->> 'tenantId' = nw ->> 'tenantId' and l.data ->> 'unitId' = nw ->> 'unitId' and coalesce(l.data ->> 'void', '') in ('', 'false')) then return new; end if;
  miss := private.papers_missing(new.org_id, nw ->> 'tenantId');
  if miss = '{}' then return new; end if;
  if coalesce(ovr, 'null') <> 'null' then
    insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'lease_override', 'records.leases', new.id,
      jsonb_build_object('reason', left(ovr ->> 'reason', 500), 'miss', to_jsonb(miss), 'tenantId', nw ->> 'tenantId', 'by', ovr ->> 'by'));
    return new;
  end if;
  if private.rec_rejects('gate') then
    raise exception 'أوراق المستأجر ناقصة: %. ارفعها أو يتجاوز المدير بسبب مكتوب', array_to_string(miss, '، ') using errcode = '23514', detail = 'state';
  end if;
  insert into public.record_issues as i (org_id, col, rec_id, field, rule, title, detail, demo, by_id)
    values (new.org_id, 'gate', new.id, 'ovr', 'missing', 'عقد جديد بأوراق ناقصة', left(array_to_string(miss, '، '), 500), false, auth.uid())
  on conflict (org_id, col, rec_id, field, rule) do update set detail = excluded.detail, by_id = excluded.by_id, fixed_at = null;
  return new;
end $$;
revoke execute on function private.lease_gate() from public, anon, authenticated;
drop trigger if exists a5_lease_gate on public.records;
create trigger a5_lease_gate before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col = 'leases') execute function private.lease_gate();

-- حالة مراجعة الورقة للمدير والمحاسب، ويختمها الخادم
create or replace function private.paper_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare od jsonb; rv jsonb := new.data -> 'rv'; rl text;
begin
  if jsonb_typeof(new.data) is distinct from 'object' then return new; end if;
  select r.data into od from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id;
  -- الحالة والسبب كما هما: يبقى ختم الخادم المحفوظ (نسخة الجهاز قد تحمل وقتها هي)
  if od ? 'rv' and rv ->> 'st' is not distinct from od -> 'rv' ->> 'st' and rv ->> 'why' is not distinct from od -> 'rv' ->> 'why' then
    new.data := jsonb_set(new.data, '{rv}', od -> 'rv'); return new; end if;
  if coalesce(rv, 'null') is not distinct from coalesce(od -> 'rv', 'null') then return new; end if;
  if od is null and private.demo_new(new.org_id, new.data) then return new; end if;
  rl := coalesce(private.my_role(new.org_id), '');
  if rl not in ('manager','accountant') and not coalesce(private.support_level(new.org_id) in ('edit','full'), false) then
    raise exception 'مراجعة الأوراق للمدير أو المحاسب' using errcode = '42501'; end if;
  if coalesce(rv, 'null') = 'null' then return new; end if;
  if rv ->> 'st' = 'rej' and btrim(coalesce(rv ->> 'why', '')) = '' then raise exception 'اكتب سبب رفض الورقة' using errcode = '23514', detail = 'missing:rv'; end if;
  new.data := jsonb_set(new.data, '{rv}', rv || jsonb_build_object('byId', auth.uid()::text, 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')));
  return new;
end $$;
revoke execute on function private.paper_guard() from public, anon, authenticated;
drop trigger if exists a4_paper_guard on public.records;
create trigger a4_paper_guard before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col = 'docs') execute function private.paper_guard();

-- ملف المالك بلا عقار: لا يخضع لنطاق العقارات
do $$
declare d text;
begin
  d := pg_get_functiondef('private.rec_scope_guard()'::regprocedure);
  if position('''owners''' in d) > 0 then return; end if;
  if position('if new.col in (''vendors'',''mtypes'') then return new; end if;' in d) = 0 then raise exception '066: لم يُعثر على موضع rec_scope_guard. لم يتغير شيء'; end if;
  execute replace(d, 'if new.col in (''vendors'',''mtypes'') then return new; end if;', 'if new.col in (''vendors'',''mtypes'',''owners'') then return new; end if;');
end $$;

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 066 بنجاح' as "النتيجة",
  (select count(*) from pg_trigger where tgname in ('a5_lease_gate','a4_paper_guard')) = 2 as "الحماية",
  (select count(*) from private.rec_fields where col in ('owners','grnt')) > 30 as "الخانات";


-- ############################################################################
-- من الملف: 067_messages.sql
-- ############################################################################

-- 067 (0.113.0، 1-1-2027): سلّم المطالبات (النقطة 29، الأمر الثاني).
-- 1) نوع جديد msgs: سجل مراسلات المستأجر (النوع، الوسيلة، المبلغ وقتها، من أرسل، متى). يُضاف ولا يُعدَّل.
-- 2) مجلد share في مخزن المستندات الخاص لملفات الروابط المؤقتة.
-- لا يغيّر أي سجل موجود ولا أي مبلغ ولا أسماء خانات، وإعادة تشغيله لا تضر. شغّله بعد 066 وقبل رفع الموقع 0.113.0.

alter table public.records drop constraint if exists records_col_check;
alter table public.records add constraint records_col_check check (col in ('props','units','tenants','leases','txns','maint','docs','vendors','apr','assets','mctr','mtypes','owners','grnt','msgs'));
insert into private.rec_sizes values ('msgs','مراسلة',2048) on conflict (col) do update set title = excluded.title, max_bytes = excluded.max_bytes;
insert into private.rec_modes(col, ord, mode) values ('msgs', 16, 'reject') on conflict (col) do nothing;

-- خانات يختمها الخادم على كل سجل (المنشئ والإلغاء)
insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link)
  select 'msgs', f.path, f.title, f.kind, f.req, f.vals, f.lo, f.hi, f.len, f.link from private.rec_fields f
  where f.col = 'tenants' and (f.path like 'created%' or f.path like 'void%')
on conflict (col, path) do nothing;

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link) values
 ('msgs','id','المعرّف','id',true,null,null,null,64,null),
 ('msgs','demo','علامة البيانات التجريبية','flag',false,null,null,null,null,null),
 ('msgs','tenantId','المستأجر','id',true,null,null,null,64,'tenants'),
 ('msgs','leaseId','العقد','id',false,null,null,null,64,'leases'),
 ('msgs','unitId','الوحدة','id',false,null,null,null,64,'units'),
 ('msgs','propId','العقار','id',false,null,null,null,64,'props'),
 ('msgs','kind','نوع المراسلة','text',true,'{rem,claim,notice,receipt,stmt,lease,chat}',null,null,null,null),
 ('msgs','ch','الوسيلة','text',true,'{wa,link,print}',null,null,null,null),
 ('msgs','ref','المستند','text',false,null,null,null,64,null),
 ('msgs','until','صلاحية الرابط','date',false,null,null,null,null,null),
 ('msgs','amount','المبلغ وقتها','num',false,null,null,null,null,null),
 ('msgs','age','أيام التأخير','num',false,null,null,null,null,null),
 ('msgs','by','أرسلها','text',false,null,null,null,120,null),
 ('msgs','byId','معرّف من أرسل','id',false,null,null,null,64,null),
 ('msgs','at','الوقت','stamp',false,null,null,null,null,null)
on conflict (col, path) do nothing;

create index if not exists records_msgs on public.records (org_id, (data->>'tenantId')) where col = 'msgs';

create or replace function private.op_sec(c text) returns text
language sql immutable set search_path = '' as $$
  select case when c in ('props','units','owners') then 'props' when c in ('tenants','leases','grnt','msgs') then 'people' when c in ('vendors','apr') then 'txns' when c in ('assets','mctr','mtypes') then 'maint' else c end
$$;

-- يكتبها المدير والمحاسب والحارس في عقاراتهم، بلا شرط صلاحية تعديل العقود
do $$
declare d text;
begin
  d := pg_get_functiondef('private.rec_write(uuid,text,text)'::regprocedure);
  if position('''msgs''' in d) = 0 then
    if position('when c = ''owners'' then false' in d) = 0 then raise exception '067: لم يُعثر على موضع rec_write. لم يتغير شيء'; end if;
    execute replace(d, 'when c = ''owners'' then false', 'when c = ''msgs'' then m.role in (''accountant'',''guard'') and private.sees_prop(m, prop)
      when c = ''owners'' then false');
  end if;
  d := pg_get_functiondef('private.rec_ops_guard()'::regprocedure);
  if position('''msgs''' in d) = 0 then
    if position('if m.id is null or m.role in (''manager'',''tenant'') then return new; end if;' in d) = 0 then raise exception '067: لم يُعثر على موضع rec_ops_guard. لم يتغير شيء'; end if;
    execute replace(d, 'if m.id is null or m.role in (''manager'',''tenant'') then return new; end if;', 'if m.id is null or m.role in (''manager'',''tenant'') or new.col = ''msgs'' then return new; end if;');
  end if;
  -- دمج العقار المكرر: المراسلات تنتقل مع عقارها
  d := pg_get_functiondef('private.merge_calc(uuid,text,text,text)'::regprocedure);
  if position('''msgs''' in d) = 0 then
    if position('''apr'',''grnt'')' in d) = 0 then raise exception '067: لم يُعثر على موضع merge_calc. لم يتغير شيء'; end if;
    execute replace(d, '''apr'',''grnt'')', '''apr'',''grnt'',''msgs'')');
  end if;
end $$;

-- المراسلة المسجلة لا تتغير، ومن أرسلها ووقتها يختمهما الخادم
create or replace function private.msg_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare od jsonb;
begin
  if jsonb_typeof(new.data) is distinct from 'object' then return new; end if;
  select r.data into od from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id;
  if od is not null then new.data := od; return new; end if;
  if new.data ? 'demo' then return new; end if;
  new.data := new.data || jsonb_build_object('byId', auth.uid()::text, 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  return new;
end $$;
revoke execute on function private.msg_guard() from public, anon, authenticated;
drop trigger if exists a4_msg_guard on public.records;
create trigger a4_msg_guard before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col = 'msgs') execute function private.msg_guard();

-- ملفات الروابط المؤقتة: {المنشأة}/{العقار أو _}/share/{عشوائي}.pdf، لمن يحق له تسجيل مراسلة في ذلك العقار
do $$ begin
  if to_regclass('storage.objects') is null then return; end if;
  execute 'drop policy if exists docs_share_add on storage.objects';
  execute $p$create policy docs_share_add on storage.objects for insert to authenticated with check (
    bucket_id = 'docs' and (storage.foldername(name))[3] = 'share' and private.rec_write(((storage.foldername(name))[1])::uuid, 'msgs', nullif((storage.foldername(name))[2], '_')))$p$;
  execute 'drop policy if exists docs_share_read on storage.objects';
  execute $p$create policy docs_share_read on storage.objects for select to authenticated using (
    bucket_id = 'docs' and (storage.foldername(name))[3] = 'share' and private.rec_write(((storage.foldername(name))[1])::uuid, 'msgs', nullif((storage.foldername(name))[2], '_')))$p$;
end $$;

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 067 بنجاح' as "النتيجة",
  (select count(*) from pg_trigger where tgname = 'a4_msg_guard') = 1 as "الحماية",
  (select count(*) from private.rec_fields where col = 'msgs') >= 20 as "الخانات";


-- ############################################################################
-- من الملف: 068_backups.sql
-- ############################################################################

-- 068: النسخ الاحتياطي بموعد ثابت (النقطة 30، بند الخطة 128): القاعدة والمرفقات إلى مخزن خارج الخادم، مشفرة بمفتاح صاحب النظام وحده.
-- هنا الإعدادات والسجل والمواعيد والتنبيهات. النسخ نفسه تنفذه مهمة خارج الخادم، والمفتاح الخاص لا يُحفظ هنا بأي صورة.
-- يحتاج 031 و033 (طابور الإشعارات) ودالة الخادم backup. إضافة فقط، ويمكن إعادة تشغيله بلا ضرر.
-- لإيقاف المواعيد وحدها: select cron.unschedule('aqar-backup'); select cron.unschedule('aqar-backup-watch');

create table if not exists public.backup_settings (
  id int primary key default 1 check (id = 1),
  keep_daily int not null default 30 check (keep_daily between 1 and 365),
  keep_monthly int not null default 12 check (keep_monthly between 0 and 120),
  endpoint text, bucket text,              -- مكان الحفظ: أي مخزن متوافق مع S3
  public_key text, key_fp text, key_at timestamptz,  -- القفل العام فقط (age1...)
  fn_url text,                             -- عنوان دالة الخادم backup
  secret text not null default encode(extensions.gen_random_bytes(32), 'hex'),
  updated_at timestamptz not null default now());
insert into public.backup_settings(id) values (1) on conflict do nothing;

create table if not exists public.backup_runs (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('scheduled', 'manual')),
  status text not null default 'queued' check (status in ('queued', 'running', 'ok', 'failed')),
  requested_at timestamptz not null default now(), started_at timestamptz, finished_at timestamptz,
  key_fp text, size bigint, files_count int, files_bytes bigint, rows_count bigint,
  objects jsonb not null default '[]'::jsonb,  -- [{k: اسم الملف في المخزن، s: حجمه، h: بصمة المشفر}]
  app_version text, error text, deleted_at timestamptz);
create index if not exists backup_runs_at on public.backup_runs(requested_at desc);

create table if not exists public.backup_checks (
  id bigserial primary key,
  kind text not null check (kind in ('integrity', 'restore')),
  at timestamptz not null default now(), ok boolean not null,
  run_id uuid references public.backup_runs(id), ms int, detail jsonb not null default '{}'::jsonb);
create index if not exists backup_checks_at on public.backup_checks(kind, at desc);

alter table public.backup_settings enable row level security;
alter table public.backup_runs enable row level security;
alter table public.backup_checks enable row level security;
revoke all on public.backup_settings, public.backup_runs, public.backup_checks from public, anon, authenticated, service_role;
revoke all on sequence public.backup_checks_id_seq from public, anon, authenticated, service_role;

create or replace function private.bk_sa() returns uuid language plpgsql stable security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if not exists (select 1 from public.profiles p where p.id = me and p.is_super_admin) then raise exception 'هذا لصاحب النظام فقط' using errcode = '42501'; end if;
  return me;
end $$;
create or replace function private.bk_audit(p_action text, p_after jsonb) returns void language sql security definer set search_path = '' as $$
  insert into public.audit_log(org_id, user_id, action, table_name, after) values (null, auth.uid(), p_action, 'backup', p_after) $$;

-- ===== التنبيهات: إلى أجهزة صاحب النظام المفعّلة =====
create or replace function private.bk_alert(p_ref text, p_title text, p_body text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.push_queue(user_id, kind, title, body, ref) select u.user_id, 'bk', p_title, p_body, 'bk:' || p_ref from private.push_sec_to() u
    on conflict do nothing;
  perform private.push_wake();
exception when others then raise warning 'bk_alert: %', sqlerrm;
end $$;

-- كما في 037، ومعه «bk» يصل صاحب النظام كإشعارات الأمان
create or replace function public.push_take(p_secret text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  if not exists (select 1 from public.push_config c where c.k = 'secret' and c.v = p_secret) then raise exception 'denied' using errcode = '42501'; end if;
  with d as (select q.id from public.push_queue q where q.sent_at is null and not private.push_quiet(q.user_id) order by q.id limit 200 for update skip locked),
  u as (update public.push_queue q set sent_at = now() from d where q.id = d.id returning q.*)
  select jsonb_agg(jsonb_build_object('endpoint', a.endpoint, 'p256dh', a.p256dh, 'auth', a.auth, 'title', u.title, 'body', u.body, 'tag', u.kind)) into r
  from u join public.account_push a on a.user_id = u.user_id and (u.kind in ('sec', 'bk') or u.kind = any(a.events)) join auth.sessions s on s.id = a.session_id;
  return coalesce(r, '[]'::jsonb);
end $$;
revoke all on function public.push_take(text) from public, anon, authenticated;
grant execute on function public.push_take(text) to service_role;

create or replace function private.bk_run_failed() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'failed' and old.status is distinct from 'failed' then
    perform private.bk_alert('fail:' || new.id, 'فشلت النسخة الاحتياطية', case when new.kind = 'manual' then 'نسخة يدوية' else 'النسخة المجدولة' end || ' · افتح سجل النسخ لمعرفة السبب');
  end if;
  return new;
end $$;
drop trigger if exists bk_run_failed_t on public.backup_runs;
create trigger bk_run_failed_t after update on public.backup_runs for each row execute function private.bk_run_failed();

create or replace function private.bk_check_failed() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not new.ok then
    perform private.bk_alert('check:' || new.id, case new.kind when 'integrity' then 'فحص سلامة النسخ: يوجد اختلاف' else 'فشلت تجربة الاسترجاع' end, 'افتح سجل النسخ');
  end if;
  return new;
end $$;
drop trigger if exists bk_check_failed_t on public.backup_checks;
create trigger bk_check_failed_t after insert on public.backup_checks for each row execute function private.bk_check_failed();

-- ===== المواعيد =====
-- يوقظ دالة الخادم لتشغّل المهمة الخارجية
create or replace function private.bk_dispatch(p_mode text, p_run uuid) returns void language plpgsql security definer set search_path = '' as $$
declare s public.backup_settings;
begin
  select * into s from public.backup_settings where id = 1;
  if s.fn_url is null then return; end if;
  execute 'select net.http_post(url := $1, headers := $2, body := $3)' using s.fn_url,
    jsonb_build_object('Content-Type', 'application/json', 'x-backup-secret', s.secret), jsonb_build_object('action', 'dispatch', 'mode', p_mode, 'run', p_run);
end $$;

-- 3 فجراً بتوقيت الكويت (00:00 بالتوقيت العالمي). لا يبدأ قبل إنشاء المفتاح وتحديد المخزن
create or replace function private.bk_daily() returns void language plpgsql security definer set search_path = '' as $$
declare r uuid;
begin
  if not exists (select 1 from public.backup_settings where public_key is not null and coalesce(endpoint, '') <> '' and coalesce(bucket, '') <> '') then return; end if;
  insert into public.backup_runs(kind) values ('scheduled') returning id into r;
  perform private.bk_dispatch('backup', r);
end $$;

-- كل ساعة: مهمة علقت، و26 ساعة بلا نسخة ناجحة، والفحص الشهري، ومرور شهر بلا تجربة استرجاع
create or replace function private.bk_watch() returns void language plpgsql security definer set search_path = '' as $$
declare s public.backup_settings; last_ok timestamptz; first_ok timestamptz; last_int timestamptz; last_rs timestamptz;
  today date := (now() at time zone 'Asia/Kuwait')::date;
begin
  select * into s from public.backup_settings where id = 1;
  update public.backup_runs set status = 'failed', finished_at = now(), error = case status when 'queued' then 'لم تبدأ مهمة النسخ' else 'توقفت مهمة النسخ قبل أن تنتهي' end
    where status in ('queued', 'running') and coalesce(started_at, requested_at) < now() - interval '2 hours';
  if s.public_key is null then return; end if;
  select max(finished_at), min(finished_at) into last_ok, first_ok from public.backup_runs where status = 'ok';
  if coalesce(last_ok, s.key_at) < now() - interval '26 hours' then
    perform private.bk_alert('stale:' || today, 'لا توجد نسخة احتياطية ناجحة منذ أكثر من 26 ساعة', 'افتح سجل النسخ');
  end if;
  if first_ok is null then return; end if;
  select max(at) into last_int from public.backup_checks where kind = 'integrity';
  if coalesce(last_int, first_ok) < now() - interval '30 days' and coalesce(extract(hour from now() at time zone 'Asia/Kuwait'), 0) = 5 then
    perform private.bk_dispatch('check', null);
  end if;
  -- إن تعذّر الفحص الشهري نفسه يُنبَّه أيضاً
  if coalesce(last_int, first_ok) < now() - interval '33 days' then
    perform private.bk_alert('noint:' || to_char(today, 'IYYY-IW'), 'فحص سلامة النسخ لم يُنفَّذ منذ أكثر من شهر', 'افتح سجل النسخ');
  end if;
  select max(at) into last_rs from public.backup_checks where kind = 'restore' and ok;
  if coalesce(last_rs, first_ok) < now() - interval '1 month' then
    perform private.bk_alert('norestore:' || to_char(today, 'IYYY-IW'), 'مرّ شهر دون تجربة استرجاع', 'افتح النسخ الاحتياطي ثم «تجربة استرجاع»');
  end if;
end $$;

-- ===== ما تستدعيه لوحة صاحب النظام =====
create or replace function public.sa_backup_state() returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.bk_sa();
  return jsonb_build_object(
    'settings', (select jsonb_build_object('keep_daily', keep_daily, 'keep_monthly', keep_monthly, 'endpoint', endpoint, 'bucket', bucket,
        'public_key', public_key, 'key_fp', key_fp, 'key_at', key_at, 'fn_url', fn_url) from public.backup_settings where id = 1),
    'runs', coalesce((select jsonb_agg(to_jsonb(r) - 'objects' order by r.requested_at desc) from (select * from public.backup_runs order by requested_at desc limit 500) r), '[]'::jsonb),
    'checks', coalesce((select jsonb_agg(to_jsonb(c) order by c.at desc) from (select * from public.backup_checks order by at desc limit 100) c), '[]'::jsonb),
    'last_ok', (select max(finished_at) from public.backup_runs where status = 'ok'),
    'last_restore', (select max(at) from public.backup_checks where kind = 'restore' and ok),
    'devices', (select count(*) from public.account_push d join auth.sessions a on a.id = d.session_id where d.user_id = auth.uid()));
end $$;

-- ملفات نسخة واحدة (لتنزيلها وتجربة استرجاعها)
create or replace function public.sa_backup_objects(p_run uuid) returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  perform private.bk_sa();
  select objects into r from public.backup_runs where id = p_run and status = 'ok' and deleted_at is null;
  if r is null then raise exception 'النسخة غير متاحة'; end if;
  perform private.bk_audit('backup_open', jsonb_build_object('run', p_run));
  return r;
end $$;

create or replace function public.sa_backup_save(p_keep_daily int, p_keep_monthly int, p_endpoint text, p_bucket text, p_fn_url text) returns void
language plpgsql security definer set search_path = '' as $$
declare e text := rtrim(btrim(coalesce(p_endpoint, '')), '/'); b text := btrim(coalesce(p_bucket, ''));
begin
  perform private.bk_sa();
  if p_keep_daily is null or p_keep_daily not between 1 and 365 then raise exception 'عدد النسخ اليومية من 1 إلى 365'; end if;
  if p_keep_monthly is null or p_keep_monthly not between 0 and 120 then raise exception 'عدد النسخ الشهرية من 0 إلى 120'; end if;
  if e <> '' and e !~ '^https://[A-Za-z0-9.-]+$' then raise exception 'عنوان المخزن يبدأ بـ https ولا يحتوي مساراً'; end if;
  if b <> '' and b !~ '^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$' then raise exception 'اسم المخزن: أحرف إنجليزية صغيرة وأرقام وشرطة'; end if;
  if coalesce(p_fn_url, '') !~ '^https://[a-z0-9]+\.supabase\.co/functions/v1/backup$' then raise exception 'عنوان دالة النسخ غير صالح'; end if;
  update public.backup_settings set keep_daily = p_keep_daily, keep_monthly = p_keep_monthly, endpoint = nullif(e, ''), bucket = nullif(b, ''), fn_url = p_fn_url, updated_at = now() where id = 1;
  perform private.bk_audit('backup_settings', jsonb_build_object('keep_daily', p_keep_daily, 'keep_monthly', p_keep_monthly, 'endpoint', e, 'bucket', b));
end $$;

-- القفل العام فقط. تغييره يصل صاحب النظام بإشعار، فلا يُبدَّل خلسة
create or replace function public.sa_backup_key(p_public text, p_fp text) returns void language plpgsql security definer set search_path = '' as $$
declare old text;
begin
  perform private.bk_sa();
  if coalesce(p_public, '') !~ '^age1[02-9ac-hj-np-z]{58}$' then raise exception 'مفتاح غير صالح'; end if;
  if coalesce(p_fp, '') !~ '^[0-9a-f]{12}$' then raise exception 'بصمة غير صالحة'; end if;
  select public_key into old from public.backup_settings where id = 1;
  update public.backup_settings set public_key = p_public, key_fp = p_fp, key_at = now(), updated_at = now() where id = 1;
  perform private.bk_audit('backup_key', jsonb_build_object('fp', p_fp, 'replaced', old is not null));
  perform private.bk_alert('key:' || p_fp, case when old is null then 'أُنشئ مفتاح النسخ الاحتياطي' else 'تغيّر مفتاح النسخ الاحتياطي' end, 'البصمة ' || p_fp || ' · إن لم تكن أنت من فعل ذلك فافتح النظام');
end $$;

-- نتيجة تجربة الاسترجاع التي أُجريت في متصفح صاحب النظام
create or replace function public.sa_backup_restore_log(p_run uuid, p_ok boolean, p_ms int, p_detail jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.bk_sa();
  if not exists (select 1 from public.backup_runs where id = p_run and status = 'ok') then raise exception 'النسخة غير متاحة'; end if;
  if pg_column_size(coalesce(p_detail, '{}'::jsonb)) > 20000 then raise exception 'تفاصيل كبيرة'; end if;
  insert into public.backup_checks(kind, ok, run_id, ms, detail) values ('restore', p_ok, p_run, p_ms, coalesce(p_detail, '{}'::jsonb));
end $$;

-- ===== ما تستدعيه دالة الخادم (مفتاح الخدمة) =====
create or replace function public.bk_server(p_op text, p_secret text default null, p_user uuid default null, p_key text default null, p_run uuid default null, p_error text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare s public.backup_settings; r uuid; sa boolean;
begin
  select * into s from public.backup_settings where id = 1;
  sa := exists (select 1 from public.profiles p where p.id = p_user and p.is_super_admin);
  if p_op = 'auth' then return jsonb_build_object('ok', sa or coalesce(p_secret = s.secret, false), 'sa', sa); end if;
  if not (sa or coalesce(p_secret = s.secret, false)) then raise exception 'denied' using errcode = '42501'; end if;
  if p_op = 'store' then return jsonb_build_object('endpoint', s.endpoint, 'bucket', s.bucket); end if;
  if p_op = 'known' then return jsonb_build_object('ok', exists (select 1 from public.backup_runs x, jsonb_array_elements(x.objects) o where x.deleted_at is null and o->>'k' = p_key)); end if;
  if p_op = 'now' then
    if not sa then raise exception 'denied' using errcode = '42501'; end if;
    if s.public_key is null then raise exception 'أنشئ مفتاح التشفير أولاً'; end if;
    if s.endpoint is null or s.bucket is null then raise exception 'حدّد المخزن أولاً'; end if;
    if exists (select 1 from public.backup_runs where status in ('queued', 'running') and requested_at > now() - interval '15 minutes') then raise exception 'توجد نسخة قيد التنفيذ، انتظر انتهاءها'; end if;
    insert into public.backup_runs(kind) values ('manual') returning id into r;
    insert into public.audit_log(org_id, user_id, action, table_name, after) values (null, p_user, 'backup_now', 'backup', jsonb_build_object('run', r));
    return jsonb_build_object('run', r);
  end if;
  if p_op = 'failed' then
    update public.backup_runs set status = 'failed', finished_at = now(), error = left(p_error, 300) where id = p_run and status = 'queued';
    return '{}'::jsonb;
  end if;
  raise exception 'op';
end $$;

do $$ declare f regprocedure; begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where (n.nspname = 'private' and p.proname like 'bk\_%') or (n.nspname = 'public' and (p.proname like 'sa\_backup\_%' or p.proname = 'bk_server')) loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
end $$;
grant execute on function public.sa_backup_state(), public.sa_backup_objects(uuid), public.sa_backup_save(int, int, text, text, text), public.sa_backup_key(text, text), public.sa_backup_restore_log(uuid, boolean, int, jsonb) to authenticated;
grant execute on function public.bk_server(text, text, uuid, text, uuid, text) to service_role;

do $$ begin
  perform 1 from pg_extension where extname = 'pg_cron';
  if found then
    execute $c$select cron.schedule('aqar-backup', '0 0 * * *', 'select private.bk_daily()')$c$;
    execute $c$select cron.schedule('aqar-backup-watch', '17 * * * *', 'select private.bk_watch()')$c$;
  end if;
end $$;
notify pgrst, 'reload schema';


-- ############################################################################
-- من الملف: 069_unit_ok.sql
-- ############################################################################

-- 069 (0.116.0، 1-1-2027): تأكيد الحفظ على وحدة تحت الصيانة أو إيجار على وحدة بلا مستأجرها الحالي
-- التطبيق ينبّه ولا يمنع. فإن أكّد المستخدم حُفظ تأكيده على العقد أو السند (unitOk)،
-- وختمه الخادم (الاسم والوقت) وكتبه في سجل التدقيق. التأكيد المسجَّل لا يتغير ولا يُمحى ولا يُكتب مرتين.
-- شغّله في SQL Editor قبل رفع الموقع 0.116.0. لا يغيّر أي سجل، ولا يمنع أي حفظ، وإعادة تشغيله لا تضر.

insert into private.rec_fields(col, path, title, kind, vals, len)
select c, p, t, k, null, n from (values ('leases'), ('txns')) x(c),
  (values ('unitOk','أكمل رغم تنبيه حالة الوحدة','arr',null::int), ('unitOk.id','معرّف التأكيد','text',64), ('unitOk.u','الوحدة وقت التأكيد','id',64),
    ('unitOk.w','سبب التنبيه','text',300), ('unitOk.by','من أكّد','text',120), ('unitOk.byId','معرّف من أكّد','id',64), ('unitOk.at','وقت التأكيد','stamp',null)) f(p,t,k,n)
on conflict (col, path) do nothing;

create or replace function private.rec_unit_log() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare o jsonb := '[]'; e jsonb; res jsonb; st jsonb; n int := 0;
begin
  -- الحفظ (upsert) فوق سجل موجود يُكتب في UPDATE وحده
  if tg_op = 'UPDATE' then
    if new.data -> 'unitOk' is not distinct from old.data -> 'unitOk' then return new; end if;
    if jsonb_typeof(old.data -> 'unitOk') = 'array' then o := old.data -> 'unitOk'; end if;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
  if jsonb_typeof(new.data -> 'unitOk') is distinct from 'array' then
    if o <> '[]' then new.data := jsonb_set(new.data, '{unitOk}', o); else new.data := new.data - 'unitOk'; end if;
    return new;
  end if;
  if private.my_role(new.org_id) is null and private.support_level(new.org_id) is null then return new; end if;
  st := jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'byId', coalesce(auth.uid()::text, ''), 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  res := o;
  for e in select x from jsonb_array_elements(new.data -> 'unitOk') x loop
    continue when jsonb_typeof(e) <> 'object' or coalesce(e ->> 'id', '') = '' or exists (select 1 from jsonb_array_elements(res) y where y ->> 'id' = e ->> 'id');
    n := n + 1; exit when n > 5;
    res := res || jsonb_build_array((e - '{by,byId,at}'::text[]) || st);
    if not new.data ? 'demo' then
      insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'unit_ok', 'records.' || new.col, new.id,
        jsonb_build_object('u', left(e ->> 'u', 64), 'w', left(e ->> 'w', 300), 'no', new.data ->> 'no', 'by', st -> 'by'));
    end if;
  end loop;
  new.data := case when res = '[]' then new.data - 'unitOk' else jsonb_set(new.data, '{unitOk}', res) end;
  return new;
end $$;
revoke execute on function private.rec_unit_log() from public, anon, authenticated;
-- بعد zz_doc_no (046) حتى يُكتب الرقم النهائي
drop trigger if exists zzz_rec_unit on public.records;
create trigger zzz_rec_unit before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col in ('leases', 'txns')) execute function private.rec_unit_log();

select 'تم تطبيق ملف 069 بنجاح' as "النتيجة", (select count(*) from pg_trigger where tgname = 'zzz_rec_unit') = 1 as "سجل التأكيد",
  (select count(*) from private.rec_fields where path like 'unitOk%') = 14 as "الخانات";


-- ############################################################################
-- من الملف: 070_prop_color_logo.sql
-- ############################################################################

-- 070: لون العقار وشعاره. خانتان جديدتان للعقار، والشعار صورة مضمّنة صغيرة فقط. يمكن تشغيله أكثر من مرة
insert into private.rec_fields(col, path, title, kind, req, vals, len) values
  ('props', 'color', 'لون العقار', 'text', false, '{navy,brown,olive,pink,indigo,coal}', 10),
  ('props', 'logo', 'شعار العقار', 'text', false, null, 12000)
on conflict (col, path) do update set title = excluded.title, kind = excluded.kind, vals = excluded.vals, len = excluded.len;
update private.rec_sizes set max_bytes = 32768 where col = 'props';

alter table public.records drop constraint if exists records_prop_logo_check;
alter table public.records add constraint records_prop_logo_check check (
  col <> 'props' or coalesce(data ->> 'logo', '') = '' or data ->> 'logo' ~ '^data:image/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$'
);


-- ############################################################################
-- من الملف: 071_prop_icon.sql
-- ############################################################################

-- 071: رمز العقار من قائمة ثابتة (يظهر مكان رسمة المبنى حين لا شعار). يمكن تشغيله أكثر من مرة
insert into private.rec_fields(col, path, title, kind, req, vals, len) values
  ('props', 'icon', 'رمز العقار', 'text', false, '{house,villa,flats,tower,cmp,shop,mall,store,ind,craft,farm,chalet,palm,park}', 10)
on conflict (col, path) do update set title = excluded.title, kind = excluded.kind, vals = excluded.vals, len = excluded.len;


-- ############################################################################
-- من الملف: 072_refund_over.sql
-- ############################################################################

-- 072 (2-1-2027): رد التأمين والعربون فوق المحصّل يخضع لحد الاعتماد
-- الرد في حدود المحصّل فعلاً يمر كما كان. وما زاد عليه يُكتب على السند وفي سجل التدقيق، وإن تجاوز حد الاعتماد لزمه طلب معتمد.
-- «المحصّل» من كل عقود المستأجر نفسه في الوحدة نفسها (والحجز وحده بسنداته). سندات المخالصة لا تمر من هنا.
-- شغّله في SQL Editor بعد 071. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link) values
 ('txns','over','الزيادة على المحصّل','num',false,null,0,1000000000,null,null),
 ('apr','over','الزيادة على المحصّل','num',false,null,0,1000000000,null,null)
on conflict (col, path) do nothing;

-- المتاح للرد على عقد: المحصّل ناقص المردود والمخصوم، وناقص طلبات الرد التي لم يصدر سندها. null = لا عقد
create or replace function private.refund_ids(p_org uuid, p_lease text) returns text[]
language sql stable security definer set search_path = '' as $$
  select case when l.data ? 'bk' then array[l.id] else array(
      select q.id from public.records q where q.org_id = p_org and q.col = 'leases' and not q.data ? 'bk'
        and (q.id = l.id or (q.data->>'tenantId' = l.data->>'tenantId' and q.data->>'unitId' = l.data->>'unitId' and coalesce(q.data->>'void', '') in ('', 'false')))) end
  from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = p_lease
$$;
revoke execute on function private.refund_ids(uuid, text) from public, anon, authenticated;

create or replace function private.refund_avail(p_org uuid, p_lease text, p_cat text, p_skip text, p_apr text) returns numeric
language plpgsql stable security definer set search_path = '' as $$
declare ids text[] := private.refund_ids(p_org, p_lease); dep boolean := p_cat = 'رد تأمين'; v numeric;
begin
  if ids is null then return null; end if;
  if dep then
    -- كما في المخالصة (fin_held)، ومعه المخصوم من تأمين الحجز. والسند الجاري تعديله لا يُحسب على نفسه
    select coalesce(sum(private.fin_held(p_org, l.id, l.data) - coalesce(private.push_num(l.data->'bk'->'secCut'->>'amount'), 0)), 0) into v
      from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = any(ids);
    v := v + coalesce((select sum(private.push_num(t.data->>'amount')) from public.records t where t.org_id = p_org and t.col = 'txns' and t.id = p_skip
        and t.data->>'kind' = 'out' and t.data->>'cat' = 'رد تأمين' and t.data->>'leaseId' = any(ids) and coalesce(t.data->>'void', '') in ('', 'false')), 0);
  else
    -- المدفوع مقدماً: كل ما دُفع. والعربون: دفعات الحجز، وفي العقد العادي سندات العربون وحدها
    select coalesce(sum(case when t.data->>'kind' = 'in' and (t.data->>'cat' in ('عربون حجز','باقي الحجز')
              or (t.data->>'cat' in ('إيجار','مستحقات إضافية') and (p_cat = 'رد مدفوع مقدماً' or l.data ? 'bk'))) then private.push_num(t.data->>'amount')
            when t.data->>'kind' = 'out' and t.data->>'cat' in ('رد عربون','رد مدفوع مقدماً') and t.id <> coalesce(p_skip, '') then -private.push_num(t.data->>'amount')
            else 0 end), 0) into v
      from public.records t join public.records l on l.org_id = t.org_id and l.col = 'leases' and l.id = t.data->>'leaseId'
      where t.org_id = p_org and t.col = 'txns' and t.data->>'leaseId' = any(ids) and coalesce(t.data->>'void', '') in ('', 'false');
  end if;
  return round(v - coalesce((select sum(private.push_num(a.data->>'amount')) from public.records a
      where a.org_id = p_org and a.col = 'apr' and a.id <> coalesce(p_apr, '') and a.data->>'leaseId' = any(ids)
        and case when dep then a.data->>'cat' = 'رد تأمين' else a.data->>'cat' in ('رد عربون','رد مدفوع مقدماً') end
        and (a.data->>'status' = 'pending' or (a.data->>'status' = 'approved' and not exists (select 1 from public.records t where t.org_id = p_org and t.col = 'txns' and t.data->>'apr' = a.id)))), 0), 3);
end $$;
revoke execute on function private.refund_avail(uuid, text, text, text, text) from public, anon, authenticated;

-- منع التجزئة: زيادات اليوم نفسه على عقود المستأجر نفسها (سندات بلا اعتماد وطلبات منتظرة)
create or replace function private.refund_day(p_org uuid, p_lease text, p_date text, p_skip text) returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(private.push_num(r.data->>'over')), 0) from public.records r
  where r.org_id = p_org and r.col in ('txns','apr') and r.id <> coalesce(p_skip, '') and r.data->>'leaseId' = any(private.refund_ids(p_org, p_lease))
    and coalesce(r.data->>'void', '') in ('', 'false') and not r.data ? 'demo'
    and case when r.col = 'apr' then r.data->>'status' = 'pending' else coalesce(r.data->>'apr', '') = '' end
    and (r.data->>'date' = p_date or case when pg_input_is_valid(coalesce(r.data->'created'->>'at', r.data->>'at'), 'timestamptz')
      then (coalesce(r.data->'created'->>'at', r.data->>'at')::timestamptz at time zone 'Asia/Kuwait')::date = (now() at time zone 'Asia/Kuwait')::date else false end)
$$;
revoke execute on function private.refund_day(uuid, text, text, text) from public, anon, authenticated;

-- للشاشة قبل الحفظ
create or replace function public.refund_check(p_org uuid, p_lease text, p_cat text, p_date text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when private.can_op(p_org, 'txns.create') then
    jsonb_build_object('avail', private.refund_avail(p_org, p_lease, p_cat, '', ''), 'day', private.refund_day(p_org, p_lease, p_date, '')) end
$$;
revoke execute on function public.refund_check(uuid, text, text, text) from public, anon;
grant execute on function public.refund_check(uuid, text, text, text) to authenticated;

create or replace function private.refund_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare nw jsonb := new.data; od jsonb; q jsonb; k text; av numeric; ov numeric := 0; lim numeric;
begin
  if jsonb_typeof(nw) is distinct from 'object' then return new; end if;
  if tg_op = 'UPDATE' then
    od := old.data;
    -- «الزيادة» يكتبها الخادم وحده
    nw := (nw - 'over') || case when od ? 'over' then jsonb_build_object('over', od->'over') else '{}' end;
    new.data := nw;
    if new.col = 'apr' or od ? 'demo' then return new; end if;
    if (select bool_and(nw->>f is not distinct from od->>f) from unnest('{kind,amount,cat,leaseId,apr,void}'::text[]) f) then return new; end if;
  elsif private.demo_new(new.org_id, nw) or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  else
    nw := nw - 'over'; new.data := nw;
  end if;
  if coalesce(nw->>'void', '') not in ('', 'false') or (new.col = 'txns' and nw->>'kind' is distinct from 'out')
     or coalesce(nw->>'cat', '') not in ('رد تأمين','رد عربون','رد مدفوع مقدماً') then
    new.data := nw - 'over'; return new; end if;
  perform pg_advisory_xact_lock(hashtextextended('refund:' || new.org_id::text || ':' || coalesce(nw->>'leaseId', ''), 0));
  k := case when new.col = 'txns' then coalesce(nw->>'apr', '') else '' end;
  if k <> '' then
    select r.data into q from public.records r where r.org_id = new.org_id and r.col = 'apr' and r.id = k;
    if q->>'leaseId' is distinct from nw->>'leaseId' then raise exception 'سند الصرف لا يطابق طلباً معتمداً' using errcode = '23514', detail = 'state'; end if;
    ov := coalesce(private.push_num(q->>'over'), 0);
  else
    av := private.refund_avail(new.org_id, nw->>'leaseId', nw->>'cat', case when new.col = 'txns' then new.id else '' end, case when new.col = 'apr' then new.id else '' end);
    -- رد بلا عقد مصروف عادي يحكمه spend_guard
    if av is null then new.data := nw - 'over'; return new; end if;
    ov := greatest(0, round(coalesce(private.push_num(nw->>'amount'), 0) - greatest(0, av), 3));
    if new.col = 'txns' and ov > 0 then
      select o.apr_limit into lim from public.organizations o where o.id = new.org_id;
      if lim is not null and ov + private.refund_day(new.org_id, nw->>'leaseId', nw->>'date', new.id) > lim then
        raise exception 'الرد يزيد على المحصّل فوق حد الاعتماد: يلزم طلب اعتماد' using errcode = '23514', detail = 'state'; end if;
    end if;
  end if;
  new.data := (nw - 'over') || case when ov > 0 then jsonb_build_object('over', ov) else '{}' end;
  if new.col = 'txns' and ov > 0 then
    insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'refund_over', 'txns', new.id,
      jsonb_build_object('no', nw->>'no', 'cat', nw->>'cat', 'amount', nw->>'amount', 'over', ov, 'leaseId', nw->>'leaseId', 'apr', k,
      -- بالخانات التي يعرضها سجل «حُفظ رغم التحذير» في الإعدادات
      'a', ov, 't', coalesce(nw->>'cat', '') || ' فوق المحصّل', 'name', coalesce((select r.data->>'name' from public.records r where r.org_id = new.org_id and r.col = 'tenants' and r.id = nw->>'tenantId'), ''),
      'u', 'الرد ' || coalesce(nw->>'amount', ''), 'by', coalesce((select p.full_name from public.profiles p where p.id = auth.uid()), '')));
  end if;
  return new;
end $$;
revoke execute on function private.refund_guard() from public, anon, authenticated;
drop trigger if exists a4_rec_refund on public.records;
create trigger a4_rec_refund before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col in ('txns','apr')) execute function private.refund_guard();

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 072 بنجاح' as "النتيجة",
  (select count(*) from pg_trigger where tgname = 'a4_rec_refund') = 1 as "الحماية",
  (select count(*) from private.rec_fields where path = 'over' and col in ('txns','apr')) = 2 as "الخانات";


-- ############################################################################
-- من الملف: 073_keys_assets.sql
-- ############################################################################

-- 073 (0.123.0، 2-1-2027): سجل المفاتيح ومواعيد صيانة الأصول (النقطة 26، الأمر الثاني).
-- 1) نوع جديد keys: مفتاح في عقار أو وحدة (اسمه وعدده ومن بحوزته وتاريخ التسليم والاستلام وسجل الحركة).
-- 2) خانتان للأصل: next (الصيانة القادمة) وevery (كل كم شهر).
-- 3) خانة keysOk على العقد: تأكيد إكمال الإخلاء ومفاتيح لم تُستلم. يختمه الخادم ويكتبه في سجل التدقيق ولا يتغير.
-- المفاتيح يقرؤها المدير والمحاسب والمشاهد، ويكتبها المدير والمحاسب. لا يعدّل أي سجل موجود، وإعادة تشغيله لا تضر.
-- شغّله بعد 072 وقبل رفع الموقع 0.123.0.

alter table public.records drop constraint if exists records_col_check;
alter table public.records add constraint records_col_check check (col in ('props','units','tenants','leases','txns','maint','docs','vendors','apr','assets','mctr','mtypes','owners','grnt','msgs','keys'));
insert into private.rec_sizes values ('keys','مفتاح',16384) on conflict (col) do update set title = excluded.title, max_bytes = excluded.max_bytes;
insert into private.rec_modes(col, ord, mode) values ('keys', 17, 'reject') on conflict (col) do nothing;

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link)
  select 'keys', f.path, f.title, f.kind, f.req, f.vals, f.lo, f.hi, f.len, f.link
  from private.rec_fields f where f.col = 'tenants' and (f.path in ('id','demo') or f.path like 'created%' or f.path like 'void%')
on conflict (col, path) do nothing;

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link) values
 ('keys','propId','العقار','id',true,null,null,null,64,'props'),
 ('keys','unitId','الوحدة','id',false,null,null,null,64,null),
 ('keys','name','اسم المفتاح','text',true,null,null,null,80,null),
 ('keys','count','عدد النسخ','num',true,null,1,200,null,null),
 ('keys','held','العدد المسلَّم','num',false,null,0,200,null,null),
 ('keys','holder','من بحوزته','text',false,null,null,null,160,null),
 ('keys','leaseId','العقد','id',false,null,null,null,64,null),
 ('keys','out','تاريخ التسليم','date',false,null,null,null,null,null),
 ('keys','note','ملاحظات','text',false,null,null,null,500,null),
 ('keys','log','سجل الحركة','arr',false,null,null,null,null,null),
 ('keys','log.holder','من كان بحوزته','text',false,null,null,null,160,null),
 ('keys','log.n','العدد المستلم','num',false,null,0,200,null,null),
 ('keys','log.out','تاريخ التسليم','date',false,null,null,null,null,null),
 ('keys','log.back','تاريخ الاستلام','date',false,null,null,null,null,null),
 ('keys','log.leaseId','العقد','id',false,null,null,null,64,null),
 ('keys','log.by','سجّلها','text',false,null,null,null,120,null),
 ('keys','log.byId','معرّف من سجّل','id',false,null,null,null,64,null),
 ('keys','log.at','وقت التسجيل','stamp',false,null,null,null,null,null),
 ('assets','next','الصيانة القادمة','date',false,null,null,null,null,null),
 ('assets','every','كل كم شهر','num',false,null,1,120,null,null),
 ('leases','keysOk','إخلاء ومفاتيح لم تُستلم','arr',false,null,null,null,null,null),
 ('leases','keysOk.id','معرّف التأكيد','text',false,null,null,null,64,null),
 ('leases','keysOk.w','المفاتيح الناقصة','text',false,null,null,null,500,null),
 ('leases','keysOk.by','من أكّد','text',false,null,null,null,120,null),
 ('leases','keysOk.byId','معرّف من أكّد','id',false,null,null,null,64,null),
 ('leases','keysOk.at','وقت التأكيد','stamp',false,null,null,null,null,null)
on conflict (col, path) do nothing;

create index if not exists records_keys_lease on public.records (org_id, (data->>'leaseId')) where col = 'keys';

create or replace function private.op_sec(c text) returns text
language sql immutable set search_path = '' as $$
  select case when c in ('props','units','owners') then 'props' when c in ('tenants','leases','grnt','msgs','keys') then 'people' when c in ('vendors','apr') then 'txns' when c in ('assets','mctr','mtypes') then 'maint' else c end
$$;

do $$
declare d text;
begin
  d := pg_get_functiondef('private.rec_write(uuid,text,text)'::regprocedure);
  if position('''keys''' in d) = 0 then
    if position('when c = ''owners'' then false' in d) = 0 then raise exception '073: لم يُعثر على موضع rec_write. لم يتغير شيء'; end if;
    execute replace(d, 'when c = ''owners'' then false', 'when c = ''keys'' then m.role = ''accountant'' and private.op_any(m, c) and private.sees_prop(m, prop)
      when c = ''owners'' then false');
  end if;
  -- دمج العقار المكرر: مفاتيحه تنتقل معه
  d := pg_get_functiondef('private.merge_calc(uuid,text,text,text)'::regprocedure);
  if position('''keys''' in d) = 0 then
    if position('''apr'',''grnt''' in d) = 0 then raise exception '073: لم يُعثر على موضع merge_calc. لم يتغير شيء'; end if;
    execute replace(d, '''apr'',''grnt''', '''apr'',''grnt'',''keys''');
  end if;
end $$;

create or replace function private.rec_keys_log() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare o jsonb := '[]'; e jsonb; res jsonb; st jsonb; n int := 0;
begin
  if tg_op = 'UPDATE' then
    if new.data -> 'keysOk' is not distinct from old.data -> 'keysOk' then return new; end if;
    if jsonb_typeof(old.data -> 'keysOk') = 'array' then o := old.data -> 'keysOk'; end if;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
  if jsonb_typeof(new.data -> 'keysOk') is distinct from 'array' then
    if o <> '[]' then new.data := jsonb_set(new.data, '{keysOk}', o); else new.data := new.data - 'keysOk'; end if;
    return new;
  end if;
  if private.my_role(new.org_id) is null and private.support_level(new.org_id) is null then return new; end if;
  st := jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'byId', coalesce(auth.uid()::text, ''), 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  res := o;
  for e in select x from jsonb_array_elements(new.data -> 'keysOk') x loop
    continue when jsonb_typeof(e) <> 'object' or coalesce(e ->> 'id', '') = '' or exists (select 1 from jsonb_array_elements(res) y where y ->> 'id' = e ->> 'id');
    n := n + 1; exit when n > 5;
    res := res || jsonb_build_array((e - '{by,byId,at}'::text[]) || st);
    if not new.data ? 'demo' then
      insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'keys_missing', 'records.leases', new.id,
        jsonb_build_object('w', left(e ->> 'w', 500), 'no', new.data ->> 'no', 'by', st -> 'by'));
    end if;
  end loop;
  new.data := case when res = '[]' then new.data - 'keysOk' else jsonb_set(new.data, '{keysOk}', res) end;
  return new;
end $$;
revoke execute on function private.rec_keys_log() from public, anon, authenticated;
drop trigger if exists zzz_rec_keys on public.records;
create trigger zzz_rec_keys before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col = 'leases') execute function private.rec_keys_log();

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 073 بنجاح' as "النتيجة",
  (select count(*) from pg_trigger where tgname = 'zzz_rec_keys') = 1 as "سجل التأكيد",
  (select count(*) from private.rec_fields where col = 'keys') > 20 as "خانات المفاتيح",
  position('''keys''' in pg_get_functiondef('private.rec_write(uuid,text,text)'::regprocedure)) > 0 as "صلاحية الكتابة";


-- ############################################################################
-- من الملف: 074_prop_colors_more.sql
-- ############################################################################

-- 074: 12 لوناً إضافياً للعقار. يوسّع القيم المقبولة لخانة «لون العقار» فقط. يمكن تشغيله أكثر من مرة
update private.rec_fields set vals = '{navy,brown,olive,pink,indigo,coal,royal,petrol,plum,maroon,slate,sand,brick,forest,sky,mustard,aubergine,choco}' where col = 'props' and path = 'color';


-- ############################################################################
-- من الملف: 075_plans.sql
-- ############################################################################

-- 075: الباقات والاشتراكات (النقطة 32، الإصدار 0.130.0). يمكن تشغيله أكثر من مرة.
-- الأسعار فارغة (تظهر «يُحدد لاحقاً») ويحددها صاحب النظام من لوحته دون كود.

-- ---------- الباقات ----------
alter table public.plans add column if not exists code text;
alter table public.plans add column if not exists units_max int;        -- فارغ = بلا حد
alter table public.plans add column if not exists users_max int;        -- فارغ = بلا حد، والمستأجر لا يُحسب
alter table public.plans add column if not exists price_month numeric(12,3);
alter table public.plans add column if not exists price_year numeric(12,3);
alter table public.plans add column if not exists contact boolean not null default false; -- «تواصل لمعرفة الأسعار»
alter table public.plans add column if not exists features text not null default '';
alter table public.plans add column if not exists sort int not null default 0;
alter table public.plans alter column billing set default 'monthly';
create unique index if not exists plans_code on public.plans(code) where code is not null;
alter table public.plans drop constraint if exists plans_vals;
alter table public.plans add constraint plans_vals check (
  (units_max is null or units_max > 0) and (users_max is null or users_max > 0)
  and (price_month is null or price_month >= 0) and (price_year is null or price_year >= 0));

insert into public.plans(code, name, units_max, users_max, contact, features, sort) values
  ('start', 'البداية', 20, 2, false, 'كل مزايا النظام', 1),
  ('office', 'المكتب', 100, 5, false, 'كل مزايا النظام', 2),
  ('pro', 'المحترف', 300, 15, false, 'كل مزايا النظام', 3),
  ('custom', 'حسب الاتفاق', null, null, true, 'كل مزايا النظام', 4)
on conflict (code) where code is not null do nothing;

insert into public.platform_settings(key, value) values ('trial_days', '92') on conflict (key) do nothing;

-- ---------- اشتراك كل عميل ----------
alter table public.organizations add column if not exists billing_cycle text;
alter table public.organizations add column if not exists sub_start date;
alter table public.organizations add column if not exists renews_on date;
alter table public.organizations drop constraint if exists organizations_cycle;
alter table public.organizations add constraint organizations_cycle check (billing_cycle is null or billing_cycle in ('month','year'));

create table if not exists public.plan_requests (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.organizations(id) on delete cascade,
  plan_id uuid not null references public.plans(id),
  cycle text not null check (cycle in ('month','year')),
  note text not null default '',
  status text not null default 'open' check (status in ('open','done','declined','cancelled')),
  by_id uuid,
  by_name text not null default '',
  at timestamptz not null default now(),
  decided_at timestamptz,
  reply text not null default ''
);
create unique index if not exists plan_requests_open on public.plan_requests(org_id) where status = 'open';
alter table public.plan_requests enable row level security;
revoke all on public.plan_requests from anon, authenticated; -- القراءة والكتابة بالدوال أدناه فقط

create or replace function private.plan_json(p public.plans) returns jsonb
language sql immutable set search_path = '' as $$
  select case when p.id is null then null else jsonb_build_object('id', p.id, 'name', p.name, 'units', p.units_max, 'users', p.users_max,
    'month', p.price_month, 'year', p.price_year, 'contact', p.contact, 'features', p.features, 'sort', p.sort, 'active', p.active) end
$$;

-- تعريف الباقات المعروض للزائر ولشاشة الاشتراك: مصدر واحد
create or replace function public.public_plans() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'trialDays', coalesce((select (value #>> '{}')::int from public.platform_settings where key = 'trial_days'), 92),
    'graceDays', 7,
    'plans', coalesce((select jsonb_agg(private.plan_json(p) order by p.sort, p.created_at) from public.plans p where p.active), '[]'::jsonb))
$$;
revoke execute on function public.public_plans() from public;
grant execute on function public.public_plans() to anon, authenticated;

create or replace function public.my_subscription(p_org uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare o public.organizations; p public.plans;
begin
  if not (coalesce(private.my_role(p_org) in ('manager','accountant'), false) or private.is_super_admin()) then
    raise exception 'not allowed' using errcode = '42501'; end if;
  select * into o from public.organizations where id = p_org;
  select * into p from public.plans where id = o.plan_id;
  return public.public_plans() || jsonb_build_object(
    'status', o.status, 'trialEnds', o.trial_ends_at, 'cycle', o.billing_cycle, 'start', o.sub_start, 'renews', o.renews_on,
    'plan', private.plan_json(p),
    'limits', jsonb_build_object('units', o.units_limit, 'users', o.users_limit),
    'used', jsonb_build_object(
      'units', (select count(*) from public.records r where r.org_id = p_org and r.col = 'units' and not (r.data ? 'void')),
      'users', (select count(*) from public.memberships m where m.org_id = p_org and m.active and m.role <> 'tenant')),
    'request', (select jsonb_build_object('plan', q.plan_id, 'name', x.name, 'cycle', q.cycle, 'status', q.status, 'note', q.note, 'reply', q.reply, 'at', q.at)
      from public.plan_requests q join public.plans x on x.id = q.plan_id where q.org_id = p_org and q.status <> 'cancelled' order by q.at desc limit 1));
end $$;
revoke execute on function public.my_subscription(uuid) from public, anon;
grant execute on function public.my_subscription(uuid) to authenticated;

-- طلب الترقية أو التخفيض: المدير وحده، ويعمل ولو كان الحساب للقراءة فقط (حتى يقدر يرقّي)
create or replace function public.request_plan(p_org uuid, p_plan uuid, p_cycle text, p_note text default '') returns void
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(private.my_role(p_org) = 'manager', false) is not true then raise exception 'الطلب للمدير فقط' using errcode = '42501'; end if;
  if p_cycle is null or p_cycle not in ('month','year') then raise exception 'اختر دورة الفوترة'; end if;
  if not exists (select 1 from public.plans where id = p_plan and active) then raise exception 'الباقة غير متاحة'; end if;
  if exists (select 1 from public.organizations where id = p_org and plan_id = p_plan and billing_cycle = p_cycle) then raise exception 'هذه باقتك الحالية'; end if;
  update public.plan_requests set status = 'cancelled', decided_at = now() where org_id = p_org and status = 'open';
  insert into public.plan_requests(org_id, plan_id, cycle, note, by_id, by_name)
  values (p_org, p_plan, p_cycle, left(btrim(coalesce(p_note, '')), 300), auth.uid(),
    coalesce((select left(btrim(full_name), 120) from public.profiles where id = auth.uid()), ''));
end $$;
revoke execute on function public.request_plan(uuid, uuid, text, text) from public, anon;
grant execute on function public.request_plan(uuid, uuid, text, text) to authenticated;

create or replace function public.cancel_plan_request(p_org uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(private.my_role(p_org) = 'manager', false) is not true then raise exception 'الطلب للمدير فقط' using errcode = '42501'; end if;
  update public.plan_requests set status = 'cancelled', decided_at = now() where org_id = p_org and status = 'open';
end $$;
revoke execute on function public.cancel_plan_request(uuid) from public, anon;
grant execute on function public.cancel_plan_request(uuid) to authenticated;

-- ---------- صاحب النظام ----------
create or replace function public.sa_plan_save(p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare r uuid := p_id; n text := left(btrim(coalesce(p ->> 'name', '')), 60);
  u int := nullif(p ->> 'units', '')::int; m int := nullif(p ->> 'users', '')::int;
begin
  if not private.is_super_admin() then raise exception 'هذا لصاحب النظام فقط' using errcode = '42501'; end if;
  if n = '' then raise exception 'اكتب اسم الباقة'; end if;
  if r is null then insert into public.plans(name) values (n) returning id into r; end if;
  update public.plans set name = n, units_max = u, users_max = m,
    price_month = nullif(p ->> 'month', '')::numeric, price_year = nullif(p ->> 'year', '')::numeric,
    contact = coalesce((p ->> 'contact')::boolean, false), features = left(btrim(coalesce(p ->> 'features', '')), 500),
    sort = coalesce(nullif(p ->> 'sort', '')::int, 0), active = coalesce((p ->> 'active')::boolean, true)
  where id = r;
  if not found then raise exception 'الباقة غير موجودة'; end if;
  -- حدود العملاء على هذه الباقة تتبعها. لا يُحذف شيء، الزيادة تُمنع فقط
  update public.organizations set units_limit = u, users_limit = m where plan_id = r;
  return r;
end $$;
revoke execute on function public.sa_plan_save(uuid, jsonb) from public, anon;
grant execute on function public.sa_plan_save(uuid, jsonb) to authenticated;

create or replace function private.apply_plan(p_org uuid, p_plan uuid, p_cycle text, p_start date, p_renews date) returns void
language plpgsql security definer set search_path = '' as $$
declare o public.organizations; p public.plans; d date := (now() at time zone 'Asia/Kuwait')::date; s date; e date; c text;
begin
  select * into o from public.organizations where id = p_org for update;
  if not found then raise exception 'العميل غير موجود'; end if;
  if p_plan is null then
    if o.plan_id is not null then
      update public.organizations set plan_id = null, units_limit = null, users_limit = null, billing_cycle = null, sub_start = null, renews_on = null where id = p_org;
      update public.subscriptions set status = 'ended' where org_id = p_org and status in ('trial','active');
    end if;
    return;
  end if;
  select * into p from public.plans where id = p_plan;
  if not found then raise exception 'الباقة غير موجودة'; end if;
  c := coalesce(p_cycle, o.billing_cycle, 'month');
  s := coalesce(p_start, o.sub_start, d);
  e := coalesce(p_renews, o.renews_on, (s + case c when 'year' then interval '1 year' else interval '1 month' end)::date);
  if e < s then raise exception 'موعد التجديد قبل تاريخ البدء'; end if;
  update public.organizations set plan_id = p.id, units_limit = p.units_max, users_limit = p.users_max,
    billing_cycle = c, sub_start = s, renews_on = e where id = p_org;
  if (o.plan_id, o.billing_cycle, o.sub_start, o.renews_on) is distinct from (p.id, c, s, e) then
    update public.subscriptions set status = 'ended' where org_id = p_org and status in ('trial','active');
    insert into public.subscriptions(org_id, plan_id, period_start, period_end, status)
    values (p_org, p.id, s, e, case when o.status = 'trial' then 'trial' else 'active' end);
  end if;
end $$;
revoke execute on function private.apply_plan(uuid, uuid, text, date, date) from public, anon, authenticated;

create or replace function public.sa_set_subscription(p_org uuid, p_plan uuid, p_cycle text, p_start date, p_renews date) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_super_admin() then raise exception 'هذا لصاحب النظام فقط' using errcode = '42501'; end if;
  perform private.apply_plan(p_org, p_plan, p_cycle, p_start, p_renews);
  update public.plan_requests set status = 'done', decided_at = now() where org_id = p_org and status = 'open' and plan_id = p_plan;
end $$;
revoke execute on function public.sa_set_subscription(uuid, uuid, text, date, date) from public, anon;
grant execute on function public.sa_set_subscription(uuid, uuid, text, date, date) to authenticated;

create or replace function public.sa_plan_requests() returns table(id uuid, org_id uuid, org text, plan text, current_plan text, cycle text, note text, by_name text, at timestamptz)
language sql stable security definer set search_path = '' as $$
  select q.id, q.org_id, o.name, p.name, c.name, q.cycle, q.note, q.by_name, q.at
  from public.plan_requests q join public.organizations o on o.id = q.org_id join public.plans p on p.id = q.plan_id
  left join public.plans c on c.id = o.plan_id
  where q.status = 'open' and private.is_super_admin() order by q.at
$$;
revoke execute on function public.sa_plan_requests() from public, anon;
grant execute on function public.sa_plan_requests() to authenticated;

create or replace function public.sa_decide_request(p_id uuid, p_ok boolean, p_reply text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare q public.plan_requests;
begin
  if not private.is_super_admin() then raise exception 'هذا لصاحب النظام فقط' using errcode = '42501'; end if;
  select * into q from public.plan_requests where id = p_id and status = 'open' for update;
  if not found then raise exception 'الطلب لم يعد مفتوحاً'; end if;
  -- الدورة تغيّرت: يبدأ موعد تجديد جديد من اليوم
  if p_ok then
    if exists (select 1 from public.organizations o where o.id = q.org_id and o.billing_cycle is distinct from q.cycle) then
      perform private.apply_plan(q.org_id, q.plan_id, q.cycle, (now() at time zone 'Asia/Kuwait')::date,
        ((now() at time zone 'Asia/Kuwait')::date + case q.cycle when 'year' then interval '1 year' else interval '1 month' end)::date);
    else perform private.apply_plan(q.org_id, q.plan_id, q.cycle, null, null);
    end if;
  end if;
  update public.plan_requests set status = case when p_ok then 'done' else 'declined' end, decided_at = now(),
    reply = left(btrim(coalesce(p_reply, '')), 300) where id = p_id;
end $$;
revoke execute on function public.sa_decide_request(uuid, boolean, text) from public, anon;
grant execute on function public.sa_decide_request(uuid, boolean, text) to authenticated;

-- ---------- فرض الحدود ----------
-- يشمل استرجاع وحدة مؤرشفة (كان يمر دون فحص)، وقفل صف العميل يمنع تجاوز الحد من جهازين معاً
create or replace function private.units_limit_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare lim int;
begin
  if new.col <> 'units' or new.data ? 'void' then return new; end if;
  if tg_op = 'UPDATE' then
    if not (old.data ? 'void') then return new; end if;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'units' and r.id = new.id) then return new;
  end if;
  select units_limit into lim from public.organizations where id = new.org_id for no key update;
  if lim is not null and (select count(*) from public.records r where r.org_id = new.org_id and r.col = 'units' and not (r.data ? 'void') and r.id <> new.id) >= lim then
    raise exception 'وصلت حد الوحدات في باقتك (%). لإضافة المزيد اطلب الترقية من «اشتراكي». بياناتك المسجلة تبقى كما هي', lim;
  end if;
  return new;
end $$;
drop trigger if exists units_limit_guard on public.records;
create trigger units_limit_guard before insert or update on public.records for each row execute function private.units_limit_guard();

create or replace function private.users_limit_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare lim int;
begin
  if not new.active or new.role = 'tenant' then return new; end if;
  if tg_op = 'UPDATE' and old.active and old.role <> 'tenant' then return new; end if;
  select users_limit into lim from public.organizations where id = new.org_id for no key update;
  if lim is not null and (select count(*) from public.memberships m where m.org_id = new.org_id and m.active and m.role <> 'tenant' and m.id <> new.id) >= lim then
    raise exception 'وصلت حد المستخدمين في باقتك (%). لإضافة المزيد اطلب الترقية من «اشتراكي»', lim;
  end if;
  return new;
end $$;

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 075 بنجاح' as "النتيجة",
  (select count(*) from public.plans) >= 4 as "الباقات",
  (select count(*) from public.plans where price_month is not null or price_year is not null) = 0 as "بلا أسعار",
  (select count(*) from pg_trigger where tgname = 'units_limit_guard') = 1 as "فرض الحد";


-- ############################################################################
-- من الملف: 076_plans_usd.sql
-- ############################################################################

-- 076: سعر بالدولار لكل باقة (الإصدار 0.131.0): الكويت ترى الدينار وغيرها الدولار. يمكن تشغيله أكثر من مرة.
-- لا تحويل تلقائي: صاحب النظام يكتب السعرين، والفارغ «يُحدد لاحقاً».

alter table public.plans add column if not exists price_month_usd numeric(12,2);
alter table public.plans add column if not exists price_year_usd numeric(12,2);
alter table public.plans drop constraint if exists plans_usd;
alter table public.plans add constraint plans_usd check (
  (price_month_usd is null or price_month_usd >= 0) and (price_year_usd is null or price_year_usd >= 0));

create or replace function private.plan_json(p public.plans) returns jsonb
language sql immutable set search_path = '' as $$
  select case when p.id is null then null else jsonb_build_object('id', p.id, 'name', p.name, 'units', p.units_max, 'users', p.users_max,
    'month', p.price_month, 'year', p.price_year, 'monthUsd', p.price_month_usd, 'yearUsd', p.price_year_usd, 'contact', p.contact, 'features', p.features, 'sort', p.sort, 'active', p.active) end
$$;

create or replace function public.my_subscription(p_org uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare o public.organizations; p public.plans;
begin
  if not (coalesce(private.my_role(p_org) in ('manager','accountant'), false) or private.is_super_admin()) then
    raise exception 'not allowed' using errcode = '42501'; end if;
  select * into o from public.organizations where id = p_org;
  select * into p from public.plans where id = o.plan_id;
  return public.public_plans() || jsonb_build_object(
    -- العملة حسب دولة حساب العميل: الكويت بالدينار وغيرها بالدولار
    'cur', case when coalesce(nullif(o.print_cfg #>> '{loc,c}', ''), 'KW') = 'KW' then 'KWD' else 'USD' end,
    'status', o.status, 'trialEnds', o.trial_ends_at, 'cycle', o.billing_cycle, 'start', o.sub_start, 'renews', o.renews_on,
    'plan', private.plan_json(p),
    'limits', jsonb_build_object('units', o.units_limit, 'users', o.users_limit),
    'used', jsonb_build_object(
      'units', (select count(*) from public.records r where r.org_id = p_org and r.col = 'units' and not (r.data ? 'void')),
      'users', (select count(*) from public.memberships m where m.org_id = p_org and m.active and m.role <> 'tenant')),
    'request', (select jsonb_build_object('plan', q.plan_id, 'name', x.name, 'cycle', q.cycle, 'status', q.status, 'note', q.note, 'reply', q.reply, 'at', q.at)
      from public.plan_requests q join public.plans x on x.id = q.plan_id where q.org_id = p_org and q.status <> 'cancelled' order by q.at desc limit 1));
end $$;
revoke execute on function public.my_subscription(uuid) from public, anon;
grant execute on function public.my_subscription(uuid) to authenticated;

create or replace function public.sa_plan_save(p_id uuid, p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare r uuid := p_id; n text := left(btrim(coalesce(p ->> 'name', '')), 60);
  u int := nullif(p ->> 'units', '')::int; m int := nullif(p ->> 'users', '')::int;
begin
  if not private.is_super_admin() then raise exception 'هذا لصاحب النظام فقط' using errcode = '42501'; end if;
  if n = '' then raise exception 'اكتب اسم الباقة'; end if;
  if r is null then insert into public.plans(name) values (n) returning id into r; end if;
  update public.plans set name = n, units_max = u, users_max = m,
    price_month = nullif(p ->> 'month', '')::numeric, price_year = nullif(p ->> 'year', '')::numeric,
    -- الخانة الغائبة (نسخة أقدم من الصفحة) تبقى كما هي
    price_month_usd = case when p ? 'monthUsd' then nullif(p ->> 'monthUsd', '')::numeric else price_month_usd end,
    price_year_usd = case when p ? 'yearUsd' then nullif(p ->> 'yearUsd', '')::numeric else price_year_usd end,
    contact = coalesce((p ->> 'contact')::boolean, false), features = left(btrim(coalesce(p ->> 'features', '')), 500),
    sort = coalesce(nullif(p ->> 'sort', '')::int, 0), active = coalesce((p ->> 'active')::boolean, true)
  where id = r;
  if not found then raise exception 'الباقة غير موجودة'; end if;
  -- حدود العملاء على هذه الباقة تتبعها. لا يُحذف شيء، الزيادة تُمنع فقط
  update public.organizations set units_limit = u, users_limit = m where plan_id = r;
  return r;
end $$;
revoke execute on function public.sa_plan_save(uuid, jsonb) from public, anon;
grant execute on function public.sa_plan_save(uuid, jsonb) to authenticated;

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 076 بنجاح' as "النتيجة",
  (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'plans' and column_name like 'price%usd') = 2 as "خانتا الدولار",
  position('''cur''' in pg_get_functiondef('public.my_subscription(uuid)'::regprocedure)) > 0 as "العملة حسب الدولة";


-- ############################################################################
-- من الملف: 077_platform_team.sql
-- ############################################################################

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


-- ############################################################################
-- تحديث ذاكرة واجهة البيانات حتى ترى الجداول الجديدة فوراً
-- ############################################################################
notify pgrst, 'reload schema';

commit;

-- فحص سريع بعد التشغيل (اختياري): يجب أن تكون كل الجداول rls = true
-- select tablename, rowsecurity as rls from pg_tables where schemaname = 'public' order by 1;
