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
