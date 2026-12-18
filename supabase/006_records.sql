-- 0.10.0 (18-12-2026): نقل بيانات العقارات من المتصفح إلى قاعدة البيانات
-- كل سجل من بيانات المنشأة (عقار، وحدة، مستأجر، عقد، سند، طلب صيانة) يُحفظ كما هو في النظام،
-- في جدول واحد records: منشأة + نوع السجل + رقمه + بياناته. فتبقى كل ميزات النظام (المجمع، الشقة المقسمة،
-- «على من»، صور الإيصالات، البيانات التجريبية) دون جدول أو عمود جديد لكل ميزة.
-- الجداول المفصلة من 001 (properties, units ...) تبقى فارغة ومحجوزة لتقارير القاعدة لاحقاً.
-- العزل: لا يرى أحد سجلاً إلا عضو نشط في منشأته (والحارس عقاراته فقط)، أو صاحب النظام بإذن دعم ساري.

create table if not exists public.records (
  org_id uuid not null references public.organizations(id) on delete cascade,
  col text not null check (col in ('props','units','tenants','leases','txns','maint')),
  id text not null check (length(id) between 1 and 64),
  prop_id text,                    -- عقار السجل (لحصر الحارس في عقاراته)، فارغ للمستأجر
  data jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid default auth.uid(),
  primary key (org_id, col, id)
);
create index if not exists records_org_upd on public.records (org_id, updated_at);
alter table public.records enable row level security;

-- القراءة: أعضاء المنشأة (الحارس سجلات عقاراته وما لا عقار له كالمستأجرين)، أو صاحب النظام بإذن ساري
create or replace function private.rec_read(org uuid, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.support_level(org) is not null or coalesce((select case
      when m.role in ('manager','accountant','maint','viewer') then true
      when m.role = 'guard' then prop is null or prop = any(m.prop_ids::text[])
      else false end
    from private.my_membership(org) m), false)
$$;

-- الكتابة (إضافة وتعديل): حسب الدور ونوع السجل، والمنشأة غير موقوفة ولا قراءة فقط.
-- صاحب النظام بإذن «اطلاع وتعديل» أو «تحكم كامل».
create or replace function private.rec_write(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) in ('edit','full'), false) or coalesce((select case
      when m.role = 'manager' then true
      when m.role = 'accountant' then c in ('tenants','leases','txns','maint')
      when m.role = 'maint' then c in ('maint','txns')
      when m.role = 'guard' then c in ('txns','tenants') and (prop is null or prop = any(m.prop_ids::text[]))
      else false end
    from private.my_membership(org) m), false))
$$;

-- الحذف: المدير، والمحاسب لغير العقارات والوحدات، وصاحب النظام بإذن «تحكم كامل» فقط
create or replace function private.rec_delete(org uuid, c text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) = 'full', false) or coalesce((select case
      when m.role = 'manager' then true
      when m.role = 'accountant' then c in ('tenants','leases','txns','maint')
      else false end
    from private.my_membership(org) m), false))
$$;

drop policy if exists rec_select on public.records;
drop policy if exists rec_insert on public.records;
drop policy if exists rec_update on public.records;
drop policy if exists rec_delete on public.records;
create policy rec_select on public.records for select to authenticated using (private.rec_read(org_id, prop_id));
create policy rec_insert on public.records for insert to authenticated with check (private.rec_write(org_id, col, prop_id));
create policy rec_update on public.records for update to authenticated
  using (private.rec_read(org_id, prop_id) and private.rec_write(org_id, col, prop_id))
  with check (private.rec_write(org_id, col, prop_id));
create policy rec_delete on public.records for delete to authenticated using (private.rec_read(org_id, prop_id) and private.rec_delete(org_id, col));

-- وقت التعديل ومن قام به يكتبهما الخادم، ولا تنتقل السجلات بين المنشآت
create or replace function private.rec_stamp() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and (new.org_id <> old.org_id or new.col <> old.col or new.id <> old.id) then
    raise exception 'record key cannot change';
  end if;
  new.updated_at := now(); new.updated_by := auth.uid();
  return new;
end $$;
drop trigger if exists rec_stamp on public.records;
create trigger rec_stamp before insert or update on public.records for each row execute function private.rec_stamp();

-- سجل العمليات: كل إضافة وتعديل وحذف (بدون صورة الإيصال حتى لا يتضخم السجل)
alter table public.audit_log add column if not exists row_key text;
create or replace function private.audit_records() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and new.data = old.data then return new; end if;
  insert into public.audit_log(org_id, user_id, action, table_name, row_key, before, after)
  values (coalesce(new.org_id, old.org_id), auth.uid(), lower(tg_op), 'records.' || coalesce(new.col, old.col),
          coalesce(new.id, old.id),
          case when tg_op <> 'INSERT' then old.data - 'photo' end,
          case when tg_op <> 'DELETE' then new.data - 'photo' end);
  return coalesce(new, old);
end $$;
drop trigger if exists audit_records on public.records;
create trigger audit_records after insert or update or delete on public.records for each row execute function private.audit_records();

grant select, insert, update, delete on public.records to authenticated;
revoke all on public.records from anon;
revoke truncate, trigger, references on public.records from authenticated;
grant select, insert, update, delete on public.records to service_role;

-- اطلاع صاحب النظام على بيانات عميل: يُسجَّل كل فتح، ويراه مدير المنشأة في «إذن الدعم الفني»
create or replace function public.log_support_open(p_org uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare lv text := private.support_level(p_org);
begin
  if lv is null then raise exception 'no support grant'; end if;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id, after)
  values (p_org, auth.uid(), 'support_open', 'organizations', p_org, jsonb_build_object('level', lv));
  return lv;
end $$;
revoke execute on function public.log_support_open(uuid) from public, anon;
grant execute on function public.log_support_open(uuid) to authenticated;

-- الأرقام العامة لكل عميل (عدد العقارات والوحدات) لصاحب النظام، دون أي تفاصيل ودون إذن
create or replace function public.org_counts() returns table(org_id uuid, props int, units int)
language sql stable security definer set search_path = '' as $$
  select r.org_id, (count(*) filter (where r.col = 'props'))::int, (count(*) filter (where r.col = 'units'))::int
  from public.records r where private.is_super_admin() group by r.org_id
$$;
revoke execute on function public.org_counts() from public, anon;
grant execute on function public.org_counts() to authenticated;
