-- 046 (0.66.0، 28-12-2026): رقم العقد والسند لا يتكرر أبداً، ويعطيه الخادم لحظة الحفظ (النقطة 9)
-- كان كل جهاز يحسب الرقم التالي من نسخته: السند المكرر ترفضه القاعدة، والعقد المكرر تقبله.
-- 1) عدّاد لكل منشأة ونوع وسنة (private.doc_seq). السجل الجديد يصل برقم «عقد ?/2026»، فيقفل الزناد سطر العدّاد
--    ويعطيه الرقم التالي داخل معاملة الحفظ نفسها. الجهاز الثاني ينتظر الأول، والحفظ المرفوض لا يستهلك رقماً.
-- 2) فهرس فريد على كل أرقام العقود والحجوزات والسندات وطلبات الصيانة، ومنها الملغي والقديم (ع-0001).
-- 3) العقد المنقول من شركة أخرى برقم مستعمل عند المستلمة يأخذ رقمها التالي، ويبقى رقم الورق في oldNo.
-- شغّله في SQL Editor بعد 045. لا يغيّر أي سجل ولا أي رقم قائم، وإعادة تشغيله لا تضر.

-- صورة الرقم عند المقارنة: أرقام عربية أو إنجليزية، ومسافات زائدة أو علامات اتجاه خفية، كلها رقم واحد
create or replace function private.no_key(t text) returns text
language sql immutable parallel safe set search_path = '' as $$
  select lower(btrim(regexp_replace(translate(coalesce(t, ''), '٠١٢٣٤٥٦٧٨٩' || U&'\200E\200F\202A\202B\202C\202D\202E\2066\2067\2068\2069', '0123456789'), U&'[\00A0[:space:]]+', ' ', 'g')))
$$;
revoke execute on function private.no_key(text) from public, anon;
grant execute on function private.no_key(text) to authenticated, service_role;

do $$
declare s text;
begin
  select string_agg(q.no || ' (' || q.n || ')', '، ') into s from (
    select min(r.data->>'no') no, count(*) n from public.records r
      where r.col in ('leases','txns','maint') and private.no_key(r.data->>'no') <> ''
      group by r.org_id, r.col, private.no_key(r.data->>'no') having count(*) > 1 limit 20) q;
  if s is not null then raise exception 'لم يُطبَّق الملف ولم يتغير شيء: توجد أرقام مكررة تحتاج قراراً أولاً: %', s; end if;
end $$;

create table if not exists private.doc_seq (
  org_id uuid not null references public.organizations(id) on delete cascade,
  kind text not null, yr text not null, last int not null default 0,
  primary key (org_id, kind, yr)
);
alter table private.doc_seq enable row level security;
revoke all on private.doc_seq from public, anon, authenticated;

drop index if exists public.records_doc_no;
create unique index records_doc_no on public.records (org_id, col, private.no_key(data->>'no'))
  where col in ('leases','txns','maint') and private.no_key(data->>'no') <> '';
-- أكبر رقم في السنة لكل نوع مهما تغيّر الحرف. شروط الاستعلام في الزناد مطابقة لهذا التعريف
create index if not exists records_doc_max on public.records
  (org_id, col, coalesce(data->>'kind', ''), (data ? 'bk'), right(data->>'no', 4), (substring(data->>'no' from ' ([0-9]{1,8})/')::int))
  where col in ('leases','txns') and data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/[0-9]{4}$';

-- هل الرقم مستعمل في المنشأة لسجل غير p_id؟ «void» لملغي، و«used» لغيره، وفارغ إن كان متاحاً
create or replace function private.no_used(p_org uuid, p_col text, p_no text, p_id text) returns text
language sql stable security definer set search_path = '' as $$
  select case when coalesce(r.data->'void', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb) then 'used' else 'void' end
  from public.records r where r.org_id = p_org and r.col = p_col and r.col in ('leases','txns','maint')
    and private.no_key(p_no) <> '' and private.no_key(r.data->>'no') <> ''
    and private.no_key(r.data->>'no') = private.no_key(p_no) and r.id <> coalesce(p_id, '') limit 1
$$;
revoke execute on function private.no_used(uuid, text, text, text) from public, anon, authenticated;

create or replace function private.doc_no_assign() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare v text := new.data->>'no'; k text := coalesce(new.data->>'kind', ''); b boolean := new.data ? 'bk'; pf text; y text; n int; m int; u text;
begin
  if coalesce(v, '') = '' or (tg_op = 'UPDATE' and v = old.data->>'no') then return new; end if;

  if v !~ ' \?/[0-9]{4}$' then
    -- رقم مكتوب: السند والحجز يمنعهما الفهرس الفريد، والعقد يُرفض هنا برسالة تُعرض كما هي
    if new.col = 'leases' and not b then
      u := private.no_used(new.org_id, 'leases', v, new.id);
      if u is not null then
        raise exception '%', 'رقم العقد «' || v || '» ' || case u when 'void' then 'لعقد ملغي، والرقم الملغي لا يُعاد استخدامه' else 'مستعمل لعقد آخر' end using errcode = '23505';
      end if;
    end if;
    return new;
  end if;

  -- رقم تلقائي. الإرسال المعاد لسجل محفوظ (ضاع رد الخادم) يبقى برقمه
  if tg_op = 'UPDATE' and coalesce(old.data->>'no', '') <> '' then
    new.data := jsonb_set(new.data, '{no}', old.data->'no'); return new;
  end if;
  pf := regexp_replace(v, ' \?/[0-9]{4}$', ''); y := right(v, 4);
  if length(pf) > 10 or pf !~ '^[[:alnum:]]+( [[:alnum:]]+)*$' then raise exception 'حرف الترقيم غير صحيح' using errcode = '22023'; end if;
  -- ساعة جهاز خاطئة لا تفتح تسلسلاً لسنة بعيدة
  if abs(y::int - extract(year from now())::int) > 1 then y := to_char(now(), 'YYYY'); end if;
  -- قفل سطر العدّاد: من يحفظ بعده في اللحظة نفسها ينتظر حتى تنتهي هذه المعاملة
  insert into private.doc_seq as s (org_id, kind, yr) values (new.org_id, new.col || ':' || case when b then 'bk' else k end, y)
    on conflict (org_id, kind, yr) do update set last = s.last returning s.last into n;
  select r.data->>'no' into u from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id;
  if coalesce(u, '') <> '' then new.data := jsonb_set(new.data, '{no}', to_jsonb(u)); return new; end if;
  select max(substring(r.data->>'no' from ' ([0-9]{1,8})/')::int) into m from public.records r
    where r.org_id = new.org_id and r.col = new.col and r.col in ('leases','txns') and coalesce(r.data->>'kind', '') = k and (r.data ? 'bk') = b and right(r.data->>'no', 4) = y
      and r.data->>'no' ~ '^[[:alnum:]]+( [[:alnum:]]+)* [0-9]{1,8}/[0-9]{4}$';
  n := greatest(n, coalesce(m, 0));
  loop n := n + 1; v := pf || ' ' || n || '/' || y; exit when private.no_used(new.org_id, new.col, v, new.id) is null; end loop;
  update private.doc_seq s set last = n where s.org_id = new.org_id and s.kind = new.col || ':' || case when b then 'bk' else k end and s.yr = y;
  new.data := jsonb_set(new.data, '{no}', to_jsonb(v));
  return new;
end $$;
revoke execute on function private.doc_no_assign() from public, anon, authenticated;
-- آخر زناد قبل الحفظ (الأسماء بالترتيب الأبجدي)، فلا يُقفل العدّاد لسجل مرفوض
drop trigger if exists zz_doc_no on public.records;
create trigger zz_doc_no before insert or update on public.records for each row
  when (new.col in ('leases','txns')) execute function private.doc_no_assign();

-- فحص الرقم المكتوب يدوياً قبل حفظ العقد، والنموذج ما زال مفتوحاً. لا يكشف شيئاً غير أن الرقم مستعمل
create or replace function public.lease_no_used(p_org uuid, p_no text, p_id text) returns text
language plpgsql stable security definer set search_path = '' as $$
begin
  if not (private.can_op(p_org, 'people.create') or private.can_op(p_org, 'people.edit')) then raise exception 'not allowed' using errcode = '42501'; end if;
  return private.no_used(p_org, 'leases', p_no, p_id);
end $$;
revoke execute on function public.lease_no_used(uuid, text, text) from public, anon;
grant execute on function public.lease_no_used(uuid, text, text) to authenticated;

-- خانة جديدة: الرقم السابق للعقد المنقول
insert into private.rec_fields (col, path, title, kind, len) values ('leases','oldNo','الرقم السابق','text',120)
  on conflict do nothing;

-- كما في 043، والتغيير في رقم العقد المنقول إن كان مستعملاً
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

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 046 بنجاح' as "النتيجة", exists (select 1 from pg_trigger where tgname = 'zz_doc_no') as "الترقيم من الخادم",
  (select count(*) from pg_indexes where indexname = 'records_doc_no' and indexdef like '%no_key%') = 1 as "منع التكرار";
