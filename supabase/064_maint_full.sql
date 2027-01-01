-- 064 (0.109.0، 31-12-2026): طلبات الصيانة كاملة (النقطة 27): أولوية وموعد مستهدف ومسؤول وصور قبل وبعد.
-- شغّله في SQL Editor بعد 063. لا يعدّل أي سجل موجود، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

-- ===== 1) الخانات الجديدة في مخطط السجلات =====
insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link) values
 ('maint','pri','الأولوية','text',false,'{urgent,high,normal,low}',null,null,null,null),
 ('maint','due','الموعد المستهدف','date',false,null,null,null,null,null),
 ('maint','asg','الموظف المسؤول','id',false,null,null,null,64,null),
 ('maint','asgName','اسم المسؤول','text',false,null,null,null,120,null),
 ('maint','photos','صور الطلب','arr',false,null,null,null,null,null),
 ('maint','chkAfter','أُغلق وصورة «بعد» متاحة','flag',false,null,null,null,null,null)
on conflict (col, path) do nothing;
update private.rec_sizes set max_bytes = 20480 where col = 'maint';

-- ===== 2) الصور في مخزن الملفات فقط، صور لا غير، والمسؤول موظف يرى العقار =====
create or replace function private.maint_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare fs jsonb := new.data -> 'photos'; o jsonb := '[]'; od jsonb := '{}'; f jsonb; a text := coalesce(new.data ->> 'asg', ''); m public.memberships; np text := coalesce(new.data ->> 'propId', '');
begin
  if jsonb_typeof(new.data) is distinct from 'object' then return new; end if;
  if tg_op = 'UPDATE' then od := old.data;
  -- الحفظ upsert: السجل الموجود يُفحص تعديلاً بالمقارنة مع المحفوظ
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  if jsonb_typeof(od -> 'photos') = 'array' then o := od -> 'photos'; end if;
  if coalesce(fs, 'null') = 'null' then fs := '[]'; end if;
  if fs is distinct from o then
    if jsonb_typeof(fs) <> 'array' or exists (select 1 from jsonb_array_elements(fs) e where jsonb_typeof(e) <> 'object') then
      raise exception 'صور الطلب: القائمة غير صحيحة' using errcode = '23514', detail = 'file'; end if;
    -- الإزالة تخفي الصورة (off) ولا تمسحها من السجل
    if exists (select 1 from jsonb_array_elements(o) x where not exists (select 1 from jsonb_array_elements(fs) e where e ->> 'path' = x ->> 'path')) then
      raise exception 'صور الطلب لا تُمسح من السجل، بل تُخفى' using errcode = '23514', detail = 'file'; end if;
    for f in select e from jsonb_array_elements(fs) e loop
      continue when exists (select 1 from jsonb_array_elements(o) x where x ->> 'path' = f ->> 'path' and x -> 'type' is not distinct from f -> 'type' and x -> 'data' is not distinct from f -> 'data' and x -> 'stage' is not distinct from f -> 'stage');
      if coalesce(f -> 'data', 'null') <> 'null' then raise exception 'صور الطلب: الصورة لا تُحفظ داخل السجل' using errcode = '23514', detail = 'file'; end if;
      if not private.doc_path(new.org_id, f ->> 'path') or split_part(f ->> 'path', '/', 3) <> new.id or split_part(f ->> 'path', '/', 4) !~ '^mnt-[A-Za-z0-9_-]+\.(jpg|jpeg|png|webp)$' then
        raise exception 'صور الطلب: مكان الملف ليس في مجلد هذا الطلب' using errcode = '23514', detail = 'file'; end if;
      if coalesce(f ->> 'type', '') not in ('image/jpeg','image/png','image/webp') then raise exception 'صور الطلب: المقبول صور فقط' using errcode = '23514', detail = 'file'; end if;
      if coalesce(f ->> 'stage', '') not in ('before','after') then raise exception 'صور الطلب: نوع الصورة قبل أو بعد' using errcode = '23514', detail = 'file'; end if;
    end loop;
    if exists (select 1 from jsonb_array_elements(fs) e where coalesce(e -> 'off', 'null') in ('null', 'false', '0') group by e ->> 'stage' having count(*) > 5) then
      raise exception 'صور الطلب: أقصى عدد 5 صور قبل و5 بعد' using errcode = '23514', detail = 'file'; end if;
  end if;
  if a <> '' and a is distinct from od ->> 'asg' then
    select * into m from public.memberships x where x.org_id = new.org_id and x.user_id::text = a and x.active and x.role in ('manager','accountant','maint');
    if m.id is null or not (m.role = 'manager' or private.sees_prop(m, np)) then
      raise exception 'المسؤول المختار لا يعمل على هذا العقار' using errcode = '23514', detail = 'ref'; end if;
  end if;
  return new;
end $$;
revoke execute on function private.maint_guard() from public, anon, authenticated;
drop trigger if exists a3_maint_guard on public.records;
create trigger a3_maint_guard before insert or update on public.records for each row when (current_user = 'authenticated' and new.col = 'maint') execute function private.maint_guard();

-- ===== 3) رفع صور الطلب وقراءتها لمن يعمل على الصيانة في العقار (ومنهم دور الصيانة، ولا يرى غيرها من الملفات) =====
create or replace function private.file_add(p text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare a text[] := string_to_array(p, '/'); o uuid;
begin
  if array_length(a, 1) < 4 or not pg_input_is_valid(a[1], 'uuid') then return false; end if;
  o := a[1]::uuid;
  if a[4] like 'mnt-%' then return private.rec_write(o, 'maint', nullif(a[2], '_')); end if;
  return private.rec_write(o, 'docs', nullif(a[2], '_'))
    or (coalesce(private.my_role(o), '') <> 'maint' and private.rec_write(o, 'txns', nullif(a[2], '_')));
end $$;
do $$
declare d text; o constant text := '-- من أُخفيت عنه المستندات';
begin
  d := pg_get_functiondef('private.doc_file_read(text,boolean)'::regprocedure);
  if position('''mnt-%''' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception 'doc_file_read: لم أجد موضع التعديل'; end if;
  execute replace(d, o, 'if a[4] like ''mnt-%'' then return private.sees_prop(m, nullif(a[2], ''_'')) and (own or m.role = ''maint'' or (m.role in (''accountant'',''viewer'') and private.op_ok(m, ''maint.view''))); end if;' || chr(10) || '  ' || o);
end $$;

-- ===== 4) أسماء من يمكن إسناد الطلب إليهم (غير المدير لا يقرأ قائمة الموظفين) =====
create or replace function public.maint_staff(p_org uuid) returns table (user_id uuid, name text, all_props boolean, prop_ids text[])
language plpgsql stable security definer set search_path = '' as $$
declare me public.memberships;
begin
  select * into me from private.my_membership(p_org);
  if private.support_level(p_org) is null and coalesce(me.role in ('manager','accountant','maint','viewer'), false) is not true then
    raise exception 'not allowed' using errcode = '42501'; end if;
  return query
    select m.user_id, coalesce(nullif(p.full_name, ''), 'موظف'), private.sees_all(m),
      -- لا يظهر للمحدود من عقارات غيره إلا ما يشاركه فيه
      array(select x::text from unnest(m.prop_ids) x where me.id is null or private.sees_prop(me, x::text))
    from public.memberships m left join public.profiles p on p.id = m.user_id
    where m.org_id = p_org and m.active and m.role in ('manager','accountant','maint') order by 2;
end $$;
revoke execute on function public.maint_staff(uuid) from public, anon;
grant execute on function public.maint_staff(uuid) to authenticated;

-- ===== 5) إلغاء طلب الصيانة أو أرشفته يلغي طلب اعتماد مصروفه المنتظر =====
create or replace function private.maint_apr_cancel() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.records set data = data || '{"status":"cancelled"}'
    where org_id = new.org_id and col = 'apr' and data ->> 'maintId' = new.id and data ->> 'status' = 'pending';
  return null;
end $$;
revoke execute on function private.maint_apr_cancel() from public, anon, authenticated;
drop trigger if exists maint_apr_cancel on public.records;
create trigger maint_apr_cancel after update on public.records for each row
  when (new.col = 'maint' and coalesce(new.data -> 'void', 'null') <> 'null' and coalesce(old.data -> 'void', 'null') = 'null')
  execute function private.maint_apr_cancel();

-- ===== 6) نقل العقار: الأولوية والموعد ينتقلان مع الطلب المفتوح (لا الصور ولا المسؤول) =====
do $$
declare d text; o constant text := 'array[''title'',''cat'',''status'',''block'',''date'',''demo'']';
begin
  d := pg_get_functiondef('public.transfer_accept(uuid,text,text)'::regprocedure);
  if position('''block'',''date'',''pri''' in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception 'transfer_accept: لم أجد موضع التعديل'; end if;
  execute replace(d, o, 'array[''title'',''cat'',''status'',''block'',''date'',''pri'',''due'',''demo'']');
end $$;

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 064 بنجاح' as "النتيجة",
  (select count(*) from pg_trigger where tgname in ('a3_maint_guard','maint_apr_cancel')) = 2 as "الحماية",
  (select count(*) from private.rec_fields where col = 'maint' and path in ('pri','due','asg','asgName','photos','chkAfter')) = 6 as "الخانات",
  position('mnt-' in pg_get_functiondef('private.doc_file_read(text,boolean)'::regprocedure)) > 0 as "قراءة الصور";
