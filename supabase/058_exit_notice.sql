-- 058 (0.88.0، 29-12-2026): حساب آخر شهر عند الإخلاء، وشهر عدم الإبلاغ بالإخلاء (تكملة النقطة 22)
-- 1) خانات: l.ntc يوم الإبلاغ في العقد، evicted.nd/oe تاريخ الإبلاغ ونهاية العقد الأصلية، ونتيجة ذلك في المخالصة.
-- 2) دالتا المخالصة تحسبان شهر عدم الإبلاغ وتفحصانه.
-- 3) حساب آخر شهر بعد الإخلاء، وإعفاء شهر عدم الإبلاغ، للمدير وحده.
-- شغّله في SQL Editor بعد 057 وقبل رفع الموقع 0.88.0. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.

-- ===== 1) الخانات =====
insert into private.rec_fields(col, path, title, kind, lo, hi) values ('leases','ntc','آخر يوم للإبلاغ بالإخلاء','num',1,31)
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind) values
  ('leases','evicted.nd','تاريخ إبلاغ المستأجر','date'), ('leases','evicted.oe','نهاية العقد قبل الإخلاء','date')
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, lo, hi, len)
  select 'leases', p || '.' || f.k, f.t, f.kind, f.lo, f.hi, f.len
  from unnest(array['fin','finLog','ho.fin']) p, (values
    ('nd','تاريخ إبلاغ المستأجر','date',null::numeric,null::numeric,null::int), ('ntcAmt','شهر عدم الإبلاغ','num',0,1000000000,null), ('ntcw','سبب الإعفاء من شهر الإبلاغ','text',null,null,300)
  ) f(k, t, kind, lo, hi, len)
on conflict (col, path) do nothing;
-- خانة اليوم تنتقل مع العقد عند نقل الإدارة
do $$
declare f regprocedure; d text; o constant text := '''demo'',''pro'',''cal''';
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('private','public') and p.prokind = 'f' and position(o in p.prosrc) > 0 loop
    d := pg_get_functiondef(f);
    if position('''ntc''' in d) = 0 then execute replace(d, o, o || ',''ntc'''); end if;
  end loop;
end $$;

-- ===== 2) الاعتماد والإلغاء =====
create or replace function public.settle_lease(p_org uuid, p_lease text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.records; d jsonb; today date := (now() at time zone 'Asia/Kuwait')::date; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  chain text[]; x jsonb; v jsonb; l jsonb; fid text := p->>'id'; util numeric := round(private.push_num(p->>'util'), 3); dmg numeric; dams jsonb;
  bal numeric; held numeric; after numeric; total numeric := 0; refund numeric; remain numeric; applied numeric := 0; off numeric := 0; theld numeric := 0; due numeric := 0;
  st jsonb; ex jsonb := '[]'; ho jsonb; fin jsonb; doc jsonb; paras text; ids text[] := '{}'; nos jsonb := '{}'; n text; pf text; u jsonb; old_rel jsonb; f jsonb; tx jsonb;
  ntc numeric := round(private.push_num(p->>'ntc'), 3); ntcw text := left(btrim(coalesce(p->>'ntcw', '')), 300); nd date; ex_d date; nfrom date; late boolean := false;
begin
  perform private.fin_mgr(p_org);
  if coalesce(fid, '') !~ '^[A-Za-z0-9-]{4,64}$' then raise exception 'بيانات المخالصة ناقصة' using errcode = '22023'; end if;
  select * into r from public.records where org_id = p_org and col = 'leases' and id = p_lease for update;
  if r.id is null or coalesce(r.data->>'void', '') not in ('', 'false') or r.data ? 'bk' then raise exception 'العقد غير موجود أو لا تُعمل له مخالصة' using errcode = '22023'; end if;
  d := r.data;
  -- الإرسال المعاد بعد ضياع رد الخادم
  if d->'fin'->>'id' = fid then return jsonb_build_object('ok', true); end if;
  if d ? 'fin' then raise exception 'على هذا العقد مخالصة معتمدة' using errcode = '23505'; end if;
  if private.push_day(d->'evicted'->>'date') is null or private.push_day(d->'evicted'->>'date') > today then raise exception 'سجّل الإخلاء (بتاريخ لا يتجاوز اليوم) قبل المخالصة' using errcode = '22023'; end if;
  if coalesce(d->'moved'->>'sw', '') not in ('', 'false') then raise exception 'حلّ محل هذا العقد عقد آخر، والمخالصة على العقد الأخير' using errcode = '22023'; end if;

  -- شهر عدم الإبلاغ (058): متأخر = أُبلغ بعد يوم d.ntc من شهر الإخلاء، والعقد يمتد إلى الشهر التالي
  ex_d := private.push_day(d->'evicted'->>'date');
  nd := coalesce(private.push_day(p->>'nd'), private.push_day(d->'evicted'->>'nd'), ex_d);
  nfrom := (date_trunc('month', ex_d) + interval '1 month')::date;
  if private.push_num(d->>'ntc') > 0 then
    if nd > ex_d then raise exception 'تاريخ الإبلاغ لا يكون بعد تاريخ الإخلاء' using errcode = '22023'; end if;
    late := nd > date_trunc('month', ex_d)::date + (least(private.push_num(d->>'ntc')::int, extract(day from nfrom - 1)::int) - 1)
      and (private.push_day(d->'evicted'->>'oe') is null or private.push_day(d->'evicted'->>'oe') >= nfrom);
  end if;
  if ntc < 0 or (ntc > 0 and (not late or ntcw <> '')) or (late and ntc = 0 and ntcw = '' and not d ? 'free') then
    raise exception 'شهر عدم الإبلاغ لا يطابق تاريخ الإبلاغ. حدّث الصفحة ثم اعتمد' using errcode = '40001';
  end if;

  -- سلسلة عقود المستأجر نفسه في الوحدة نفسها (التجديدات)
  with recursive c(id, data, n) as (
    select r.id, d, 0
    union all
    select q.id, q.data, c.n + 1 from c join public.records q on q.org_id = p_org and q.col = 'leases' and q.id = c.data->>'from'
      where c.n < 50 and q.data->>'tenantId' = d->>'tenantId' and q.data->>'unitId' = d->>'unitId' and coalesce(q.data->>'void', '') in ('', 'false'))
  select array_agg(c.id) into chain from c;
  if (select count(*) from jsonb_array_elements(p->'leases') e) <> cardinality(chain) or exists (select 1 from unnest(chain) c where not exists (select 1 from jsonb_array_elements(p->'leases') e where e->>'id' = c)) then
    raise exception 'تغيّرت عقود المستأجر. حدّث الصفحة ثم اعتمد' using errcode = '40001';
  end if;

  dams := case when jsonb_typeof(p->'damages') = 'array' then p->'damages' else '[]' end;
  if exists (select 1 from jsonb_array_elements(dams) e where not (private.push_num(e->>'amount') > 0 and btrim(coalesce(e->>'desc', '')) <> '' and coalesce(e->>'file', '') <> '')) then
    raise exception 'كل تلفية تحتاج وصفاً ومبلغاً وصورة' using errcode = '22023';
  end if;
  if util < 0 or (util > 0 and btrim(coalesce(p->>'utilRef', '')) = '') then raise exception 'اكتب مرجع فاتورة الخدمات' using errcode = '22023'; end if;
  select coalesce(round(sum(private.push_num(e->>'amount')), 3), 0) into dmg from jsonb_array_elements(dams) e;
  refund := round(private.push_num(p->>'refund'), 3); remain := round(private.push_num(p->>'remain'), 3);
  if refund < 0 or remain < 0 or (refund > 0 and remain > 0) then raise exception 'نتيجة المخالصة غير صحيحة' using errcode = '22023'; end if;
  if exists (select 1 from jsonb_array_elements(p->'vouchers') e where not (
      private.push_num(e->>'amount') > 0 and e->>'leaseId' = any(chain) and coalesce(e->>'id', '') ~ '^[A-Za-z0-9-]{4,64}$'
      and ((e->>'kind' = 'out' and e->>'cat' in ('رد تأمين','رد مدفوع مقدماً') and coalesce(e->>'by', '') in ('', 'مقاصة من التأمين', 'مقاصة رصيد'))
        or (e->>'kind' = 'in' and e->>'cat' in ('إيجار','مستحقات إضافية') and e->>'by' in ('مقاصة من التأمين', 'مقاصة رصيد'))))) then
    raise exception 'سند غير صحيح في المخالصة' using errcode = '22023';
  end if;

  -- كل عقد: المدفوع لم يتغير منذ العرض، والتأمين كله مسوّى، وما بقي من رصيده هو المتبقي
  for x in select e from jsonb_array_elements(p->'leases') e loop
    select q.data into l from public.records q where q.org_id = p_org and q.col = 'leases' and q.id = x->>'id';
    if abs(coalesce(private.push_paid(p_org, x->>'id'), 0) - private.push_num(x->>'paid')) > 0.0005 then raise exception 'تغيّرت السندات منذ عرض المخالصة. حدّث الصفحة ثم اعتمد' using errcode = '40001'; end if;
    held := greatest(0, round(private.fin_held(p_org, x->>'id', l), 3));
    if abs(held - private.push_num(x->>'held')) > 0.0005 then raise exception 'تغيّر التأمين المحتفظ به منذ عرض المخالصة. حدّث الصفحة ثم اعتمد' using errcode = '40001'; end if;
    if abs(held - coalesce((select sum(private.push_num(e->>'amount')) from jsonb_array_elements(p->'vouchers') e where e->>'leaseId' = x->>'id' and e->>'cat' = 'رد تأمين'), 0)) > 0.0005 then
      raise exception 'سندات التأمين لا تساوي التأمين المحتفظ به' using errcode = '22023';
    end if;
    bal := round(private.push_num(x->>'bal'), 3) + case when x->>'id' = p_lease then util + dmg + ntc else 0 end;
    after := bal - coalesce((select sum(case when e->>'kind' = 'in' then 1 else -1 end * private.push_num(e->>'amount')) from jsonb_array_elements(p->'vouchers') e
      where e->>'leaseId' = x->>'id' and e->>'cat' <> 'رد تأمين'), 0);
    if after < -0.0005 then raise exception 'السندات أكبر من المطلوب على أحد العقود' using errcode = '22023'; end if;
    total := total + after; theld := theld + held; due := due + bal;
  end loop;
  if abs(total - remain) > 0.0005 then raise exception 'المتبقي لا يطابق السندات' using errcode = '22023'; end if;
  if abs(coalesce((select sum(case when e->>'kind' = 'in' then 1 else -1 end * private.push_num(e->>'amount')) from jsonb_array_elements(p->'vouchers') e where coalesce(e->>'by', '') <> ''), 0)) > 0.0005 then
    raise exception 'المقاصة غير متوازنة' using errcode = '22023';
  end if;
  if abs(refund - coalesce((select sum(private.push_num(e->>'amount')) from jsonb_array_elements(p->'vouchers') e where coalesce(e->>'by', '') = ''), 0)) > 0.0005 then
    raise exception 'المبلغ المعاد لا يطابق السندات' using errcode = '22023';
  end if;
  select coalesce(sum(private.push_num(e->>'amount')), 0) into applied from jsonb_array_elements(p->'vouchers') e where e->>'kind' = 'out' and e->>'cat' = 'رد تأمين' and e->>'by' = 'مقاصة من التأمين';
  select coalesce(sum(private.push_num(e->>'amount')), 0) into off from jsonb_array_elements(p->'vouchers') e where e->>'kind' = 'in' and e->>'by' = 'مقاصة رصيد';

  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  st := jsonb_build_object('by', coalesce(who, ''), 'byId', auth.uid(), 'at', at);
  select q.data into u from public.records q where q.org_id = p_org and q.col = 'units' and q.id = d->>'unitId';

  -- ملفات الإقرار (صور التلفيات): من مخزن هذه المنشأة وصوراً أو PDF
  doc := p->'doc';
  if coalesce(doc->>'id', '') !~ '^[A-Za-z0-9-]{4,64}$' or jsonb_typeof(doc->'paras') <> 'array' then raise exception 'إقرار المخالصة ناقص' using errcode = '22023'; end if;
  for f in select e from jsonb_array_elements(coalesce(doc->'files', '[]')) e loop
    if not private.doc_path(p_org, f->>'path') or coalesce(f->'data', 'null') <> 'null' or not private.doc_mime(f->>'type') then raise exception 'صورة التلفية غير مقبولة' using errcode = '22023'; end if;
  end loop;
  if exists (select 1 from jsonb_array_elements(dams) e where not exists (select 1 from jsonb_array_elements(coalesce(doc->'files', '[]')) g where g->>'id' = e->>'file')) then
    raise exception 'كل تلفية تحتاج وصفاً ومبلغاً وصورة' using errcode = '22023';
  end if;

  -- السندات: رقمها من الخادم (046)
  for v in select e from jsonb_array_elements(p->'vouchers') e loop
    select q.data into l from public.records q where q.org_id = p_org and q.col = 'leases' and q.id = v->>'leaseId';
    pf := coalesce(nullif(p->'prefix'->>(v->>'kind'), ''), case v->>'kind' when 'in' then 'ق' else 'ص' end);
    tx := jsonb_build_object('id', v->>'id', 'kind', v->>'kind', 'cat', v->>'cat', 'amount', round(private.push_num(v->>'amount'), 3), 'date', to_char(today, 'YYYY-MM-DD'),
        'method', coalesce(nullif(v->>'by', ''), nullif(p->>'method', ''), 'نقدي'), 'unitId', d->>'unitId', 'propId', coalesce(r.prop_id, u->>'propId', ''),
        'leaseId', v->>'leaseId', 'tenantId', d->>'tenantId', 'fin', fid, 'for', 'مخالصة نهائية للعقد ' || coalesce(l->>'no', '') || ': ' || (v->>'cat'),
        'note', 'مخالصة نهائية', 'no', pf || ' ?/' || to_char(today, 'YYYY')) || st
      || case when v->>'kind' = 'out' then jsonb_build_object('payee', coalesce((select q.data->>'name' from public.records q where q.org_id = p_org and q.col = 'tenants' and q.id = d->>'tenantId'), '')) else '{}' end
      || case when d ? 'demo' then jsonb_build_object('demo', d->'demo') else '{}' end;
    insert into public.records(org_id, col, id, prop_id, data) values (p_org, 'txns', v->>'id', r.prop_id, tx) returning data->>'no' into n;
    ids := ids || (v->>'id'); nos := nos || jsonb_build_object(v->>'id', n);
  end loop;

  -- ما يُضاف على العقد: فاتورة الخدمات والتلفيات
  if util > 0 then ex := ex || jsonb_build_array(jsonb_build_object('id', fid || '-u', 'date', to_char(today, 'YYYY-MM-DD'), 'amount', util, 'src', 'fin', 'ref', fid, 'unitId', d->>'unitId',
    'desc', left('فاتورة خدمات' || coalesce(' - ' || nullif(p->>'utilNote', ''), '') || ' (مرجع ' || (p->>'utilRef') || ')', 500)) || st); end if;
  select ex || coalesce(jsonb_agg(jsonb_build_object('id', fid || '-' || i, 'date', to_char(today, 'YYYY-MM-DD'), 'amount', round(private.push_num(e->>'amount'), 3), 'src', 'fin', 'ref', fid, 'unitId', d->>'unitId',
    'desc', left('تلفية: ' || (e->>'desc'), 500)) || st order by i), '[]') into ex from jsonb_array_elements(dams) with ordinality q(e, i);

  if ntc > 0 then ex := ex || jsonb_build_array(jsonb_build_object('id', fid || '-n', 'date', to_char(today, 'YYYY-MM-DD'), 'amount', ntc, 'src', 'fin', 'ref', fid, 'unitId', d->>'unitId',
    'desc', 'إيجار شهر ' || to_char(nfrom, 'FMMM-YYYY') || ' لعدم الإبلاغ بالإخلاء في موعده') || st); end if;

  -- الإقرار: أرقام السندات مكان ⟦معرّفها⟧
  paras := (doc->'paras')::text;
  for n in select unnest(ids) loop paras := replace(paras, '⟦' || n || '⟧', nos->>n); end loop;
  doc := (doc - array['signed','void','arch','next','prev']) || jsonb_build_object('paras', paras::jsonb, 'type', 'evict', 'form', 'release', 'src', '', 'leaseId', p_lease, 'fin', fid,
    'tenantId', d->>'tenantId', 'unitId', d->>'unitId', 'propId', coalesce(r.prop_id, u->>'propId', ''), 'created', st, 'log', jsonb_build_array(jsonb_build_object('t', 'إنشاء', 'by', st->>'by', 'at', at, 'n', 'اعتماد المخالصة النهائية')))
    || case when d ? 'demo' then jsonb_build_object('demo', d->'demo') else '{}' end;
  insert into public.records(org_id, col, id, prop_id, data) values (p_org, 'docs', doc->>'id', r.prop_id, doc);

  ho := case when jsonb_typeof(d->'ho') = 'object' then d->'ho' else '{}' end;
  old_rel := ho->'rel';
  -- إبراء الحزمة السابق (إن وُجد) يصير مستبدَلاً بالإقرار الجديد
  if old_rel->>'doc' is not null then update public.records set data = data || jsonb_build_object('next', doc->>'id') where org_id = p_org and col = 'docs' and id = old_rel->>'doc' and not data ? 'next'; end if;
  ho := (ho - 'fin') || jsonb_build_object('rel', jsonb_build_object('date', to_char(today, 'YYYY-MM-DD'), 'bal', case when remain > 0 then remain else 0 end, 'doc', doc->>'id') || st);
  fin := jsonb_strip_nulls(jsonb_build_object('id', fid, 'date', to_char(today, 'YYYY-MM-DD'), 'exit', d->'evicted'->>'date', 'util', util, 'utilRef', nullif(p->>'utilRef', ''), 'utilNote', nullif(p->>'utilNote', ''),
    'damages', dams, 'method', nullif(p->>'method', ''), 'note', nullif(p->>'note', ''), 'held', theld, 'applied', applied, 'offset', off, 'refund', refund, 'remain', remain, 'due', due,
    'doc', doc->>'id', 'txns', to_jsonb(ids), 'prevRel', old_rel,
    'nd', case when private.push_num(d->>'ntc') > 0 then to_char(nd, 'YYYY-MM-DD') end, 'ntcAmt', nullif(ntc, 0), 'ntcw', case when late then nullif(ntcw, '') end) || st);
  update public.records set data = d || jsonb_build_object('ho', ho, 'fin', fin, 'extras', case when jsonb_typeof(d->'extras') = 'array' then d->'extras' else '[]' end || ex)
    where org_id = p_org and col = 'leases' and id = p_lease;

  insert into public.audit_log(org_id, user_id, action, table_name, row_key, before, after)
    values (p_org, auth.uid(), 'settle', 'records.leases', p_lease, null, jsonb_build_object('fin', fin, 'nos', nos, 'by', who));
  return jsonb_build_object('ok', true, 'nos', nos);
end $$;
create or replace function public.settle_cancel(p_org uuid, p_lease text, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.records; d jsonb; fin jsonb; fin2 jsonb; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'); vd jsonb; ho jsonb; why text := btrim(coalesce(p_reason, ''));
begin
  perform private.fin_mgr(p_org);
  if why = '' then raise exception 'اكتب سبب الإلغاء' using errcode = '22023'; end if;
  select * into r from public.records where org_id = p_org and col = 'leases' and id = p_lease for update;
  d := r.data; fin := d->'fin';
  if fin is null then raise exception 'لا توجد مخالصة معتمدة على هذا العقد' using errcode = '22023'; end if;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  vd := jsonb_build_object('reason', left(why, 500), 'by', coalesce(who, ''), 'byId', auth.uid(), 'at', at);
  update public.records set data = data || jsonb_build_object('void', vd) where org_id = p_org and col = 'txns' and data->>'fin' = fin->>'id' and coalesce(data->>'void', '') in ('', 'false');
  update public.records set data = data || jsonb_build_object('void', vd) where org_id = p_org and col = 'docs' and id = fin->>'doc';
  if fin->'prevRel'->>'doc' is not null then update public.records set data = data - 'next' where org_id = p_org and col = 'docs' and id = fin->'prevRel'->>'doc' and data->>'next' = fin->>'doc'; end if;
  ho := case when jsonb_typeof(d->'ho') = 'object' then d->'ho' else '{}' end;
  -- المسودة تعود بصور تلفياتها كاملة: من ملفات الإقرار الملغى
  select fin || jsonb_build_object('damages', coalesce(jsonb_agg(e || jsonb_build_object('file', coalesce((select g from public.records q, jsonb_array_elements(case when jsonb_typeof(q.data->'files') = 'array' then q.data->'files' else '[]' end) g
      where q.org_id = p_org and q.col = 'docs' and q.id = fin->>'doc' and g->>'id' = e->>'file' limit 1), e->'file')) order by i), '[]')) into fin2
    from jsonb_array_elements(case when jsonb_typeof(fin->'damages') = 'array' then fin->'damages' else '[]' end) with ordinality w(e, i);
  ho := (ho - 'rel') || case when fin ? 'prevRel' then jsonb_build_object('rel', fin->'prevRel') else '{}' end
    || jsonb_build_object('fin', jsonb_strip_nulls(jsonb_build_object('util', fin->'util', 'utilRef', fin->'utilRef', 'utilNote', fin->'utilNote', 'damages', fin2->'damages', 'method', fin->'method', 'note', fin->'note', 'nd', fin->'nd', 'ntcw', fin->'ntcw', 'by', coalesce(who, ''), 'byId', auth.uid(), 'at', at)));
  update public.records set data = (d - 'fin') || jsonb_build_object('ho', ho,
      'finLog', case when jsonb_typeof(d->'finLog') = 'array' then d->'finLog' else '[]' end || jsonb_build_array(fin || jsonb_build_object('void', vd)),
      'extras', coalesce((select jsonb_agg(case when e->>'ref' = fin->>'id' and e->>'src' = 'fin' and not e ? 'void' then e || jsonb_build_object('void', vd) else e end order by i)
        from jsonb_array_elements(case when jsonb_typeof(d->'extras') = 'array' then d->'extras' else '[]' end) with ordinality q(e, i)), '[]'))
    where org_id = p_org and col = 'leases' and id = p_lease;
  insert into public.audit_log(org_id, user_id, action, table_name, row_key, before, after)
    values (p_org, auth.uid(), 'settle_cancel', 'records.leases', p_lease, fin, vd);
  return jsonb_build_object('ok', true);
end $$;
-- ===== 3) للمدير وحده =====
create or replace function private.fin_exit_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare mgr boolean := coalesce(private.my_role(new.org_id), '') = 'manager' or coalesce(private.support_level(new.org_id) in ('edit','full'), false);
begin
  if mgr then return new; end if;
  if (old.data ? 'evicted' or new.data ? 'evicted') and old.data->'pro' is distinct from new.data->'pro' then
    raise exception 'حساب آخر شهر عند الإخلاء يغيّره المدير فقط' using errcode = '23514', detail = 'state';
  end if;
  if coalesce(old.data->'ho'->'fin'->>'ntcw', '') <> coalesce(new.data->'ho'->'fin'->>'ntcw', '') then
    raise exception 'الإعفاء من شهر عدم الإبلاغ للمدير فقط' using errcode = '23514', detail = 'state';
  end if;
  return new;
end $$;
revoke execute on function private.fin_exit_guard() from public, anon, authenticated;
drop trigger if exists a4_fin_exit on public.records;
create trigger a4_fin_exit before update on public.records for each row
  when (current_user = 'authenticated' and new.col = 'leases') execute function private.fin_exit_guard();

-- ===== 4) حساب آخر شهر يغيّره المدير عند الإخلاء ولو كان العقد موقّعاً =====
do $$
declare f constant regprocedure := 'private.rec_state(text, public.records, jsonb)'; d text; o constant text := '    if ks <> ''{}'' then' || chr(10) || '      -- النسخة الموقّعة';
begin
  d := pg_get_functiondef(f);
  if position('array_remove(ks, ''pro'')' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception '058: لم يُعثر على قفل العقد الموقّع. لم يتغير شيء'; end if;
  execute replace(d, o, '    if mgr and d ? ''evicted'' then ks := array_remove(ks, ''pro''); end if;' || chr(10) || o);
end $$;

-- ===== 5) تعديل الإخلاء أو إلغاؤه قبل اعتماد المخالصة، للمدير وحده =====
-- p: date تاريخ الإخلاء الجديد (فارغ = إلغاؤه)، oe نهاية العقد الأصلية (فارغة = مفتوح)، reason السبب
create or replace function public.evict_fix(p_org uuid, p_lease text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.records; d jsonb; nw jsonb; ev jsonb; nd date; oe date; fin_end date; chk date; who text; why text := btrim(coalesce(p->>'reason', ''));
  at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
begin
  perform private.fin_mgr(p_org);
  if why = '' then raise exception 'اكتب السبب' using errcode = '22023'; end if;
  select * into r from public.records where org_id = p_org and col = 'leases' and id = p_lease for update;
  d := r.data;
  if r.id is null or coalesce(d->>'void', '') not in ('', 'false') or d ? 'bk' or not d ? 'evicted' then raise exception 'لا يوجد إخلاء مسجل على هذا العقد' using errcode = '22023'; end if;
  if d ? 'fin' then raise exception 'المخالصة معتمدة: ألغها أولاً' using errcode = '23514', detail = 'state'; end if;
  if d ? 'moved' then raise exception 'حلّ محل هذا العقد عقد آخر' using errcode = '22023'; end if;
  nd := private.push_day(p->>'date'); oe := coalesce(private.push_day(d->'evicted'->>'oe'), private.push_day(p->>'oe'));
  if nd < private.push_day(d->>'start') then raise exception 'تاريخ الإخلاء قبل بداية العقد' using errcode = '22023'; end if;
  fin_end := case when nd is null then oe when oe is null or nd <= oe then nd else oe end;
  chk := case when nd is null then oe else nd end;
  if exists (select 1 from public.records q where q.org_id = p_org and q.col = 'leases' and q.id <> p_lease and q.data->>'unitId' = d->>'unitId' and coalesce(q.data->>'void', '') in ('', 'false')
      and private.push_day(q.data->>'start') <= coalesce(chk, 'infinity'::date) and coalesce(private.push_day(q.data->>'end'), 'infinity'::date) >= private.push_day(d->>'start')) then
    raise exception 'يوجد عقد آخر على نفس الوحدة في هذه الفترة' using errcode = '23505';
  end if;
  select coalesce(q.full_name, '') into who from public.profiles q where q.id = auth.uid();
  nw := d || jsonb_build_object('end', coalesce(to_char(fin_end, 'YYYY-MM-DD'), ''));
  if nd is null then
    nw := nw - 'evicted';
    if jsonb_typeof(nw->'ho'->'fin') = 'object' then nw := jsonb_set(nw, '{ho,fin}', (nw->'ho'->'fin') - 'nd' - 'ntcw'); end if;
  else
    ev := (d->'evicted') || jsonb_build_object('date', to_char(nd, 'YYYY-MM-DD'), 'by', who, 'byId', auth.uid(), 'at', at);
    if oe is not null then ev := ev || jsonb_build_object('oe', to_char(oe, 'YYYY-MM-DD')); end if;
    if private.push_day(ev->>'nd') > nd then ev := ev || jsonb_build_object('nd', to_char(nd, 'YYYY-MM-DD')); end if;
    nw := nw || jsonb_build_object('evicted', ev);
  end if;
  update public.records set data = nw where org_id = p_org and col = 'leases' and id = p_lease;
  insert into public.audit_log(org_id, user_id, action, table_name, row_key, before, after)
    values (p_org, auth.uid(), 'evict_fix', 'records.leases', p_lease, jsonb_build_object('end', d->>'end', 'evicted', d->'evicted'),
      jsonb_build_object('end', nw->>'end', 'evicted', nw->'evicted', 'reason', left(why, 500), 'by', who));
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function public.evict_fix(uuid, text, jsonb) from public, anon;
grant execute on function public.evict_fix(uuid, text, jsonb) to authenticated;

select 'تم تطبيق ملف 058 بنجاح' as "النتيجة", exists (select 1 from pg_trigger where tgname = 'a4_fin_exit') as "الحماية",
  (select count(*) from private.rec_fields where col = 'leases' and path in ('ntc','evicted.nd','evicted.oe')) = 3 as "الخانات";
