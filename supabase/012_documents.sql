-- 0.14.0 (22-12-2026): المستندات والأرشفة، ومنع الحذف النهائي
-- 1) نوع سجل جديد docs في records (حالة المستند، النسخة الموقّعة، مكان الأصل، سجل الحركات).
-- 2) لا يُحذف عقد ولا سند ولا طلب صيانة ولا مستند ولا أي سجل آخر (البيانات التجريبية وحدها تُحذف).
-- 3) المستند الموقّع لا تتغير ملفاته، وسجل حركاته لا يُنقص، والإلغاء والأرشفة والاستبدال للمدير.
-- 4) مخزن ملفات خاص docs: قراءة ورفع فقط، بلا تعديل ولا حذف.

alter table public.records drop constraint if exists records_col_check;
alter table public.records add constraint records_col_check check (col in ('props','units','tenants','leases','txns','maint','docs'));

create or replace function private.rec_write(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) in ('edit','full'), false) or coalesce((select case
      when m.role = 'manager' then true
      when m.role = 'accountant' then c in ('tenants','leases','txns','maint','docs')
      when m.role = 'maint' then c in ('maint','txns','docs')
      when m.role = 'guard' then c = 'tenants' or (c in ('txns','docs') and prop = any(m.prop_ids::text[]))
      else false end
    from private.my_membership(org) m), false))
$$;

create or replace function private.rec_no_delete() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- حذف المنشأة نفسها (من لوحة القاعدة) يحذف سجلاتها، والبيانات التجريبية تُحذف
  if old.data ? 'demo' or not exists (select 1 from public.organizations o where o.id = old.org_id) then return old; end if;
  raise exception 'hard delete is not allowed: archive or cancel instead' using errcode = '42501';
end $$;
drop trigger if exists rec_no_delete on public.records;
create trigger rec_no_delete before delete on public.records for each row execute function private.rec_no_delete();

create or replace function private.rec_guard_update() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- لا يُوسم سجل حقيقي «تجريبياً» ليُحذف
  if new.data ? 'demo' and not old.data ? 'demo' then
    raise exception 'cannot mark a real record as demo' using errcode = '42501';
  end if;
  if new.col <> 'docs' then return new; end if;
  if old.data ? 'signed' and ((new.data->'signed') is distinct from (old.data->'signed')
      or (new.data->'files') is distinct from (old.data->'files') or (new.data->'snap') is distinct from coalesce(old.data->'snap', new.data->'snap')) then
    raise exception 'signed document is locked' using errcode = '42501';
  end if;
  if not coalesce(new.data->'log', '[]'::jsonb) @> coalesce(old.data->'log', '[]'::jsonb) then
    raise exception 'audit log cannot be reduced' using errcode = '42501';
  end if;
  if ((new.data->'void') is distinct from (old.data->'void') or (new.data->'arch') is distinct from (old.data->'arch') or (new.data->'next') is distinct from (old.data->'next'))
     and coalesce(private.my_role(new.org_id) = 'manager', false) is not true
     and coalesce(private.support_level(new.org_id) in ('edit','full'), false) is not true then
    raise exception 'manager only' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists rec_guard_update on public.records;
create trigger rec_guard_update before update on public.records for each row execute function private.rec_guard_update();

-- مخزن الملفات. المسار: المنشأة/العقار (أو _)/المستند/الملف
do $$ begin
  if to_regclass('storage.objects') is null then return; end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('docs', 'docs', false, 5242880, array['image/jpeg','image/png','image/webp','application/pdf'])
  on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
  execute 'drop policy if exists docs_read on storage.objects';
  execute $p$create policy docs_read on storage.objects for select to authenticated using (
    bucket_id = 'docs' and private.rec_read(((storage.foldername(name))[1])::uuid, 'docs', nullif((storage.foldername(name))[2], '_')))$p$;
  execute 'drop policy if exists docs_add on storage.objects';
  execute $p$create policy docs_add on storage.objects for insert to authenticated with check (
    bucket_id = 'docs' and private.rec_write(((storage.foldername(name))[1])::uuid, 'docs', nullif((storage.foldername(name))[2], '_')))$p$;
end $$;
