-- 0.17.0 (23-12-2026): نقل إدارة العقار مباشرة بين منشأتين برمز (البنود 10-16 من خطة النقل)
-- 1) المنشأة المسلِّمة تُنهي إدارة العقار ثم تنشئ رمزاً صالحاً 7 أيام ولمرة واحدة، ويمكن إلغاؤه.
-- 2) المستلمة تكتب الرمز فترى ملخصاً، ثم تقبل أو ترفض. لا يُنسخ شيء قبل القبول.
-- 3) عند القبول تُنسخ في معاملة واحدة: العقار ووحداته ومستأجرو عقوده القائمة وعقوده وحجوزاته وصيانته المفتوحة ونسخ العقود الموقّعة.
--    لا تنتقل السندات ولا المصروفات ولا الملاحظات الداخلية، ولا يتغير شيء من سجلات المسلِّمة إلا علامة «تم الاستلام».
-- 4) إن تغيّر العقار أو عقوده أو سنداته بعد إنشاء الرمز يُرفض القبول، ويُطلب رمز جديد، حتى لا تنتقل أرصدة قديمة.
-- الصلاحية: مدير المنشأة، أو صاحب النظام بإذن دعم «تحكم كامل».

create table if not exists private.prop_transfers (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  from_org uuid not null references public.organizations(id) on delete cascade,
  prop_id text not null,
  bal jsonb not null,              -- رصيد كل عقد قائم يوم التسليم: موجب متأخر، سالب مدفوع مقدماً
  sig text not null,               -- بصمة سجلات العقار وقت إنشاء الرمز
  status text not null default 'open' check (status in ('open','canceled','rejected','accepted')),
  created_by uuid, created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days',
  to_org uuid references public.organizations(id) on delete set null,
  to_prop text, done_by uuid, done_at timestamptz
);
create index if not exists prop_transfers_from on private.prop_transfers (from_org, prop_id, created_at desc);
create unique index if not exists prop_transfers_open on private.prop_transfers (from_org, prop_id) where status = 'open';
alter table private.prop_transfers enable row level security;

-- ملفات العقود الموقّعة التي تنتظر النسخ إلى مجلد المستلمة. قراءة الأصل مسموحة لها حتى يتم النسخ فقط
create table if not exists private.transfer_files (
  org_id uuid not null references public.organizations(id) on delete cascade,
  prop_id text not null, path_from text not null, path_to text not null,
  done_at timestamptz,
  primary key (org_id, path_to)
);
create index if not exists transfer_files_from on private.transfer_files (path_from) where done_at is null;
alter table private.transfer_files enable row level security;
revoke all on private.prop_transfers, private.transfer_files from public, anon, authenticated;

create or replace function private.xfer_allowed(org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.my_role(org) = 'manager', false) or coalesce(private.support_level(org) = 'full', false)
$$;

create or replace function private.xfer_pick(d jsonb, ks text[]) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_object_agg(e.key, e.value), '{}') from jsonb_each(d) e where e.key = any(ks) and e.value <> 'null'::jsonb
$$;

create or replace function private.xfer_num(v text) returns numeric
language sql immutable set search_path = '' as $$
  select case when v ~ '^-?[0-9]+(\.[0-9]+)?$' then v::numeric else 0 end
$$;

-- العقود والحجوزات القائمة يوم التسليم أو بعده
create or replace function private.xfer_leases(org uuid, pid text, d text) returns setof public.records
language sql stable security definer set search_path = '' as $$
  select l.* from public.records l
  join public.records u on u.org_id = org and u.col = 'units' and u.id = l.data->>'unitId' and u.data->>'propId' = pid
  where l.org_id = org and l.col = 'leases' and private.lease_live(l.data)
    and coalesce(nullif(l.data->>'end', ''), '9999') >= d
    and coalesce(u.data->'void', 'null'::jsonb) = 'null'::jsonb
$$;

-- كل ما يؤثر على ما سينتقل: العقار ووحداته وعقوده وسندات عقوده حتى يوم التسليم
create or replace function private.xfer_rows(org uuid, pid text, d text) returns table (k text, at timestamptz)
language sql stable security definer set search_path = '' as $$
  with us as (select r.id, r.updated_at from public.records r where r.org_id = org and r.col = 'units' and r.data->>'propId' = pid),
       ls as (select r.id, r.updated_at from public.records r where r.org_id = org and r.col = 'leases' and r.data->>'unitId' in (select us.id from us))
  select 'p' || r.id, r.updated_at from public.records r where r.org_id = org and r.col = 'props' and r.id = pid
  union all select 'u' || us.id, us.updated_at from us
  union all select 'l' || ls.id, ls.updated_at from ls
  union all select 't' || r.id, r.updated_at from public.records r
    where r.org_id = org and r.col = 'txns' and r.data->>'leaseId' in (select ls.id from ls) and coalesce(r.data->>'date', '') <= d
$$;

create or replace function private.xfer_sig(org uuid, pid text, d text) returns text
language sql stable security definer set search_path = '' as $$
  select md5(coalesce(string_agg(x.k || extract(epoch from x.at)::text, ',' order by x.k), '')) from private.xfer_rows(org, pid, d) x
$$;

create or replace function private.xfer_status(t private.prop_transfers) returns text
language sql stable set search_path = '' as $$
  select case when t.status = 'open' and t.expires_at <= now() then 'expired' else t.status end
$$;

-- آخر رمز للعقار عند المسلِّمة
create or replace function public.transfer_status(p_org uuid, p_prop text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare t private.prop_transfers;
begin
  if not private.xfer_allowed(p_org) then raise exception 'not allowed' using errcode = '42501'; end if;
  select * into t from private.prop_transfers x where x.from_org = p_org and x.prop_id = p_prop order by x.created_at desc limit 1;
  if t.id is null then return null; end if;
  return jsonb_build_object('status', private.xfer_status(t), 'expires', t.expires_at, 'at', coalesce(t.done_at, t.created_at),
    'code', case when private.xfer_status(t) = 'open' then t.code end,
    'stale', t.status = 'open' and t.sig is distinct from private.xfer_sig(p_org, p_prop, (select r.data->'moved'->>'date' from public.records r where r.org_id = p_org and r.col = 'props' and r.id = p_prop)));
end $$;

-- p_seen: آخر تعديل وصل لجهاز المستخدم. إن وُجد أحدث منه فأرصدته قديمة ويُطلب التحديث أولاً
create or replace function public.transfer_create(p_org uuid, p_prop text, p_bal jsonb, p_seen timestamptz) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare p jsonb; d text; c text := ''; b bytea; i int; abc constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
begin
  if not private.xfer_allowed(p_org) then raise exception 'not allowed' using errcode = '42501'; end if;
  -- قفل سجل العقار: لا يُنشأ رمزان معاً، ولا يُتراجع عن التسليم أثناء الإنشاء
  select r.data into p from public.records r where r.org_id = p_org and r.col = 'props' and r.id = p_prop for update;
  d := p->'moved'->>'date';
  if d is null then raise exception 'xfer: not moved'; end if;
  if p->'moved' ? 'acc' then raise exception 'xfer: already accepted'; end if;
  if exists (select 1 from private.xfer_rows(p_org, p_prop, d) x where x.at > p_seen)
     or exists (select 1 from private.xfer_leases(p_org, p_prop, d) l where jsonb_typeof(p_bal->l.id) is distinct from 'number') then
    raise exception 'xfer: stale'; end if;
  update private.prop_transfers set status = 'canceled', done_at = now(), done_by = auth.uid() where from_org = p_org and prop_id = p_prop and status = 'open';
  -- 12 حرفاً من 32 = 60 بت عشوائية، فلا يُخمَّن
  b := extensions.gen_random_bytes(12);
  for i in 0..11 loop c := c || substr(abc, 1 + (get_byte(b, i) & 31), 1); end loop;
  insert into private.prop_transfers (code, from_org, prop_id, bal, sig, created_by)
  values (c, p_org, p_prop, p_bal, private.xfer_sig(p_org, p_prop, d), auth.uid());
  insert into public.audit_log (org_id, user_id, action, table_name, row_key) values (p_org, auth.uid(), 'transfer_code', 'records.props', p_prop);
  return public.transfer_status(p_org, p_prop);
end $$;

create or replace function public.transfer_cancel(p_org uuid, p_prop text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.xfer_allowed(p_org) then raise exception 'not allowed' using errcode = '42501'; end if;
  update private.prop_transfers set status = 'canceled', done_at = now(), done_by = auth.uid() where from_org = p_org and prop_id = p_prop and status = 'open';
  if found then insert into public.audit_log (org_id, user_id, action, table_name, row_key) values (p_org, auth.uid(), 'transfer_cancel', 'records.props', p_prop); end if;
end $$;

-- الرمز كما يكتبه المستخدم (بشرطات أو مسافات أو حروف صغيرة)، مع قفل صفّه. يرمي سبباً واضحاً إن لم يعد صالحاً
create or replace function private.xfer_open(p_org uuid, p_code text) returns private.prop_transfers
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; s text; p jsonb;
begin
  if not private.xfer_allowed(p_org) then raise exception 'not allowed' using errcode = '42501'; end if;
  if not private.org_writable(p_org) then raise exception 'xfer: org read only'; end if;
  select * into t from private.prop_transfers x where x.code = regexp_replace(upper(coalesce(p_code, '')), '[^A-Z0-9]', '', 'g') for update;
  if t.id is null then raise exception 'xfer: not found'; end if;
  s := private.xfer_status(t);
  if s <> 'open' then raise exception 'xfer: %', s; end if;
  if t.from_org = p_org then raise exception 'xfer: same org'; end if;
  select r.data into p from public.records r where r.org_id = t.from_org and r.col = 'props' and r.id = t.prop_id for update;
  if p->'moved'->>'date' is null or coalesce(p->'void', 'null'::jsonb) <> 'null'::jsonb
     or t.sig is distinct from private.xfer_sig(t.from_org, t.prop_id, p->'moved'->>'date') then raise exception 'xfer: changed'; end if;
  return t;
end $$;

create or replace function private.xfer_civil(d jsonb) returns text
language sql immutable set search_path = '' as $$
  select nullif(regexp_replace(translate(coalesce(d->>'civil', ''), '٠١٢٣٤٥٦٧٨٩', '0123456789'), '[^0-9]', '', 'g'), '')
$$;

-- نسخ العقود الموقّعة السارية: آخر نسخة معتمدة لكل عقد
create or replace function private.xfer_docs(org uuid, pid text, d text) returns setof public.records
language sql stable security definer set search_path = '' as $$
  select distinct on (r.data->>'ref') r.* from public.records r
  where r.org_id = org and r.col = 'docs' and r.data->>'src' = 'l'
    and r.data->>'ref' in (select l.id from private.xfer_leases(org, pid, d) l)
    and coalesce(r.data->'signed', 'null'::jsonb) <> 'null'::jsonb
    and coalesce(r.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(r.data->'arch', 'null'::jsonb) = 'null'::jsonb
  order by r.data->>'ref', private.xfer_num(r.data->>'ver') desc
$$;

create or replace function public.transfer_preview(p_org uuid, p_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; d text; o jsonb;
begin
  t := private.xfer_open(p_org, p_code);
  select r.data into p from public.records r where r.org_id = t.from_org and r.col = 'props' and r.id = t.prop_id;
  d := p->'moved'->>'date';
  select jsonb_build_object(
      'leases', count(*) filter (where not l.data ? 'bk'), 'bks', count(*) filter (where l.data ? 'bk'),
      'due', case when p->'moved'->>'arr' = 'new' then coalesce(sum(greatest((t.bal->>l.id)::numeric, 0)), 0) else 0 end,
      'pre', coalesce(sum(greatest(-(t.bal->>l.id)::numeric, 0)), 0),
      'dep', case when p->'moved'->>'dep' = 'new' then coalesce(sum(private.xfer_num(l.data->>'deposit')) filter (where coalesce(l.data->>'depAt', 'us') = 'us'), 0) else 0 end)
    into o from private.xfer_leases(t.from_org, t.prop_id, d) l;
  return o || jsonb_build_object('name', p->>'name', 'owner', p->>'owner', 'area', p->>'area', 'date', d, 'expires', t.expires_at,
    'from', (select g.name from public.organizations g where g.id = t.from_org),
    'units', (select count(*) from public.records r where r.org_id = t.from_org and r.col = 'units' and r.data->>'propId' = t.prop_id
        and coalesce(r.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(r.data->>'retired', '') in ('', 'false', '0')),
    'maint', (select count(*) from public.records r where r.org_id = t.from_org and r.col = 'maint' and r.data->>'propId' = t.prop_id
        and coalesce(r.data->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(r.data->>'status', '') <> 'done'),
    'docs', (select count(*) from private.xfer_docs(t.from_org, t.prop_id, d)),
    'linked', (select count(*) from public.records a where a.org_id = t.from_org and a.col = 'tenants'
        and a.id in (select l.data->>'tenantId' from private.xfer_leases(t.from_org, t.prop_id, d) l)
        and private.xfer_civil(a.data) in (select private.xfer_civil(b.data) from public.records b where b.org_id = p_org and b.col = 'tenants'
            and coalesce(b.data->'void', 'null'::jsonb) = 'null'::jsonb)));
end $$;

create or replace function public.transfer_reject(p_org uuid, p_code text) returns void
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers;
begin
  t := private.xfer_open(p_org, p_code);
  update private.prop_transfers set status = 'rejected', to_org = p_org, done_at = now(), done_by = auth.uid() where id = t.id;
  insert into public.audit_log (org_id, user_id, action, table_name, row_key)
  values (p_org, auth.uid(), 'transfer_reject', 'records.props', null), (t.from_org, null, 'transfer_reject', 'records.props', t.prop_id);
end $$;

create or replace function public.transfer_accept(p_org uuid, p_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; p jsonb; m jsonb; d text; np text := gen_random_uuid()::text; nm text := btrim(coalesce(p_name, ''));
  fo text; tn text; who text; at text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  um jsonb := '{}'; tm jsonb := '{}'; lm jsonb := '{}'; r public.records; x jsonb; nid text; tid text; v numeric; n int; yr text; fs jsonb; f jsonb; nf int := 0; pt text;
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
    if jsonb_typeof(r.data->'bk') = 'object' then x := x || jsonb_build_object('bk', private.xfer_pick(r.data->'bk', array['per','inT','outT'])); end if;
    if r.data->>'no' ~ '^ح [0-9]+/[0-9]{4}$' then
      yr := right(r.data->>'no', 4);
      perform pg_advisory_xact_lock(hashtextextended(p_org::text || '/bk/' || yr, 0));
      select coalesce(max(substring(b.data->>'no' from '^ح ([0-9]{1,8})/')::int), 0) + 1 into n from public.records b
        where b.org_id = p_org and b.col = 'leases' and b.data->>'no' ~ ('^ح [0-9]{1,8}/' || yr || '$');
      x := x || jsonb_build_object('no', 'ح ' || n || '/' || yr);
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
    nid := 'l-' || (lm->>(r.data->>'ref')); fs := '[]';
    for f in select e from jsonb_array_elements(coalesce(r.data->'files', '[]')) e where coalesce(e->'off', 'null'::jsonb) in ('null'::jsonb, 'false'::jsonb) loop
      if f->>'path' is not null then
        -- لا يُنسخ إلا ملف داخل مجلد المسلِّمة نفسها
        if f->>'path' not like t.from_org::text || '/%' then continue; end if;
        pt := p_org::text || '/' || np || '/' || nid || '/' || gen_random_uuid()::text || coalesce(substring(f->>'path' from '\.[A-Za-z0-9]{1,5}$'), '');
        insert into private.transfer_files (org_id, prop_id, path_from, path_to) values (p_org, np, f->>'path', pt);
        f := f || jsonb_build_object('path', pt); nf := nf + 1;
      end if;
      fs := fs || jsonb_build_array(private.xfer_pick(f, array['id','name','type','size','path','data','by','at']));
    end loop;
    select l.data into x from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = lm->>(r.data->>'ref');
    insert into public.records (org_id, col, id, prop_id, data) values (p_org, 'docs', nid, np,
      private.xfer_pick(r.data, array['src','type','code','title','signed','printed','demo']) || jsonb_build_object('id', nid, 'ver', 1, 'ref', x->>'id', 'files', fs,
        'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId', 'created', jsonb_build_object('by', who, 'at', at),
        'snap', coalesce(r.data->'snap', '{}'::jsonb) || jsonb_build_object('no', coalesce(x->>'no', ''), 'propId', np, 'unitId', x->>'unitId', 'tenantId', x->>'tenantId'),
        'log', jsonb_build_array(jsonb_build_object('t', 'انتقل مع العقار', 'n', 'من ' || fo, 'by', who, 'at', at))));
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

-- بعد القبول لا يتغير تسليم العقار عند المسلِّمة، ولو من جهاز لم يصله الخبر بعد
create or replace function private.xfer_lock() returns trigger
language plpgsql set search_path = '' as $$
begin
  if (new.data->'moved') is distinct from (old.data->'moved') then
    raise exception 'transferred property is locked' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists xfer_lock on public.records;
create trigger xfer_lock before update on public.records
  for each row when (old.col = 'props' and (old.data->'moved') ? 'acc') execute function private.xfer_lock();

-- الملفات التي تنتظر النسخ، وتأكيد ما نُسخ
create or replace function public.transfer_files(p_org uuid, p_prop text) returns table (path_from text, path_to text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.xfer_allowed(p_org) then raise exception 'not allowed' using errcode = '42501'; end if;
  return query select f.path_from, f.path_to from private.transfer_files f where f.org_id = p_org and f.prop_id = p_prop and f.done_at is null;
end $$;

create or replace function public.transfer_files_done(p_org uuid, p_prop text, p_paths text[]) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if not private.xfer_allowed(p_org) then raise exception 'not allowed' using errcode = '42501'; end if;
  update private.transfer_files f set done_at = now() where f.org_id = p_org and f.prop_id = p_prop and f.path_to = any(p_paths) and f.done_at is null;
  select count(*) into n from private.transfer_files f where f.org_id = p_org and f.prop_id = p_prop and f.done_at is null;
  update public.records r set data = case when n = 0 then r.data #- '{got,files}' else jsonb_set(r.data, '{got,files}', to_jsonb(n)) end
    where r.org_id = p_org and r.col = 'props' and r.id = p_prop and r.data ? 'got';
  return n;
end $$;

create or replace function private.xfer_file_read(p text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.transfer_files f where f.path_from = p and f.done_at is null and private.xfer_allowed(f.org_id))
$$;

do $$ declare f text; begin
  foreach f in array array['transfer_status(uuid,text)','transfer_create(uuid,text,jsonb,timestamptz)','transfer_cancel(uuid,text)','transfer_preview(uuid,text)',
    'transfer_reject(uuid,text)','transfer_accept(uuid,text,text)','transfer_files(uuid,text)','transfer_files_done(uuid,text,text[])'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  -- الدوال الداخلية تتجاوز الصلاحيات، فلا يستدعيها المستخدم مباشرة
  foreach f in array array['xfer_leases(uuid,text,text)','xfer_rows(uuid,text,text)','xfer_sig(uuid,text,text)','xfer_open(uuid,text)','xfer_docs(uuid,text,text)','xfer_allowed(uuid)'] loop
    execute format('revoke execute on function private.%s from public, anon, authenticated', f);
  end loop;
  grant execute on function private.xfer_file_read(text) to authenticated;
  if to_regclass('storage.objects') is null then return; end if;
  execute 'drop policy if exists docs_read_transfer on storage.objects';
  execute $p$create policy docs_read_transfer on storage.objects for select to authenticated using (bucket_id = 'docs' and private.xfer_file_read(name))$p$;
end $$;
notify pgrst, 'reload schema';
