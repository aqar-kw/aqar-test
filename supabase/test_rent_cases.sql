-- فحص 056 على قاعدة محلية (ليس على قاعدة الموقع). كل سطر يجب أن يبدأ بـ ok
begin;
create or replace function pg_temp.chk(n text, v boolean) returns void language plpgsql as $$ begin raise notice '% %', case when v then 'ok  ' else 'FAIL' end, n; end $$;
create or replace function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlerrm; end $$;
\set o '''fa000000-0000-0000-0000-000000000056'''
insert into public.organizations(id, name, status) values (:o, 'منشأة', 'active');
insert into auth.users(id, email) values ('f5600000-0000-0000-0000-000000000001', 'p56@x.t'), ('f5600000-0000-0000-0000-000000000002', 'q56@x.t');
insert into public.profiles(id, full_name) values ('f5600000-0000-0000-0000-000000000001', 'المدير'), ('f5600000-0000-0000-0000-000000000002', 'محاسب') on conflict (id) do update set full_name = excluded.full_name;
insert into public.memberships(org_id, user_id, role, all_props) values (:o, 'f5600000-0000-0000-0000-000000000001', 'manager', true), (:o, 'f5600000-0000-0000-0000-000000000002', 'accountant', true);
create or replace function pg_temp.me(n text) returns void language sql as $$ select set_config('request.jwt.claim.sub', 'f5600000-0000-0000-0000-00000000000' || n, true), set_config('request.jwt.claims', '{"sub":"f5600000-0000-0000-0000-00000000000' || n || '"}', true) $$;
create or replace function pg_temp.up(i text, j jsonb) returns text language sql as $$ select pg_temp.err(format('update public.records set data = data || %L, rev = rev where org_id = %L and id = %L', j, 'fa000000-0000-0000-0000-000000000056', i)) $$;
-- مبالغ العقد حتى تاريخ
create or replace function pg_temp.sum(l jsonb, upto date, pe date default null) returns numeric language sql as $$ select sum(amount) from private.push_charges(l, upto, null, 3, pe) $$;
grant execute on function pg_temp.sum(jsonb, date, date) to public;

-- الحساب (الأمثلة المعتمدة)
select pg_temp.chk('شهر مجاني مرتان: 3000', pg_temp.sum('{"start":"2027-01-01","end":"2027-12-31","per":"m","rent":300,"free":[{"from":"2027-01-01","n":1},{"from":"2027-07-01","n":1}]}', '2027-12-31') = 3000);
select pg_temp.chk('متدرج: 7560', pg_temp.sum('{"start":"2027-01-01","end":"2028-12-31","per":"m","rent":300,"steps":[{"from":"2028-01-01","rent":330}]}', '2028-12-31') = 7560);
select pg_temp.chk('بداية 15-01: 164.516', pg_temp.sum('{"start":"2027-01-15","per":"m","rent":300,"cal":1}', '2027-01-31') = 164.516);
select pg_temp.chk('نهاية 10-03: 696.774', pg_temp.sum('{"start":"2027-01-01","end":"2027-03-10","per":"m","rent":300,"pro":1}', '2027-03-31') = 696.774);
select pg_temp.chk('بلا كسر كما كان: 900', pg_temp.sum('{"start":"2027-01-01","end":"2027-03-10","per":"m","rent":300}', '2027-03-31') = 900);
select pg_temp.chk('المستأجر باقٍ: الشهر كامل', pg_temp.sum('{"start":"2027-01-01","end":"2027-03-10","per":"m","rent":300,"pro":1}', '2027-03-31', '9999-12-31') = 900);

set local session_replication_role = replica;
insert into public.records(org_id, col, id, data) values (:o, 'props', 'p', '{"id":"p","name":"عمارة"}');
insert into public.records(org_id, col, id, data) select :o, 'units', 'u' || n, jsonb_build_object('id', 'u' || n, 'no', n::text, 'propId', 'p') from generate_series(1, 4) n;
insert into public.records(org_id, col, id, data) values (:o, 'tenants', 't', '{"id":"t","name":"م"}');
-- بدأ قبل 70 يوماً، وسُدد منه شهران
insert into public.records(org_id, col, id, data) select :o, 'leases', 'L1', jsonb_build_object('id', 'L1', 'unitId', 'u1', 'tenantId', 't', 'start', current_date - 70, 'end', current_date + 600, 'per', 'm', 'rent', 300, 'created', '{"at":"2020-01-01T00:00:00Z"}'::jsonb);
insert into public.records(org_id, col, id, data) values (:o, 'txns', 'x', '{"id":"x","kind":"in","cat":"إيجار","leaseId":"L1","amount":600}');
set local session_replication_role = origin;
create temp table g as select current_date d; grant select on g to public;

select pg_temp.me('2'); set local role authenticated;
select pg_temp.chk('الموظف لا يضيف شهراً مجانياً', pg_temp.up('L1', jsonb_build_object('free', jsonb_build_array(jsonb_build_object('id','a','from', d + 200, 'n', 1)))) like '%للمدير فقط%') from g;
select pg_temp.chk('ولا عقداً جديداً بتدرج', pg_temp.err($$insert into public.records(org_id, col, id, data) values ('fa000000-0000-0000-0000-000000000056', 'leases', 'L9', '{"id":"L9","unitId":"u2","tenantId":"t","start":"2027-01-01","per":"m","rent":300,"steps":[{"id":"s","from":"2028-01-01","rent":330}]}')$$) like '%للمدير فقط%');
select pg_temp.chk('وأقساط التأمين يضيفها', pg_temp.up('L1', jsonb_build_object('deposit', 300, 'depPlan', jsonb_build_array(jsonb_build_object('id','d1','d', d, 'a', 150), jsonb_build_object('id','d2','d', d + 30, 'a', 150)))) = '') from g;
reset role; select pg_temp.me('1'); set local role authenticated;
select pg_temp.chk('المدير: من تاريخ مضى يُرفض', pg_temp.up('L1', jsonb_build_object('steps', jsonb_build_array(jsonb_build_object('id','s','from', d - 30, 'rent', 330)))) like '%لا يتغير مطلوب دفعة%') from g;
select pg_temp.chk('المدير: مجانية على الشهر الأول المسدد تُرفض', pg_temp.up('L1', jsonb_build_object('free', jsonb_build_array(jsonb_build_object('id','a','from', d - 70, 'n', 1)))) like '%لا يتغير مطلوب دفعة%') from g;
select pg_temp.chk('المدير: من تاريخ قادم يُقبل', pg_temp.up('L1', jsonb_build_object('steps', jsonb_build_array(jsonb_build_object('id','s','from', d + 100, 'rent', 330)))) = '') from g;
reset role;
select pg_temp.chk('سُجّل في التدقيق باسم المدير', (select count(*) = 1 and bool_and(after ->> 'by' = 'المدير' and row_key = 'L1') from public.audit_log where org_id = :o and action = 'rent_terms'));
select pg_temp.chk('لا خانة غير معروفة', not exists (select 1 from public.record_issues where org_id = :o and rec_id = 'L1' and rule in ('unknown', 'type')));
rollback;
