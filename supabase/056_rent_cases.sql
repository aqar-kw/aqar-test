-- 056 (0.84.0، 29-12-2026): حالات الإيجار الخاصة: كسر الشهر، والأشهر المجانية، والإيجار المتدرج، وأقساط التأمين (النقطة 21)
-- 1) خانات جديدة اختيارية على العقد: pro وcal وfree وsteps وdepPlan.
-- 2) حساب المتأخر في القاعدة (إشعار الهاتف والغرامة) كما في assets/rent.js.
-- 3) الأشهر المجانية والإيجار المتدرج للمدير وحده، ولا يتغير مطلوب دفعة حلّت أو سُدد منها شيء، وكل تغيير في سجل التدقيق.
-- 4) العقار المنقول تنتقل معه هذه الخانات.
-- شغّله في SQL Editor بعد 055 وقبل رفع الموقع 0.84.0. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

-- ===== 1) الخانات =====
insert into private.rec_fields(col, path, title, kind, lo, hi) values
  ('leases','pro','كسر الشهر','num',0,1), ('leases','cal','الدفعات من أول الشهر','num',0,1),
  ('leases','free','الأشهر المجانية','arr',null,null), ('leases','free.from','بداية المجانية','date',null,null), ('leases','free.n','عدد الأشهر المجانية','num',1,120),
  ('leases','steps','الإيجار المتدرج','arr',null,null), ('leases','steps.from','بداية الإيجار الجديد','date',null,null), ('leases','steps.rent','الإيجار المتدرج','num',0,1000000000),
  ('leases','depPlan','أقساط التأمين','arr',null,null), ('leases','depPlan.d','تاريخ القسط','date',null,null), ('leases','depPlan.a','مبلغ القسط','num',0,1000000000)
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, len)
  select 'leases', p || '.' || f.k, f.t, f.kind, f.len from unnest(array['free','steps']) p,
    (values ('by','أضافه','text',120), ('byId','معرّف من أضافه','id',64), ('at','وقت الإضافة','stamp',null::int), ('void','إلغاء السطر','obj',null)) f(k, t, kind, len)
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, len)
  select 'leases', p || '.id', 'معرّف السطر', 'id', 64 from unnest(array['free','steps','depPlan']) p
on conflict (col, path) do nothing;

-- ===== 2) الدفعات المستحقة (نظير charges وdueParts وheldParts وrent.js) =====
-- تقريب كما يقرّبه المتصفح (Math.round بالفاصلة العائمة)، حتى لا يختلف الإشعار عن الشاشة بفلس
create or replace function private.mny(x float8, p_dec int) returns numeric language sql immutable set search_path = '' as $$
  select round((floor(x * (10 ^ p_dec)::float8 + 0.5) / (10 ^ p_dec)::float8)::numeric, p_dec) $$;

-- p_end: آخر يوم يبقى فيه المستأجر. أبعد من نهاية العقد = باقٍ، فشهر البقاء كامل ولا كسر
create or replace function private.push_charges(l jsonb, p_upto date, p_moved date, p_dec int, p_end date default null) returns table(day date, amount numeric)
language plpgsql immutable set search_path = '' as $$
declare s date := private.push_day(l->>'start'); e date := private.push_day(l->>'end'); mg date := private.push_day(l->>'mgFrom');
  n int := case l->>'per' when 'q' then 3 when 'h' then 6 when 'y' then 12 else 1 end; a date; st int := 0; held boolean; cut date;
  k int := 0; j int; i int; d date; lim date; fr int[] := '{}'; f jsonb; ss date; se date; ln int; used int; isfree boolean;
  full_ int; ffull int; pnum int; den int; fnum int; rn bigint; tn bigint; rd bigint; rent numeric; dsc numeric; ad numeric; full_rent numeric; base numeric; amt numeric; x jsonb; xa numeric; k0 int; sd date;
begin
  if s is null then return; end if;
  a := s;
  if private.push_num(l->>'cal') > 0 and extract(day from s) <> 1 then a := (date_trunc('month', s) + interval '1 month')::date; st := 1; end if;
  held := p_end is not null and e is not null and p_end > e;
  cut := case when private.push_num(l->>'pro') > 0 and e is not null and not held then e end;
  -- شهور العقد المجانية: الجزء الأول رقمه -1
  for f in select q from jsonb_array_elements(case when jsonb_typeof(l->'free') = 'array' then l->'free' else '[]' end) q where coalesce(q->'void', 'null') in ('null', 'false') loop
    sd := private.push_day(f->>'from'); if sd is null then continue; end if;
    if sd < a then i := -1; else i := 0; while i < 1200 and (a + make_interval(months => i + 1))::date <= sd loop i := i + 1; end loop; end if;
    for j in 0 .. least(120, greatest(1, floor(private.push_num(f->>'n'))::int)) - 1 loop fr := fr || (i + j); end loop;
  end loop;
  lim := least(coalesce(e, p_upto), p_upto);
  while k < 600 loop
    d := case when k < st then s else (a + make_interval(months => (k - st) * n))::date end;
    exit when d > lim or (p_moved is not null and d >= p_moved);
    if mg is null or d >= mg then
      full_ := 0; ffull := 0; pnum := 0; den := 1; fnum := 0;
      for j in 0 .. case when k < st then 0 else n - 1 end loop
        if k < st then i := -1; ss := s; se := a - 1; ln := se - date_trunc('month', s)::date + 1;
        else i := (k - st) * n + j; ss := (a + make_interval(months => i))::date; se := (a + make_interval(months => i + 1))::date - 1; ln := se - ss + 1; end if;
        used := greatest(0, case when cut is not null and cut < se then cut else se end - ss + 1);
        isfree := i = any(fr);
        if used = ln then full_ := full_ + 1; if not isfree then ffull := ffull + 1; end if;
        elsif used > 0 then pnum := used; den := ln; if not isfree then fnum := used; end if;
        end if;
      end loop;
      tn := full_::bigint * den + pnum; rn := ffull::bigint * den + fnum; rd := den::bigint * n;
      -- الإيجار المتدرج: آخر سطر بدأ
      full_rent := private.push_num(l->>'rent');
      select private.push_num(q->>'rent') into xa from jsonb_array_elements(case when jsonb_typeof(l->'steps') = 'array' then l->'steps' else '[]' end) with ordinality t(q, o)
        where coalesce(q->'void', 'null') in ('null', 'false') and private.push_day(q->>'from') <= d order by private.push_day(q->>'from') desc, o desc limit 1;
      if found then full_rent := xa; end if;
      -- أسطر الخصم والإضافي
      dsc := 0; ad := 0;
      for x in select q from jsonb_array_elements(case when jsonb_typeof(l->'adj') = 'array' then l->'adj' else '[]' end) q where coalesce(q->'void', 'null') in ('null', 'false') loop
        sd := private.push_day(x->>'from');
        continue when sd is null or d < sd or (private.push_day(x->>'to') is not null and d >= private.push_day(x->>'to'));
        if private.push_num(x->>'n') > 0 then
          k0 := 0; while k0 < 1200 and (case when k0 < st then s else (a + make_interval(months => (k0 - st) * n))::date end) < sd loop k0 := k0 + 1; end loop;
          continue when k - k0 >= private.push_num(x->>'n');
        end if;
        if private.push_num(x->>'sign') < 0 then dsc := dsc + private.push_num(x->>'a'); else ad := ad + private.push_num(x->>'a'); end if;
      end loop;
      rent := case when rn = rd then full_rent when rn = 0 then 0 else private.mny(full_rent::float8 * rn / rd, p_dec) end;
      dsc := least(dsc, full_rent);
      dsc := least(case when rn = rd then dsc when rn = 0 then 0 else private.mny(dsc::float8 * rn / rd, p_dec) end, rent);
      ad := case when tn = rd then ad when tn = 0 then 0 else private.mny(ad::float8 * tn / rd, p_dec) end;
      base := rent - dsc;
      amt := base + ad + case when private.push_num(l->'tax'->>'r') > 0 and d >= coalesce(private.push_day(l->'tax'->>'from'), s)
        then round(base * private.push_num(l->'tax'->>'r') / 100 + 0.000000001, p_dec) else 0 end;
      day := d; amount := amt; return next;
    end if;
    k := k + 1;
  end loop;
  if not held then return; end if;
  -- بعد نهاية العقد والمستأجر باقٍ: شهر كامل، ونصيبه من دفعة العقد
  for j in greatest(0, k - st) * n .. 1199 loop
    d := (a + make_interval(months => j))::date;
    exit when d > p_upto or d > p_end or (p_moved is not null and d >= p_moved);
    continue when d <= e or (mg is not null and d < mg);
    i := 0; while i < 1199 and (case when i + 1 < st then s else (a + make_interval(months => (i + 1 - st) * n))::date end) <= d loop i := i + 1; end loop;
    full_rent := private.push_num(l->>'rent');
    select private.push_num(q->>'rent') into xa from jsonb_array_elements(case when jsonb_typeof(l->'steps') = 'array' then l->'steps' else '[]' end) with ordinality t(q, o)
      where coalesce(q->'void', 'null') in ('null', 'false') and private.push_day(q->>'from') <= d order by private.push_day(q->>'from') desc, o desc limit 1;
    if found then full_rent := xa; end if;
    if n > 1 then full_rent := private.mny(full_rent::float8 / n, p_dec); end if;
    dsc := 0; ad := 0;
    for x in select q from jsonb_array_elements(case when jsonb_typeof(l->'adj') = 'array' then l->'adj' else '[]' end) q where coalesce(q->'void', 'null') in ('null', 'false') loop
      sd := private.push_day(x->>'from');
      continue when sd is null or d < sd or (private.push_day(x->>'to') is not null and d >= private.push_day(x->>'to'));
      if private.push_num(x->>'n') > 0 then
        k0 := 0; while k0 < 1200 and (case when k0 < st then s else (a + make_interval(months => (k0 - st) * n))::date end) < sd loop k0 := k0 + 1; end loop;
        continue when i - k0 >= private.push_num(x->>'n');
      end if;
      xa := private.push_num(x->>'a'); if n > 1 and sd <= e then xa := private.mny(xa::float8 / n, p_dec); end if;
      if private.push_num(x->>'sign') < 0 then dsc := dsc + xa; else ad := ad + xa; end if;
    end loop;
    base := full_rent - least(dsc, full_rent);
    day := d; amount := base + ad + case when private.push_num(l->'tax'->>'r') > 0 and d >= coalesce(private.push_day(l->'tax'->>'from'), s)
      then round(base * private.push_num(l->'tax'->>'r') / 100 + 0.000000001, p_dec) else 0 end;
    return next;
  end loop;
end $$;

-- ===== 3) حماية الأشهر المجانية والإيجار المتدرج =====
create or replace function private.rent_terms(d jsonb) returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_build_object(
    'free', coalesce((select jsonb_agg(jsonb_build_array(q->>'from', private.push_num(q->>'n')) order by q->>'from', private.push_num(q->>'n'))
      from jsonb_array_elements(case when jsonb_typeof(d->'free') = 'array' then d->'free' else '[]' end) q where coalesce(q->'void', 'null') in ('null', 'false')), '[]'),
    'steps', coalesce((select jsonb_agg(jsonb_build_array(q->>'from', private.push_num(q->>'rent')) order by q->>'from', private.push_num(q->>'rent'))
      from jsonb_array_elements(case when jsonb_typeof(d->'steps') = 'array' then d->'steps' else '[]' end) q where coalesce(q->'void', 'null') in ('null', 'false')), '[]')) $$;

create or replace function private.rent_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare mgr boolean; od jsonb; nt jsonb; ot jsonb; paid numeric; lk date; dec int; pe date; today date := (now() at time zone 'Asia/Kuwait')::date; who text;
begin
  mgr := coalesce(private.my_role(new.org_id), '') = 'manager' or coalesce(private.support_level(new.org_id) in ('edit','full'), false);
  if tg_op = 'INSERT' then
    if private.demo_new(new.org_id, new.data) or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id = new.id) then return new; end if;
    od := '{}';
  else
    od := old.data;
    if new.data->'free' is not distinct from od->'free' and new.data->'steps' is not distinct from od->'steps' then return new; end if;
  end if;
  nt := private.rent_terms(new.data); ot := private.rent_terms(od);
  if not mgr and (nt <> ot or (tg_op = 'UPDATE' and (new.data->'free' is distinct from od->'free' or new.data->'steps' is distinct from od->'steps'))) then
    raise exception 'الأشهر المجانية والإيجار المتدرج للمدير فقط' using errcode = '23514', detail = 'state';
  end if;
  if nt = ot then return new; end if;
  if tg_op = 'UPDATE' then
    paid := private.push_paid(new.org_id, new.id); dec := private.push_dec(new.org_id);
    if not (coalesce(paid, 0) = 0 and left(coalesce(od->'created'->>'at', ''), 10) = to_char(now() at time zone 'UTC', 'YYYY-MM-DD')) then
      pe := private.push_day(greatest(private.lease_end(new.org_id, new.id, od), od->'evicted'->>'date'));
      select greatest(today, coalesce(max(q.day) filter (where q.before < paid - 0.0001), today)) into lk
        from (select c.day, coalesce(sum(c.amount) over (order by c.day rows between unbounded preceding and 1 preceding), 0) before
              from private.push_charges(od, (today + interval '20 years')::date, null, dec, pe) c) q;
      if exists ((select c.day, c.amount from private.push_charges(od, lk, null, dec, pe) c except select c.day, c.amount from private.push_charges(new.data, lk, null, dec, pe) c)
        union all (select c.day, c.amount from private.push_charges(new.data, lk, null, dec, pe) c except select c.day, c.amount from private.push_charges(od, lk, null, dec, pe) c)) then
        raise exception 'لا يتغير مطلوب دفعة حلّت أو سُدد منها شيء. اختر تاريخاً بعد %', to_char(lk, 'DD-MM-YYYY') using errcode = '23514', detail = 'state';
      end if;
    end if;
  end if;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  insert into public.audit_log(org_id, user_id, action, table_name, row_key, before, after)
    values (new.org_id, auth.uid(), 'rent_terms', 'records.leases', new.id, ot, nt || jsonb_build_object('by', coalesce(who, '')));
  return new;
end $$;
drop trigger if exists a3_rent_guard on public.records;
create trigger a3_rent_guard before insert or update on public.records for each row when (new.col = 'leases' and current_user = 'authenticated') execute function private.rent_guard();

-- ===== 4) غرامة التأخير: كما في 055، ولا غرامة على شهر مجاني =====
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
    select c.amount into amt from private.push_charges(d, today, null, dec, private.push_day(greatest(private.lease_end(p_org, d ->> 'id', d), d -> 'evicted' ->> 'date'))) c where c.day = due;
    if coalesce(amt, 0) <= 0 then return 'لا توجد دفعة تستحق في هذا اليوم'; end if;
    if private.push_num(e ->> 'amount') <= 0 or private.push_num(e ->> 'amount') > (case f ->> 'k' when 'pct' then round(amt * private.push_num(f ->> 'v') / 100 + 0.000000001, dec) else private.push_num(f ->> 'v') end) then
      return 'مبلغ الغرامة لا يطابق الإعدادات'; end if;
  end loop;
  return null;
end $$;

-- ===== 5) نقل العقار: كما في 055، ومعه الحالات الخاصة =====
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
    x := private.xfer_pick(r.data, array['no','oldNo','start','end','per','rent','deposit','purpose','notes','costs','demo','pro','cal'])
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
    -- الأشهر المجانية والإيجار المتدرج الساريان وأقساط التأمين (0.84.0)، بلا أسماء موظفي الجهة المسلِّمة
    for pt in select unnest(array['free','steps','depPlan']) loop
      if jsonb_typeof(r.data->pt) = 'array' then
        x := x || jsonb_build_object(pt, coalesce((select jsonb_agg(private.xfer_pick(e, array['id','from','n','rent','d','a'])) from jsonb_array_elements(r.data->pt) e where not e ? 'void'), '[]'::jsonb));
      end if;
    end loop;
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

revoke execute on function private.push_charges(jsonb, date, date, int, date), private.rent_terms(jsonb), private.rent_guard(), private.mny(float8, int), private.fee_bad(uuid, jsonb, jsonb) from public, anon, authenticated;

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 056 بنجاح' as "النتيجة", (select count(*) from private.rec_fields where col = 'leases' and (path in ('pro','cal','free','steps','depPlan') or path like 'free.%' or path like 'steps.%' or path like 'depPlan.%')) = 22 as "الخانات",
  to_regprocedure('private.rent_guard()') is not null as "الحماية",
  (select sum(amount) from private.push_charges('{"start":"2027-01-15","end":"2027-02-28","per":"m","rent":300,"cal":1}', date '2027-02-28', null, 3)) = 464.516 as "كسر الشهر";
