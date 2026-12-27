-- 0.62.0 (27-12-2026): منع الأكواد الضارة في المستندات المرفوعة. بعد 040، ويمكن تشغيله أكثر من مرة، ولا يعدّل أي سجل موجود.
-- 1) ملفات المستند مكانها مخزن الملفات فقط: أي محتوى مكتوب داخل السجل (files[].data) يُرفض من التطبيق وAPI، ومعه أي مسار خارج مجلد المنشأة
--    أو صيغة غير الصور وPDF. الرفض دائم ولا يتبع مفتاح «فرض المخطط» لأنه قاعدة أمان.
-- 2) الملف المحفوظ من قبل كما هو لا يوقف تعديل مستنده (مثل صور البيانات التجريبية القديمة).
-- 3) نقل العقار: لا ينتقل إلا ملف موجود في المخزن وصيغته صورة أو PDF، ولا ينتقل محتوى مكتوب داخل السجل.

-- الصيغ المقبولة لملفات المستندات. SVG وHTML ليسا منها لأنهما يحملان أكواداً
create or replace function private.doc_mime(t text) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(lower(t) in ('image/jpeg','image/png','image/webp','application/pdf'), false)
$$;

create or replace function private.doc_path(p_org uuid, p text) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(starts_with(p, p_org::text || '/') and p ~ '^[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)+\.(jpg|jpeg|png|webp|pdf)$', false)
$$;

-- ===== 1) الحفظ من التطبيق أو API =====
create or replace function private.doc_files_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare fs jsonb := new.data -> 'files'; o jsonb := '[]'; f jsonb;
begin
  if jsonb_typeof(new.data) is distinct from 'object' or coalesce(fs, 'null') = 'null' then return new; end if;
  if tg_op = 'UPDATE' then
    if fs is not distinct from old.data -> 'files' then return new; end if;
    if jsonb_typeof(old.data -> 'files') = 'array' then o := old.data -> 'files'; end if;
  -- الحفظ فوق سجل موجود (upsert) يُفحص في UPDATE بالمقارنة مع المحفوظ
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  if jsonb_typeof(fs) <> 'array' then raise exception 'المرفقات: قائمة الملفات غير صحيحة' using errcode = '23514', detail = 'file'; end if;
  for f in select e from jsonb_array_elements(fs) e loop
    if jsonb_typeof(f) <> 'object' then raise exception 'المرفقات: قائمة الملفات غير صحيحة' using errcode = '23514', detail = 'file'; end if;
    -- ملف كان محفوظاً بالمحتوى والمكان والصيغة نفسها
    if exists (select 1 from jsonb_array_elements(o) e where jsonb_typeof(e) = 'object' and e -> 'data' is not distinct from f -> 'data'
        and e -> 'path' is not distinct from f -> 'path' and e -> 'type' is not distinct from f -> 'type') then continue; end if;
    if coalesce(f -> 'data', 'null') <> 'null' then
      raise exception 'المرفقات: محتوى الملف لا يُحفظ داخل السجل. ارفعه من «المستندات» صورة أو PDF' using errcode = '23514', detail = 'file';
    end if;
    if not private.doc_path(new.org_id, f ->> 'path') then
      raise exception 'المرفقات: مكان الملف ليس في مخزن هذه المنشأة' using errcode = '23514', detail = 'file';
    end if;
    if coalesce(f -> 'type', 'null') <> 'null' and not private.doc_mime(f ->> 'type') then
      raise exception 'المرفقات: صيغة الملف غير مقبولة، المقبول صور أو PDF' using errcode = '23514', detail = 'file';
    end if;
  end loop;
  return new;
end $$;
-- بعد الختم وقواعد الحالة (a1 وa2)، ولما يصل من المتصفح أو API. دوال الخادم ومحرر SQL (استعادة نسخة) لا يشملهما
drop trigger if exists a3_doc_files on public.records;
create trigger a3_doc_files before insert or update on public.records for each row when (current_user = 'authenticated' and new.col = 'docs') execute function private.doc_files_guard();

-- ===== 2) نقل العقار: الملف المتحقق منه، أو فارغ إن لم يكن =====
create or replace function private.xfer_file(p_org uuid, f jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m text;
begin
  if jsonb_typeof(f) is distinct from 'object' or not starts_with(coalesce(f ->> 'path', ''), p_org::text || '/') then return null; end if;
  if to_regclass('storage.objects') is null then return null; end if;
  -- الصيغة من المخزن نفسه، لا مما كُتب في السجل
  execute 'select lower(metadata ->> ''mimetype'') from storage.objects where bucket_id = ''docs'' and name = $1' into m using f ->> 'path';
  if not private.doc_mime(m) then return null; end if;
  return private.xfer_pick(f, array['id','name','size','path','by','at']) || jsonb_build_object('type', m);
end $$;

-- كما في 038، والتغيير في حلقة ملفات النسخ الموقّعة فقط
create or replace function public.transfer_accept(p_org uuid, p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; m jsonb; d text; np text := gen_random_uuid()::text; nm text := btrim(coalesce(p_name, ''));
  fo text; tn text; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  um jsonb := '{}'; tm jsonb := '{}'; lm jsonb := '{}'; r public.records; x jsonb; nid text; tid text; v numeric; n int; yr text; fs jsonb; f jsonb; nf int := 0; nx int; pt text; pf text;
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
    if private.xfer_civil(r.data) is not null then
      select b.id into tid from public.records b where b.org_id = p_org and b.col = 'tenants' and private.xfer_civil(b.data) = private.xfer_civil(r.data)
        and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb order by b.updated_at limit 1;
    end if;
    if tid is null then
      tid := gen_random_uuid()::text;
      insert into public.records (org_id, col, id, data) values (p_org, 'tenants', tid,
        private.xfer_pick(r.data, array['name','civil','phone','nat','kind','work','email','guest','demo']) || jsonb_build_object('id', tid));
    end if;
    tm := tm || jsonb_build_object(r.id, tid);
  end loop;

  -- العقود والحجوزات بأرصدتها يوم التسليم. رقم العقد يبقى كما في الورق، والحجز يأخذ رقماً جديداً لأن أرقامه لا تتكرر
  for r in select l.* from private.xfer_leases(t.from_org, t.prop_id, d) l order by l.data->>'start', l.id loop
    nid := gen_random_uuid()::text; lm := lm || jsonb_build_object(r.id, nid); v := round((t.bal->>r.id)::numeric, 3);
    x := private.xfer_pick(r.data, array['no','start','end','per','rent','deposit','purpose','notes','costs','demo'])
      || jsonb_build_object('id', nid, 'unitId', um->>(r.data->>'unitId'), 'tenantId', coalesce(tm->>(r.data->>'tenantId'), ''), 'created', jsonb_build_object('by', who, 'byId', auth.uid(), 'at', at));
    -- ضريبة الإيجار: نسبتها وتاريخ بدايتها كما في العقد (0.50.0)
    if private.xfer_num(r.data->'tax'->>'r') between 0.01 and 100 then
      x := x || jsonb_build_object('tax', jsonb_build_object('r', private.xfer_num(r.data->'tax'->>'r'), 'from', coalesce(r.data->'tax'->>'from', r.data->>'start')));
    end if;
    -- أسطر الخصم والمبلغ الإضافي السارية (0.59.0)، بلا أسماء موظفي الجهة المسلِّمة
    if jsonb_typeof(r.data->'adj') = 'array' then
      x := x || jsonb_build_object('adj', coalesce((select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to'])) from jsonb_array_elements(r.data->'adj') e where not e ? 'void'), '[]'::jsonb));
    end if;
    if jsonb_typeof(r.data->'bk') = 'object' then x := x || jsonb_build_object('bk', private.xfer_pick(r.data->'bk', array['per','inT','outT'])); end if;
    -- الحجز المستلَم يأخذ حرف الجهة المستلمة ورقمها التالي
    if jsonb_typeof(r.data->'bk') = 'object' and r.data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]+/[0-9]{4}$' then
      yr := right(r.data->>'no', 4);
      perform pg_advisory_xact_lock(hashtextextended(p_org::text || '/bk/' || yr, 0));
      select coalesce(nullif(g.print_cfg->'no'->>'book', ''), 'ح') into pf from public.organizations g where g.id = p_org;
      if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then pf := 'ح'; end if;
      select coalesce(max(substring(b.data->>'no' from ' ([0-9]{1,8})/')::int), 0) + 1 into n from public.records b
        where b.org_id = p_org and b.col = 'leases' and b.data->>'no' ~ ('^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/' || yr || '$');
      x := x || jsonb_build_object('no', pf || ' ' || n || '/' || yr);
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
  return jsonb_build_object('prop', np, 'files', nf);
end $$;

revoke execute on function private.doc_mime(text), private.doc_path(uuid, text), private.doc_files_guard(), private.xfer_file(uuid, jsonb) from public, anon, authenticated;
