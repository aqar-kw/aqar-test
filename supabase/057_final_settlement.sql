-- 057 (0.87.0، 29-12-2026): المخالصة النهائية وتسوية التأمين (النقطة 22)
-- 1) خانات المخالصة: المسودة ho.fin، والمعتمدة fin، وسجل الملغاة finLog، وصنف «رد مدفوع مقدماً».
-- 2) دالتان: settle_lease تعتمد (سندات مرقمة + إقرار + قفل) دفعة واحدة، وsettle_cancel تلغي بسبب. للمدير وحده، وكلاهما في سجل التدقيق.
-- 3) المعتمدة لا تتعدل ولا لمدير: العقد وسنداتها وإقرارها مقفلة، والتصحيح بالإلغاء ثم إعادة الإصدار.
-- شغّله في SQL Editor بعد 056 وقبل رفع الموقع 0.87.0. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

-- ===== 1) الخانات =====
insert into private.rec_fields(col, path, title, kind) values
  ('leases','fin','المخالصة النهائية','obj'), ('leases','finLog','المخالصات الملغاة','arr'), ('leases','ho.fin','مسودة المخالصة','obj')
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, lo, hi, len)
  select 'leases', p || '.' || f.k, f.t, f.kind, f.lo, f.hi, f.len
  from unnest(array['fin','finLog','ho.fin']) p, (values
    ('id','معرّف المخالصة','id',null::numeric,null::numeric,64), ('date','تاريخ المخالصة','date',null,null,null), ('exit','تاريخ الإخلاء','date',null,null,null),
    ('util','فاتورة الخدمات','num',0,1000000000,null), ('utilRef','مرجع الفاتورة','text',null,null,200), ('utilNote','بيان الخدمات','text',null,null,500),
    ('damages','التلفيات','arr',null,null,null), ('method','طريقة الرد','text',null,null,40), ('note','ملاحظات المخالصة','text',null,null,2000),
    ('held','التأمين المحتفظ به','num',0,1000000000,null), ('applied','المخصوم من التأمين','num',0,1000000000,null), ('offset','رصيد مقدّم قوبل بالمطلوب','num',0,1000000000,null),
    ('refund','المعاد للمستأجر','num',0,1000000000,null), ('remain','المتبقي على المستأجر','num',0,1000000000,null), ('due','المطلوب','num',-1000000000,1000000000,null),
    ('doc','إقرار المخالصة','id',null,null,64), ('txns','سندات المخالصة','arr',null,null,null), ('prevRel','إبراء سابق','obj',null,null,null),
    ('by','اعتمدها','text',null,null,120), ('byId','معرّف المعتمد','id',null,null,64), ('at','وقت الاعتماد','stamp',null,null,null), ('void','الإلغاء','obj',null,null,null)
  ) f(k, t, kind, lo, hi, len)
on conflict (col, path) do nothing;
insert into private.rec_fields(col, path, title, kind, len) values
  ('txns','fin','المخالصة','id',64), ('docs','fin','المخالصة','id',64)
on conflict (col, path) do nothing;
update private.rec_fields set vals = vals || array['رد مدفوع مقدماً'] where col = 'txns' and path = 'cat' and not 'رد مدفوع مقدماً' = any(vals);
update private.rec_fields set vals = vals || array['fin'] where col = 'leases' and path = 'extras.src' and not 'fin' = any(vals);

-- ===== 2) «رد مدفوع مقدماً» يُطرح من المدفوع في حساب القاعدة أيضاً (الإشعار والمتأخر)، كما في assets/ledger.js =====
do $$
declare f regprocedure; d text; o constant text := 't.data->>''cat'' = ''رد عربون''';
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'private' and p.proname in ('push_paid','push_late') loop
    d := pg_get_functiondef(f);
    if position('رد مدفوع مقدماً' in d) > 0 then continue; end if;
    if position(o in d) = 0 then raise exception '057: لم يُعثر على سطر المدفوع في %. لم يتغير شيء', f; end if;
    execute replace(d, o, 't.data->>''cat'' in (''رد عربون'',''رد مدفوع مقدماً'')');
  end loop;
end $$;

-- ===== 3) القفل: ما يصل من المتصفح أو API =====
create or replace function private.fin_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare od jsonb; nw jsonb := new.data; ks text[]; ph text[];
  lock_msg constant text := 'المخالصة معتمدة ولا تتعدل. للتصحيح: يلغيها المدير بسبب مكتوب ثم تُعتمد من جديد';
begin
  if jsonb_typeof(nw) is distinct from 'object' then return new; end if;
  if tg_op = 'UPDATE' then od := old.data;
  -- الحفظ فوق سجل موجود (upsert) يُفحص في UPDATE
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  if new.col = 'leases' then
    if (nw -> 'fin') is distinct from (od -> 'fin') or (nw -> 'finLog') is distinct from (od -> 'finLog') then
      raise exception '%', case when od ? 'fin' then lock_msg else 'المخالصة تُعتمد وتُلغى من شاشتها فقط' end using errcode = '23514', detail = 'state';
    end if;
    if od ? 'fin' and ((nw - array['ho','created']) is distinct from (od - array['ho','created']) or (nw -> 'ho' -> 'rel') is distinct from (od -> 'ho' -> 'rel') or (nw -> 'ho' -> 'fin') is distinct from (od -> 'ho' -> 'fin')) then
      raise exception '%', lock_msg using errcode = '23514', detail = 'state';
    end if;
    return new;
  end if;
  if od is not null then
    select coalesce(array_agg(k), '{}') into ks from (select jsonb_object_keys(nw) union select jsonb_object_keys(od)) x(k)
      where k <> 'created' and coalesce(nullif(nw -> k, '""'), 'null') is distinct from coalesce(nullif(od -> k, '""'), 'null');
  end if;
  if new.col = 'txns' then
    if od is null then
      if nw ? 'fin' then raise exception 'سندات المخالصة تصدر من اعتمادها فقط' using errcode = '23514', detail = 'state'; end if;
      if nw ->> 'cat' in ('تأمين','رد تأمين','رد عربون','رد مدفوع مقدماً') and exists (select 1 from public.records l where l.org_id = new.org_id and l.col = 'leases' and l.id = nw ->> 'leaseId' and l.data ? 'fin') then
        raise exception 'العقد منتهٍ بمخالصة: يُقبل عليه تحصيل المتبقي فقط' using errcode = '23514', detail = 'state';
      end if;
    elsif od ? 'fin' or nw ? 'fin' then
      -- صورة الإيصال ورقمه اليدوي والطباعة. ونص «وذلك عن» والضريبة يُثبَّتان مرة واحدة عند أول طباعة
      if exists (select 1 from unnest(ks) k where k <> all (array['photo','photoPath','photoAt','manualNo','printed']) and not (k = 'vat' and coalesce(od -> k, 'null') = 'null')) then
        raise exception '%', lock_msg using errcode = '23514', detail = 'state';
      end if;
    end if;
  elsif new.col = 'docs' then
    if od is null then
      if nw ? 'fin' then raise exception 'إقرار المخالصة يصدر من اعتمادها فقط' using errcode = '23514', detail = 'state'; end if;
    elsif od ? 'fin' or nw ? 'fin' then
      if exists (select 1 from unnest(ks) k where k <> all (array['files','signed','printed','log','cust','snap','exp'])) then raise exception '%', lock_msg using errcode = '23514', detail = 'state'; end if;
      -- صور التلفيات جزء من المخالصة، فلا تُستبعد ولا تُستبدل
      if exists (select 1 from jsonb_array_elements(case when jsonb_typeof(od -> 'files') = 'array' then od -> 'files' else '[]' end) f
          where f ->> 'id' in (select x ->> 'file' from public.records l, jsonb_array_elements(case when jsonb_typeof(l.data -> 'fin' -> 'damages') = 'array' then l.data -> 'fin' -> 'damages' else '[]' end) x
            where l.org_id = new.org_id and l.col = 'leases' and l.id = od ->> 'leaseId')
          and not exists (select 1 from jsonb_array_elements(case when jsonb_typeof(nw -> 'files') = 'array' then nw -> 'files' else '[]' end) g where g = f)) then
        raise exception '%', lock_msg using errcode = '23514', detail = 'state';
      end if;
    end if;
  end if;
  return new;
end $$;
revoke execute on function private.fin_guard() from public, anon, authenticated;
drop trigger if exists a2_rec_fin on public.records;
create trigger a2_rec_fin before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col in ('leases','txns','docs')) execute function private.fin_guard();

-- ===== 4) الاعتماد =====
create or replace function private.fin_mgr(p_org uuid) returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not (private.org_writable(p_org) and (coalesce(private.my_role(p_org), '') = 'manager' or coalesce(private.support_level(p_org) in ('edit','full'), false))) then
    raise exception 'المخالصة النهائية يعتمدها ويلغيها المدير فقط' using errcode = '42501';
  end if;
end $$;
revoke execute on function private.fin_mgr(uuid) from public, anon, authenticated;

-- تأمين العقد المحتفظ به، كما في depOf: المحصّل بسند − المردود + المستلم مع عقد الإدارة السابقة بلا سند
create or replace function private.fin_held(p_org uuid, p_lease text, d jsonb) returns numeric language sql stable set search_path = '' as $$
  select coalesce(sum(case when t.data->>'kind' = 'in' and t.data->>'cat' = 'تأمين' then private.push_num(t.data->>'amount') when t.data->>'kind' = 'out' and t.data->>'cat' = 'رد تأمين' then -private.push_num(t.data->>'amount') else 0 end), 0)
    + case when private.push_day(d->>'mgFrom') is not null and coalesce(d->>'depAt', 'us') = 'us' and private.push_num(d->>'deposit') > 0
        and not coalesce(bool_or(t.data->>'kind' = 'in' and t.data->>'cat' = 'تأمين'), false)
        and not exists (select 1 from public.records o where o.org_id = p_org and o.col = 'leases' and o.id = d->>'from' and o.data->'moved'->>'to' = p_lease and coalesce(o.data->'moved'->>'sw', '') not in ('', 'false'))
      then private.push_num(d->>'deposit') else 0 end
  from public.records t where t.org_id = p_org and t.col = 'txns' and t.data->>'leaseId' = p_lease and coalesce(t.data->>'void', '') in ('', 'false') $$;
revoke execute on function private.fin_held(uuid, text, jsonb) from public, anon, authenticated;

create or replace function public.settle_lease(p_org uuid, p_lease text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.records; d jsonb; today date := (now() at time zone 'Asia/Kuwait')::date; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  chain text[]; x jsonb; v jsonb; l jsonb; fid text := p->>'id'; util numeric := round(private.push_num(p->>'util'), 3); dmg numeric; dams jsonb;
  bal numeric; held numeric; after numeric; total numeric := 0; refund numeric; remain numeric; applied numeric := 0; off numeric := 0; theld numeric := 0; due numeric := 0;
  st jsonb; ex jsonb := '[]'; ho jsonb; fin jsonb; doc jsonb; paras text; ids text[] := '{}'; nos jsonb := '{}'; n text; pf text; u jsonb; old_rel jsonb; f jsonb; tx jsonb;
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
    bal := round(private.push_num(x->>'bal'), 3) + case when x->>'id' = p_lease then util + dmg else 0 end;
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
    'doc', doc->>'id', 'txns', to_jsonb(ids), 'prevRel', old_rel) || st);
  update public.records set data = d || jsonb_build_object('ho', ho, 'fin', fin, 'extras', case when jsonb_typeof(d->'extras') = 'array' then d->'extras' else '[]' end || ex)
    where org_id = p_org and col = 'leases' and id = p_lease;

  insert into public.audit_log(org_id, user_id, action, table_name, row_key, before, after)
    values (p_org, auth.uid(), 'settle', 'records.leases', p_lease, null, jsonb_build_object('fin', fin, 'nos', nos, 'by', who));
  return jsonb_build_object('ok', true, 'nos', nos);
end $$;
revoke execute on function public.settle_lease(uuid, text, jsonb) from public, anon;
grant execute on function public.settle_lease(uuid, text, jsonb) to authenticated;

-- ===== 5) الإلغاء الموثق: يُلغي سندات المخالصة وإقرارها ومستحقاتها، ويعيد المسودة للتصحيح =====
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
    || jsonb_build_object('fin', jsonb_strip_nulls(jsonb_build_object('util', fin->'util', 'utilRef', fin->'utilRef', 'utilNote', fin->'utilNote', 'damages', fin2->'damages', 'method', fin->'method', 'note', fin->'note', 'by', coalesce(who, ''), 'byId', auth.uid(), 'at', at)));
  update public.records set data = (d - 'fin') || jsonb_build_object('ho', ho,
      'finLog', case when jsonb_typeof(d->'finLog') = 'array' then d->'finLog' else '[]' end || jsonb_build_array(fin || jsonb_build_object('void', vd)),
      'extras', coalesce((select jsonb_agg(case when e->>'ref' = fin->>'id' and e->>'src' = 'fin' and not e ? 'void' then e || jsonb_build_object('void', vd) else e end order by i)
        from jsonb_array_elements(case when jsonb_typeof(d->'extras') = 'array' then d->'extras' else '[]' end) with ordinality q(e, i)), '[]'))
    where org_id = p_org and col = 'leases' and id = p_lease;
  insert into public.audit_log(org_id, user_id, action, table_name, row_key, before, after)
    values (p_org, auth.uid(), 'settle_cancel', 'records.leases', p_lease, fin, vd);
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function public.settle_cancel(uuid, text, text) from public, anon;
grant execute on function public.settle_cancel(uuid, text, text) to authenticated;

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 057 بنجاح' as "النتيجة", exists (select 1 from pg_trigger where tgname = 'a2_rec_fin') as "القفل",
  (select count(*) from pg_proc where proname in ('settle_lease','settle_cancel')) = 2 as "الاعتماد والإلغاء";
