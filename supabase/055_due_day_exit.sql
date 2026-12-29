-- 055 (0.83.0، 29-12-2026): يوم الاستحقاق ومهلة السماح، وحزمة الإخلاء، ومفتاح غرامة التأخير (النقطة 20)
-- 1) خانات جديدة على العقد: pay (يوم الاستحقاق والمهلة) وho (المفاتيح والعدادات والبراءة والإبراء)، وعلى المستند: رقم عقده.
-- 2) إشعار الإيجار المتأخر يُحسب من آخر موعد (الاستحقاق + المهلة) كما في الشاشات، ومع الخصم والإضافي ورفع الخصم.
-- 3) غرامة التأخير مغلقة ولا رقم لها. يفتحها ويغلقها مدير المنشأة وحده، وكل فتح وإغلاق في سجل التدقيق.
-- 4) العقار المنقول تنتقل معه مواعيد عقوده وقراءات السكن.
-- شغّله في SQL Editor بعد 054 وقبل رفع الموقع 0.83.0. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

-- ===== 1) الخانات =====
insert into private.rec_fields(col, path, title, kind, vals, lo, hi, len, link) values
  ('leases','pay','موعد الدفع','obj',null,null,null,null,null), ('leases','pay.d','يوم الاستحقاق','num',null,0,31,null,null), ('leases','pay.g','مهلة السماح بالأيام','num',null,0,90,null,null),
  ('leases','ho','حزمة الإخلاء','obj',null,null,null,null,null),
  ('leases','ho.in','التسليم عند السكن','obj',null,null,null,null,null), ('leases','ho.out','الاستلام عند الإخلاء','obj',null,null,null,null,null),
  ('leases','ho.util','براءة الكهرباء والماء','obj',null,null,null,null,null), ('leases','ho.rel','إبراء الذمة','obj',null,null,null,null,null),
  ('leases','ho.util.st','حالة الكهرباء والماء','text','{ok,due,na}',null,null,null,null), ('leases','ho.util.no','رقم شهادة البراءة','text',null,null,null,60,null),
  ('leases','ho.util.amount','المتبقي للكهرباء والماء','num',null,0,1000000000,null,null), ('leases','ho.rel.bal','المتبقي يوم الإبراء','num',null,-1000000000,1000000000,null,null),
  ('leases','extras.due','الدفعة المتأخرة','date',null,null,null,null,null),
  ('docs','leaseId','العقد','id',null,null,null,64,'leases')
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, len)
  select 'leases', 'ho.' || p || '.' || f.k, f.t, f.kind, f.len from unnest(array['in','out','util','rel']) p,
    (values ('date','التاريخ','date',null::int), ('note','ملاحظات','text',2000), ('doc','المستند','id',64), ('by','سجّله','text',120), ('byId','معرّف من سجّله','id',64), ('at','وقت التسجيل','stamp',null)) f(k, t, kind, len)
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, lo, hi)
  select 'leases', 'ho.' || p || '.' || f.k, f.t, 'num', 0, f.hi from unnest(array['in','out']) p, (values ('keys','عدد المفاتيح',1000), ('elec','قراءة عداد الكهرباء',1000000000), ('water','قراءة عداد الماء',1000000000)) f(k, t, hi)
on conflict (col, path) do nothing;
update private.rec_fields set vals = '{util,maint,common,late}' where col = 'leases' and path = 'extras.src';

-- كما في 039، وتُفحص خانات المستوى الثالث الموصوفة (أجزاء حزمة الإخلاء)
create or replace function private.rec_find(p_rows public.records[])
returns table(org_id uuid, col text, rec_id text, field text, rule text, title text, detail text, link_to text, demo boolean, by_id uuid)
language plpgsql stable set search_path = '' set jit = off as $$
#variable_conflict use_column
begin
  return query
  with r as materialized (
    select x.org_id, x.col, x.id, x.updated_by, x.data, octet_length(x.data::text) as bytes, z.max_bytes,
      x.data ? 'demo' as demo, jsonb_typeof(x.data) = 'object' as ok
    from unnest(p_rows) x join private.rec_sizes z on z.col = x.col
  ), top as (
    -- السجل الذي يتجاوز نصف ميغابايت يُسجَّل حجمه فقط ولا تُفحص خاناته حتى لا يبطئ الحفظ
    select r.org_id, r.col, r.id, e.key as path, e.value as v
    from r cross join lateral jsonb_each(case when r.ok and r.bytes <= 524288 then r.data else '{}'::jsonb end) e
  ), parents as (
    select distinct f.col, split_part(f.path, '.', 1) as path from private.rec_fields f where f.path like '%.%'
  ), deep as (
    select distinct f.col, substring(f.path from '^[^.]+\.[^.]+') as path from private.rec_fields f where f.path like '%.%.%'
  ), items as (
    select t.org_id, t.col, t.id, t.path, x.v
    from top t join parents p on p.col = t.col and p.path = t.path
    cross join lateral jsonb_array_elements(case jsonb_typeof(t.v) when 'array' then t.v when 'object' then jsonb_build_array(t.v) else '[]'::jsonb end) x(v)
  ), cells as (
    select * from top
    union all
    select i.org_id, i.col, i.id, i.path || '.' || e.key, e.value
    from items i cross join lateral jsonb_each(case when jsonb_typeof(i.v) = 'object' then i.v else '{}'::jsonb end) e
    union all
    -- المستوى الثالث لما وُصف منه فقط (مثل ho.in.keys)
    select i.org_id, i.col, i.id, i.path || '.' || e.key || '.' || h.key, h.value
    from items i cross join lateral jsonb_each(case when jsonb_typeof(i.v) = 'object' then i.v else '{}'::jsonb end) e
      join deep d on d.col = i.col and d.path = i.path || '.' || e.key
      cross join lateral jsonb_each(case when jsonb_typeof(e.value) = 'object' then e.value else '{}'::jsonb end) h
  ), c as materialized (
    select a.org_id, a.col, a.id, a.path, a.v, jsonb_typeof(a.v) as t, a.v #>> '{}' as s, f.title, f.kind, f.req, f.vals, f.lo, f.hi, f.len, f.link, f.path is not null as known
    from cells a left join private.rec_fields f on f.col = a.col and f.path = a.path
  ), found as (
    -- خانة واحدة = مخالفة واحدة: أول قاعدة تنطبق
    select c.org_id, c.col, c.id, c.path, q.rule, c.title, q.detail, null::text as link_to
    from c cross join lateral (select
      case
        when not c.known then 'unknown'
        when c.t = 'null' then null
        when c.s = '' and c.t = 'string' then case when c.req then 'missing' when c.kind = 'num' then 'empty' when c.kind in ('obj','arr','flag') then 'type' end
        when c.t <> all (case c.kind when 'num' then '{number}' when 'flag' then '{number,boolean}' when 'obj' then '{object}' when 'arr' then '{array}' else '{string}' end::text[]) then 'type'
        when c.kind = 'date' and not (c.s ~ '^\d{4}-\d{2}-\d{2}$' and pg_input_is_valid(c.s, 'date')) then 'date'
        when c.kind = 'stamp' and not (c.s ~ '^\d{4}-\d{2}-\d{2}(T|$)' and pg_input_is_valid(c.s, 'timestamptz')) then 'date'
        when c.kind = 'date' and left(c.s, 4)::int not between 1950 and 2150 then 'range'
        when c.kind = 'num' and ((c.v)::text::numeric < c.lo or (c.v)::text::numeric > c.hi) then 'range'
        when c.vals is not null and c.s <> all (c.vals) then 'value'
        when c.len is not null and length(c.s) > c.len then 'len'
      end) k(rule) cross join lateral (select k.rule, case k.rule
        when 'unknown' then 'خانة غير معروفة في المخطط'
        when 'missing' then 'خانة مطلوبة وهي فارغة'
        when 'empty' then 'خانة رقم فارغة محفوظة كنص فارغ'
        when 'type' then 'المتوقع ' || case c.kind when 'num' then 'رقم' when 'flag' then 'علامة' when 'obj' then 'مجموعة خانات' when 'arr' then 'قائمة' else 'نص' end
          || ' والمحفوظ ' || case c.t when 'string' then 'نص' when 'number' then 'رقم' when 'boolean' then 'نعم/لا' when 'array' then 'قائمة' else 'مجموعة خانات' end
          || case when c.kind = 'num' and c.t = 'string' then ': «' || left(c.s, 30) || '»' else '' end
        when 'date' then 'تاريخ غير صحيح: «' || left(c.s, 30) || '»'
        when 'range' then 'خارج الحد المسموح: ' || left(c.s, 30)
        when 'value' then 'قيمة غير معروفة: «' || left(c.s, 30) || '»'
        when 'len' then 'طول النص ' || length(c.s) || ' والمسموح ' || c.len
      end) q(rule, detail)
    where k.rule is not null
    union all
    -- خانة مطلوبة غير موجودة أصلاً
    select r.org_id, r.col, r.id, f.path, 'missing', f.title, 'خانة مطلوبة غير موجودة', null
    from r join private.rec_fields f on f.col = r.col and f.req
    where r.ok and coalesce(jsonb_typeof(r.data -> f.path), 'null') = 'null'
    union all
    select r.org_id, r.col, r.id, '-', 'type', 'السجل كله', 'محتوى السجل ليس مجموعة خانات', null from r where not r.ok
    union all
    select r.org_id, r.col, r.id, '-', 'size', 'السجل كله', 'الحجم ' || ceil(r.bytes / 1024.0) || ' كيلوبايت والمسموح ' || r.max_bytes / 1024, null from r where r.bytes > r.max_bytes
    union all
    select r.org_id, r.col, r.id, 'id', 'match', 'المعرّف', 'المعرّف داخل السجل يختلف عن مفتاحه', null from r where r.ok and r.data ->> 'id' <> r.id
    union all
    -- رابط إلى سجل غير موجود في المنشأة نفسها
    select c.org_id, c.col, c.id, c.path, 'link', c.title, 'السجل المشار إليه غير موجود: ' || z.title, c.link || ':' || left(c.s, 80)
    from c join private.rec_sizes z on z.col = c.link
    where c.link is not null and c.t = 'string' and c.s <> ''
      and not exists (select 1 from public.records y where y.org_id = c.org_id and y.col = c.link and y.id = c.s)
    union all
    select r.org_id, r.col, r.id, 'ref', 'link', 'العقد أو السند', 'السجل المشار إليه غير موجود: ' || case r.data ->> 'src' when 'l' then 'عقد' else 'سند' end,
      case r.data ->> 'src' when 'l' then 'leases' else 'txns' end || ':' || left(r.data ->> 'ref', 80)
    from r where r.col = 'docs' and r.data ->> 'src' in ('l','t') and coalesce(r.data ->> 'ref', '') <> ''
      and not exists (select 1 from public.records y where y.org_id = r.org_id and y.col = case r.data ->> 'src' when 'l' then 'leases' else 'txns' end and y.id = r.data ->> 'ref')
    union all
    -- العقد: النهاية قبل البداية
    select r.org_id, r.col, r.id, 'end', 'order', 'نهاية العقد', 'النهاية ' || left(r.data ->> 'end', 10) || ' قبل البداية ' || left(r.data ->> 'start', 10), null
    from r where r.col = 'leases' and r.data ->> 'end' ~ '^\d{4}-\d{2}-\d{2}$' and r.data ->> 'start' ~ '^\d{4}-\d{2}-\d{2}$' and r.data ->> 'end' < r.data ->> 'start'
    union all
    -- السند: التصنيف لا يناسب القبض أو الصرف
    select r.org_id, r.col, r.id, 'cat', 'match', 'التصنيف', 'تصنيف «' || left(r.data ->> 'cat', 30) || '» لا يناسب سند ' || case r.data ->> 'kind' when 'in' then 'قبض' else 'صرف' end, null
    from r where r.col = 'txns' and ((r.data ->> 'kind' = 'in' and r.data ->> 'cat' in ('صيانة','كهرباء وماء','رواتب عمال','نظافة','عمولة','رد تأمين','رد عربون','مصروفات إدارية'))
      or (r.data ->> 'kind' = 'out' and r.data ->> 'cat' in ('إيجار','عربون حجز','باقي الحجز','مستحقات إضافية','تأمين','رسوم خدمات')))
    union all
    -- السند: وحدته أو مستأجره يختلفان عن عقده
    select r.org_id, r.col, r.id, k.f, 'match', k.t, '«' || k.t || '» في السند ليس كما في العقد', null
    from r join public.records l on l.org_id = r.org_id and l.col = 'leases' and l.id = r.data ->> 'leaseId'
    cross join (values ('unitId','الوحدة'),('tenantId','المستأجر')) k(f, t)
    where r.col = 'txns' and coalesce(r.data ->> k.f, '') <> '' and r.data ->> k.f <> l.data ->> k.f
    union all
    -- السند والصيانة: العقار يختلف عن عقار الوحدة
    select r.org_id, r.col, r.id, 'propId', 'match', 'العقار', 'العقار يختلف عن عقار الوحدة', null
    from r join public.records u on u.org_id = r.org_id and u.col = 'units' and u.id = r.data ->> 'unitId'
    where r.col in ('txns','maint') and coalesce(r.data ->> 'propId', '') <> '' and r.data ->> 'propId' <> u.data ->> 'propId'
    union all
    -- الوحدة: عمارتها ليست من عمارات العقار
    select r.org_id, r.col, r.id, 'bld', 'link', 'العمارة', 'العمارة غير موجودة في العقار', null
    from r join public.records p on p.org_id = r.org_id and p.col = 'props' and p.id = r.data ->> 'propId'
    where r.col = 'units' and coalesce(r.data ->> 'bld', '') <> '' and not coalesce(p.data -> 'blds', '[]'::jsonb) @> jsonb_build_array(jsonb_build_object('id', r.data ->> 'bld'))
  ), one as (
    -- عناصر القائمة تُجمع: أول مثال وعددها، وحد أقصى 40 مخالفة للسجل
    select f.org_id, f.col, f.id, left(f.path, 80) as path, f.rule, min(coalesce(f.title, '')) as title,
      min(f.detail) || case when count(*) > 1 then ' (' || count(*) || ' مرات)' else '' end as detail, min(f.link_to) as link_to,
      row_number() over (partition by f.org_id, f.col, f.id order by left(f.path, 80), f.rule) as n
    from found f group by f.org_id, f.col, f.id, left(f.path, 80), f.rule
  )
  select o.org_id, o.col, o.id, o.path, o.rule, o.title, o.detail, o.link_to, r.demo, r.updated_by
  from one o join r on r.org_id = o.org_id and r.col = o.col and r.id = o.id where o.n <= 40;
end $$;

-- ===== 2) المواعيد: نظير assets/due.js =====
-- إعداد المكتب print_cfg.due = { d: يوم الاستحقاق (0 = يوم بداية العقد)، g: المهلة بالأيام }. وما على العقد نفسه يغلبه
create or replace function private.due_n(p jsonb, k text, hi int) returns int language sql immutable set search_path = '' as $$
  select case when p ->> k ~ '^\d{1,3}$' and (p ->> k)::int <= hi then (p ->> k)::int end $$;
create or replace function private.due_cfg(p_org uuid) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('d', coalesce(private.due_n(o.print_cfg -> 'due', 'd', 31), 0), 'g', coalesce(private.due_n(o.print_cfg -> 'due', 'g', 90), 0)) from public.organizations o where o.id = p_org $$;
create or replace function private.lease_pay(l jsonb, cfg jsonb) returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_build_object('d', coalesce(private.due_n(l -> 'pay', 'd', 31), private.due_n(cfg, 'd', 31), 0), 'g', coalesce(private.due_n(l -> 'pay', 'g', 90), private.due_n(cfg, 'g', 90), 0)) $$;
-- أول يوم رقمه n في بداية الفترة أو بعدها. والشهر الأقصر آخر يوم فيه
create or replace function private.due_day(p_day date, n int) returns date language sql immutable set search_path = '' as $$
  select case when coalesce(n, 0) = 0 then p_day when a.c >= p_day then a.c else a.m2 + least(n, extract(day from (a.m2 + interval '1 month - 1 day'))::int) - 1 end
  from (select m.m1 + least(n, extract(day from (m.m1 + interval '1 month - 1 day'))::int) - 1 c, (m.m1 + interval '1 month')::date m2
    from (select date_trunc('month', p_day::timestamp)::date m1) m) a $$;
create or replace function private.due_last(p_day date, p_pay jsonb) returns date language sql immutable set search_path = '' as $$
  select private.due_day(p_day, (p_pay ->> 'd')::int) + (p_pay ->> 'g')::int $$;

-- ===== 3) المتأخر في القاعدة =====
-- كما في 052، مع الخصم والمبلغ الإضافي (l.adj) كما تحسبهما dueParts وheldParts في app.js
create or replace function private.push_charges(l jsonb, p_upto date, p_moved date, p_dec int, p_end date default null) returns table(day date, amount numeric)
language sql immutable set search_path = '' as $$
  with a as (select private.push_day(l->>'start') s, private.push_day(l->>'end') e, case l->>'per' when 'q' then 3 when 'h' then 6 when 'y' then 12 else 1 end n),
  m as (select a.*, k, (a.s + make_interval(months => k))::date d
    from a, lateral generate_series(0, least(1199, (extract(year from p_upto) - extract(year from a.s)) * 12 + extract(month from p_upto) - extract(month from a.s))::int) k),
  r as (select m.d, m.s, m.e, m.n, m.k / m.n k, private.push_num(l->>'rent') v, 1 dv from m where m.k % m.n = 0 and m.d <= coalesce(m.e, p_upto)
    union all
    select m.d, m.s, m.e, m.n, m.k / m.n, round(private.push_num(l->>'rent') / m.n + 0.000000001, p_dec), m.n from m
    where p_end is not null and m.e is not null and m.d > m.e and m.d <= p_end
      and m.k >= coalesce((select max(x.k) + x.n from m x where x.k % x.n = 0 and x.d <= x.e group by x.n), 0)),
  j as (select private.push_num(x->>'a') a, private.push_num(x->>'sign') sg, private.push_day(x->>'from') f, private.push_day(x->>'to') t, private.push_num(x->>'n') c,
      (select min(m.k / m.n) from m where m.k % m.n = 0 and m.d >= private.push_day(x->>'from')) k0
    from jsonb_array_elements(case when jsonb_typeof(l->'adj') = 'array' then l->'adj' else '[]' end) x where coalesce(x->'void', 'null') in ('null', 'false')),
  q as (select r.d, r.s, r.v, coalesce(sum(z.a) filter (where j.sg < 0), 0) dc, coalesce(sum(z.a) filter (where j.sg >= 0), 0) ad
    from r left join j on r.d >= j.f and not (j.t is not null and r.d >= j.t) and not (j.c > 0 and r.k - coalesce(j.k0, r.k + 1) >= j.c)
      left join lateral (select case when r.dv = 1 or j.f > r.e then j.a else round(j.a / r.dv + 0.000000001, p_dec) end a) z on true
    group by r.d, r.s, r.v)
  select q.d, b.b + q.ad + case when private.push_num(l->'tax'->>'r') > 0 and q.d >= coalesce(private.push_day(l->'tax'->>'from'), q.s)
      then round(b.b * private.push_num(l->'tax'->>'r') / 100 + 0.000000001, p_dec) else 0 end
  from q, lateral (select q.v - least(q.dc, q.v) b) b
  where q.d <= p_upto and (p_moved is null or q.d < p_moved) and q.d >= coalesce(private.push_day(l->>'mgFrom'), q.d)
  order by 1
$$;

-- كما في 031، مع رفع الخصم المسجل على السندات (x.lift)
create or replace function private.push_extras(p_org uuid, p_id text, l jsonb, p_upto date, p_moved date, p_dec int, p_deep int default 0) returns numeric
language plpgsql stable set search_path = '' as $$
declare s numeric := 0; o jsonb; today date := (now() at time zone 'Asia/Kuwait')::date;
begin
  if jsonb_typeof(l->'extras') = 'array' then
    select coalesce(sum(private.push_num(x->>'amount')), 0) into s from jsonb_array_elements(l->'extras') x
    where coalesce(x->>'void', '') in ('', 'false') and private.push_day(x->>'date') <= p_upto; end if;
  s := s + coalesce((select sum(private.push_num(t.data->'lift'->>'a')) from public.records t where t.org_id = p_org and t.col = 'txns' and t.data->>'leaseId' = p_id and t.data->>'kind' = 'in'
    and coalesce(t.data->>'void', '') in ('', 'false') and private.push_num(t.data->'lift'->>'a') > 0 and private.push_day(t.data->'lift'->>'due') <= p_upto), 0);
  if coalesce(private.push_day(l->>'mgFrom'), private.push_day(l->>'start')) <= p_upto then
    s := s + greatest(0, private.push_num(l->>'prevDue')) - greatest(0, private.push_num(l->>'prevPaid')); end if;
  if coalesce(l->>'from', '') <> '' then
    select data into o from public.records where org_id = p_org and col = 'leases' and id = l->>'from';
    if o is not null and coalesce(o->>'void', '') in ('', 'false') and coalesce(o->'moved'->>'sw', '') not in ('', 'false') and o->'moved'->>'to' = p_id
       and private.push_day(o->'moved'->>'date') <= least(p_upto, today) then
      s := s - private.push_credit(p_org, l->>'from', p_moved, p_dec, p_deep + 1); end if;
  end if;
  return s;
end $$;

-- كما في 052، والمتأخر ما مضى آخر موعد له وحده. due: يوم آخر دفعة تأخرت، وp_from وp_to يحصران آخر موعد لها
create or replace function private.push_late(p_org uuid, p_from date default null, p_to date default null)
returns table(lease text, prop text, unit text, due date, amount numeric)
language plpgsql stable set search_path = '' as $$
declare today date := (now() at time zone 'Asia/Kuwait')::date; dec int := private.push_dec(p_org); cfg jsonb := private.due_cfg(p_org);
begin
  return query
  with pp as (select r.id, private.push_day(r.data->'moved'->>'date') mv from public.records r where r.org_id = p_org and r.col = 'props' and coalesce(r.data->>'void', '') in ('', 'false')),
  ls as (select r.id, r.data d, u.id uid, pp.id pid, pp.mv, private.lease_pay(r.data, cfg) py from public.records r
      join public.records u on u.org_id = p_org and u.col = 'units' and u.id = r.data->>'unitId'
      join pp on pp.id = u.data->>'propId' and (pp.mv is null or pp.mv > today)
    where r.org_id = p_org and r.col = 'leases' and coalesce(r.data->>'void', '') in ('', 'false') and jsonb_typeof(r.data->'bk') is distinct from 'object'),
  ch as (select ls.*, c.last, c.total from ls cross join lateral (select max(x.day) filter (where y.z < today) last, coalesce(sum(x.amount) filter (where y.z < today), 0) total
      from private.push_charges(ls.d, today, ls.mv, dec, private.push_day(greatest(private.lease_end(p_org, ls.id, ls.d), ls.d->'evicted'->>'date'))) x,
        lateral (select private.due_last(x.day, ls.py) z) y) c
    where (p_from is null or private.due_last(c.last, ls.py) >= p_from) and (p_to is null or private.due_last(c.last, ls.py) <= p_to)),
  pd as (select t.data->>'leaseId' lid, sum(case when t.data->>'kind' = 'in' then 1 else -1 end * private.push_num(t.data->>'amount')) s
    from public.records t where t.org_id = p_org and t.col = 'txns' and coalesce(t.data->>'leaseId', '') <> '' and coalesce(t.data->>'void', '') in ('', 'false')
      and case when t.data->>'kind' = 'in' then t.data->>'cat' in ('إيجار','عربون حجز','باقي الحجز','مستحقات إضافية') else t.data->>'cat' = 'رد عربون' end group by 1),
  al as (select ch.id, ch.pid, ch.uid, ch.last, ch.total + private.push_extras(p_org, ch.id, ch.d, today, ch.mv, dec)
      + case when coalesce(ch.d->'moved'->>'sw', '') not in ('', 'false') and private.push_day(ch.d->'moved'->>'date') <= today
          and exists (select 1 from public.records n where n.org_id = p_org and n.col = 'leases' and n.id = ch.d->'moved'->>'to' and coalesce(n.data->>'void', '') in ('', 'false'))
        then private.push_credit(p_org, ch.id, ch.mv, dec) else 0 end - coalesce(pd.s, 0) amt
    from ch left join pd on pd.lid = ch.id)
  select al.id, al.pid, al.uid, al.last, round(al.amt, 3) from al where al.amt > 0.5 / 10 ^ dec;
end $$;

create or replace function private.push_daily() returns void language plpgsql security definer set search_path = '' as $$
declare g record; today date := (now() at time zone 'Asia/Kuwait')::date;
begin
  for g in select distinct m.org_id org from public.memberships m join public.account_push a on a.user_id = m.user_id where m.active loop
    begin
      with x as materialized (select l.lease || ':' || l.due k, l.prop, private.push_unit(g.org, l.unit, l.prop) t from private.push_late(g.org, today - 7, today - 1) l where l.due is not null),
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

-- ===== 4) غرامة التأخير: مفتاح للمدير وحده =====
-- print_cfg.fee = { on, k: fix مبلغ | pct نسبة من الدفعة، v }. تُكتب من set_late_fee فقط، وحفظ باقي الإعدادات لا يمسها
create or replace function public.set_late_fee(p_org uuid, p_on boolean, p_kind text default null, p_val numeric default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare o jsonb; n jsonb; act text;
begin
  if private.my_role(p_org) is distinct from 'manager' then raise exception 'غرامة التأخير لمدير المنشأة فقط' using errcode = '42501'; end if;
  if not private.org_writable(p_org) then raise exception 'الحساب للقراءة فقط' using errcode = '42501'; end if;
  select coalesce(g.print_cfg -> 'fee', '{}') into o from public.organizations g where g.id = p_org for update;
  if coalesce(p_on, false) then
    if p_kind is null or p_kind not in ('fix','pct') then raise exception 'اختر نوع الغرامة: مبلغ أو نسبة' using errcode = '23514'; end if;
    if p_val is null or not (p_val > 0) or p_val > (case p_kind when 'pct' then 100 else 1000000000 end) or p_val <> round(p_val, 3) then raise exception 'اكتب قيمة الغرامة' using errcode = '23514'; end if;
    n := jsonb_build_object('on', true, 'k', p_kind, 'v', trim_scale(p_val));
  else n := '{"on":false}'; end if;
  if n = o or (coalesce(o ->> 'on', 'false') = 'false' and n ->> 'on' = 'false') then return n; end if;
  act := case when n ->> 'on' = 'false' then 'late_fee_off' when o ->> 'on' = 'true' then 'late_fee_set' else 'late_fee_on' end;
  update public.organizations set print_cfg = coalesce(print_cfg, '{}') || jsonb_build_object('fee', n) where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id, before, after) values (p_org, auth.uid(), act, 'organizations', p_org, o,
    n || jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), '')));
  return n;
end $$;
revoke execute on function public.set_late_fee(uuid, boolean, text, numeric) from public, anon;
grant execute on function public.set_late_fee(uuid, boolean, text, numeric) to authenticated;

-- كما في 044، والغرامة تبقى كما في القاعدة مهما أرسل المتصفح
create or replace function public.set_org_print(p_org uuid, p_cfg jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.can_op(p_org, 'settings.edit') and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_cfg is not null and (jsonb_typeof(p_cfg) <> 'object' or length(p_cfg::text) > 20000) then raise exception 'invalid print settings'; end if;
  update public.organizations set print_cfg = case when print_cfg ? 'fee' then coalesce(p_cfg, '{}') || jsonb_build_object('fee', print_cfg -> 'fee') else p_cfg - 'fee' end where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_print', 'organizations', p_org);
end $function$;

-- سبب رفض غرامة على العقد، أو فارغ
create or replace function private.fee_bad(p_org uuid, d jsonb, od jsonb) returns text
language plpgsql stable security definer set search_path = '' as $$
declare nx jsonb := case when jsonb_typeof(d -> 'extras') = 'array' then d -> 'extras' else '[]' end; ox jsonb := case when jsonb_typeof(od -> 'extras') = 'array' then od -> 'extras' else '[]' end;
  e jsonb; o jsonb; f jsonb; cfg jsonb; due date; amt numeric; today date := (now() at time zone 'Asia/Kuwait')::date; dec int;
begin
  if nx = ox or nx::text not like '%"late"%' then return null; end if;
  for e in select x from jsonb_array_elements(nx) x where x ->> 'src' = 'late' loop
    select x into o from jsonb_array_elements(ox) x where x ->> 'id' = e ->> 'id' limit 1;
    if o is not null then
      if o - 'void' is distinct from e - 'void' then return 'غرامة التأخير المسجلة لا تُعدَّل، تُلغى فقط'; end if;
      if coalesce(o -> 'void', 'null') <> 'null' and coalesce(e -> 'void', 'null') = 'null' then return 'غرامة التأخير الملغاة لا ترجع'; end if;
      continue;
    end if;
    if f is null then
      select coalesce(g.print_cfg -> 'fee', '{}') into f from public.organizations g where g.id = p_org;
      cfg := private.lease_pay(d, private.due_cfg(p_org)); dec := private.push_dec(p_org);
    end if;
    if f ->> 'on' is distinct from 'true' then return 'غرامة التأخير مغلقة. يفتحها المدير من الإعدادات'; end if;
    due := private.push_day(e ->> 'due');
    if due is null or not private.due_last(due, cfg) < today then return 'الغرامة لدفعة مضى آخر موعد لها فقط'; end if;
    if (select count(*) from jsonb_array_elements(nx) x where x ->> 'src' = 'late' and x ->> 'due' = e ->> 'due' and coalesce(x -> 'void', 'null') = 'null') > 1 then return 'على هذه الدفعة غرامة تأخير مسجلة'; end if;
    select c.amount into amt from private.push_charges(d, today, null, dec, today) c where c.day = due;
    if amt is null then return 'لا توجد دفعة تستحق في هذا اليوم'; end if;
    if private.push_num(e ->> 'amount') <= 0 or private.push_num(e ->> 'amount') > (case f ->> 'k' when 'pct' then round(amt * private.push_num(f ->> 'v') / 100 + 0.000000001, dec) else private.push_num(f ->> 'v') end) then
      return 'مبلغ الغرامة لا يطابق الإعدادات'; end if;
  end loop;
  return null;
end $$;

-- كما في 045، مع حزمة الإخلاء على العقد الموقّع، ومفتاح الغرامة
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

  -- غرامة التأخير (055): لا تُضاف وخيارها مغلق، ولا بغير القيمة المضبوطة، ولا مرتين على الدفعة نفسها
  if n.col = 'leases' then ad := private.fee_bad(n.org_id, d, od); if ad is not null then return ad; end if; end if;

  if od is null then
    -- العقد الجديد: الخصم والمبلغ الإضافي للمدير وحده، كما في التعديل. ويُقبل ما وافق عليه المدير من قبل
    -- حين ينتقل كما هو إلى عقد المستأجر نفسه الجديد (إلغاء تقسيم الشقة)
    if n.col = 'leases' and not mgr and coalesce(d -> 'adj', nil) not in (nil, '[]', '""')
       and not exists (select 1 from public.records r where r.org_id = n.org_id and r.col = 'leases' and r.id = d ->> 'from'
         and r.data ->> 'tenantId' = d ->> 'tenantId' and jsonb_typeof(r.data -> 'adj') = 'array' and jsonb_typeof(d -> 'adj') = 'array'
         -- بلا اسم المسجّل ووقته، فالخادم يختمهما من جديد في العقد الجديد
         and (select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to']) || jsonb_build_object('v', e ? 'void') order by i) from jsonb_array_elements(r.data -> 'adj') with ordinality x(e, i))
           = (select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to']) || jsonb_build_object('v', e ? 'void') order by i) from jsonb_array_elements(d -> 'adj') with ordinality x(e, i))) then
      return 'الخصم والمبلغ الإضافي للمدير فقط';
    end if;
    return null;
  end if;

  if n.col = 'leases' then
    if 'void' = any(ks) and not mgr and not private.can_op(n.org_id, 'people.void') then return 'إلغاء العقد للمدير أو من منحه صلاحيته'; end if;
    if 'adj' = any(ks) and not mgr then return 'الخصم والمبلغ الإضافي للمدير فقط'; end if;
    -- بنود العقد: كل خانة إلا ما يُسجَّل عليه أثناء سريانه (المستحقات والإخلاء وحزمته والنقل والإلغاء)
    ks := array(select k from unnest(ks) k where k <> all ('{extras,evicted,moved,void,created,demo,bk,end,ho}')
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

-- ===== 5) نقل العقار: كما في 046، مع مواعيد الدفع وقراءات السكن =====
create or replace function public.transfer_accept(p_org uuid, p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; m jsonb; d text; np text := gen_random_uuid()::text; nm text := btrim(coalesce(p_name, ''));
  fo text; tn text; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  um jsonb := '{}'; tm jsonb := '{}'; lm jsonb := '{}'; r public.records; x jsonb; nid text; tid text; v numeric; n int; yr text; fs jsonb; f jsonb; nf int := 0; nx int; pt text; pf text; rn int := 0;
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

  -- العقود والحجوزات بأرصدتها يوم التسليم. رقم العقد يبقى كما في الورق إلا إن كان مستعملاً عند المستلمة، والحجز يأخذ رقماً جديداً
  for r in select l.* from private.xfer_leases(t.from_org, t.prop_id, d) l order by l.data->>'start', l.id loop
    nid := gen_random_uuid()::text; lm := lm || jsonb_build_object(r.id, nid); v := round((t.bal->>r.id)::numeric, 3);
    x := private.xfer_pick(r.data, array['no','oldNo','start','end','per','rent','deposit','purpose','notes','costs','demo'])
      || jsonb_build_object('id', nid, 'unitId', um->>(r.data->>'unitId'), 'tenantId', coalesce(tm->>(r.data->>'tenantId'), ''), 'created', jsonb_build_object('by', who, 'byId', auth.uid(), 'at', at));
    -- ضريبة الإيجار: نسبتها وتاريخ بدايتها كما في العقد (0.50.0)
    if private.xfer_num(r.data->'tax'->>'r') between 0.01 and 100 then
      x := x || jsonb_build_object('tax', jsonb_build_object('r', private.xfer_num(r.data->'tax'->>'r'), 'from', coalesce(r.data->'tax'->>'from', r.data->>'start')));
    end if;
    -- يوم الاستحقاق والمهلة كما كانا عند المسلِّمة، ولو من إعداد مكتبها. وقراءات السكن بلا أرقام مستنداتها (0.83.0)
    if jsonb_typeof(r.data->'bk') is distinct from 'object' then
      x := x || jsonb_build_object('pay', private.lease_pay(r.data, private.due_cfg(t.from_org)));
      if jsonb_typeof(r.data->'ho'->'in') = 'object' then x := x || jsonb_build_object('ho', jsonb_build_object('in', private.xfer_pick(r.data->'ho'->'in', array['date','keys','elec','water','note']))); end if;
    end if;
    -- أسطر الخصم والمبلغ الإضافي السارية (0.59.0)، بلا أسماء موظفي الجهة المسلِّمة
    if jsonb_typeof(r.data->'adj') = 'array' then
      x := x || jsonb_build_object('adj', coalesce((select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to'])) from jsonb_array_elements(r.data->'adj') e where not e ? 'void'), '[]'::jsonb));
    end if;
    if jsonb_typeof(r.data->'bk') = 'object' then x := x || jsonb_build_object('bk', private.xfer_pick(r.data->'bk', array['per','inT','outT'])); end if;
    -- الحجز المستلَم يأخذ حرف الجهة المستلمة ورقمها التالي
    if jsonb_typeof(r.data->'bk') = 'object' and (r.data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]+/[0-9]{4}$' or private.no_used(p_org, 'leases', r.data->>'no', '') is not null) then
      yr := case when r.data->>'no' ~ ' [0-9]+/[0-9]{4}$' then right(r.data->>'no', 4) else to_char(now(), 'YYYY') end;
      perform pg_advisory_xact_lock(hashtextextended(p_org::text || '/bk/' || yr, 0));
      select coalesce(nullif(g.print_cfg->'no'->>'book', ''), 'ح') into pf from public.organizations g where g.id = p_org;
      if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then pf := 'ح'; end if;
      select coalesce(max(substring(b.data->>'no' from ' ([0-9]{1,8})/')::int), 0) + 1 into n from public.records b
        where b.org_id = p_org and b.col = 'leases' and b.data->>'no' ~ ('^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/' || yr || '$');
      x := x || jsonb_build_object('no', pf || ' ' || n || '/' || yr);
    -- 0.66.0: رقم العقد المستعمل عند المستلمة لا يتكرر: يأخذ العقد رقمها التالي (يعطيه زناد الترقيم) ويبقى رقم الورق في oldNo
    elsif jsonb_typeof(r.data->'bk') is distinct from 'object' and private.no_used(p_org, 'leases', r.data->>'no', '') is not null then
      select coalesce(nullif(g.print_cfg->'no'->>'lease', ''), 'ع') into pf from public.organizations g where g.id = p_org;
      if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then pf := 'ع'; end if;
      x := x || jsonb_build_object('no', pf || ' ?/' || to_char(now(), 'YYYY'), 'oldNo', left(concat_ws('، ', nullif(r.data->>'oldNo', ''), r.data->>'no'), 120));
      rn := rn + 1;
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
  return jsonb_build_object('prop', np, 'files', nf, 'renum', rn);
end $$;

revoke execute on function private.due_n(jsonb, text, int), private.due_cfg(uuid), private.lease_pay(jsonb, jsonb), private.due_day(date, int), private.due_last(date, jsonb), private.push_charges(jsonb, date, date, int, date),
  private.push_extras(uuid, text, jsonb, date, date, int, int), private.push_late(uuid, date, date), private.push_daily(), private.fee_bad(uuid, jsonb, jsonb), private.rec_find(public.records[]), private.rec_state(text, public.records, jsonb) from public, anon, authenticated;

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر وفيه t ثلاث مرات. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 055 بنجاح' as "النتيجة", (select count(*) from private.rec_fields where (col = 'leases' and (path = 'pay' or path like 'pay.%' or path = 'ho' or path like 'ho.%' or path = 'extras.due')) or (col = 'docs' and path = 'leaseId')) = 44 as "الخانات",
  to_regprocedure('public.set_late_fee(uuid,boolean,text,numeric)') is not null as "مفتاح الغرامة", private.due_day(date '2027-02-28', 31) = date '2027-02-28' as "المواعيد";
