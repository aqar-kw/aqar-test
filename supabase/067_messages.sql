-- 067 (0.113.0، 1-1-2027): سلّم المطالبات (النقطة 29، الأمر الثاني).
-- 1) نوع جديد msgs: سجل مراسلات المستأجر (النوع، الوسيلة، المبلغ وقتها، من أرسل، متى). يُضاف ولا يُعدَّل.
-- 2) مجلد share في مخزن المستندات الخاص لملفات الروابط المؤقتة.
-- لا يغيّر أي سجل موجود ولا أي مبلغ ولا أسماء خانات، وإعادة تشغيله لا تضر. شغّله بعد 066 وقبل رفع الموقع 0.113.0.

alter table public.records drop constraint if exists records_col_check;
alter table public.records add constraint records_col_check check (col in ('props','units','tenants','leases','txns','maint','docs','vendors','apr','assets','mctr','mtypes','owners','grnt','msgs'));
insert into private.rec_sizes values ('msgs','مراسلة',2048) on conflict (col) do update set title = excluded.title, max_bytes = excluded.max_bytes;
insert into private.rec_modes(col, ord, mode) values ('msgs', 16, 'reject') on conflict (col) do nothing;

-- خانات يختمها الخادم على كل سجل (المنشئ والإلغاء)
insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link)
  select 'msgs', f.path, f.title, f.kind, f.req, f.vals, f.lo, f.hi, f.len, f.link from private.rec_fields f
  where f.col = 'tenants' and (f.path like 'created%' or f.path like 'void%')
on conflict (col, path) do nothing;

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link) values
 ('msgs','id','المعرّف','id',true,null,null,null,64,null),
 ('msgs','demo','علامة البيانات التجريبية','flag',false,null,null,null,null,null),
 ('msgs','tenantId','المستأجر','id',true,null,null,null,64,'tenants'),
 ('msgs','leaseId','العقد','id',false,null,null,null,64,'leases'),
 ('msgs','unitId','الوحدة','id',false,null,null,null,64,'units'),
 ('msgs','propId','العقار','id',false,null,null,null,64,'props'),
 ('msgs','kind','نوع المراسلة','text',true,'{rem,claim,notice,receipt,stmt,lease,chat}',null,null,null,null),
 ('msgs','ch','الوسيلة','text',true,'{wa,link,print}',null,null,null,null),
 ('msgs','ref','المستند','text',false,null,null,null,64,null),
 ('msgs','until','صلاحية الرابط','date',false,null,null,null,null,null),
 ('msgs','amount','المبلغ وقتها','num',false,null,null,null,null,null),
 ('msgs','age','أيام التأخير','num',false,null,null,null,null,null),
 ('msgs','by','أرسلها','text',false,null,null,null,120,null),
 ('msgs','byId','معرّف من أرسل','id',false,null,null,null,64,null),
 ('msgs','at','الوقت','stamp',false,null,null,null,null,null)
on conflict (col, path) do nothing;

create index if not exists records_msgs on public.records (org_id, (data->>'tenantId')) where col = 'msgs';

create or replace function private.op_sec(c text) returns text
language sql immutable set search_path = '' as $$
  select case when c in ('props','units','owners') then 'props' when c in ('tenants','leases','grnt','msgs') then 'people' when c in ('vendors','apr') then 'txns' when c in ('assets','mctr','mtypes') then 'maint' else c end
$$;

-- يكتبها المدير والمحاسب والحارس في عقاراتهم، بلا شرط صلاحية تعديل العقود
do $$
declare d text;
begin
  d := pg_get_functiondef('private.rec_write(uuid,text,text)'::regprocedure);
  if position('''msgs''' in d) = 0 then
    if position('when c = ''owners'' then false' in d) = 0 then raise exception '067: لم يُعثر على موضع rec_write. لم يتغير شيء'; end if;
    execute replace(d, 'when c = ''owners'' then false', 'when c = ''msgs'' then m.role in (''accountant'',''guard'') and private.sees_prop(m, prop)
      when c = ''owners'' then false');
  end if;
  d := pg_get_functiondef('private.rec_ops_guard()'::regprocedure);
  if position('''msgs''' in d) = 0 then
    if position('if m.id is null or m.role in (''manager'',''tenant'') then return new; end if;' in d) = 0 then raise exception '067: لم يُعثر على موضع rec_ops_guard. لم يتغير شيء'; end if;
    execute replace(d, 'if m.id is null or m.role in (''manager'',''tenant'') then return new; end if;', 'if m.id is null or m.role in (''manager'',''tenant'') or new.col = ''msgs'' then return new; end if;');
  end if;
  -- دمج العقار المكرر: المراسلات تنتقل مع عقارها
  d := pg_get_functiondef('private.merge_calc(uuid,text,text,text)'::regprocedure);
  if position('''msgs''' in d) = 0 then
    if position('''apr'',''grnt'')' in d) = 0 then raise exception '067: لم يُعثر على موضع merge_calc. لم يتغير شيء'; end if;
    execute replace(d, '''apr'',''grnt'')', '''apr'',''grnt'',''msgs'')');
  end if;
end $$;

-- المراسلة المسجلة لا تتغير، ومن أرسلها ووقتها يختمهما الخادم
create or replace function private.msg_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare od jsonb;
begin
  if jsonb_typeof(new.data) is distinct from 'object' then return new; end if;
  select r.data into od from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id;
  if od is not null then new.data := od; return new; end if;
  if new.data ? 'demo' then return new; end if;
  new.data := new.data || jsonb_build_object('byId', auth.uid()::text, 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  return new;
end $$;
revoke execute on function private.msg_guard() from public, anon, authenticated;
drop trigger if exists a4_msg_guard on public.records;
create trigger a4_msg_guard before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col = 'msgs') execute function private.msg_guard();

-- ملفات الروابط المؤقتة: {المنشأة}/{العقار أو _}/share/{عشوائي}.pdf، لمن يحق له تسجيل مراسلة في ذلك العقار
do $$ begin
  if to_regclass('storage.objects') is null then return; end if;
  execute 'drop policy if exists docs_share_add on storage.objects';
  execute $p$create policy docs_share_add on storage.objects for insert to authenticated with check (
    bucket_id = 'docs' and (storage.foldername(name))[3] = 'share' and private.rec_write(((storage.foldername(name))[1])::uuid, 'msgs', nullif((storage.foldername(name))[2], '_')))$p$;
  execute 'drop policy if exists docs_share_read on storage.objects';
  execute $p$create policy docs_share_read on storage.objects for select to authenticated using (
    bucket_id = 'docs' and (storage.foldername(name))[3] = 'share' and private.rec_write(((storage.foldername(name))[1])::uuid, 'msgs', nullif((storage.foldername(name))[2], '_')))$p$;
end $$;

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 067 بنجاح' as "النتيجة",
  (select count(*) from pg_trigger where tgname = 'a4_msg_guard') = 1 as "الحماية",
  (select count(*) from private.rec_fields where col = 'msgs') >= 20 as "الخانات";
