-- 066 (0.112.0، 1-1-2027): البيانات الناقصة (النقطة 29، الأمر الأول).
-- 1) نوعان جديدان: owners (ملف المالك: فرد/شركة/ورثة/وكيل) وgrnt (ضامن العقد).
-- 2) خانات أوراق المستأجر على المستند (paper وrv)، وخانتا التجاوز والاستيراد على العقد (ovr وimp). كلها اختيارية.
-- 3) عقد جديد وأوراق المستأجر ناقصة: يُسجَّل في سجل المخالفات، وبعد التفعيل يُرفض إلا بتجاوز المدير بسبب مكتوب.
--    يبدأ «تسجيل فقط». للتفعيل: select public.set_rec_mode('gate','reject');  وللإيقاف: select public.set_rec_mode('gate','log');
-- التجاوز للمدير وحده ويُكتب في سجل التدقيق ولا يتغير بعد ذلك، أياً كان المفتاح.
-- شغّله بعد 065 وقبل رفع الموقع 0.112.0. لا يعدّل أي سجل موجود ولا أي مبلغ، وإعادة تشغيله لا تضر.

-- ===== 1) الأنواع وخاناتها =====
alter table public.records drop constraint if exists records_col_check;
alter table public.records add constraint records_col_check check (col in ('props','units','tenants','leases','txns','maint','docs','vendors','apr','assets','mctr','mtypes','owners','grnt'));
insert into private.rec_sizes values ('owners','ملف مالك',10240), ('grnt','ضامن',10240), ('gate','أوراق المستأجر قبل العقد',1)
  on conflict (col) do update set title = excluded.title, max_bytes = excluded.max_bytes;
insert into private.rec_modes(col, ord, mode) values ('owners', 13, 'reject'), ('grnt', 14, 'reject'), ('gate', 15, 'log') on conflict (col) do nothing;

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link)
  select c.col, f.path, f.title, f.kind, f.req, f.vals, f.lo, f.hi, f.len, f.link
  from unnest('{owners,grnt}'::text[]) c(col) join private.rec_fields f on f.col = 'tenants' and (f.path in ('id','demo') or f.path like 'created%' or f.path like 'void%')
on conflict (col, path) do nothing;

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link) values
 ('owners','name','اسم المالك','text',true,null,null,null,120,null),
 ('owners','kind','نوع المالك','text',true,'{person,company,heirs,agent}',null,null,null,null),
 ('owners','phone','الهاتف','text',false,null,null,null,40,null),
 ('owners','civil','رقم الهوية','text',false,null,null,null,40,null),
 ('owners','cr','السجل التجاري','text',false,null,null,null,60,null),
 ('owners','signer','المفوّض بالتوقيع','text',false,null,null,null,120,null),
 ('owners','deed','حصر الورثة','text',false,null,null,null,80,null),
 ('owners','heirs','أسماء الورثة','text',false,null,null,null,2000,null),
 ('owners','rep','ممثل الورثة','text',false,null,null,null,120,null),
 ('owners','agent','اسم الوكيل','text',false,null,null,null,120,null),
 ('owners','agentCivil','هوية الوكيل','text',false,null,null,null,40,null),
 ('owners','agentPhone','هاتف الوكيل','text',false,null,null,null,40,null),
 ('owners','poaNo','رقم الوكالة','text',false,null,null,null,80,null),
 ('owners','poaFrom','بداية الوكالة','date',false,null,null,null,null,null),
 ('owners','poaTo','نهاية الوكالة','date',false,null,null,null,null,null),
 ('owners','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('grnt','leaseId','العقد','id',true,null,null,null,64,'leases'),
 ('grnt','propId','العقار','id',false,null,null,null,64,'props'),
 ('grnt','name','اسم الضامن','text',true,null,null,null,160,null),
 ('grnt','civil','رقم الهوية','text',false,null,null,null,40,null),
 ('grnt','phone','الهاتف','text',false,null,null,null,40,null),
 ('grnt','rel','علاقته بالمستأجر','text',false,null,null,null,80,null),
 ('grnt','work','جهة العمل','text',false,null,null,null,160,null),
 ('grnt','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('docs','paper','ورقة المستأجر','text',false,null,null,null,40,null),
 ('docs','party','صاحب المستند','text',false,'{grnt}',null,null,null,null),
 ('docs','rv','مراجعة الورقة','obj',false,null,null,null,null,null),
 ('docs','rv.st','حالة المراجعة','text',false,'{review,ok,rej}',null,null,null,null),
 ('docs','rv.why','سبب الرفض','text',false,null,null,null,500,null),
 ('docs','rv.by','راجعها','text',false,null,null,null,120,null),
 ('docs','rv.byId','معرّف من راجعها','id',false,null,null,null,64,null),
 ('docs','rv.at','وقت المراجعة','stamp',false,null,null,null,null,null),
 ('leases','imp','مستورد من Excel','flag',false,null,null,null,null,null),
 ('leases','ovr','تجاوز نقص الأوراق','obj',false,null,null,null,null,null),
 ('leases','ovr.reason','سبب التجاوز','text',false,null,null,null,500,null),
 ('leases','ovr.miss','الأوراق الناقصة','arr',false,null,null,null,null,null),
 ('leases','ovr.by','تجاوزه','text',false,null,null,null,120,null),
 ('leases','ovr.byId','معرّف من تجاوز','id',false,null,null,null,64,null),
 ('leases','ovr.at','وقت التجاوز','stamp',false,null,null,null,null,null)
on conflict (col, path) do nothing;

create index if not exists records_paper on public.records (org_id, (data->>'tenantId')) where col = 'docs' and data ? 'paper';
create unique index if not exists records_grnt_lease on public.records (org_id, (data->>'leaseId'))
  where col = 'grnt' and coalesce(data->>'void', '') in ('', 'false');

-- ===== 2) القراءة والكتابة =====
create or replace function private.op_sec(c text) returns text
language sql immutable set search_path = '' as $$
  select case when c in ('props','units','owners') then 'props' when c in ('tenants','leases','grnt') then 'people' when c in ('vendors','apr') then 'txns' when c in ('assets','mctr','mtypes') then 'maint' else c end
$$;

create or replace function private.rec_read(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.support_level(org) is not null or coalesce((select case
      when m.role = 'manager' then true
      when c = 'vendors' then m.role in ('accountant','viewer','maint')
      when c = 'mtypes' then m.role in ('accountant','viewer','maint','guard')
      when m.role in ('accountant','viewer') then private.sees_prop(m, prop) and (c not in ('maint','docs','assets','mctr') or private.op_ok(m, case when c = 'docs' then 'docs' else 'maint' end || '.view'))
      when m.role = 'maint' then c in ('props','units','maint','txns','apr','assets') and private.sees_prop(m, prop)
      when m.role = 'guard' then c not in ('tenants','apr','assets','mctr','owners','grnt') and private.sees_prop(m, prop)
      else false end
    from private.my_membership(org) m), false)
$$;

create or replace function private.rec_write(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) in ('edit','full'), false) or coalesce((select case
      when m.role = 'manager' then true
      when c = 'owners' then false
      when c = 'grnt' then m.role = 'accountant' and private.op_any(m, c) and private.sees_prop(m, prop)
      when m.role in ('accountant','viewer','maint') and c = 'vendors' then private.op_any(m, c)
      when c = 'mtypes' then m.role = 'accountant' and private.op_any(m, c)
      when c = 'mctr' then m.role = 'accountant' and private.op_any(m, c) and private.sees_prop(m, prop)
      when c = 'assets' then m.role in ('accountant','maint') and private.op_any(m, c) and private.sees_prop(m, prop)
      when m.role in ('accountant','viewer','maint','guard') then c <> 'vendors' and not (m.role = 'guard' and c = 'apr') and private.op_any(m, c) and (c = 'tenants' or private.sees_prop(m, prop))
      else false end
    from private.my_membership(org) m), false))
$$;

-- دمج العقار المكرر: ضامنو عقوده ينتقلون معه
do $$
declare d text; o constant text := '''assets'',''mctr'',''apr'')';
begin
  d := pg_get_functiondef('private.merge_calc(uuid,text,text,text)'::regprocedure);
  if position('''grnt''' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception '066: لم يُعثر على موضع merge_calc. لم يتغير شيء'; end if;
  execute replace(d, o, '''assets'',''mctr'',''apr'',''grnt'')');
end $$;

-- ===== 3) أوراق المستأجر =====
-- المطلوب: ما ضبطه المكتب في الإعدادات (print_cfg.papers)، وإلا الافتراضي. نظيره AqarPapers.required في assets/papers.js
create or replace function private.papers_req(p_org uuid, p_co boolean) returns table(k text, t text)
language sql stable security definer set search_path = '' as $$
  with c as (select o.print_cfg -> 'papers' -> case when p_co then 'c' else 'p' end v from public.organizations o where o.id = p_org)
  select e ->> 'k', e ->> 't' from c, jsonb_array_elements(case when jsonb_typeof(c.v) = 'array' then c.v
    when p_co then '[{"k":"cr","t":"السجل التجاري"},{"k":"sig","t":"اعتماد التوقيع"}]'::jsonb
    else '[{"k":"id","t":"البطاقة المدنية أو الإقامة"},{"k":"pay","t":"شهادة الراتب أو عقد العمل"}]'::jsonb end) e
$$;
revoke execute on function private.papers_req(uuid, boolean) from public, anon, authenticated;

-- الناقص لتفعيل العقد: لا ملف، أو مرفوضة، أو منتهية. المرفوعة وقيد المراجعة تكفي
create or replace function private.papers_missing(p_org uuid, p_tenant text) returns text[]
language plpgsql stable security definer set search_path = '' as $$
declare t jsonb; today text := to_char(now() at time zone 'Asia/Kuwait', 'YYYY-MM-DD');
begin
  select r.data into t from public.records r where r.org_id = p_org and r.col = 'tenants' and r.id = p_tenant;
  return coalesce((select array_agg(q.t) from private.papers_req(p_org, coalesce(t ->> 'kind', '') = 'شركة') q
    where not exists (select 1 from public.records d where d.org_id = p_org and d.col = 'docs' and d.data ->> 'tenantId' = p_tenant and d.data ->> 'paper' = q.k
      and coalesce(d.data ->> 'void', '') in ('', 'false') and coalesce(d.data ->> 'arch', '') in ('', 'false') and coalesce(d.data ->> 'next', '') = '' and coalesce(d.data ->> 'status', '') <> 'cancelled'
      and jsonb_typeof(d.data -> 'files') = 'array' and jsonb_array_length(d.data -> 'files') > 0
      and coalesce(d.data -> 'rv' ->> 'st', '') <> 'rej' and coalesce(nullif(d.data ->> 'exp', ''), today) >= today)), '{}');
end $$;
revoke execute on function private.papers_missing(uuid, text) from public, anon, authenticated;

create or replace function private.lease_gate() returns trigger
language plpgsql security definer set search_path = '' as $$
declare nw jsonb := new.data; od jsonb; mgr boolean; miss text[]; ovr jsonb;
begin
  if jsonb_typeof(nw) is distinct from 'object' then return new; end if;
  mgr := coalesce(private.my_role(new.org_id), '') = 'manager' or coalesce(private.support_level(new.org_id) in ('edit','full'), false);
  -- الحفظ upsert: السجل القائم يُقارن بالمحفوظ
  select r.data into od from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id;
  if od is not null then
    -- الخادم يختم التجاوز بوقته ومعرّف صاحبه، فنسخة الجهاز قد تختلف عنه: المحفوظ يبقى كما هو دون رفض
    new.data := (new.data - 'ovr' - 'imp')
      || case when od ? 'ovr' then jsonb_build_object('ovr', od -> 'ovr') else '{}'::jsonb end
      || case when od ? 'imp' then jsonb_build_object('imp', od -> 'imp') else '{}'::jsonb end;
    return new;
  end if;
  if private.demo_new(new.org_id, nw) then return new; end if;
  ovr := nw -> 'ovr';
  if coalesce(ovr, 'null') <> 'null' then
    if not mgr then raise exception 'تجاوز نقص الأوراق للمدير فقط' using errcode = '42501'; end if;
    if jsonb_typeof(ovr) <> 'object' or btrim(coalesce(ovr ->> 'reason', '')) = '' then
      raise exception 'التجاوز يحتاج سبباً مكتوباً' using errcode = '23514', detail = 'missing:ovr'; end if;
    new.data := jsonb_set(new.data, '{ovr}', ovr || jsonb_build_object('byId', auth.uid()::text, 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')));
  end if;
  if coalesce(nw ->> 'imp', '') not in ('', 'false') then
    if not mgr then raise exception 'استيراد العقود للمدير فقط' using errcode = '42501'; end if;
    return new;
  end if;
  -- الحجوزات والتجديد والعقد البديل لا تتأثر
  if jsonb_typeof(nw -> 'bk') = 'object' or coalesce(nw ->> 'from', '') <> '' or coalesce(nw ->> 'void', '') not in ('', 'false') then return new; end if;
  if exists (select 1 from public.records l where l.org_id = new.org_id and l.col = 'leases' and l.id <> new.id
      and l.data ->> 'tenantId' = nw ->> 'tenantId' and l.data ->> 'unitId' = nw ->> 'unitId' and coalesce(l.data ->> 'void', '') in ('', 'false')) then return new; end if;
  miss := private.papers_missing(new.org_id, nw ->> 'tenantId');
  if miss = '{}' then return new; end if;
  if coalesce(ovr, 'null') <> 'null' then
    insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'lease_override', 'records.leases', new.id,
      jsonb_build_object('reason', left(ovr ->> 'reason', 500), 'miss', to_jsonb(miss), 'tenantId', nw ->> 'tenantId', 'by', ovr ->> 'by'));
    return new;
  end if;
  if private.rec_rejects('gate') then
    raise exception 'أوراق المستأجر ناقصة: %. ارفعها أو يتجاوز المدير بسبب مكتوب', array_to_string(miss, '، ') using errcode = '23514', detail = 'state';
  end if;
  insert into public.record_issues as i (org_id, col, rec_id, field, rule, title, detail, demo, by_id)
    values (new.org_id, 'gate', new.id, 'ovr', 'missing', 'عقد جديد بأوراق ناقصة', left(array_to_string(miss, '، '), 500), false, auth.uid())
  on conflict (org_id, col, rec_id, field, rule) do update set detail = excluded.detail, by_id = excluded.by_id, fixed_at = null;
  return new;
end $$;
revoke execute on function private.lease_gate() from public, anon, authenticated;
drop trigger if exists a5_lease_gate on public.records;
create trigger a5_lease_gate before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col = 'leases') execute function private.lease_gate();

-- حالة مراجعة الورقة للمدير والمحاسب، ويختمها الخادم
create or replace function private.paper_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare od jsonb; rv jsonb := new.data -> 'rv'; rl text;
begin
  if jsonb_typeof(new.data) is distinct from 'object' then return new; end if;
  select r.data into od from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id;
  -- الحالة والسبب كما هما: يبقى ختم الخادم المحفوظ (نسخة الجهاز قد تحمل وقتها هي)
  if od ? 'rv' and rv ->> 'st' is not distinct from od -> 'rv' ->> 'st' and rv ->> 'why' is not distinct from od -> 'rv' ->> 'why' then
    new.data := jsonb_set(new.data, '{rv}', od -> 'rv'); return new; end if;
  if coalesce(rv, 'null') is not distinct from coalesce(od -> 'rv', 'null') then return new; end if;
  if od is null and private.demo_new(new.org_id, new.data) then return new; end if;
  rl := coalesce(private.my_role(new.org_id), '');
  if rl not in ('manager','accountant') and not coalesce(private.support_level(new.org_id) in ('edit','full'), false) then
    raise exception 'مراجعة الأوراق للمدير أو المحاسب' using errcode = '42501'; end if;
  if coalesce(rv, 'null') = 'null' then return new; end if;
  if rv ->> 'st' = 'rej' and btrim(coalesce(rv ->> 'why', '')) = '' then raise exception 'اكتب سبب رفض الورقة' using errcode = '23514', detail = 'missing:rv'; end if;
  new.data := jsonb_set(new.data, '{rv}', rv || jsonb_build_object('byId', auth.uid()::text, 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')));
  return new;
end $$;
revoke execute on function private.paper_guard() from public, anon, authenticated;
drop trigger if exists a4_paper_guard on public.records;
create trigger a4_paper_guard before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col = 'docs') execute function private.paper_guard();

-- ملف المالك بلا عقار: لا يخضع لنطاق العقارات
do $$
declare d text;
begin
  d := pg_get_functiondef('private.rec_scope_guard()'::regprocedure);
  if position('''owners''' in d) > 0 then return; end if;
  if position('if new.col in (''vendors'',''mtypes'') then return new; end if;' in d) = 0 then raise exception '066: لم يُعثر على موضع rec_scope_guard. لم يتغير شيء'; end if;
  execute replace(d, 'if new.col in (''vendors'',''mtypes'') then return new; end if;', 'if new.col in (''vendors'',''mtypes'',''owners'') then return new; end if;');
end $$;

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 066 بنجاح' as "النتيجة",
  (select count(*) from pg_trigger where tgname in ('a5_lease_gate','a4_paper_guard')) = 2 as "الحماية",
  (select count(*) from private.rec_fields where col in ('owners','grnt')) > 30 as "الخانات";
