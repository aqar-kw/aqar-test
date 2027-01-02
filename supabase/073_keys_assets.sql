-- 073 (0.123.0، 2-1-2027): سجل المفاتيح ومواعيد صيانة الأصول (النقطة 26، الأمر الثاني).
-- 1) نوع جديد keys: مفتاح في عقار أو وحدة (اسمه وعدده ومن بحوزته وتاريخ التسليم والاستلام وسجل الحركة).
-- 2) خانتان للأصل: next (الصيانة القادمة) وevery (كل كم شهر).
-- 3) خانة keysOk على العقد: تأكيد إكمال الإخلاء ومفاتيح لم تُستلم. يختمه الخادم ويكتبه في سجل التدقيق ولا يتغير.
-- المفاتيح يقرؤها المدير والمحاسب والمشاهد، ويكتبها المدير والمحاسب. لا يعدّل أي سجل موجود، وإعادة تشغيله لا تضر.
-- شغّله بعد 072 وقبل رفع الموقع 0.123.0.

alter table public.records drop constraint if exists records_col_check;
alter table public.records add constraint records_col_check check (col in ('props','units','tenants','leases','txns','maint','docs','vendors','apr','assets','mctr','mtypes','owners','grnt','msgs','keys'));
insert into private.rec_sizes values ('keys','مفتاح',16384) on conflict (col) do update set title = excluded.title, max_bytes = excluded.max_bytes;
insert into private.rec_modes(col, ord, mode) values ('keys', 17, 'reject') on conflict (col) do nothing;

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link)
  select 'keys', f.path, f.title, f.kind, f.req, f.vals, f.lo, f.hi, f.len, f.link
  from private.rec_fields f where f.col = 'tenants' and (f.path in ('id','demo') or f.path like 'created%' or f.path like 'void%')
on conflict (col, path) do nothing;

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link) values
 ('keys','propId','العقار','id',true,null,null,null,64,'props'),
 ('keys','unitId','الوحدة','id',false,null,null,null,64,null),
 ('keys','name','اسم المفتاح','text',true,null,null,null,80,null),
 ('keys','count','عدد النسخ','num',true,null,1,200,null,null),
 ('keys','held','العدد المسلَّم','num',false,null,0,200,null,null),
 ('keys','holder','من بحوزته','text',false,null,null,null,160,null),
 ('keys','leaseId','العقد','id',false,null,null,null,64,null),
 ('keys','out','تاريخ التسليم','date',false,null,null,null,null,null),
 ('keys','note','ملاحظات','text',false,null,null,null,500,null),
 ('keys','log','سجل الحركة','arr',false,null,null,null,null,null),
 ('keys','log.holder','من كان بحوزته','text',false,null,null,null,160,null),
 ('keys','log.n','العدد المستلم','num',false,null,0,200,null,null),
 ('keys','log.out','تاريخ التسليم','date',false,null,null,null,null,null),
 ('keys','log.back','تاريخ الاستلام','date',false,null,null,null,null,null),
 ('keys','log.leaseId','العقد','id',false,null,null,null,64,null),
 ('keys','log.by','سجّلها','text',false,null,null,null,120,null),
 ('keys','log.byId','معرّف من سجّل','id',false,null,null,null,64,null),
 ('keys','log.at','وقت التسجيل','stamp',false,null,null,null,null,null),
 ('assets','next','الصيانة القادمة','date',false,null,null,null,null,null),
 ('assets','every','كل كم شهر','num',false,null,1,120,null,null),
 ('leases','keysOk','إخلاء ومفاتيح لم تُستلم','arr',false,null,null,null,null,null),
 ('leases','keysOk.id','معرّف التأكيد','text',false,null,null,null,64,null),
 ('leases','keysOk.w','المفاتيح الناقصة','text',false,null,null,null,500,null),
 ('leases','keysOk.by','من أكّد','text',false,null,null,null,120,null),
 ('leases','keysOk.byId','معرّف من أكّد','id',false,null,null,null,64,null),
 ('leases','keysOk.at','وقت التأكيد','stamp',false,null,null,null,null,null)
on conflict (col, path) do nothing;

create index if not exists records_keys_lease on public.records (org_id, (data->>'leaseId')) where col = 'keys';

create or replace function private.op_sec(c text) returns text
language sql immutable set search_path = '' as $$
  select case when c in ('props','units','owners') then 'props' when c in ('tenants','leases','grnt','msgs','keys') then 'people' when c in ('vendors','apr') then 'txns' when c in ('assets','mctr','mtypes') then 'maint' else c end
$$;

do $$
declare d text;
begin
  d := pg_get_functiondef('private.rec_write(uuid,text,text)'::regprocedure);
  if position('''keys''' in d) = 0 then
    if position('when c = ''owners'' then false' in d) = 0 then raise exception '073: لم يُعثر على موضع rec_write. لم يتغير شيء'; end if;
    execute replace(d, 'when c = ''owners'' then false', 'when c = ''keys'' then m.role = ''accountant'' and private.op_any(m, c) and private.sees_prop(m, prop)
      when c = ''owners'' then false');
  end if;
  -- دمج العقار المكرر: مفاتيحه تنتقل معه
  d := pg_get_functiondef('private.merge_calc(uuid,text,text,text)'::regprocedure);
  if position('''keys''' in d) = 0 then
    if position('''apr'',''grnt''' in d) = 0 then raise exception '073: لم يُعثر على موضع merge_calc. لم يتغير شيء'; end if;
    execute replace(d, '''apr'',''grnt''', '''apr'',''grnt'',''keys''');
  end if;
end $$;

create or replace function private.rec_keys_log() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare o jsonb := '[]'; e jsonb; res jsonb; st jsonb; n int := 0;
begin
  if tg_op = 'UPDATE' then
    if new.data -> 'keysOk' is not distinct from old.data -> 'keysOk' then return new; end if;
    if jsonb_typeof(old.data -> 'keysOk') = 'array' then o := old.data -> 'keysOk'; end if;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
  if jsonb_typeof(new.data -> 'keysOk') is distinct from 'array' then
    if o <> '[]' then new.data := jsonb_set(new.data, '{keysOk}', o); else new.data := new.data - 'keysOk'; end if;
    return new;
  end if;
  if private.my_role(new.org_id) is null and private.support_level(new.org_id) is null then return new; end if;
  st := jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'byId', coalesce(auth.uid()::text, ''), 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  res := o;
  for e in select x from jsonb_array_elements(new.data -> 'keysOk') x loop
    continue when jsonb_typeof(e) <> 'object' or coalesce(e ->> 'id', '') = '' or exists (select 1 from jsonb_array_elements(res) y where y ->> 'id' = e ->> 'id');
    n := n + 1; exit when n > 5;
    res := res || jsonb_build_array((e - '{by,byId,at}'::text[]) || st);
    if not new.data ? 'demo' then
      insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'keys_missing', 'records.leases', new.id,
        jsonb_build_object('w', left(e ->> 'w', 500), 'no', new.data ->> 'no', 'by', st -> 'by'));
    end if;
  end loop;
  new.data := case when res = '[]' then new.data - 'keysOk' else jsonb_set(new.data, '{keysOk}', res) end;
  return new;
end $$;
revoke execute on function private.rec_keys_log() from public, anon, authenticated;
drop trigger if exists zzz_rec_keys on public.records;
create trigger zzz_rec_keys before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col = 'leases') execute function private.rec_keys_log();

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 073 بنجاح' as "النتيجة",
  (select count(*) from pg_trigger where tgname = 'zzz_rec_keys') = 1 as "سجل التأكيد",
  (select count(*) from private.rec_fields where col = 'keys') > 20 as "خانات المفاتيح",
  position('''keys''' in pg_get_functiondef('private.rec_write(uuid,text,text)'::regprocedure)) > 0 as "صلاحية الكتابة";
