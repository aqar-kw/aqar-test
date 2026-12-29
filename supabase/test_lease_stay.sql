-- فحص 052 على قاعدة محلية (ليس على قاعدة الموقع). كل سطر يجب أن يبدأ بـ ok
begin;
create or replace function pg_temp.chk(n text, v boolean) returns void language plpgsql as $$ begin raise notice '% %', case when v then 'ok  ' else 'FAIL' end, n; end $$;
create or replace function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlstate; end $$;
create temp view k as select (now() at time zone 'Asia/Kuwait')::date t;
\set o '''fa000000-0000-0000-0000-000000000052'''
insert into public.organizations(id, name, status) values (:o, 'منشأة', 'active');
insert into auth.users(id, email) values ('f5200000-0000-0000-0000-000000000001', 'p52@x.t');
insert into public.profiles(id, full_name) values ('f5200000-0000-0000-0000-000000000001', 'م') on conflict do nothing;
insert into public.memberships(org_id, user_id, role, all_props) values (:o, 'f5200000-0000-0000-0000-000000000001', 'manager', true);
select set_config('request.jwt.claim.sub', 'f5200000-0000-0000-0000-000000000001', true), set_config('request.jwt.claims', '{"sub":"f5200000-0000-0000-0000-000000000001"}', true);
grant select on k to public;
-- عقد بدأ قبل 6 شهور وانتهى قبل 90 يوماً
create or replace function pg_temp.add(c text, i text, j jsonb) returns void language sql as $$ insert into public.records(org_id, col, id, data) values ('fa000000-0000-0000-0000-000000000052', c, i, j) on conflict (org_id, col, id) do update set data = excluded.data $$;
create or replace function pg_temp.le(i text) returns text language sql security definer as $$ select private.lease_end(org_id, id, data) from public.records where org_id = 'fa000000-0000-0000-0000-000000000052' and col = 'leases' and id = i $$;
create or replace function pg_temp.ls(i text, u text, tn text, x jsonb) returns text language sql as $$ select pg_temp.err(format('select pg_temp.add(%L, %L, %L)', 'leases', i, jsonb_build_object('id', i, 'unitId', u, 'tenantId', tn, 'rent', 300) || x)) $$;
set local session_replication_role = replica;
select pg_temp.add('props', 'p', '{"name":"عمارة"}');
select pg_temp.add('units', 'u' || n, jsonb_build_object('no', n, 'propId', 'p')) from generate_series(1, 9) n;
select pg_temp.add('units', 'u8', '{"no":"8","propId":"p","split":true}'), pg_temp.add('units', 'u8a', '{"no":"8أ","propId":"p","parentId":"u8"}');
select pg_temp.add('tenants', 't' || n, jsonb_build_object('name', 'م' || n)) from generate_series(1, 9) n;
select pg_temp.ls('L' || n, 'u' || n, 't' || n, jsonb_build_object('start', t - 180, 'end', t - 90)) from k, generate_series(1, 7) n;
select pg_temp.ls('L8', 'u8a', 't8', jsonb_build_object('start', t - 180, 'end', t - 90)) from k;
select pg_temp.ls('L9', 'u9', 't9', jsonb_build_object('start', t - 180, 'end', t - 90, 'bk', '{}'::jsonb)) from k;
set local session_replication_role = origin;
set local role authenticated;

select pg_temp.chk('باقٍ: مفتوح النهاية', pg_temp.le('L1') = '9999-12-31');
select pg_temp.chk('الحجز لا يتأثر', pg_temp.le('L9') = (t - 90)::text) from k;
select pg_temp.chk('تأجير لغيره يُرفض', pg_temp.ls('N1', 'u1', 't2', jsonb_build_object('start', t, 'end', t + 300)) = '23P01') from k;
select pg_temp.chk('حجز على وحدة فيها مستأجر باقٍ يُرفض', pg_temp.ls('N1', 'u1', '', jsonb_build_object('start', t, 'end', t + 3, 'bk', '{}'::jsonb)) = '23P01') from k;
select pg_temp.chk('الشقة الأم وفيها فرعية باقٍ مستأجرها', pg_temp.ls('N8', 'u8', 't2', jsonb_build_object('start', t, 'end', t + 300)) = '23P01') from k;
select pg_temp.chk('تجديد للمستأجر نفسه', pg_temp.ls('N2', 'u2', 't2', jsonb_build_object('start', t - 89, 'end', t + 300)) = '') from k;
select pg_temp.chk('بعد التجديد: القديم ينتهي بيوم قبل الجديد', pg_temp.le('L2') = (t - 90)::text) from k;
select pg_temp.chk('تجديد ببداية متأخرة يبقي ما قبلها على القديم', pg_temp.ls('N3', 'u3', 't3', jsonb_build_object('start', t - 10, 'end', t + 300, 'from', 'L3')) = '' and pg_temp.le('L3') = (t - 11)::text) from k;
select pg_temp.chk('تسجيل التسليم المتأخر يُقبل', pg_temp.ls('L4', 'u4', 't4', jsonb_build_object('start', t - 180, 'end', t - 90, 'evicted', jsonb_build_object('date', t - 20))) = '' and pg_temp.le('L4') = (t - 21)::text) from k;
select pg_temp.chk('بعد التسليم: تأجير يبدأ قبله يُرفض', pg_temp.ls('N4', 'u4', 't1', jsonb_build_object('start', t - 25, 'end', t + 300)) = '23P01') from k;
select pg_temp.chk('بعد التسليم: تأجير لغيره يُقبل', pg_temp.ls('N4', 'u4', 't1', jsonb_build_object('start', t - 20, 'end', t + 300)) = '') from k;
select pg_temp.chk('تسليم اليوم: الوحدة تُؤجَّر اليوم نفسه', pg_temp.ls('L6', 'u6', 't6', jsonb_build_object('start', t - 180, 'end', t - 90, 'evicted', jsonb_build_object('date', t))) = '' and pg_temp.ls('N6', 'u6', 't1', jsonb_build_object('start', t, 'end', t + 300)) = '') from k;
select pg_temp.chk('تسليم في يوم النهاية', pg_temp.ls('L5', 'u5', 't5', jsonb_build_object('start', t - 180, 'end', t - 90, 'evicted', jsonb_build_object('date', t - 90))) = '' and pg_temp.le('L5') = (t - 90)::text) from k;
select pg_temp.chk('وبعده التأجير يُقبل', pg_temp.ls('N5', 'u5', 't1', jsonb_build_object('start', t - 89, 'end', t + 300)) = '') from k;
reset role;
select pg_temp.chk('نقل العقار يشمل عقد الباقي دون المسلَّم', array(select id from private.xfer_leases(:o, 'p', t::text) order by 1) = array['L1','L7','L8','N2','N3','N4','N5','N6']) from k;

reset role;
-- الاستحقاق بتواريخ ثابتة: 300 شهرياً، انتهى 30-09، حتى 29-12
create or replace function pg_temp.c(l jsonb, u date, e date) returns text language sql as $$ select count(*) || '/' || trim_scale(coalesce(sum(amount), 0)) from private.push_charges(l, u, null, 3, e) $$;
create temp view m as select '{"start":"2025-10-01","end":"2026-09-30","rent":300}'::jsonb j;
select pg_temp.chk('شهري: 12 شهراً ثم 3 بعد النهاية', pg_temp.c(j, '2026-12-29', '9999-12-31') = '15/4500') from m;
select pg_temp.chk('شهري سُلّم 15-11: شهران بعد النهاية', pg_temp.c(j, '2026-12-29', '2026-11-15') = '14/4200') from m;
select pg_temp.chk('بلا تسليم متأخر: كما كان', pg_temp.c(j, '2026-12-29', '2026-09-30') = '12/3600') from m;
select pg_temp.chk('ربعي 900: نصيب الشهر 300', pg_temp.c(j || '{"per":"q","rent":900}', '2026-12-29', '9999-12-31') = '7/4500') from m;
select pg_temp.chk('سنوي 3600: نصيب الشهر 300', pg_temp.c(j || '{"per":"y","rent":3600}', '2026-12-29', '9999-12-31') = '4/4500') from m;
select pg_temp.chk('ربعي ينتهي وسط الربع: لا يتكرر شهر مدفوع', pg_temp.c(j || '{"per":"q","rent":900,"end":"2026-07-31"}', '2026-10-29', '9999-12-31') = '5/3900') from m;
select pg_temp.chk('ضريبة 5', pg_temp.c(j || '{"tax":{"r":5}}', '2026-10-29', '9999-12-31') = '13/4095') from m;
select pg_temp.chk('المتأخر يعد شهور ما بعد النهاية، ولا يعدها بعد التسليم', (select amount from private.push_late(:o) where lease = 'L7') = (select sum(x.amount) from private.push_charges(jsonb_build_object('start', t - 180, 'rent', 300), t, null, 3) x)) from k;
select pg_temp.chk('المسلَّم أقل من الباقي', (select amount from private.push_late(:o) where lease = 'L5') < (select amount from private.push_late(:o) where lease = 'L7'));
rollback;
