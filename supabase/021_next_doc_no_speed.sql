-- 0.21.4 (23-12-2026): رقم السند التالي من فهرس مباشر بدل قراءة كل سندات المنشأة. النتيجة نفسها.
-- آمن إن شُغّل أكثر من مرة. يُشغَّل بعد 020.

drop index if exists public.records_doc_seq;
create index records_doc_seq on public.records
  (org_id, split_part(data->>'no', ' ', 1), right(data->>'no', 4), (substring(data->>'no' from ' ([0-9]{1,8})/')::int))
  where col in ('txns','leases','maint') and data->>'no' ~ '^[[:alnum:]]{1,10} [0-9]{1,8}/[0-9]{4}$';

-- شروط الاستعلام مطابقة لتعريف الفهرس حرفياً، وأي تغيير في أحدهما يُكرَّر في الآخر
create or replace function public.next_doc_no(p_org uuid, p_prefix text, p_year text) returns int
language plpgsql stable security definer set search_path = '' as $$
declare n int;
begin
  if coalesce(private.my_role(p_org) in ('manager','accountant','maint','guard'), false) is not true
     and coalesce(private.support_level(p_org) in ('edit','full'), false) is not true then raise exception 'not allowed'; end if;
  if p_prefix !~ '^[[:alnum:]]{1,10}$' or p_year !~ '^[0-9]{4}$' then raise exception 'invalid number'; end if;
  select max(substring(r.data->>'no' from ' ([0-9]{1,8})/')::int) into n from public.records r
    where r.org_id = p_org and r.col in ('txns','leases','maint')
      and r.data->>'no' ~ '^[[:alnum:]]{1,10} [0-9]{1,8}/[0-9]{4}$'
      and split_part(r.data->>'no', ' ', 1) = p_prefix and right(r.data->>'no', 4) = p_year;
  return coalesce(n, 0) + 1;
end $$;
revoke execute on function public.next_doc_no(uuid, text, text) from public, anon;
grant execute on function public.next_doc_no(uuid, text, text) to authenticated;
