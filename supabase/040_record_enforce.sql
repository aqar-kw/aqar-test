-- 0.61.0 (27-12-2026): فرض مخطط السجلات نوعاً بنوع. بعد 039، ويمكن تشغيله أكثر من مرة.
-- ما يفعله من لحظة تشغيله:
--   1) المنشئ ووقته يُختمان من جلسة المستخدم ووقت الخادم، وما يرسله المتصفح لهما يُتجاهل بصمت.
--   2) مفتاح لكل نوع سجل: log «تسجيل فقط» أو reject «رفض». على قاعدة فيها بيانات تبدأ كل الأنواع log، فلا يُرفض أي حفظ حتى يُفعَّل النوع.
-- وحين يُفعَّل نوع: يُرفض ما يخالف مخططه أو قواعد حالته برسالة عربية. المخالفة القديمة الباقية كما هي في السجل لا توقف حفظه.
-- ما لا يفعله: لا يعدّل أي سجل موجود ولا يحذفه، ولا يمسّ استلام العقار بالرمز ولا محرر SQL.
-- التفعيل والإيقاف (أو من لوحة صاحب النظام): select public.set_rec_mode('tenants','reject');   select public.set_rec_mode('tenants','log');
-- إيقاف كل الأنواع فوراً:                     update private.rec_modes set mode = 'log' where true;

-- ===== 1) مفتاح كل نوع =====
create table if not exists private.rec_modes (
  col   text primary key references private.rec_sizes(col),
  ord   int not null,                    -- ترتيب التفعيل المقترح
  mode  text not null default 'log' check (mode in ('log','reject')),
  at    timestamptz not null default now(),
  by_id uuid
);
alter table private.rec_modes enable row level security;
revoke all on private.rec_modes from public, anon, authenticated;
-- موقع جديد بلا بيانات يبدأ بالرفض، والقائم يبدأ بالتسجيل فقط
insert into private.rec_modes(col, ord, mode)
  select v.c, v.o, case when exists (select 1 from public.records) then 'log' else 'reject' end
  from (values ('tenants',1),('props',2),('maint',3),('txns',4),('docs',5),('leases',6),('units',7)) v(c, o)
on conflict (col) do nothing;

create or replace function private.rec_rejects(c text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.rec_modes m where m.col = c and m.mode = 'reject')
$$;
revoke execute on function private.rec_rejects(text) from public, anon, authenticated;

-- حالة الأنواع: الوضع لكل من دخل حسابه، وعدد المخالفات القائمة في كل المنشآت لصاحب النظام فقط (رقم بلا تفاصيل)
create or replace function public.rec_modes() returns table(col text, title text, ord int, mode text, at timestamptz, open int)
language sql stable security definer set search_path = '' as $$
  select m.col, z.title, m.ord, m.mode, m.at,
    case when private.is_super_admin() then (select count(*)::int from public.record_issues i where i.col = m.col and i.fixed_at is null) end
  from private.rec_modes m join private.rec_sizes z on z.col = m.col order by m.ord
$$;
revoke execute on function public.rec_modes() from public, anon;
grant execute on function public.rec_modes() to authenticated;

-- التبديل لصاحب النظام فقط (أو من محرر SQL حيث لا جلسة مستخدم)
create or replace function public.set_rec_mode(p_col text, p_mode text) returns text
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and private.is_super_admin() is not true then raise exception 'not allowed' using errcode = '42501'; end if;
  update private.rec_modes set mode = p_mode, at = now(), by_id = auth.uid() where col = p_col;
  if not found then raise exception 'نوع سجل غير معروف: %', p_col using errcode = '22023'; end if;
  return p_mode;
end $$;
revoke execute on function public.set_rec_mode(text, text) from public, anon;
grant execute on function public.set_rec_mode(text, text) to authenticated;

-- ===== 2) إضافات المخطط: خانة «معرّف من اعتمده» وقاعدتا «الخصم» و«الحالة» =====
insert into private.rec_fields(col, path, title, kind, len) values ('docs','signed.byId','معرّف من اعتمده','id',64)
on conflict (col, path) do nothing;
alter table public.record_issues drop constraint if exists record_issues_rule_check;
alter table public.record_issues add constraint record_issues_rule_check
  check (rule in ('unknown','type','empty','value','range','date','order','missing','link','match','len','size','disc','state'));

-- مخالفات 039 ومعها: مجموع خصم العقد أكبر من إيجاره في أي تاريخ (كما يفحصها التطبيق)
create or replace function private.rec_all(p_rows public.records[])
returns table(org_id uuid, col text, rec_id text, field text, rule text, title text, detail text, link_to text, demo boolean, by_id uuid)
language sql stable set search_path = '' as $$
  select * from private.rec_find(p_rows)
  union all
  select r.org_id, r.col, r.id, 'adj', 'disc', 'الخصم والمبلغ الإضافي', 'مجموع الخصم ' || max(x.s) || ' أكبر من إيجار العقد ' || (r.data ->> 'rent'), null, r.data ? 'demo', r.updated_by
  from unnest(p_rows) r
  cross join lateral (
    with a as (select (e ->> 'a')::numeric as a, coalesce(e ->> 'from', '') as f, nullif(e ->> 'to', '') as t
      from jsonb_array_elements(case when jsonb_typeof(r.data -> 'adj') = 'array' then r.data -> 'adj' else '[]' end) e
      where jsonb_typeof(e -> 'a') = 'number' and e -> 'sign' = '-1' and coalesce(e -> 'void', 'null') = 'null')
    select sum(a.a) as s from (select distinct f as d from a) q join a on a.f <= q.d and (a.t is null or q.d < a.t) group by q.d
  ) x
  where r.col = 'leases' and jsonb_typeof(r.data -> 'rent') = 'number' and x.s > (r.data ->> 'rent')::numeric + 0.0005
  group by r.org_id, r.col, r.id, r.data, r.updated_by
$$;
revoke execute on function private.rec_all(public.records[]) from public, anon, authenticated;

-- ===== 3) ختم المنشئ والوقت من الخادم =====
-- كائن فيه by/byId/at: إن كان هو نفسه المحفوظ يبقى ختمه الأول، والجديد أو المتغير يُختم الآن
create or replace function private.seal_obj(n jsonb, o jsonb, st jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(n) is distinct from 'object' then n
    when jsonb_typeof(o) = 'object' and (n -> 'at' = o -> 'at' or n - '{by,byId,at}'::text[] = o - '{by,byId,at}'::text[])
      then (n - '{by,byId,at}'::text[]) || private.xfer_pick(o, '{by,byId,at}')
    else n || st end
$$;

-- قائمة عناصرها لها id (المستحقات، أسطر الخصم، الملفات): العنصر المحفوظ يبقى ختمه، والجديد يُختم
create or replace function private.seal_list(n jsonb, o jsonb, st jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_agg(case when jsonb_typeof(e.v) <> 'object' then e.v else
      (case when p.v is null then e.v || st else (e.v - '{by,byId,at}'::text[]) || private.xfer_pick(p.v, '{by,byId,at}') end)
      || case when jsonb_typeof(e.v -> 'void') = 'object' then jsonb_build_object('void', private.seal_obj(e.v -> 'void', p.v -> 'void', st)) else '{}' end
      || case when jsonb_typeof(e.v -> 'end') = 'object' then jsonb_build_object('end', private.seal_obj(e.v -> 'end', p.v -> 'end', st)) else '{}' end
    end order by e.i), '[]')
  from jsonb_array_elements(n) with ordinality e(v, i)
  left join lateral (select x.v from jsonb_array_elements(case when jsonb_typeof(o) = 'array' then o else '[]' end) x(v)
    where jsonb_typeof(x.v) = 'object' and x.v ->> 'id' = e.v ->> 'id' limit 1) p on true
$$;

-- سجل حركات المستند: السطر المحفوظ في موضعه يبقى كما هو، والمضاف يُختم. وما نقص أو تغيّر يرفضه 012 كما كان
create or replace function private.seal_log(n jsonb, o jsonb, st jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_agg(case when jsonb_typeof(e.v) <> 'object' then e.v
      when jsonb_typeof(o -> (e.i::int - 1)) = 'object' then case when e.v - '{by,at}'::text[] = (o -> (e.i::int - 1)) - '{by,at}'::text[] then o -> (e.i::int - 1) else e.v end
      else e.v || (st - 'byId') end order by e.i), '[]')
  from jsonb_array_elements(n) with ordinality e(v, i)
$$;

-- بيانات زر «البيانات التجريبية» في منشأة تجريبية: تُحمَّل بتواريخها القديمة كما هي. وما يسجّله مستخدم بنفسه يحمل byId فلا يُستثنى
create or replace function private.demo_new(p_org uuid, d jsonb) returns boolean
language sql stable security definer set search_path = '' as $$
  select d ? 'demo' and not d ? 'byId' and not coalesce(d -> 'created' ? 'byId', false) and not coalesce(d -> 'signed' ? 'byId', false)
    and exists (select 1 from public.organizations o where o.id = p_org and o.demo)
$$;

create or replace function private.rec_seal() returns trigger
language plpgsql security definer set search_path = '' as $$
declare d jsonb := new.data; o jsonb; st jsonb; k text; z private.rec_sizes; n int;
begin
  if jsonb_typeof(d) is distinct from 'object' then return new; end if;
  -- السجل الضخم يُرفض قبل أي عمل آخر
  if private.rec_rejects(new.col) then
    n := octet_length(d::text); select * into z from private.rec_sizes s where s.col = new.col;
    if n > z.max_bytes and (tg_op = 'INSERT' or n > octet_length(old.data::text)) then
      raise exception 'حجم السجل كبير: % كيلوبايت، والمسموح %', ceil(n / 1024.0), z.max_bytes / 1024 using errcode = '23514', detail = 'size';
    end if;
  end if;
  if tg_op = 'UPDATE' then
    o := old.data;
    if d = o then return new; end if;
  elsif private.demo_new(new.org_id, d)
    -- الحفظ فوق سجل موجود (upsert) يُختم في UPDATE بالمقارنة مع المحفوظ
    or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  st := jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''),
    'byId', coalesce(auth.uid()::text, ''), 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  -- المنشئ: مرة واحدة عند الإضافة، ولا يتغير بعدها
  if o is null then
    d := d || jsonb_build_object('created', st);
    if new.col = 'txns' then d := d || st; end if;
  else
    d := (d - 'created') || private.xfer_pick(o, '{created}');
    if new.col = 'txns' then d := (d - '{by,byId,at}'::text[]) || private.xfer_pick(o, '{by,byId,at}'); end if;
  end if;
  foreach k in array case new.col when 'props' then '{void,moved}' when 'leases' then '{void,evicted,moved}' when 'txns' then '{void,printed,photoAt}'
      when 'maint' then '{void,charge}' when 'docs' then '{void,arch,signed}' else '{void}' end::text[] loop
    if jsonb_typeof(d -> k) = 'object' then d := d || jsonb_build_object(k, private.seal_obj(d -> k, o -> k, st)); end if;
  end loop;
  if new.col = 'leases' and jsonb_typeof(d -> 'bk' -> 'cancel') = 'object' then
    d := jsonb_set(d, '{bk,cancel}', private.seal_obj(d -> 'bk' -> 'cancel', o -> 'bk' -> 'cancel', st));
  end if;
  foreach k in array case new.col when 'leases' then '{extras,adj}' when 'docs' then '{files}' else '{}' end::text[] loop
    if jsonb_typeof(d -> k) = 'array' then d := d || jsonb_build_object(k, private.seal_list(d -> k, o -> k, st)); end if;
  end loop;
  if new.col = 'docs' and jsonb_typeof(d -> 'log') = 'array' then d := d || jsonb_build_object('log', private.seal_log(d -> 'log', o -> 'log', st)); end if;
  new.data := d;
  return new;
end $$;

-- ===== 4) قواعد الحالات: التوقيع، والعقد الموقّع، والسند بعد يومه =====
-- التعديلات التي طُبّقت على عقد موقّع: كل ملحق يُجيز تعديلاً واحداً
create table if not exists private.lease_amends (
  org_id   uuid not null references public.organizations(id) on delete cascade,
  doc_id   text not null,                -- الملحق
  lease_id text not null,
  keys     text[] not null,              -- الخانات التي تغيّرت
  by_id    uuid,
  at       timestamptz not null default now(),
  primary key (org_id, doc_id)
);
alter table private.lease_amends enable row level security;
revoke all on private.lease_amends from public, anon, authenticated;
create index if not exists records_doc_ref on public.records (org_id, (data->>'ref')) where col = 'docs';

-- هل في المستند نسخة موقّعة مرفوعة فعلاً؟ ملف غير مستبعد موجود في مخزن المنشأة، أو صورة الإيصال على السند
create or replace function private.doc_has_file(p_org uuid, d jsonb) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare ps text[]; ok boolean;
begin
  select array_agg(f ->> 'path') into ps from jsonb_array_elements(case when jsonb_typeof(d -> 'files') = 'array' then d -> 'files' else '[]' end) f
    where coalesce(f -> 'off', 'null') in ('null', 'false', '0') and f ->> 'path' like p_org::text || '/%';
  if d ->> 'src' = 't' then
    if exists (select 1 from public.records t where t.org_id = p_org and t.col = 'txns' and t.id = d ->> 'ref' and coalesce(t.data ->> 'photo', '') <> '') then return true; end if;
    select ps || array_agg(t.data ->> 'photoPath') into ps from public.records t where t.org_id = p_org and t.col = 'txns' and t.id = d ->> 'ref' and t.data ->> 'photoPath' like p_org::text || '/%';
  end if;
  if ps is null then return false; end if;
  if to_regclass('storage.objects') is null then return true; end if;
  execute 'select exists (select 1 from storage.objects where bucket_id = ''docs'' and name = any($1))' into ok using ps;
  return ok;
end $$;

-- يرجع سبب الرفض بالعربية، أو فارغاً
create or replace function private.rec_state(p_op text, n public.records, od jsonb) returns text
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_variable
declare d jsonb := n.data; mgr boolean; rl text; ks text[]; ad text; nil constant jsonb := 'null';
begin
  if jsonb_typeof(d) is distinct from 'object' then return null; end if;
  rl := coalesce(private.my_role(n.org_id), '');
  mgr := rl = 'manager' or coalesce(private.support_level(n.org_id) in ('edit','full'), false);
  if od is not null then
    select coalesce(array_agg(k order by k), '{}') into ks from (select jsonb_object_keys(d) union select jsonb_object_keys(od)) x(k)
      where coalesce(nullif(d -> k, '""'), nil) is distinct from coalesce(nullif(od -> k, '""'), nil);  -- الخانة الفارغة كأنها غير موجودة
  end if;

  if n.col = 'docs' then
    if p_op = 'INSERT' then
      if coalesce(d -> 'signed', nil) <> nil then return 'لا يُسجَّل مستند «موقّع» من البداية: ارفع النسخة الموقّعة ثم اعتمدها'; end if;
      if not mgr and (coalesce(d -> 'void', nil) <> nil or coalesce(d -> 'arch', nil) <> nil or coalesce(d -> 'next', nil) <> nil or coalesce(d ->> 'prev', '') <> '') then
        return 'إلغاء المستند وأرشفته واستبداله للمدير فقط'; end if;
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

  if od is null then return null; end if;

  if n.col = 'leases' then
    if 'void' = any(ks) and not mgr then return 'إلغاء العقد للمدير فقط'; end if;
    if 'adj' = any(ks) and not mgr then return 'الخصم والمبلغ الإضافي للمدير فقط'; end if;
    -- بنود العقد: كل خانة إلا ما يُسجَّل عليه أثناء سريانه (المستحقات والإخلاء والنقل والإلغاء)
    ks := array(select k from unnest(ks) k where k <> all ('{extras,evicted,moved,void,created,demo,bk,end}')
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
end $$;
revoke execute on function private.rec_state(text, public.records, jsonb), private.doc_has_file(uuid, jsonb), private.demo_new(uuid, jsonb) from public, anon, authenticated;

create or replace function private.rec_state_check() returns trigger
language plpgsql security definer set search_path = '' as $$
declare m text; od jsonb;
begin
  if tg_op = 'UPDATE' then od := old.data; if new.data = od then return new; end if;
  elsif private.demo_new(new.org_id, new.data)
    or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  m := private.rec_state(tg_op, new, od);
  if m is null then return new; end if;
  if private.rec_rejects(new.col) then raise exception '%', m using errcode = '23514', detail = 'state'; end if;
  insert into public.record_issues as i (org_id, col, rec_id, field, rule, title, detail, demo, by_id)
    values (new.org_id, new.col, new.id, '-', 'state', 'حالة السجل', m, new.data ? 'demo', auth.uid())
  on conflict (org_id, col, rec_id, field, rule) do update set detail = excluded.detail, by_id = excluded.by_id, at = now(), fixed_at = null;
  return new;
end $$;
revoke execute on function private.rec_seal(), private.rec_state_check() from public, anon, authenticated;

-- الأسماء تحدد الترتيب: الختم أولاً (قبل قفل السند والمستند من 012 و015)، ثم قواعد الحالة
-- authenticated فقط: كل حفظ يأتي من المتصفح أو API. أما دوال الخادم (استلام العقار بالرمز) فتعمل بصلاحية صاحبها
drop trigger if exists a1_rec_seal on public.records;
create trigger a1_rec_seal before insert or update on public.records for each row when (current_user = 'authenticated') execute function private.rec_seal();
drop trigger if exists a2_rec_state on public.records;
create trigger a2_rec_state before insert or update on public.records for each row when (current_user = 'authenticated') execute function private.rec_state_check();

-- ===== 5) الفحص بعد الحفظ: يرفض النوع المفعَّل، ويسجّل كما كان =====
drop function if exists private.rec_log(public.records[]);
create or replace function private.rec_log(p_rows public.records[], p_found jsonb default null) returns int
language plpgsql set search_path = '' as $$
declare f jsonb := p_found; k int := 0;
begin
  if f is null then select coalesce(jsonb_agg(to_jsonb(x)), '[]') into f from private.rec_all(p_rows) x; end if;
  if f <> '[]' then
    insert into public.record_issues as i (org_id, col, rec_id, field, rule, title, detail, link_to, demo, by_id)
      select x.org_id, x.col, x.rec_id, x.field, x.rule, x.title, x.detail, x.link_to, x.demo, x.by_id
      from jsonb_to_recordset(f) x(org_id uuid, col text, rec_id text, field text, rule text, title text, detail text, link_to text, demo boolean, by_id uuid)
      order by 1, 2, 3, 4, 5
    on conflict (org_id, col, rec_id, field, rule) do update
      set title = excluded.title, detail = excluded.detail, link_to = excluded.link_to, demo = excluded.demo, by_id = excluded.by_id,
          at = case when i.fixed_at is null then i.at else now() end, fixed_at = null
      where i.fixed_at is not null or i.detail <> excluded.detail or i.link_to is distinct from excluded.link_to or i.demo <> excluded.demo;
    k := jsonb_array_length(f);
  end if;
  -- مخالفة قديمة لم تعد موجودة في السجل = صُحّحت. ومخالفة الحالة تُغلق مع أول حفظ سليم بعدها، لا في الحفظ نفسه
  update public.record_issues i set fixed_at = now()
    from unnest(p_rows) r
    where i.org_id = r.org_id and i.col = r.col and i.rec_id = r.id and i.fixed_at is null and not (i.rule = 'state' and i.at = now())
      and (i.org_id, i.col, i.rec_id, i.field, i.rule) not in (
        select x.org_id, x.col, x.rec_id, x.field, x.rule from jsonb_to_recordset(f) x(org_id uuid, col text, rec_id text, field text, rule text));
  return k;
end $$;
revoke execute on function private.rec_log(public.records[], jsonb) from public, anon, authenticated;

create or replace function private.rec_check() returns trigger
language plpgsql security definer set search_path = '' set lock_timeout = '500ms' as $$
declare a public.records[]; b public.records[]; f jsonb; x record;
begin
  if tg_op = 'DELETE' then
    begin
      delete from public.record_issues i using o where i.org_id = o.org_id and i.col = o.col and i.rec_id = o.id;
    exception when query_canceled or others then raise log 'rec_check: % %', sqlstate, sqlerrm;
    end;
    return null;
  end if;
  select array_agg(row(n.*)::public.records) into a from n;
  if a is null then return null; end if;

  -- الرفض: ما وصل من المتصفح أو API لنوع مفعَّل. المخالفة التي كانت في السجل نفسه قبل التعديل لا توقفه
  if tg_argv[0] = 'api' and exists (select 1 from private.rec_modes m where m.mode = 'reject' and m.col in (select r.col from unnest(a) r)) then
    select coalesce(jsonb_agg(to_jsonb(q)), '[]') into f from private.rec_all(a) q;
    if f <> '[]' then
      if tg_op = 'UPDATE' then
        select array_agg(row(o.*)::public.records) into b from o where (o.org_id, o.col, o.id) in (select (e ->> 'org_id')::uuid, e ->> 'col', e ->> 'rec_id' from jsonb_array_elements(f) e);
      end if;
      select e ->> 'rule' as rule, e ->> 'field' as field, e ->> 'detail' as detail, coalesce(nullif(e ->> 'title', ''), e ->> 'field') as title into x
        from jsonb_array_elements(f) e join private.rec_modes m on m.col = e ->> 'col' and m.mode = 'reject'
        where not exists (select 1 from private.rec_all(b) w where w.org_id::text = e ->> 'org_id' and w.col = e ->> 'col' and w.rec_id = e ->> 'rec_id'
          and w.field = e ->> 'field' and w.rule = e ->> 'rule' and w.detail = e ->> 'detail')
        order by (e ->> 'rule' = 'link'), e ->> 'field' limit 1;
      -- الرابط الناقص رمزه 23503: التطبيق يعيد إرساله بعد أن يصل السجل المرتبط
      if x.rule is not null then
        raise exception '%: %', x.title, x.detail using errcode = case x.rule when 'link' then '23503' else '23514' end, detail = x.rule || ':' || x.field;
      end if;
    end if;
  end if;

  begin
    perform private.rec_log(a, f);
    -- التطبيق يرسل السجلات على دفعات، فقد يصل العقد قبل وحدته: تزول المخالفة حين يصل السجل الناقص
    if tg_op = 'INSERT' then
      delete from public.record_issues i using n
        where i.org_id = n.org_id and i.link_to = n.col || ':' || n.id and i.fixed_at is null and i.rule = 'link';
    end if;
  exception when query_canceled or others then
    -- التسجيل لا يوقف الحفظ أبداً: أي خطأ هنا (حتى انتهاء المهلة) يُكتب في سجل الخادم فقط
    raise log 'rec_check: % %', sqlstate, sqlerrm;
  end;
  return null;
end $$;
revoke execute on function private.rec_check() from public, anon, authenticated;

drop trigger if exists rec_check_ins on public.records;
create trigger rec_check_ins after insert on public.records referencing new table as n for each statement when (current_user <> 'authenticated') execute function private.rec_check();
drop trigger if exists rec_check_upd on public.records;
create trigger rec_check_upd after update on public.records referencing old table as o new table as n for each statement when (current_user <> 'authenticated') execute function private.rec_check();
drop trigger if exists rec_check_ins_api on public.records;
create trigger rec_check_ins_api after insert on public.records referencing new table as n for each statement when (current_user = 'authenticated') execute function private.rec_check('api');
drop trigger if exists rec_check_upd_api on public.records;
create trigger rec_check_upd_api after update on public.records referencing old table as o new table as n for each statement when (current_user = 'authenticated') execute function private.rec_check('api');
