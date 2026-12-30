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
