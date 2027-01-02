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
