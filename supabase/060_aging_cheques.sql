-- 060 (0.91.0، 29-12-2026): شيكات الإيجار المؤجلة، والمتأخر من توزيع السندات (النقطة 23)
-- 1) خانات: l.chqs على العقد، وx.chq على سند تحصيل الشيك، ومستحق «رسوم ارتجاع». وسند واحد للشيك.
-- 2) الشيكات ليست من بنود العقد الموقّع. ورسوم الارتجاع بقيمة المدير وحدها، وهو وحده يغيّرها.
-- 3) إشعار الإيجار المتأخر يحسب كالشاشة: توزيع السندات على المستحقات، والشيك لم تمضِ مهلته لا يُعد متأخراً.
-- شغّله في SQL Editor بعد 059 وقبل رفع الموقع 0.91.0. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

-- ===== 1) الخانات =====
insert into private.rec_fields(col, path, title, kind) values ('leases','chqs','شيكات الإيجار','arr') on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, lo, hi, len)
  select 'leases', 'chqs.' || f.k, f.t, f.kind, f.lo, f.hi, f.len from (values
    ('id','معرّف الشيك','id',null::numeric,null::numeric,64), ('no','رقم الشيك','text',null,null,60), ('bank','بنك الشيك','text',null,null,120),
    ('amount','قيمة الشيك','num',0,1000000000,null), ('due','استحقاق الشيك','date',null,null,null), ('note','ملاحظة الشيك','text',null,null,500),
    ('of','بدل الشيك','id',null,null,64), ('bd','تاريخ الارتجاع','date',null,null,null), ('why','سبب الارتجاع','text',null,null,500), ('pic','صورة الشيك','text',null,null,300),
    ('by','سجّله','text',null,null,120), ('byId','معرّف المسجّل','id',null,null,64), ('at','وقت التسجيل','stamp',null,null,null), ('void','إلغاء الشيك','obj',null,null,null)
  ) f(k, t, kind, lo, hi, len)
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, len) values ('txns','chq','الشيك المحصّل','id',64) on conflict (col, path) do nothing;
update private.rec_fields set vals = vals || array['chq'] where col = 'leases' and path = 'extras.src' and not 'chq' = any(vals);

create unique index if not exists records_txn_chq on public.records (org_id, (data->>'chq'))
  where col = 'txns' and coalesce(data->>'chq', '') <> '' and coalesce(data->>'void', '') in ('', 'false');

-- ===== 2) الشيكات تُسجَّل على العقد الموقّع دون ملحق =====
do $$
declare d text; o constant text := '{extras,evicted,moved,void,created,demo,bk,end,ho}';
begin
  d := pg_get_functiondef('private.rec_state(text,public.records,jsonb)'::regprocedure);
  if position('ho,chqs}' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception '060: لم يُعثر على قائمة بنود العقد في rec_state. لم يتغير شيء'; end if;
  execute replace(d, o, '{extras,evicted,moved,void,created,demo,bk,end,ho,chqs}');
end $$;

create or replace function private.chq_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare od jsonb := '{}'; nw jsonb := new.data; fee numeric; e jsonb; c jsonb; l jsonb;
begin
  if jsonb_typeof(nw) is distinct from 'object' then return new; end if;
  if tg_op = 'UPDATE' then od := old.data;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  if nw ? 'demo' then return new; end if;
  if new.col = 'txns' then
    if coalesce(nw->>'chq', '') = '' or (tg_op = 'UPDATE' and nw->>'chq' is not distinct from od->>'chq' and nw->>'amount' is not distinct from od->>'amount') then return new; end if;
    select r.data into l from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id = nw->>'leaseId';
    select q into c from jsonb_array_elements(case when jsonb_typeof(l->'chqs') = 'array' then l->'chqs' else '[]' end) q where q->>'id' = nw->>'chq' and coalesce(q->'void', 'null') = 'null';
    if c is null or coalesce(c->>'bd', '') <> '' or nw->>'kind' is distinct from 'in' or private.push_num(nw->>'amount') <> private.push_num(c->>'amount') then
      raise exception 'سند تحصيل الشيك لا يطابق الشيك المسجل على العقد. حدّث الصفحة' using errcode = '23514', detail = 'state'; end if;
    if private.push_day(c->>'due') > (now() at time zone 'Asia/Kuwait')::date then raise exception 'لم يحل موعد الشيك' using errcode = '23514', detail = 'state'; end if;
    return new;
  end if;
  -- رسوم الارتجاع: بقيمة إعداد المدير، مرة واحدة لشيك مرتجع
  if nw->'extras' is not distinct from od->'extras' then return new; end if;
  select private.push_num(o.print_cfg->>'chqFee') into fee from public.organizations o where o.id = new.org_id;
  for e in select q from jsonb_array_elements(case when jsonb_typeof(nw->'extras') = 'array' then nw->'extras' else '[]' end) q
      where q->>'src' = 'chq' and coalesce(q->'void', 'null') = 'null'
        and not exists (select 1 from jsonb_array_elements(case when jsonb_typeof(od->'extras') = 'array' then od->'extras' else '[]' end) p where p->>'id' = q->>'id') loop
    if coalesce(fee, 0) <= 0 or private.push_num(e->>'amount') <> fee then raise exception 'رسوم الارتجاع تُضاف بالقيمة التي كتبها المدير فقط' using errcode = '23514', detail = 'state'; end if;
    if not exists (select 1 from jsonb_array_elements(case when jsonb_typeof(nw->'chqs') = 'array' then nw->'chqs' else '[]' end) q where q->>'id' = e->>'ref' and coalesce(q->>'bd', '') <> '')
       or (select count(*) from jsonb_array_elements(nw->'extras') q where q->>'src' = 'chq' and q->>'ref' = e->>'ref' and coalesce(q->'void', 'null') = 'null') > 1 then
      raise exception 'رسوم الارتجاع مرة واحدة لشيك مرتجع' using errcode = '23514', detail = 'state'; end if;
  end loop;
  return new;
end $$;
revoke execute on function private.chq_guard() from public, anon, authenticated;
drop trigger if exists a3_rec_chq on public.records;
create trigger a3_rec_chq before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col in ('leases','txns')) execute function private.chq_guard();

-- رسوم الارتجاع (print_cfg.chqFee) لا يغيّرها غير المدير. وباقي الإعدادات كما كانت
create or replace function public.set_org_print(p_org uuid, p_cfg jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare boss boolean := coalesce(private.my_role(p_org), '') = 'manager' or coalesce(private.support_level(p_org) in ('edit','full'), false);
begin
  if not private.can_op(p_org, 'settings.edit') and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_cfg is not null and (jsonb_typeof(p_cfg) <> 'object' or length(p_cfg::text) > 20000) then raise exception 'invalid print settings'; end if;
  update public.organizations set print_cfg = nullif(
      (coalesce(p_cfg, '{}') - 'fee' - case when boss then '' else 'chqFee' end)
      || case when print_cfg ? 'fee' then jsonb_build_object('fee', print_cfg -> 'fee') else '{}' end
      || case when not boss and print_cfg ? 'chqFee' then jsonb_build_object('chqFee', print_cfg -> 'chqFee') else '{}' end, '{}')
    where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_print', 'organizations', p_org);
end $$;

-- صورة الشيك (chq-*.jpg تحت العقد) يراها من يرى العقار
do $$
declare d text; o constant text := 'return exists (select 1 from public.records r where r.org_id = o and r.col = ''txns''';
begin
  d := pg_get_functiondef('private.doc_file_read(text,boolean)'::regprocedure);
  if position('chq-%' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception '060: لم يُعثر على قراءة صور السندات. لم يتغير شيء'; end if;
  execute replace(d, o, 'if m.role <> ''guard'' and a[4] like ''chq-%'' and exists (select 1 from public.records r where r.org_id = o and r.col = ''leases'' and r.id = a[3] and private.sees_prop(m, r.prop_id)) then return true; end if;
    ' || o);
end $$;

-- ===== 3) المتأخر في القاعدة: نظير LED.split وLED.aging في assets/ledger.js =====
-- يوزّع مبلغاً على المستحقات بالترتيب المعطى، ويرجع الباقي على كل مستحق
create or replace function private.aging_fill(p_rem numeric[], p_amt numeric, p_order int[]) returns numeric[] language plpgsql immutable set search_path = '' as $$
declare i int; g numeric;
begin
  foreach i in array p_order loop
    exit when p_amt <= 0;
    g := least(p_rem[i], p_amt);
    if g > 0 then p_rem[i] := p_rem[i] - g; p_amt := p_amt - g; end if;
  end loop;
  return p_rem;
end $$;

-- متأخر عقد واحد: مجموع ما مضى آخر موعده ولم يُسدَّد ولا يغطيه شيك، ويوم آخر دفعة منه
create or replace function private.lease_late(p_org uuid, p_id text, l jsonb, p_moved date, p_dec int, p_py jsonb, p_deep int default 0, out amount numeric, out due date)
language plpgsql stable set search_path = '' as $$
declare today date := (now() at time zone 'Asia/Kuwait')::date; upto date := today + 400; o jsonb; cr numeric; x record; c jsonb; i int;
  ds date[]; am numeric[]; oth boolean[]; now_ boolean[]; rem numeric[]; cov numeric[]; a_all int[]; a_rent int[]; a_oth int[]; rv int[];
  n int := 0; paid numeric := 0; back numeric; g numeric; left_ numeric; before numeric[];
begin
  amount := 0;
  select coalesce(array_agg(q.day order by q.day, q.k), '{}'), coalesce(array_agg(q.amt order by q.day, q.k), '{}'),
      coalesce(array_agg(q.o order by q.day, q.k), '{}'), coalesce(array_agg(q.nw order by q.day, q.k), '{}')
    into ds, am, oth, now_
  from (
    -- دفعات الإيجار
    select p.day, p.amount amt, false o, false nw, 1 k from private.push_charges(l, upto, p_moved, p_dec, private.push_day(greatest(private.lease_end(p_org, p_id, l), l->'evicted'->>'date'))) p
    union all
    -- المستحقات الإضافية، ورفع الخصم، وما نُقل من إدارة أو عقد سابق
    select private.push_day(e->>'date'), private.push_num(e->>'amount'), coalesce(e->>'src', '') <> '', true, 2
      from jsonb_array_elements(case when jsonb_typeof(l->'extras') = 'array' then l->'extras' else '[]' end) e where coalesce(e->>'void', '') in ('', 'false') and private.push_day(e->>'date') <= today
    union all
    select private.push_day(t.data->'lift'->>'due'), private.push_num(t.data->'lift'->>'a'), false, true, 3 from public.records t where t.org_id = p_org and t.col = 'txns' and t.data->>'leaseId' = p_id
      and t.data->>'kind' = 'in' and coalesce(t.data->>'void', '') in ('', 'false') and private.push_num(t.data->'lift'->>'a') > 0 and private.push_day(t.data->'lift'->>'due') <= today
    union all
    select coalesce(private.push_day(l->>'mgFrom'), private.push_day(l->>'start')), v.a, false, true, 4 from (values (greatest(0, private.push_num(l->>'prevDue'))), (-greatest(0, private.push_num(l->>'prevPaid')))) v(a)
      where v.a <> 0 and coalesce(private.push_day(l->>'mgFrom'), private.push_day(l->>'start')) <= today
  ) q where q.day is not null;
  -- رصيد مقدّم من العقد السابق، أو المنقول إلى العقد الجديد
  if coalesce(l->>'from', '') <> '' then
    select data into o from public.records where org_id = p_org and col = 'leases' and id = l->>'from';
    if o is not null and coalesce(o->>'void', '') in ('', 'false') and coalesce(o->'moved'->>'sw', '') not in ('', 'false') and o->'moved'->>'to' = p_id and private.push_day(o->'moved'->>'date') <= today then
      cr := private.push_credit(p_org, l->>'from', p_moved, p_dec, p_deep + 1);
      if cr > 0 then ds := ds || private.push_day(o->'moved'->>'date'); am := am || -cr; oth := oth || false; now_ := now_ || true; end if;
    end if;
  end if;
  if coalesce(l->'moved'->>'sw', '') not in ('', 'false') and private.push_day(l->'moved'->>'date') <= today
      and exists (select 1 from public.records q where q.org_id = p_org and q.col = 'leases' and q.id = l->'moved'->>'to' and coalesce(q.data->>'void', '') in ('', 'false')) then
    cr := private.push_credit(p_org, p_id, p_moved, p_dec);
    if cr > 0 then ds := ds || private.push_day(l->'moved'->>'date'); am := am || cr; oth := oth || false; now_ := now_ || true; end if;
  end if;
  n := coalesce(array_length(ds, 1), 0); if n = 0 then return; end if;

  -- الترتيب بالتاريخ مع ما أُضيف آخراً
  select array_agg(i2 order by ds[i2], i2) into a_all from generate_subscripts(ds, 1) i2;
  ds := (select array_agg(ds[q.i] order by q.o) from unnest(a_all) with ordinality q(i, o)); am := (select array_agg(am[q.i] order by q.o) from unnest(a_all) with ordinality q(i, o));
  oth := (select array_agg(oth[q.i] order by q.o) from unnest(a_all) with ordinality q(i, o)); now_ := (select array_agg(now_[q.i] order by q.o) from unnest(a_all) with ordinality q(i, o));
  select array_agg(g2), coalesce(array_agg(g2 order by g2) filter (where not oth[g2]), '{}'), coalesce(array_agg(g2 order by g2) filter (where oth[g2]), '{}'), array_agg(g2 order by g2 desc)
    into a_all, a_rent, a_oth, rv from generate_series(1, n) g2;
  rem := (select array_agg(greatest(0, v) order by o2) from unnest(am) with ordinality q(v, o2));

  -- الأرصدة السالبة (مدفوع مقدماً ونحوه) ثم السندات. قبل 29-12-2026 19:30 بالأقدم
  rem := private.aging_fill(rem, coalesce((select sum(-v) from unnest(am) v where v < 0), 0), a_all);
  for x in select private.push_num(t.data->>'amount') amt, coalesce(t.data->>'at', '') at, t.data->>'cat' cat from public.records t
      where t.org_id = p_org and t.col = 'txns' and t.data->>'leaseId' = p_id and t.data->>'kind' = 'in' and t.data->>'cat' in ('إيجار','عربون حجز','باقي الحجز','مستحقات إضافية') and coalesce(t.data->>'void', '') in ('', 'false')
      order by coalesce(t.data->>'date', '') collate "C", coalesce(t.data->>'at', '') collate "C", coalesce(t.data->>'no', '') collate "C" loop
    paid := paid + x.amt;
    rem := private.aging_fill(rem, x.amt, case when (x.at collate "C") < '2026-12-29T19:30' then a_all when x.cat = 'مستحقات إضافية' then a_oth || a_rent else a_rent || a_oth end);
  end loop;
  back := coalesce((select sum(private.push_num(t.data->>'amount')) from public.records t where t.org_id = p_org and t.col = 'txns' and t.data->>'leaseId' = p_id and t.data->>'kind' = 'out'
    and t.data->>'cat' in ('رد عربون','رد مدفوع مقدماً') and coalesce(t.data->>'void', '') in ('', 'false')), 0);
  -- ما دُفع زيادة على كل المستحقات يُردّ منه أولاً
  back := greatest(0, back - greatest(0, paid + (select coalesce(sum(greatest(0, -v) - greatest(0, v)), 0) from unnest(am) v) + (select coalesce(sum(v), 0) from unnest(rem) v)));
  foreach i in array rv loop
    exit when back <= 0;
    g := least(back, greatest(0, am[i]) - rem[i]);
    if g > 0 then rem[i] := rem[i] + g; back := back - g; end if;
  end loop;

  -- الشيكات التي لم تمضِ مهلتها: تغطي الإيجار المستحق حتى تاريخها، الأحدث أولاً
  cov := array_fill(0::numeric, array[n]);
  for c in select q from jsonb_array_elements(case when jsonb_typeof(l->'chqs') = 'array' then l->'chqs' else '[]' end) q
      where coalesce(q->'void', 'null') = 'null' and coalesce(q->>'bd', '') = '' and private.push_day(q->>'due') is not null
        and private.due_last(private.push_day(q->>'due'), p_py) >= today
        and not exists (select 1 from jsonb_array_elements(l->'chqs') z where z->>'of' = q->>'id' and coalesce(z->'void', 'null') = 'null')
        and not exists (select 1 from public.records t where t.org_id = p_org and t.col = 'txns' and t.data->>'chq' = q->>'id' and coalesce(t.data->>'void', '') in ('', 'false'))
      order by q->>'due' collate "C" loop
    left_ := private.push_num(c->>'amount');
    foreach i in array (select coalesce(array_agg(r2 order by oth[r2], r2 desc), '{}') from unnest(rv) r2) loop
      exit when left_ <= 0;
      continue when ds[i] > private.push_day(c->>'due');
      g := least(rem[i] - cov[i], left_);
      if g > 0 then cov[i] := cov[i] + g; left_ := left_ - g; end if;
    end loop;
  end loop;

  for i in 1 .. n loop
    continue when ds[i] > today or rem[i] - cov[i] <= 0;
    if oth[i] or now_[i] or private.due_last(ds[i], p_py) < today then
      amount := amount + rem[i] - cov[i]; due := greatest(due, ds[i]);
    end if;
  end loop;
end $$;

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
  al as (select ls.id, ls.pid, ls.uid, ls.py, q.due last, q.amount amt from ls cross join lateral private.lease_late(p_org, ls.id, ls.d, ls.mv, dec, ls.py) q)
  select al.id, al.pid, al.uid, al.last, round(al.amt, 3) from al where al.amt > 0.5 / 10 ^ dec
    and (p_from is null or private.due_last(al.last, al.py) >= p_from) and (p_to is null or private.due_last(al.last, al.py) <= p_to);
end $$;
revoke execute on function private.aging_fill(numeric[], numeric, int[]), private.lease_late(uuid, text, jsonb, date, int, jsonb, int), private.push_late(uuid, date, date) from public, anon, authenticated;

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر وفيه t ثلاث مرات. إن لم يظهر فالملف لم يعمل
select exists (select 1 from pg_indexes where indexname = 'records_txn_chq') as index_ok,
  exists (select 1 from pg_trigger where tgname = 'a3_rec_chq') as guard_ok,
  position('ho,chqs}' in pg_get_functiondef('private.rec_state(text,public.records,jsonb)'::regprocedure)) > 0 as signed_ok;
