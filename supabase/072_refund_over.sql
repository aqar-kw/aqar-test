-- 072 (2-1-2027): رد التأمين والعربون فوق المحصّل يخضع لحد الاعتماد
-- الرد في حدود المحصّل فعلاً يمر كما كان. وما زاد عليه يُكتب على السند وفي سجل التدقيق، وإن تجاوز حد الاعتماد لزمه طلب معتمد.
-- «المحصّل» من كل عقود المستأجر نفسه في الوحدة نفسها (والحجز وحده بسنداته). سندات المخالصة لا تمر من هنا.
-- شغّله في SQL Editor بعد 071. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link) values
 ('txns','over','الزيادة على المحصّل','num',false,null,0,1000000000,null,null),
 ('apr','over','الزيادة على المحصّل','num',false,null,0,1000000000,null,null)
on conflict (col, path) do nothing;

-- المتاح للرد على عقد: المحصّل ناقص المردود والمخصوم، وناقص طلبات الرد التي لم يصدر سندها. null = لا عقد
create or replace function private.refund_ids(p_org uuid, p_lease text) returns text[]
language sql stable security definer set search_path = '' as $$
  select case when l.data ? 'bk' then array[l.id] else array(
      select q.id from public.records q where q.org_id = p_org and q.col = 'leases' and not q.data ? 'bk'
        and (q.id = l.id or (q.data->>'tenantId' = l.data->>'tenantId' and q.data->>'unitId' = l.data->>'unitId' and coalesce(q.data->>'void', '') in ('', 'false')))) end
  from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = p_lease
$$;
revoke execute on function private.refund_ids(uuid, text) from public, anon, authenticated;

create or replace function private.refund_avail(p_org uuid, p_lease text, p_cat text, p_skip text, p_apr text) returns numeric
language plpgsql stable security definer set search_path = '' as $$
declare ids text[] := private.refund_ids(p_org, p_lease); dep boolean := p_cat = 'رد تأمين'; v numeric;
begin
  if ids is null then return null; end if;
  if dep then
    -- كما في المخالصة (fin_held)، ومعه المخصوم من تأمين الحجز. والسند الجاري تعديله لا يُحسب على نفسه
    select coalesce(sum(private.fin_held(p_org, l.id, l.data) - coalesce(private.push_num(l.data->'bk'->'secCut'->>'amount'), 0)), 0) into v
      from public.records l where l.org_id = p_org and l.col = 'leases' and l.id = any(ids);
    v := v + coalesce((select sum(private.push_num(t.data->>'amount')) from public.records t where t.org_id = p_org and t.col = 'txns' and t.id = p_skip
        and t.data->>'kind' = 'out' and t.data->>'cat' = 'رد تأمين' and t.data->>'leaseId' = any(ids) and coalesce(t.data->>'void', '') in ('', 'false')), 0);
  else
    -- المدفوع مقدماً: كل ما دُفع. والعربون: دفعات الحجز، وفي العقد العادي سندات العربون وحدها
    select coalesce(sum(case when t.data->>'kind' = 'in' and (t.data->>'cat' in ('عربون حجز','باقي الحجز')
              or (t.data->>'cat' in ('إيجار','مستحقات إضافية') and (p_cat = 'رد مدفوع مقدماً' or l.data ? 'bk'))) then private.push_num(t.data->>'amount')
            when t.data->>'kind' = 'out' and t.data->>'cat' in ('رد عربون','رد مدفوع مقدماً') and t.id <> coalesce(p_skip, '') then -private.push_num(t.data->>'amount')
            else 0 end), 0) into v
      from public.records t join public.records l on l.org_id = t.org_id and l.col = 'leases' and l.id = t.data->>'leaseId'
      where t.org_id = p_org and t.col = 'txns' and t.data->>'leaseId' = any(ids) and coalesce(t.data->>'void', '') in ('', 'false');
  end if;
  return round(v - coalesce((select sum(private.push_num(a.data->>'amount')) from public.records a
      where a.org_id = p_org and a.col = 'apr' and a.id <> coalesce(p_apr, '') and a.data->>'leaseId' = any(ids)
        and case when dep then a.data->>'cat' = 'رد تأمين' else a.data->>'cat' in ('رد عربون','رد مدفوع مقدماً') end
        and (a.data->>'status' = 'pending' or (a.data->>'status' = 'approved' and not exists (select 1 from public.records t where t.org_id = p_org and t.col = 'txns' and t.data->>'apr' = a.id)))), 0), 3);
end $$;
revoke execute on function private.refund_avail(uuid, text, text, text, text) from public, anon, authenticated;

-- منع التجزئة: زيادات اليوم نفسه على عقود المستأجر نفسها (سندات بلا اعتماد وطلبات منتظرة)
create or replace function private.refund_day(p_org uuid, p_lease text, p_date text, p_skip text) returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(private.push_num(r.data->>'over')), 0) from public.records r
  where r.org_id = p_org and r.col in ('txns','apr') and r.id <> coalesce(p_skip, '') and r.data->>'leaseId' = any(private.refund_ids(p_org, p_lease))
    and coalesce(r.data->>'void', '') in ('', 'false') and not r.data ? 'demo'
    and case when r.col = 'apr' then r.data->>'status' = 'pending' else coalesce(r.data->>'apr', '') = '' end
    and (r.data->>'date' = p_date or case when pg_input_is_valid(coalesce(r.data->'created'->>'at', r.data->>'at'), 'timestamptz')
      then (coalesce(r.data->'created'->>'at', r.data->>'at')::timestamptz at time zone 'Asia/Kuwait')::date = (now() at time zone 'Asia/Kuwait')::date else false end)
$$;
revoke execute on function private.refund_day(uuid, text, text, text) from public, anon, authenticated;

-- للشاشة قبل الحفظ
create or replace function public.refund_check(p_org uuid, p_lease text, p_cat text, p_date text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when private.can_op(p_org, 'txns.create') then
    jsonb_build_object('avail', private.refund_avail(p_org, p_lease, p_cat, '', ''), 'day', private.refund_day(p_org, p_lease, p_date, '')) end
$$;
revoke execute on function public.refund_check(uuid, text, text, text) from public, anon;
grant execute on function public.refund_check(uuid, text, text, text) to authenticated;

create or replace function private.refund_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare nw jsonb := new.data; od jsonb; q jsonb; k text; av numeric; ov numeric := 0; lim numeric;
begin
  if jsonb_typeof(nw) is distinct from 'object' then return new; end if;
  if tg_op = 'UPDATE' then
    od := old.data;
    -- «الزيادة» يكتبها الخادم وحده
    nw := (nw - 'over') || case when od ? 'over' then jsonb_build_object('over', od->'over') else '{}' end;
    new.data := nw;
    if new.col = 'apr' or od ? 'demo' then return new; end if;
    if (select bool_and(nw->>f is not distinct from od->>f) from unnest('{kind,amount,cat,leaseId,apr,void}'::text[]) f) then return new; end if;
  elsif private.demo_new(new.org_id, nw) or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  else
    nw := nw - 'over'; new.data := nw;
  end if;
  if coalesce(nw->>'void', '') not in ('', 'false') or (new.col = 'txns' and nw->>'kind' is distinct from 'out')
     or coalesce(nw->>'cat', '') not in ('رد تأمين','رد عربون','رد مدفوع مقدماً') then
    new.data := nw - 'over'; return new; end if;
  perform pg_advisory_xact_lock(hashtextextended('refund:' || new.org_id::text || ':' || coalesce(nw->>'leaseId', ''), 0));
  k := case when new.col = 'txns' then coalesce(nw->>'apr', '') else '' end;
  if k <> '' then
    select r.data into q from public.records r where r.org_id = new.org_id and r.col = 'apr' and r.id = k;
    if q->>'leaseId' is distinct from nw->>'leaseId' then raise exception 'سند الصرف لا يطابق طلباً معتمداً' using errcode = '23514', detail = 'state'; end if;
    ov := coalesce(private.push_num(q->>'over'), 0);
  else
    av := private.refund_avail(new.org_id, nw->>'leaseId', nw->>'cat', case when new.col = 'txns' then new.id else '' end, case when new.col = 'apr' then new.id else '' end);
    -- رد بلا عقد مصروف عادي يحكمه spend_guard
    if av is null then new.data := nw - 'over'; return new; end if;
    ov := greatest(0, round(coalesce(private.push_num(nw->>'amount'), 0) - greatest(0, av), 3));
    if new.col = 'txns' and ov > 0 then
      select o.apr_limit into lim from public.organizations o where o.id = new.org_id;
      if lim is not null and ov + private.refund_day(new.org_id, nw->>'leaseId', nw->>'date', new.id) > lim then
        raise exception 'الرد يزيد على المحصّل فوق حد الاعتماد: يلزم طلب اعتماد' using errcode = '23514', detail = 'state'; end if;
    end if;
  end if;
  new.data := (nw - 'over') || case when ov > 0 then jsonb_build_object('over', ov) else '{}' end;
  if new.col = 'txns' and ov > 0 then
    insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'refund_over', 'txns', new.id,
      jsonb_build_object('no', nw->>'no', 'cat', nw->>'cat', 'amount', nw->>'amount', 'over', ov, 'leaseId', nw->>'leaseId', 'apr', k,
      -- بالخانات التي يعرضها سجل «حُفظ رغم التحذير» في الإعدادات
      'a', ov, 't', coalesce(nw->>'cat', '') || ' فوق المحصّل', 'name', coalesce((select r.data->>'name' from public.records r where r.org_id = new.org_id and r.col = 'tenants' and r.id = nw->>'tenantId'), ''),
      'u', 'الرد ' || coalesce(nw->>'amount', ''), 'by', coalesce((select p.full_name from public.profiles p where p.id = auth.uid()), '')));
  end if;
  return new;
end $$;
revoke execute on function private.refund_guard() from public, anon, authenticated;
drop trigger if exists a4_rec_refund on public.records;
create trigger a4_rec_refund before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col in ('txns','apr')) execute function private.refund_guard();

notify pgrst, 'reload schema';
select 'تم تطبيق ملف 072 بنجاح' as "النتيجة",
  (select count(*) from pg_trigger where tgname = 'a4_rec_refund') = 1 as "الحماية",
  (select count(*) from private.rec_fields where path = 'over' and col in ('txns','apr')) = 2 as "الخانات";
