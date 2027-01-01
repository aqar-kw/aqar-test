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
