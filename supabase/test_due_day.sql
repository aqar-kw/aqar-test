-- فحص 055 على قاعدة محلية (ليس على قاعدة الموقع). كل سطر يجب أن يبدأ بـ ok
begin;
create or replace function pg_temp.chk(n text, v boolean) returns void language plpgsql as $$ begin raise notice '% %', case when v then 'ok  ' else 'FAIL' end, n; end $$;
create or replace function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlerrm; end $$;
create temp view k as select (now() at time zone 'Asia/Kuwait')::date t; grant select on k to public;
\set o '''fa000000-0000-0000-0000-000000000055'''
insert into public.organizations(id, name, status) values (:o, 'منشأة', 'active');
insert into auth.users(id, email) values ('f5500000-0000-0000-0000-000000000001', 'p55@x.t'), ('f5500000-0000-0000-0000-000000000002', 'q55@x.t');
insert into public.profiles(id, full_name) values ('f5500000-0000-0000-0000-000000000001', 'المدير'), ('f5500000-0000-0000-0000-000000000002', 'محاسب') on conflict (id) do update set full_name = excluded.full_name;
insert into public.memberships(org_id, user_id, role, all_props) values (:o, 'f5500000-0000-0000-0000-000000000001', 'manager', true), (:o, 'f5500000-0000-0000-0000-000000000002', 'accountant', true);
create or replace function pg_temp.me(n text) returns void language sql as $$ select set_config('request.jwt.claim.sub', 'f5500000-0000-0000-0000-00000000000' || n, true), set_config('request.jwt.claims', '{"sub":"f5500000-0000-0000-0000-00000000000' || n || '"}', true) $$;
create or replace function pg_temp.add(c text, i text, j jsonb) returns void language sql as $$ insert into public.records(org_id, col, id, data) values ('fa000000-0000-0000-0000-000000000055', c, i, j || jsonb_build_object('id', i)) $$;
create or replace function pg_temp.up(i text, j jsonb) returns text language sql as $$ select pg_temp.err(format('update public.records set data = data || %L, rev = rev where org_id = %L and id = %L', j, 'fa000000-0000-0000-0000-000000000055', i)) $$;
create or replace function pg_temp.amt(i text) returns numeric language sql security definer as $$ select coalesce((select amount from private.push_late('fa000000-0000-0000-0000-000000000055') where lease = i), 0) $$;

-- المواعيد (كما في tools/test-due.mjs)
select pg_temp.chk('يوم ' || x.n || ' من ' || x.d || ' هو ' || x.w, private.due_day(x.d, x.n) = x.w) from (values (date '2027-01-01', 5, date '2027-01-05'), ('2027-01-15', 5, '2027-02-05'), ('2027-01-31', 31, '2027-01-31'), ('2027-02-28', 31, '2027-02-28'), ('2028-02-01', 31, '2028-02-29'), ('2027-12-31', 5, '2028-01-05'), ('2027-01-15', 0, '2027-01-15')) x(d, n, w);
select pg_temp.chk('فبراير لعقد يبدأ 31 بمهلة 5', private.due_last('2027-02-28', '{"d":0,"g":5}') = '2027-03-05' and private.due_last('2028-02-29', '{"d":0,"g":5}') = '2028-03-05');
select pg_temp.chk('ما على العقد يغلب المكتب ولو صفراً', private.lease_pay('{"pay":{"d":0}}', '{"d":5,"g":5}') = '{"d":0,"g":5}');

-- المتأخر: بدأ قبل 4 أيام
select pg_temp.me('1');
insert into public.records(org_id, col, id, data) select :o, 'props', 'p', '{"id":"p","name":"عمارة"}';
insert into public.records(org_id, col, id, data) select :o, 'units', 'u' || n, jsonb_build_object('id', 'u' || n, 'no', n::text, 'propId', 'p') from generate_series(1, 9) n;
insert into public.records(org_id, col, id, data) values (:o, 'tenants', 't', '{"id":"t","name":"م"}');
set local session_replication_role = replica;
select pg_temp.add('leases', 'L' || n, jsonb_build_object('unitId', 'u' || n, 'tenantId', 't', 'start', t - 4, 'end', t + 360, 'per', 'm', 'rent', 300) || x) from k, (values (1, '{}'::jsonb), (2, '{"pay":{"d":0,"g":4}}'), (3, '{"pay":{"d":0,"g":3}}'), (5, '{"adj":[{"id":"a","sign":-1,"a":50,"desc":"خ","from":"2020-01-01"}]}')) v(n, x);
select pg_temp.add('txns', 'x5', '{"kind":"in","cat":"إيجار","leaseId":"L5","amount":250}');
set local session_replication_role = origin;
select pg_temp.chk('بلا مهلة: متأخر', pg_temp.amt('L1') = 300);
select pg_temp.chk('آخر موعد اليوم: ليس متأخراً', pg_temp.amt('L2') = 0);
select pg_temp.chk('آخر موعد أمس: متأخر', pg_temp.amt('L3') = 300);
select pg_temp.chk('خصم سُدد باقيه: لا إشعار', pg_temp.amt('L5') = 0);
update public.organizations set print_cfg = '{"due":{"d":0,"g":10}}' where id = :o;
select pg_temp.chk('إعداد المكتب يسري على عقد بلا موعد', pg_temp.amt('L1') = 0 and pg_temp.amt('L3') = 300);

-- الغرامة: مقفولة افتراضياً، والمدير وحده
create temp table g as select t from k; grant select on g to public;
set local role authenticated;
select pg_temp.chk('مقفولة: غرامة على العقد تُرفض', pg_temp.up('L3', jsonb_build_object('extras', jsonb_build_array(jsonb_build_object('id', 'e1', 'date', t, 'amount', 5, 'desc', 'غ', 'src', 'late', 'due', t - 4)))) like '%مقفولة%' or pg_temp.up('L3', jsonb_build_object('extras', jsonb_build_array(jsonb_build_object('id', 'e1', 'date', t, 'amount', 5, 'desc', 'غ', 'src', 'late', 'due', t - 4)))) like '%مغلقة%') from g;
select pg_temp.me('2');
select pg_temp.chk('الموظف لا يفتحها', pg_temp.err($$select public.set_late_fee('fa000000-0000-0000-0000-000000000055', true, 'fix', 5)$$) like '%لمدير المنشأة%');
select pg_temp.me('1');
select pg_temp.chk('لا تُفتح بلا رقم', pg_temp.err($$select public.set_late_fee('fa000000-0000-0000-0000-000000000055', true, 'fix', null)$$) <> '');
select pg_temp.chk('ولا نسبة فوق 100', pg_temp.err($$select public.set_late_fee('fa000000-0000-0000-0000-000000000055', true, 'pct', 101)$$) <> '');
select pg_temp.chk('المدير يفتحها', pg_temp.err($$select public.set_late_fee('fa000000-0000-0000-0000-000000000055', true, 'fix', 5)$$) = '');
select public.set_org_print(:o, '{"due":{"d":0,"g":0},"fee":{"on":true,"k":"fix","v":999}}');
select pg_temp.chk('حفظ الإعدادات لا يغيّر الغرامة', (select print_cfg -> 'fee' = '{"on":true,"k":"fix","v":5}' and print_cfg -> 'due' ->> 'g' = '0' from public.organizations where id = :o));
create or replace function pg_temp.fee(l text, a numeric, d date, i text) returns text language sql as $$ select pg_temp.up(l, jsonb_build_object('extras', coalesce((select data -> 'extras' from public.records where org_id = 'fa000000-0000-0000-0000-000000000055' and id = l), '[]') || jsonb_build_array(jsonb_build_object('id', i, 'date', (select t from g), 'amount', a, 'desc', 'غرامة', 'src', 'late', 'due', d)))) $$;
select pg_temp.chk('دفعة في مهلتها: تُرفض', pg_temp.fee('L2', 5, t - 4, 'e0') like '%مضى آخر موعد%') from g;
select pg_temp.chk('أكثر من المعتمد: تُرفض', pg_temp.fee('L3', 6, t - 4, 'e0') like '%لا يطابق%') from g;
select pg_temp.chk('المبلغ المعتمد يُقبل', pg_temp.fee('L3', 5, t - 4, 'e1') = '') from g;
select pg_temp.chk('مرة ثانية على الدفعة: تُرفض', pg_temp.fee('L3', 5, t - 4, 'e2') like '%مسجلة%') from g;
select pg_temp.chk('تعديلها يُرفض', pg_temp.up('L3', (select jsonb_build_object('extras', jsonb_build_array((data -> 'extras' -> 0) || '{"amount":1}')) from public.records where org_id = :o and id = 'L3')) like '%لا تُعدَّل%');
select pg_temp.chk('إلغاؤها يُقبل', pg_temp.up('L3', (select jsonb_build_object('extras', jsonb_build_array((data -> 'extras' -> 0) || '{"void":{"reason":"خطأ"}}')) from public.records where org_id = :o and id = 'L3')) = '');
select pg_temp.chk('المدير يغلقها', pg_temp.err($$select public.set_late_fee('fa000000-0000-0000-0000-000000000055', false)$$) = '');
select pg_temp.chk('بعد الإغلاق تُرفض', pg_temp.fee('L1', 5, t - 4, 'e9') like '%مغلقة%') from g;
reset role;
select pg_temp.chk('سجل التدقيق: فتح ثم إغلاق باسم المدير', (select string_agg(action || ':' || (after ->> 'by'), ',' order by id) from public.audit_log where org_id = :o and action like 'late_fee%') = 'late_fee_on:المدير,late_fee_off:المدير');

-- حزمة الإخلاء على العقد، والعقد الموقّع
set local session_replication_role = replica;
select pg_temp.add('docs', 'l-L1', '{"src":"l","ref":"L1","type":"contract","ver":1,"signed":{"by":"م"},"files":[],"log":[]}');
set local session_replication_role = origin; set local role authenticated;
select pg_temp.chk('الحزمة تُحفظ على عقد موقّع', pg_temp.up('L1', '{"ho":{"in":{"date":"2027-01-01","keys":2,"elec":100.5,"water":8,"doc":"d1","by":"م"},"util":{"date":"2027-01-01","st":"ok","no":"1"},"rel":{"date":"2027-01-01","bal":0}}}') = '');
select pg_temp.chk('موعد الدفع لا يتغير على عقد موقّع', pg_temp.up('L1', '{"pay":{"d":5,"g":5}}') <> '');
select pg_temp.chk('وعلى غير الموقّع يتغير', pg_temp.up('L2', '{"pay":{"d":5,"g":5}}') = '');
select pg_temp.chk('مهلة 91 تُرفض', pg_temp.up('L2', '{"pay":{"d":5,"g":91}}') <> '');
select pg_temp.chk('حالة كهرباء غير معروفة تُرفض', pg_temp.up('L2', '{"ho":{"util":{"date":"2027-01-01","st":"xx"}}}') <> '');
select pg_temp.chk('المستند يحمل عقده', pg_temp.err($$select pg_temp.add('docs', 'd9', '{"src":"","type":"evict","ver":1,"title":"مخالصة","leaseId":"L1","tenantId":"t","unitId":"u1","propId":"p","files":[],"log":[]}')$$) = '');
rollback;
