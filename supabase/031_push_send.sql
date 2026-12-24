-- 031: إشعارات الأجهزة (بند 23): إيجار متأخر، عقد ينتهي، طلب صيانة جديد. تصل والموقع مغلق إلى من فعّلها من «حسابي».
-- يحتاج نشر دالة الخادم push (supabase/functions/push). بلا رسوم: pg_cron وpg_net من Supabase نفسه.
-- إضافة فقط، ويمكن إعادة تشغيله بلا ضرر. لإيقاف الإرسال وحده: select cron.unschedule('aqar-push');

-- قاعدة بلا هاتين الإضافتين (فحص محلي) يعمل فيها كل شيء إلا الإرسال نفسه
do $$ begin
  create extension if not exists pg_cron;
  create extension if not exists pg_net;
exception when others then raise notice 'pg_cron أو pg_net غير متاح: %', sqlerrm; end $$;

-- الجهاز مربوط بجلسته: من خرج أو أُخرج من جهاز لا تصله إشعارات عليه
alter table public.account_push add column if not exists session_id uuid;
alter table public.account_push alter column events set default array['late','end','mnt'];

-- المفاتيح تنشئها الدالة push أول مرة، ولا تُكتب في أي ملف
create table if not exists public.push_config (k text primary key, v text not null);
create table if not exists public.push_queue (
  id bigserial primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null, title text not null, body text, ref text not null,
  created_at timestamptz not null default now(), sent_at timestamptz,
  unique (user_id, ref));
create index if not exists push_queue_due on public.push_queue(id) where sent_at is null;
alter table public.push_config enable row level security;
alter table public.push_queue enable row level security;
revoke all on public.push_config, public.push_queue from public, anon, authenticated, service_role;
revoke all on sequence public.push_queue_id_seq from public, anon, authenticated, service_role;
insert into public.push_config values ('secret', encode(extensions.gen_random_bytes(32), 'hex')) on conflict do nothing;

create or replace function public.acc_push_subscribe(p_endpoint text, p_p256dh text, p_auth text, p_ua text) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  if coalesce(p_endpoint, '') !~ '^https://' or length(p_endpoint) > 1000 or coalesce(p_p256dh, '') = '' or length(p_p256dh) > 200 or coalesce(p_auth, '') = '' or length(p_auth) > 100
    then raise exception 'اشتراك غير صالح'; end if;
  -- الجهاز لآخر من دخل منه: يحتفظ باختياراته إن كان صاحبه، وإلا يبدأ بكل الأنواع
  insert into public.account_push as a (endpoint, user_id, p256dh, auth, ua, session_id) values (p_endpoint, me, p_p256dh, p_auth, left(p_ua, 300), acc_hooks.sid())
  on conflict (endpoint) do update set p256dh = excluded.p256dh, auth = excluded.auth, ua = excluded.ua, session_id = excluded.session_id,
    events = case when a.user_id = me then a.events else excluded.events end, user_id = me;
end $$;

-- ===== المتأخر على العقد: نفس حساب الموقع (leaseDue وarrears في app.js) لغير الحجوزات =====
create or replace function private.push_num(p text) returns numeric language sql immutable set search_path = '' as $$
  select case when p ~ '^\s*-?\d*\.?\d+\s*$' then round(p::numeric, 3) else 0 end $$;
create or replace function private.push_day(p text) returns date language sql immutable set search_path = '' as $$
  select case when p ~ '^\d{4}-\d\d-\d\d' and pg_input_is_valid(left(p, 10), 'date') then left(p, 10)::date end $$;
create or replace function private.push_dec(p_org uuid) returns int language sql stable set search_path = '' as $$
  select case coalesce(nullif(o.print_cfg->'loc'->>'cur', ''), 'KWD') when 'KWD' then 3 when 'BHD' then 3 when 'OMR' then 3 when 'JOD' then 3 when 'LYD' then 3 when 'TND' then 3 when 'IQD' then 0 when 'LBP' then 0 when 'SYP' then 0 when 'YER' then 0 when 'SOS' then 0 when 'DJF' then 0 when 'KMF' then 0 else 2 end
  from public.organizations o where o.id = p_org $$;

-- دفعات الإيجار المستحقة حتى يوم: مقدماً في أول كل فترة، مع الضريبة إن وُجدت
create or replace function private.push_charges(l jsonb, p_upto date, p_moved date, p_dec int) returns table(day date, amount numeric)
language sql immutable set search_path = '' as $$
  select c.d, private.push_num(l->>'rent') + case when private.push_num(l->'tax'->>'r') > 0 and c.d >= coalesce(private.push_day(l->'tax'->>'from'), c.s)
      then round(private.push_num(l->>'rent') * private.push_num(l->'tax'->>'r') / 100 + 0.000000001, p_dec) else 0 end
  from (select a.s, (a.s + make_interval(months => k * a.n))::date d
    from (select private.push_day(l->>'start') s, case l->>'per' when 'q' then 3 when 'h' then 6 when 'y' then 12 else 1 end n) a,
      lateral generate_series(0, least(599, ((extract(year from p_upto) - extract(year from a.s)) * 12 + extract(month from p_upto) - extract(month from a.s))::int / a.n)) k) c
  where c.d <= least(p_upto, coalesce(private.push_day(l->>'end'), p_upto)) and (p_moved is null or c.d < p_moved)
    and c.d >= coalesce(private.push_day(l->>'mgFrom'), c.d)
$$;

create or replace function private.push_paid(p_org uuid, p_lease text) returns numeric language sql stable set search_path = '' as $$
  select coalesce(sum(case when t.data->>'kind' = 'in' then 1 else -1 end * private.push_num(t.data->>'amount')), 0)
  from public.records t where t.org_id = p_org and t.col = 'txns' and t.data->>'leaseId' = p_lease and coalesce(t.data->>'void', '') in ('', 'false')
    and case when t.data->>'kind' = 'in' then t.data->>'cat' in ('إيجار','عربون حجز','باقي الحجز','مستحقات إضافية') else t.data->>'cat' = 'رد عربون' end
$$;

-- رصيد العقد القديم عند استبداله بعقد جديد (0.49.0): المدفوع مقدماً عليه يُحسب للجديد
create or replace function private.push_credit(p_org uuid, p_old text, p_moved date, p_dec int, p_deep int default 0) returns numeric
language plpgsql stable set search_path = '' as $$
declare o jsonb; b numeric;
begin
  select data into o from public.records where org_id = p_org and col = 'leases' and id = p_old;
  if o is null or p_deep > 20 then return 0; end if;
  b := coalesce((select sum(amount) from private.push_charges(o, private.push_day(o->'moved'->>'date') - 1, p_moved, p_dec)), 0)
    + private.push_extras(p_org, p_old, o, date '9999-01-01', p_moved, p_dec, p_deep) - private.push_paid(p_org, p_old);
  return greatest(0, -b);
end $$;
-- المستحقات الإضافية، وما نُقل من إدارة سابقة أو عقد سابق
create or replace function private.push_extras(p_org uuid, p_id text, l jsonb, p_upto date, p_moved date, p_dec int, p_deep int default 0) returns numeric
language plpgsql stable set search_path = '' as $$
declare s numeric := 0; o jsonb; today date := (now() at time zone 'Asia/Kuwait')::date;
begin
  if jsonb_typeof(l->'extras') = 'array' then
    select coalesce(sum(private.push_num(x->>'amount')), 0) into s from jsonb_array_elements(l->'extras') x
    where coalesce(x->>'void', '') in ('', 'false') and private.push_day(x->>'date') <= p_upto; end if;
  if coalesce(private.push_day(l->>'mgFrom'), private.push_day(l->>'start')) <= p_upto then
    s := s + greatest(0, private.push_num(l->>'prevDue')) - greatest(0, private.push_num(l->>'prevPaid')); end if;
  if coalesce(l->>'from', '') <> '' then
    select data into o from public.records where org_id = p_org and col = 'leases' and id = l->>'from';
    if o is not null and coalesce(o->>'void', '') in ('', 'false') and coalesce(o->'moved'->>'sw', '') not in ('', 'false') and o->'moved'->>'to' = p_id
       and private.push_day(o->'moved'->>'date') <= least(p_upto, today) then
      s := s - private.push_credit(p_org, l->>'from', p_moved, p_dec, p_deep + 1); end if;
  end if;
  return s;
end $$;

-- العقود التي عليها متأخر، وآخر يوم استحقاق لكل منها. p_from وp_to يحصران آخر استحقاق (للسرعة)
create or replace function private.push_late(p_org uuid, p_from date default null, p_to date default null)
returns table(lease text, prop text, unit text, due date, amount numeric)
language plpgsql stable set search_path = '' as $$
declare today date := (now() at time zone 'Asia/Kuwait')::date; dec int := private.push_dec(p_org);
begin
  return query
  with pp as (select r.id, private.push_day(r.data->'moved'->>'date') mv from public.records r where r.org_id = p_org and r.col = 'props' and coalesce(r.data->>'void', '') in ('', 'false')),
  ls as (select r.id, r.data d, u.id uid, pp.id pid, pp.mv from public.records r
      join public.records u on u.org_id = p_org and u.col = 'units' and u.id = r.data->>'unitId'
      join pp on pp.id = u.data->>'propId' and (pp.mv is null or pp.mv > today)
    where r.org_id = p_org and r.col = 'leases' and coalesce(r.data->>'void', '') in ('', 'false') and jsonb_typeof(r.data->'bk') is distinct from 'object'),
  ch as (select ls.*, c.last, c.total from ls cross join lateral (select max(x.day) last, coalesce(sum(x.amount), 0) total from private.push_charges(ls.d, today, ls.mv, dec) x) c
    where (p_from is null or c.last >= p_from) and (p_to is null or c.last <= p_to)),
  pd as (select t.data->>'leaseId' lid, sum(case when t.data->>'kind' = 'in' then 1 else -1 end * private.push_num(t.data->>'amount')) s
    from public.records t where t.org_id = p_org and t.col = 'txns' and coalesce(t.data->>'leaseId', '') <> '' and coalesce(t.data->>'void', '') in ('', 'false')
      and case when t.data->>'kind' = 'in' then t.data->>'cat' in ('إيجار','عربون حجز','باقي الحجز','مستحقات إضافية') else t.data->>'cat' = 'رد عربون' end group by 1),
  al as (select ch.id, ch.pid, ch.uid, ch.last, ch.total + private.push_extras(p_org, ch.id, ch.d, today, ch.mv, dec)
      + case when coalesce(ch.d->'moved'->>'sw', '') not in ('', 'false') and private.push_day(ch.d->'moved'->>'date') <= today
          and exists (select 1 from public.records n where n.org_id = p_org and n.col = 'leases' and n.id = ch.d->'moved'->>'to' and coalesce(n.data->>'void', '') in ('', 'false'))
        then private.push_credit(p_org, ch.id, ch.mv, dec) else 0 end - coalesce(pd.s, 0) amt
    from ch left join pd on pd.lid = ch.id)
  select al.id, al.pid, al.uid, al.last, round(al.amt, 3) from al where al.amt > 0.5 / 10 ^ dec;
end $$;

-- ===== من يصله ماذا =====
-- أعضاء المنشأة الذين فعّلوا هذا النوع على جهاز ما زال داخلاً. الحارس: المتأخر في عقاراته فقط. فني الصيانة: الصيانة فقط
create or replace function private.push_to(p_org uuid, p_kind text) returns table(user_id uuid, props text[], org_name text)
language sql stable set search_path = '' as $$
  select m.user_id, case when m.role = 'guard' then m.prop_ids::text[] end,
    case when (select count(*) from public.memberships x where x.user_id = m.user_id and x.active) > 1 then o.name end
  from public.memberships m join public.organizations o on o.id = m.org_id and o.status <> 'suspended'
  where m.org_id = p_org and m.active
    and (m.role in ('manager','accountant','viewer') or (m.role = 'guard' and p_kind = 'late') or (m.role = 'maint' and p_kind = 'mnt'))
    and exists (select 1 from public.account_push a join auth.sessions s on s.id = a.session_id where a.user_id = m.user_id and p_kind = any(a.events))
$$;
create or replace function private.push_unit(p_org uuid, p_unit text, p_prop text) returns text language sql stable set search_path = '' as $$
  select left(concat_ws(' ', (select r.data->>'name' from public.records r where r.org_id = p_org and r.col = 'props' and r.id = p_prop),
    (select 'وحدة ' || (r.data->>'no') from public.records r where r.org_id = p_org and r.col = 'units' and r.id = p_unit)), 80) $$;
-- العدد بصيغته: الواحد والاثنان بلا رقم
create or replace function private.push_cnt(n int, one text, two text, few text, many text) returns text language sql immutable set search_path = '' as $$
  select case when n = 1 then one when n = 2 then two when n % 100 between 3 and 10 then n || ' ' || few else n || ' ' || many end $$;

-- مرة كل يوم: المتأخر بعد 3 أيام من الاستحقاق، والعقد قبل نهايته بشهر ثم بأسبوع. كل عقد يُذكر مرة واحدة لكل موعد
-- النص بلا مبلغ ولا اسم مستأجر، لأنه يظهر على شاشة الجهاز المقفلة
create or replace function private.push_daily() returns void language plpgsql security definer set search_path = '' as $$
declare g record; today date := (now() at time zone 'Asia/Kuwait')::date;
begin
  for g in select distinct m.org_id org from public.memberships m join public.account_push a on a.user_id = m.user_id where m.active loop
    begin
      with x as materialized (select l.lease || ':' || l.due k, l.prop, private.push_unit(g.org, l.unit, l.prop) t from private.push_late(g.org, today - 9, today - 3) l where l.due is not null),
      y as (select u.user_id, u.org_name, x.k, x.t from private.push_to(g.org, 'late') u join x on u.props is null or x.prop = any(u.props)
        where not exists (select 1 from public.push_queue q where q.user_id = u.user_id and q.ref = 'late:' || x.k)),
      z as (select y.user_id, y.org_name, count(*)::int n, (array_agg(y.t order by y.t))[1:3] ts, min(y.k) k from y group by 1, 2),
      -- صفوف «مرسلة» لكل عقد حتى لا يتكرر، وصف واحد يُرسل
      i as (insert into public.push_queue(user_id, kind, title, ref, sent_at) select y.user_id, 'late', '', 'late:' || y.k, now() from y on conflict do nothing)
      insert into public.push_queue(user_id, kind, title, body, ref)
      select z.user_id, 'late', 'إيجار متأخر: ' || private.push_cnt(z.n, 'عقد واحد', 'عقدان', 'عقود', 'عقداً') || coalesce(' · ' || z.org_name, ''),
        array_to_string(z.ts, '، ') || case when z.n > 3 then ' و' || (z.n - 3) || ' غيرها' else '' end, 'day:late:' || g.org || ':' || today from z on conflict do nothing;

      with x as materialized (select r.id || ':' || (r.data->>'end') || case when e.d - today <= 7 then ':7' else ':30' end k, private.push_unit(g.org, r.data->>'unitId', u.data->>'propId') t
        from public.records r cross join lateral (select private.push_day(r.data->>'end') d) e
        join public.records u on u.org_id = g.org and u.col = 'units' and u.id = r.data->>'unitId'
        join public.records p on p.org_id = g.org and p.col = 'props' and p.id = u.data->>'propId' and coalesce(p.data->>'void', '') in ('', 'false') and coalesce(private.push_day(p.data->'moved'->>'date'), today + 1) > today
        where r.org_id = g.org and r.col = 'leases' and coalesce(r.data->>'void', '') in ('', 'false') and jsonb_typeof(r.data->'bk') is distinct from 'object'
          and coalesce(r.data->'moved'->>'sw', '') in ('', 'false') and (e.d between today and today + 7 or e.d between today + 24 and today + 30)),
      y as (select u.user_id, u.org_name, x.k, x.t from private.push_to(g.org, 'end') u cross join x
        where not exists (select 1 from public.push_queue q where q.user_id = u.user_id and q.ref = 'end:' || x.k)),
      z as (select y.user_id, y.org_name, count(*)::int n, (array_agg(y.t order by y.t))[1:3] ts from y group by 1, 2),
      i as (insert into public.push_queue(user_id, kind, title, ref, sent_at) select y.user_id, 'end', '', 'end:' || y.k, now() from y on conflict do nothing)
      insert into public.push_queue(user_id, kind, title, body, ref)
      select z.user_id, 'end', 'ينتهي قريباً: ' || private.push_cnt(z.n, 'عقد واحد', 'عقدان', 'عقود', 'عقداً') || coalesce(' · ' || z.org_name, ''),
        array_to_string(z.ts, '، ') || case when z.n > 3 then ' و' || (z.n - 3) || ' غيرها' else '' end, 'day:end:' || g.org || ':' || today from z on conflict do nothing;
    exception when others then raise warning 'push_daily %: %', g.org, sqlerrm; end;
  end loop;
end $$;

-- طلب صيانة جديد: فوراً لغير من سجّله. وأي خطأ هنا لا يوقف الحفظ
create or replace function private.push_maint() returns trigger language plpgsql security definer set search_path = '' as $$
declare g record;
begin
  if not exists (select 1 from n where n.col = 'maint') then return null; end if;
  begin
    for g in select n.org_id org, count(*)::int c, min(n.id) id, left(min(n.data->>'title'), 80) title, min(n.data->>'unitId') uid, min(n.prop_id) pid
      from n where n.col = 'maint' and coalesce(n.data->>'status', '') <> 'done' and coalesce(n.data->>'void', '') in ('', 'false') group by 1 loop
      insert into public.push_queue(user_id, kind, title, body, ref)
      select u.user_id, 'mnt', case when g.c = 1 then 'طلب صيانة جديد' else 'صيانة: ' || private.push_cnt(g.c, '', 'طلبان جديدان', 'طلبات جديدة', 'طلباً جديداً') end || coalesce(' · ' || u.org_name, ''),
        case when g.c = 1 then concat_ws(' · ', nullif(g.title, ''), nullif(private.push_unit(g.org, g.uid, g.pid), '')) else '' end, 'mnt:' || g.org || ':' || g.id
      from private.push_to(g.org, 'mnt') u where u.user_id is distinct from auth.uid() on conflict do nothing;
    end loop;
  exception when others then raise warning 'push_maint: %', sqlerrm; end;
  return null;
end $$;
drop trigger if exists push_maint_t on public.records;
create trigger push_maint_t after insert on public.records referencing new table as n for each statement execute function private.push_maint();

-- ===== الإرسال =====
-- وقت الهدوء بتوقيت الكويت: ما يصل خلاله ينتظر نهايته
create or replace function private.push_quiet(p_user uuid) returns boolean language sql stable set search_path = '' as $$
  select coalesce((select case when q.quiet_from < q.quiet_to then t.m >= q.quiet_from and t.m < q.quiet_to else t.m >= q.quiet_from or t.m < q.quiet_to end
    from public.account_profile q, (select (extract(hour from now() at time zone 'Asia/Kuwait') * 60 + extract(minute from now() at time zone 'Asia/Kuwait'))::int m) t
    where q.user_id = p_user and q.quiet_from is not null and q.quiet_to is not null), false) $$;

-- كل 5 دقائق: اليومي بعد التاسعة صباحاً، ثم إيقاظ دالة الإرسال إن وُجد ما يُرسل
create or replace function private.push_run() returns void language plpgsql security definer set search_path = '' as $$
declare t timestamp := now() at time zone 'Asia/Kuwait'; url text; sec text;
begin
  if not exists (select 1 from public.account_push) then return; end if;
  if extract(hour from t) >= 9 and extract(hour from t) < 21 and coalesce((select c.v from public.push_config c where c.k = 'daily'), '') <> t::date::text then
    insert into public.push_config values ('daily', t::date::text) on conflict (k) do update set v = excluded.v;
    perform private.push_daily();
    delete from public.push_queue where created_at < now() - interval '90 days';
  end if;
  update public.push_queue set sent_at = now() where sent_at is null and created_at < now() - interval '24 hours';
  if not exists (select 1 from public.push_queue q where q.sent_at is null and not private.push_quiet(q.user_id)) then return; end if;
  select c.v into url from public.push_config c where c.k = 'url'; select c.v into sec from public.push_config c where c.k = 'secret';
  if url is null then return; end if;
  execute 'select net.http_post(url := $1, headers := $2, body := $3)' using url, jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', sec), '{"action":"send"}'::jsonb;
end $$;

-- هل الإرسال مجهّز في هذه القاعدة؟ وبدونه لا يظهر قسم «إشعارات الجهاز» في «حسابي»
create or replace function public.acc_push_ready() returns boolean language sql stable security definer set search_path = '' as $$
  select count(*) = 2 from pg_extension where extname in ('pg_cron', 'pg_net') $$;
revoke all on function public.acc_push_ready() from public, anon;
grant execute on function public.acc_push_ready() to authenticated;
-- ما يلي للدالة push وحدها (مفتاح الخدمة)
create or replace function public.push_keys(p_url text default null, p_public text default null, p_private text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if p_public is not null and p_private is not null then
    insert into public.push_config values ('vapid', jsonb_build_object('pub', p_public, 'prv', p_private)::text) on conflict (k) do nothing; end if;
  if p_url ~ '^https://' then insert into public.push_config values ('url', p_url) on conflict (k) do update set v = excluded.v where push_config.v <> excluded.v; end if;
  return (select c.v::jsonb from public.push_config c where c.k = 'vapid');
end $$;
create or replace function public.push_take(p_secret text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  if not exists (select 1 from public.push_config c where c.k = 'secret' and c.v = p_secret) then raise exception 'denied' using errcode = '42501'; end if;
  with d as (select q.id from public.push_queue q where q.sent_at is null and not private.push_quiet(q.user_id) order by q.id limit 200 for update skip locked),
  u as (update public.push_queue q set sent_at = now() from d where q.id = d.id returning q.*)
  select jsonb_agg(jsonb_build_object('endpoint', a.endpoint, 'p256dh', a.p256dh, 'auth', a.auth, 'title', u.title, 'body', u.body, 'tag', u.kind)) into r
  from u join public.account_push a on a.user_id = u.user_id and u.kind = any(a.events) join auth.sessions s on s.id = a.session_id;
  return coalesce(r, '[]'::jsonb);
end $$;
create or replace function public.push_dead(p_endpoints text[]) returns void language sql security definer set search_path = '' as $$
  delete from public.account_push where endpoint = any(p_endpoints) $$;

do $$ declare f regprocedure; begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace s on s.oid = p.pronamespace
    where (s.nspname = 'private' and p.proname like 'push\_%') or (s.nspname = 'public' and p.proname in ('push_keys','push_take','push_dead')) loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    if f::text ~ '^(public\.)?push_(keys|take|dead)\(' then execute format('grant execute on function %s to service_role', f); end if;
  end loop;
end $$;

do $$ begin
  perform 1 from pg_extension where extname = 'pg_cron';
  if found then execute $c$select cron.schedule('aqar-push', '*/5 * * * *', 'select private.push_run()')$c$; end if;
end $$;
notify pgrst, 'reload schema';
