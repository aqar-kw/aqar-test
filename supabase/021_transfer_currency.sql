-- 0.22.0 (23-12-2026): لا يُنقل عقار بالرمز بين منشأتين عملتهما مختلفة
-- عملة المنشأة في organizations.print_cfg.loc.cur، ومن لم تختر فعملتها الافتراضية KWD (كما في config.js).
-- بلا هذا الفحص يصير إيجار 300 دينار 300 جنيه عند المستلمة. لا يغيّر الملف أي بيانات، ويمكن تشغيله أكثر من مرة.
create or replace function private.xfer_open(p_org uuid, p_code text) returns private.prop_transfers
language plpgsql security definer set search_path = '' as $$
declare t private.prop_transfers; s text; p jsonb; c1 text; c2 text;
begin
  if not private.xfer_allowed(p_org) then raise exception 'not allowed' using errcode = '42501'; end if;
  if not private.org_writable(p_org) then raise exception 'xfer: org read only'; end if;
  select * into t from private.prop_transfers x where x.code = regexp_replace(upper(coalesce(p_code, '')), '[^A-Z0-9]', '', 'g') for update;
  if t.id is null then raise exception 'xfer: not found'; end if;
  s := private.xfer_status(t);
  if s <> 'open' then raise exception 'xfer: %', s; end if;
  if t.from_org = p_org then raise exception 'xfer: same org'; end if;
  select coalesce(g.print_cfg->'loc'->>'cur', 'KWD') into c1 from public.organizations g where g.id = t.from_org;
  select coalesce(g.print_cfg->'loc'->>'cur', 'KWD') into c2 from public.organizations g where g.id = p_org;
  if c1 <> c2 then raise exception 'xfer: currency'; end if;
  select r.data into p from public.records r where r.org_id = t.from_org and r.col = 'props' and r.id = t.prop_id for update;
  if p->'moved'->>'date' is null or coalesce(p->'void', 'null'::jsonb) <> 'null'::jsonb
     or t.sig is distinct from private.xfer_sig(t.from_org, t.prop_id, p->'moved'->>'date') then raise exception 'xfer: changed'; end if;
  return t;
end $$;
