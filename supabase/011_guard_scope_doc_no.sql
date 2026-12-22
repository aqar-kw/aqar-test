-- 0.13.13 (22-12-2026، المراجعة الدورية): حصر الحارس في عقاراته فعلاً، ورقم السند التالي من القاعدة
-- 1) كان الحارس يقرأ ويكتب كل سجل بلا عقار، والمقصود المستأجرون فقط (لا عقار لهم في السجل).
--    فكانت مصروفات المكتب العامة (سند صرف بلا عقار) مقروءة له من خارج الشاشات. الآن بلا عقار = المستأجرون فقط.
-- 2) كان عقار السجل prop_id يُؤخذ كما يرسله المتصفح، فيمكن لحارس أن يسجّل سنداً على عقار غير عقاره.
--    الآن يأخذه الخادم من بيانات السجل نفسها قبل فحص الصلاحية.
-- 3) next_doc_no: الحارس لا يرى سندات باقي العقارات، فكان رقمه التالي أقل من الموجود بكثير ويُرفض مرة بعد مرة.
--    الدالة تعطي الرقم التالي في المنشأة كلها، وهو رقم فقط بلا أي بيانات أخرى.

create or replace function private.rec_read(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.support_level(org) is not null or coalesce((select case
      when m.role in ('manager','accountant','maint','viewer') then true
      when m.role = 'guard' then c = 'tenants' or prop = any(m.prop_ids::text[])
      else false end
    from private.my_membership(org) m), false)
$$;

create or replace function private.rec_write(org uuid, c text, prop text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.org_writable(org) and (
    coalesce(private.support_level(org) in ('edit','full'), false) or coalesce((select case
      when m.role = 'manager' then true
      when m.role = 'accountant' then c in ('tenants','leases','txns','maint')
      when m.role = 'maint' then c in ('maint','txns')
      when m.role = 'guard' then c = 'tenants' or (c = 'txns' and prop = any(m.prop_ids::text[]))
      else false end
    from private.my_membership(org) m), false))
$$;

drop policy if exists rec_select on public.records;
drop policy if exists rec_update on public.records;
drop policy if exists rec_delete on public.records;
create policy rec_select on public.records for select to authenticated using (private.rec_read(org_id, col, prop_id));
create policy rec_update on public.records for update to authenticated
  using (private.rec_read(org_id, col, prop_id) and private.rec_write(org_id, col, prop_id))
  with check (private.rec_write(org_id, col, prop_id));
create policy rec_delete on public.records for delete to authenticated using (private.rec_read(org_id, col, prop_id) and private.rec_delete(org_id, col));
drop function if exists private.rec_read(uuid, text);

create or replace function private.rec_stamp() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and (new.org_id <> old.org_id or new.col <> old.col or new.id <> old.id) then
    raise exception 'record key cannot change';
  end if;
  new.prop_id := case new.col when 'props' then new.id when 'tenants' then null
    else coalesce(nullif(new.data->>'propId', ''), new.prop_id) end;
  new.updated_at := now(); new.updated_by := auth.uid();
  return new;
end $$;

create or replace function public.next_doc_no(p_org uuid, p_prefix text, p_year text) returns int
language plpgsql stable security definer set search_path = '' as $$
declare n int;
begin
  if coalesce(private.my_role(p_org) in ('manager','accountant','maint','guard'), false) is not true
     and coalesce(private.support_level(p_org) in ('edit','full'), false) is not true then raise exception 'not allowed'; end if;
  if p_prefix not in ('ق','ص','ح') or p_year !~ '^[0-9]{4}$' then raise exception 'invalid number'; end if;
  select max(substring(r.data->>'no' from '^[^ ]+ ([0-9]{1,8})/')::int) into n from public.records r
    where r.org_id = p_org and r.col = case when p_prefix = 'ح' then 'leases' else 'txns' end
      and r.data->>'no' ~ ('^' || p_prefix || ' [0-9]{1,8}/' || p_year || '$');
  return coalesce(n, 0) + 1;
end $$;
revoke execute on function public.next_doc_no(uuid, text, text) from public, anon;
grant execute on function public.next_doc_no(uuid, text, text) to authenticated;
