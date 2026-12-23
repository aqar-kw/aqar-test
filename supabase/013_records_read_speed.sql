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
