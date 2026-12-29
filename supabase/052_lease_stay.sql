-- 052 (الإصدار 0.80.0، البند 181): العقد المنتهي والمستأجر ما زال في الوحدة
-- الحالة مشتقة من العقد نفسه، ولا خانة جديدة في السجلات: عقد مضت نهايته بلا تسليم مسجل ولا عقد لاحق على الوحدة.
-- يُشغَّل بعد 051. يعيد تعريف دوال فقط ولا يغيّر أي سجل، ويصلح تشغيله أكثر من مرة.

-- آخر يوم الوحدة فيه مشغولة: نهاية العقد، أو اليوم السابق للتسليم إن كان بعدها (يوم التسليم نفسه شاغرة)، أو '9999-12-31' لعقد مفتوح أو مستأجر ما زال في الوحدة.
-- ومثلها في التطبيق stay() وlEnd()
create or replace function private.lease_end(p_org uuid, p_id text, d jsonb) returns text
language plpgsql stable security definer set search_path = '' as $$
declare e text := coalesce(d ->> 'end', ''); ev text := coalesce(d -> 'evicted' ->> 'date', ''); mv text := coalesce(d -> 'moved' ->> 'date', '');
  big constant text := '9999-12-31'; o text := '9999-12-31'; u text := d ->> 'unitId'; ud jsonb; us text[]; nx text;
begin
  if e = '' then return big; end if;
  if jsonb_typeof(d -> 'bk') = 'object' then return e; end if;
  if jsonb_typeof(d -> 'evicted') = 'object' then
    if ev <= e or not pg_input_is_valid(ev, 'date') then return e; end if; o := (ev::date - 1)::text;
  elsif e >= (now() at time zone 'Asia/Kuwait')::date::text then return e; end if;
  if jsonb_typeof(d -> 'moved') = 'object' and pg_input_is_valid(mv, 'date') then o := least(o, (mv::date - 1)::text); end if;
  if ev = '' then
    select r.data into ud from public.records r where r.org_id = p_org and r.col = 'units' and r.id = u;
    if ud is null or coalesce(ud ->> 'retired', '') not in ('', 'false', '0') then return e; end if;
    us := array[u, coalesce(ud ->> 'parentId', '')];
    if coalesce(ud ->> 'split', '') not in ('', 'false', '0') then
      select us || coalesce(array_agg(r.id), '{}') into us from public.records r
      where r.org_id = p_org and r.col = 'units' and r.data ->> 'parentId' = u and coalesce(r.data ->> 'retired', '') in ('', 'false', '0'); end if;
    select min(r.data ->> 'start') into nx from public.records r where r.org_id = p_org and r.col = 'leases' and r.id <> p_id
      and r.data ->> 'unitId' = any(us) and r.data ->> 'unitId' <> '' and r.data ->> 'start' > e and private.lease_live(r.data);
    if pg_input_is_valid(nx, 'date') then o := least(o, (nx::date - 1)::text); end if;
  end if;
  return greatest(o, e);
end $$;
revoke execute on function private.lease_end(uuid, text, jsonb) from public, anon, authenticated;

-- ===== 1) منع تأجير الوحدة لغيره قبل تسجيل التسليم (كما في 048، والمقارنة بآخر يوم فعلي) =====
create or replace function private.lease_no_overlap() returns trigger
language plpgsql security definer set search_path = '' as $$
declare u text := new.data->>'unitId'; s text := coalesce(new.data->>'start', ''); e text := coalesce(nullif(new.data->>'end', ''), '9999');
  ud jsonb; root text; us text[];
begin
  if coalesce(u, '') = '' or not private.lease_live(new.data) then return new; end if;
  e := greatest(e, coalesce(new.data->'evicted'->>'date', ''));
  if tg_op = 'INSERT' then
    -- البيانات التجريبية تُحمَّل دفعة واحدة جاهزة. والسجل الموجود (upsert) يُفحص في UPDATE
    if new.data ? 'demo' or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id = new.id) then return new; end if;
  elsif old.data->'void' ? 'root' and new.data = old.data - 'void' then return new;
  -- تعديل لا يغيّر الوحدة ولا يوسّع المدة (مثل الإخلاء) لا يحتاج فحصاً
  elsif private.lease_live(old.data) and old.data->>'unitId' = u and s >= coalesce(old.data->>'start', '')
        and e <= greatest(coalesce(nullif(old.data->>'end', ''), '9999'), coalesce(old.data->'evicted'->>'date', '')) then return new;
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

-- عقد منتهٍ والمستأجر باقٍ: لا يُؤجَّر لغيره قبل التسليم. والتجديد للمستأجر نفسه يُقبل ولو وصل قبل إقفال القديم.
-- يعمل على الحفظ من التطبيق فقط. أما الدمج ونقل العقار فينقلان عقوداً مسجلة، والعقد اللاحق فيها يُنهي بقاء السابق.
create or replace function private.lease_held_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare u text := new.data->>'unitId'; s text := coalesce(new.data->>'start', ''); ud jsonb; us text[];
begin
  if coalesce(u, '') = '' or new.data ? 'demo' or not private.lease_live(new.data) then return new; end if;
  if exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id = new.id and private.lease_live(r.data)
      and r.data->>'unitId' = u and coalesce(r.data->>'start', '') <= s) then return new; end if;
  select r.data into ud from public.records r where r.org_id = new.org_id and r.col = 'units' and r.id = u;
  us := array[u, coalesce(ud->>'parentId', '')];
  if coalesce(ud->>'split', '') not in ('', 'false', '0') then
    select us || coalesce(array_agg(r.id), '{}') into us from public.records r
    where r.org_id = new.org_id and r.col = 'units' and r.data->>'parentId' = u and coalesce(r.data->>'retired', '') in ('', 'false', '0');
  end if;
  if exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id <> new.id
      and r.data->>'unitId' = any(us) and r.data->>'unitId' <> '' and private.lease_live(r.data) and coalesce(r.data->>'end', '') <> '' and r.data->>'end' < s
      and r.id is distinct from new.data->>'from' and r.data->>'tenantId' is distinct from new.data->>'tenantId'
      and private.lease_end(new.org_id, r.id, r.data) >= s) then
    raise exception 'على الوحدة عقد انتهى والمستأجر ما زال فيها. سجّل التسليم أو التجديد أولاً' using errcode = '23P01';
  end if;
  return new;
end $$;
revoke execute on function private.lease_held_guard() from public, anon, authenticated;
drop trigger if exists lease_no_overlap_held on public.records;
create trigger lease_no_overlap_held before insert or update on public.records
  for each row when (new.col = 'leases' and current_user = 'authenticated') execute function private.lease_held_guard();

-- ===== 2) إشعار الإيجار المتأخر: شهور ما بعد نهاية العقد =====
-- p_end يوم التسليم، أو lease_end لمن لم يُسلِّم. وبعد نهاية العقد دفعة كل شهر، وللربعي وما فوق نصيب الشهر من الدفعة
drop function if exists private.push_charges(jsonb, date, date, int);
create or replace function private.push_charges(l jsonb, p_upto date, p_moved date, p_dec int, p_end date default null) returns table(day date, amount numeric)
language sql immutable set search_path = '' as $$
  with a as (select private.push_day(l->>'start') s, private.push_day(l->>'end') e, case l->>'per' when 'q' then 3 when 'h' then 6 when 'y' then 12 else 1 end n),
  m as (select a.*, k, (a.s + make_interval(months => k))::date d
    from a, lateral generate_series(0, least(1199, (extract(year from p_upto) - extract(year from a.s)) * 12 + extract(month from p_upto) - extract(month from a.s))::int) k),
  r as (select m.d, m.s, private.push_num(l->>'rent') v from m where m.k % m.n = 0 and m.d <= coalesce(m.e, p_upto)
    union all
    select m.d, m.s, round(private.push_num(l->>'rent') / m.n + 0.000000001, p_dec) from m
    where p_end is not null and m.e is not null and m.d > m.e and m.d <= p_end
      and m.k >= coalesce((select max(x.k) + x.n from m x where x.k % x.n = 0 and x.d <= x.e group by x.n), 0))
  select r.d, r.v + case when private.push_num(l->'tax'->>'r') > 0 and r.d >= coalesce(private.push_day(l->'tax'->>'from'), r.s)
      then round(r.v * private.push_num(l->'tax'->>'r') / 100 + 0.000000001, p_dec) else 0 end
  from r where r.d <= p_upto and (p_moved is null or r.d < p_moved) and r.d >= coalesce(private.push_day(l->>'mgFrom'), r.d)
$$;

-- رصيد العقد القديم والمتأخر (كما في 031، مع شهور ما بعد النهاية)
create or replace function private.push_credit(p_org uuid, p_old text, p_moved date, p_dec int, p_deep int default 0) returns numeric
language plpgsql stable set search_path = '' as $$
declare o jsonb; b numeric;
begin
  select data into o from public.records where org_id = p_org and col = 'leases' and id = p_old;
  if o is null or p_deep > 20 then return 0; end if;
  b := coalesce((select sum(amount) from private.push_charges(o, private.push_day(o->'moved'->>'date') - 1, p_moved, p_dec, private.push_day(greatest(private.lease_end(p_org, p_old, o), o->'evicted'->>'date')))), 0)
    + private.push_extras(p_org, p_old, o, date '9999-01-01', p_moved, p_dec, p_deep) - private.push_paid(p_org, p_old);
  return greatest(0, -b);
end $$;
create or replace function private.push_late(p_org uuid, p_from date default null, p_to date default null)
returns table(lease text, prop text, unit text, due date, amount numeric)
language plpgsql stable set search_path = '' as $$
declare today date := (now() at time zone 'Asia/Kuwait')::date; dec int := private.push_dec(p_org);
begin
  return query
  with pp as (select r.id, private.push_day(r.data->'moved'->>'date') mv from public.records r where r.org_id = p_org and r.col = 'props' and coalesce(r.data->>'void', '') in ('', 'false')),
  ls as (select r.id, r.data d, u.id uid, pp.id pid, pp.mv from public.records r
      join public.records u on u.org_id = p_org and u.col = 'units' and u.id = r.data->>'unitId'
      join pp on pp.id = u.data->>'propId' and (pp.mv is null or pp.mv > today)
    where r.org_id = p_org and r.col = 'leases' and coalesce(r.data->>'void', '') in ('', 'false') and jsonb_typeof(r.data->'bk') is distinct from 'object'),
  ch as (select ls.*, c.last, c.total from ls cross join lateral (select max(x.day) last, coalesce(sum(x.amount), 0) total from private.push_charges(ls.d, today, ls.mv, dec, private.push_day(greatest(private.lease_end(p_org, ls.id, ls.d), ls.d->'evicted'->>'date'))) x) c
    where (p_from is null or c.last >= p_from) and (p_to is null or c.last <= p_to)),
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

-- ===== 3) هاتف المستأجر الباقي للصيانة (كما في 043) =====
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
      and l.data ->> 'start' <= d and private.lease_end(p_org, l.id, l.data) >= d
      -- عقد الوحدة نفسها، أو عقد الشقة الأم إن كان الطلب على وحدة فرعية
      and l.data ->> 'unitId' in (select q.u from q union select u.data ->> 'parentId' from public.records u join q on q.u = u.id where u.org_id = p_org and u.col = 'units');
end $$;

-- ===== 4) نقل العقار: عقد المستأجر الباقي ينتقل كعقد قائم (كما في 017) =====
create or replace function private.xfer_leases(org uuid, pid text, d text) returns setof public.records
language sql stable security definer set search_path = '' as $$
  select l.* from public.records l
  join public.records u on u.org_id = org and u.col = 'units' and u.id = l.data->>'unitId' and u.data->>'propId' = pid
  where l.org_id = org and l.col = 'leases' and private.lease_live(l.data)
    and private.lease_end(org, l.id, l.data) >= d
    and coalesce(u.data->'void', 'null'::jsonb) = 'null'::jsonb
$$;

-- ===== 5) عدد العقود الجارية في نافذة الأرشفة (كما في 048) =====
create or replace function private.arch_count(p_rows jsonb) returns jsonb
language sql stable set search_path = '' as $$
  with r as (select x.col, x.data from jsonb_to_recordset(p_rows) x(col text, id text, data jsonb)), t as (select to_char(now() at time zone 'Asia/Kuwait', 'YYYY-MM-DD') as d)
  select jsonb_build_object(
    'units', count(*) filter (where r.col = 'units'),
    'leases', count(*) filter (where r.col = 'leases' and not r.data ? 'bk'),
    'live', count(*) filter (where r.col = 'leases' and not r.data ? 'bk' and r.data ->> 'start' <= t.d and (coalesce(nullif(r.data ->> 'end', ''), '9999') >= t.d or (not r.data ? 'evicted' and not r.data ? 'moved'
        and not exists (select 1 from jsonb_to_recordset(p_rows) y(col text, data jsonb) where y.col = 'leases' and y.data ->> 'unitId' = r.data ->> 'unitId' and y.data ->> 'start' > r.data ->> 'end')))),
    'books', count(*) filter (where r.col = 'leases' and r.data ? 'bk'),
    'ins', count(*) filter (where r.col = 'txns' and r.data ->> 'kind' = 'in'),
    'inSum', coalesce(sum((r.data ->> 'amount')::numeric) filter (where r.col = 'txns' and r.data ->> 'kind' = 'in' and jsonb_typeof(r.data -> 'amount') = 'number'), 0),
    'outs', count(*) filter (where r.col = 'txns' and r.data ->> 'kind' = 'out'),
    'outSum', coalesce(sum((r.data ->> 'amount')::numeric) filter (where r.col = 'txns' and r.data ->> 'kind' = 'out' and jsonb_typeof(r.data -> 'amount') = 'number'), 0),
    'maint', count(*) filter (where r.col = 'maint'))
  from t left join r on true
$$;

revoke execute on function private.push_charges(jsonb, date, date, int, date) from public, anon, authenticated;

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 052 بنجاح' as "النتيجة";
