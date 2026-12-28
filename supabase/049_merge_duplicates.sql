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
