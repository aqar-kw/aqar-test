-- فحص 058 على قاعدة محلية (ليس على قاعدة الموقع). كل سطر يجب أن يبدأ بـ ok
begin;
create or replace function pg_temp.chk(n text, v boolean) returns void language plpgsql as $$ begin raise notice '% %', case when v then 'ok  ' else 'FAIL' end, n; end $$;
create or replace function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlerrm; end $$;
\set o '''fa000000-0000-0000-0000-000000000057'''
insert into public.organizations(id, name, status) values (:o, 'منشأة', 'active');
insert into auth.users(id, email) values ('f5700000-0000-0000-0000-000000000001', 'p57@x.t'), ('f5700000-0000-0000-0000-000000000002', 'q57@x.t');
insert into public.profiles(id, full_name) values ('f5700000-0000-0000-0000-000000000001', 'المدير'), ('f5700000-0000-0000-0000-000000000002', 'محاسب') on conflict (id) do update set full_name = excluded.full_name;
insert into public.memberships(org_id, user_id, role, all_props) values (:o, 'f5700000-0000-0000-0000-000000000001', 'manager', true), (:o, 'f5700000-0000-0000-0000-000000000002', 'accountant', true);
create or replace function pg_temp.me(n text) returns void language sql as $$ select set_config('request.jwt.claim.sub', 'f5700000-0000-0000-0000-00000000000' || n, true), set_config('request.jwt.claims', '{"sub":"f5700000-0000-0000-0000-00000000000' || n || '","role":"authenticated"}', true) $$;
create or replace function pg_temp.add(c text, i text, j jsonb) returns text language sql as $$ select pg_temp.err(format('insert into public.records(org_id, col, id, data) values (%L, %L, %L, %L)', 'fa000000-0000-0000-0000-000000000057', c, i, j || jsonb_build_object('id', i))) $$;
create or replace function pg_temp.up(c text, i text, j jsonb) returns text language sql as $$ select pg_temp.err(format('update public.records set data = data || %L where org_id = %L and col = %L and id = %L', j, 'fa000000-0000-0000-0000-000000000057', c, i)) $$;
create or replace function pg_temp.d(c text, i text) returns jsonb language sql security definer as $$ select data from public.records where org_id = 'fa000000-0000-0000-0000-000000000057' and col = c and id = i $$;

select pg_temp.me('1');
set local role authenticated;
select 'seed', concat(
  pg_temp.add('props', 'p', '{"name":"عمارة","ptype":"inv","area":"حولي"}'), pg_temp.add('units', 'u1', '{"no":"1","propId":"p"}'), pg_temp.add('tenants', 't', '{"name":"سالم"}'),
  pg_temp.add('leases', 'L1', '{"no":"ع ?/2026","unitId":"u1","tenantId":"t","start":"2026-10-01","end":"2026-12-20","per":"m","rent":300,"pro":1,"ntc":10,"evicted":{"date":"2026-12-20","nd":"2026-12-15","oe":"2027-09-30"}}'));
reset role;
-- عقد موقّع: القفل قائم
insert into public.records(org_id, col, id, data) values (:o, 'docs', 'sg-1', '{"id":"sg-1","no":"م 9/2026","ref":"L1","src":"l","type":"contract","title":"عقد","date":"2026-10-01","code":"VRF-9","paras":[],"signs":[],"signed":{"at":"2026-10-01"}}');
create temp table k(p jsonb); grant all on k to public;
-- المتأخر 793.548 وشهر يناير 300 لعدم الإبلاغ، بلا تأمين
insert into k select jsonb_build_object('id', 'fin-0058', 'util', 0, 'method', 'نقدي', 'refund', 0, 'remain', 1093.548, 'ntc', 300, 'nd', '2026-12-15', 'prefix', '{"in":"ق","out":"ص"}'::jsonb,
  'damages', '[]'::jsonb, 'leases', '[{"id":"L1","bal":793.548,"held":0,"paid":0}]'::jsonb, 'vouchers', '[]'::jsonb,
  'doc', jsonb_build_object('id', 'doc-0058', 'no', 'م 1/2026', 'title', 'إقرار', 'date', '2026-12-29', 'code', 'VRF-2', 'paras', '[]'::jsonb, 'signs', '[]'::jsonb, 'files', '[]'::jsonb));
create or replace function pg_temp.go(j jsonb) returns text language sql as $$ select pg_temp.err(format('select public.settle_lease(%L, %L, %L)', 'fa000000-0000-0000-0000-000000000057', 'L1', j)) $$;
select pg_temp.me('2'); set local role authenticated;
select pg_temp.chk('المحاسب لا يغيّر حساب آخر شهر', pg_temp.up('leases', 'L1', '{"pro":0}') <> '');
select pg_temp.chk('ولا يُعفي', pg_temp.up('leases', 'L1', '{"ho":{"fin":{"ntcw":"x"}}}') like '%للمدير%');
select pg_temp.chk('ويحفظ تاريخ الإبلاغ', pg_temp.up('leases', 'L1', '{"ho":{"fin":{"nd":"2026-12-15"}}}') = '');
select pg_temp.me('1');
select pg_temp.chk('المدير يغيّر حساب آخر شهر على عقد موقّع', pg_temp.up('leases', 'L1', '{"pro":0}') = '' and pg_temp.up('leases', 'L1', '{"pro":1}') = '');
select pg_temp.chk('وبقية بنوده مقفلة', pg_temp.up('leases', 'L1', '{"rent":1}') like '%موقّع ومقفل%');
create or replace function pg_temp.fix(j jsonb) returns text language sql as $$ select pg_temp.err(format('select public.evict_fix(%L, %L, %L)', 'fa000000-0000-0000-0000-000000000057', 'L1', j)) $$;
select pg_temp.me('2');
select pg_temp.chk('المحاسب لا يعدّل الإخلاء', pg_temp.fix('{"date":"2026-12-25","reason":"x"}') like '%المدير فقط%');
select pg_temp.me('1');
select pg_temp.chk('بلا سبب يُرفض', pg_temp.fix('{"date":"2026-12-25"}') like '%السبب%');
select pg_temp.chk('المدير يغيّر التاريخ', pg_temp.fix('{"date":"2026-12-25","reason":"تأخر"}') = '' and pg_temp.d('leases', 'L1')->>'end' = '2026-12-25' and pg_temp.d('leases', 'L1')->'evicted'->>'oe' = '2027-09-30');
select pg_temp.chk('ويلغيه فتعود النهاية', pg_temp.fix('{"date":"","reason":"باقٍ"}') = '' and pg_temp.d('leases', 'L1')->>'end' = '2027-09-30' and not pg_temp.d('leases', 'L1') ? 'evicted');
select pg_temp.chk('ثم يُخلى من جديد', pg_temp.up('leases', 'L1', '{"end":"2026-12-20","evicted":{"date":"2026-12-20","nd":"2026-12-15","oe":"2027-09-30"}}') = '');
select pg_temp.chk('إسقاط الشهر بلا سبب يُرفض', pg_temp.go(p || '{"ntc":0,"remain":793.548}') like '%شهر عدم الإبلاغ%') from k;
select pg_temp.chk('شهر على من أبلغ في موعده يُرفض', pg_temp.go(p || '{"nd":"2026-12-10"}') like '%شهر عدم الإبلاغ%') from k;
select pg_temp.chk('المدير يعتمد بالشهر', pg_temp.go(p) = '') from k;
select pg_temp.chk('الشهر مستحق على العقد', (select count(*) = 1 from jsonb_array_elements(pg_temp.d('leases', 'L1')->'extras') e where e->>'desc' like 'إيجار شهر 1-2027%' and (e->>'amount')::numeric = 300));
select pg_temp.chk('المخالصة تحمله', (pg_temp.d('leases', 'L1')->'fin') @> '{"ntcAmt":300,"nd":"2026-12-15","remain":1093.548}');
select pg_temp.chk('الإلغاء يعيد تاريخ الإبلاغ', pg_temp.err($$select public.settle_cancel('fa000000-0000-0000-0000-000000000057', 'L1', 'تجربة')$$) = '' and pg_temp.d('leases', 'L1')->'ho'->'fin'->>'nd' = '2026-12-15');
select pg_temp.chk('الإعفاء بسبب يُقبل', pg_temp.go(replace(p::text, '0058', '0059')::jsonb || '{"ntc":0,"remain":793.548,"ntcw":"اتفاق"}') = '') from k;
select pg_temp.chk('والسبب محفوظ', pg_temp.d('leases', 'L1')->'fin'->>'ntcw' = 'اتفاق' and not (pg_temp.d('leases', 'L1')->'fin') ? 'ntcAmt');
-- 059: الاعتماد قبل يوم الإخلاء
select pg_temp.chk('يُلغي ثم يسجّل إخلاءً قادماً', pg_temp.err($$select public.settle_cancel('fa000000-0000-0000-0000-000000000057', 'L1', 'تجربة')$$) = ''
  and pg_temp.fix(jsonb_build_object('date', to_char((now() + interval '20 days')::date, 'YYYY-MM-DD'), 'reason', 'موعد قادم')) = '');
select pg_temp.chk('المدير يعتمد قبل يوم الإخلاء', pg_temp.go(replace(p::text, '0058', '0060')::jsonb || '{"ntc":0,"remain":793.548,"ntcw":"اتفاق"}') = '') from k;
select pg_temp.chk('المخالصة تحمل التاريخ القادم', (pg_temp.d('leases', 'L1')->'fin'->>'exit')::date > current_date);
reset role;
select pg_temp.chk('لا مخالفات في المخطط', not exists (select 1 from private.rec_find((select array_agg(r) from public.records r where r.org_id = :o))));
rollback;
