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
