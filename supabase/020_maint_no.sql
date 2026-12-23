-- 0.21.0 (23-12-2026): رقم لكل طلب صيانة. يمنع تكراره، ويرقم الطلبات القديمة بترتيب تاريخها.
-- يُشغَّل مرة واحدة من SQL Editor بعد 019.

drop index if exists public.records_doc_no;
create unique index records_doc_no on public.records (org_id, col, (data->>'no'))
  where (col in ('txns','maint') and data->>'no' ~ '^[[:alnum:]]{1,10} [0-9]+/[0-9]{4}$')
     or (col = 'leases' and data ? 'bk' and data->>'no' ~ '^[[:alnum:]]{1,10} [0-9]+/[0-9]{4}$');

create or replace function public.next_doc_no(p_org uuid, p_prefix text, p_year text) returns int
language plpgsql stable security definer set search_path = '' as $$
declare n int;
begin
  if coalesce(private.my_role(p_org) in ('manager','accountant','maint','guard'), false) is not true
     and coalesce(private.support_level(p_org) in ('edit','full'), false) is not true then raise exception 'not allowed'; end if;
  if p_prefix !~ '^[[:alnum:]]{1,10}$' or p_year !~ '^[0-9]{4}$' then raise exception 'invalid number'; end if;
  select max(substring(r.data->>'no' from '^[^ ]+ ([0-9]{1,8})/')::int) into n from public.records r
    where r.org_id = p_org and r.col in ('txns','leases','maint')
      and r.data->>'no' ~ ('^' || p_prefix || ' [0-9]{1,8}/' || p_year || '$');
  return coalesce(n, 0) + 1;
end $$;
revoke execute on function public.next_doc_no(uuid, text, text) from public, anon;
grant execute on function public.next_doc_no(uuid, text, text) to authenticated;

-- الطلبات القديمة: رقم بحرف المنشأة وسنة تاريخ الطلب. العقارات المنقولة إلى إدارة أخرى لا تُلمس
with m as (
  select r.org_id, r.id,
    case when g.print_cfg->'no'->>'maint' ~ '^[[:alnum:]]{1,10}$' then g.print_cfg->'no'->>'maint' else 'ط' end pf,
    case when r.data->>'date' ~ '^[0-9]{4}-' then left(r.data->>'date', 4) else to_char(now(), 'YYYY') end yr,
    r.data->>'date' d
  from public.records r join public.organizations g on g.id = r.org_id
  where r.col = 'maint' and coalesce(r.data->>'no', '') = ''
    and not exists (select 1 from public.records p where p.org_id = r.org_id and p.col = 'props' and p.id = r.data->>'propId' and p.data ? 'moved')
), k as (
  select m.*, row_number() over (partition by org_id, yr order by d, id)
    + coalesce((select max(substring(b.data->>'no' from ' ([0-9]{1,8})/')::int) from public.records b
        where b.org_id = m.org_id and b.col = 'maint' and b.data->>'no' ~ ('^[[:alnum:]]{1,10} [0-9]{1,8}/' || m.yr || '$')), 0) n
  from m
)
update public.records r set data = r.data || jsonb_build_object('no', k.pf || ' ' || k.n || '/' || k.yr)
  from k where r.org_id = k.org_id and r.col = 'maint' and r.id = k.id;
