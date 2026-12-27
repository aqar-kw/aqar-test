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
