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
