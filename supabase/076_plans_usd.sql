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
