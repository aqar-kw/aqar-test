-- اختبار ملف 018 على قاعدة تجريبية: psql -f supabase/test_review.sql (المتوقع في سطر === ، لا يُشغَّل على القاعدة الفعلية)
\set ON_ERROR_STOP 0
update private.rec_modes set mode = 'log' where true; -- بيانات هذا الاختبار ناقصة عمداً، وفرض المخطط له اختباره test_record_enforce.sql
\set A '00000000-0000-0000-0000-0000000018a1'
\set M '00000000-0000-0000-0000-0000000018b1'
\set S '00000000-0000-0000-0000-0000000018d1'
insert into auth.users(id,email) values (:'A','a18@x'),(:'M','m18@x'),(:'S','s18@x');
insert into public.profiles(id,is_super_admin) values (:'S',true) on conflict (id) do update set is_super_admin = true;
select set_config('request.jwt.claim.sub', :'A', false);
select public.create_org('اختبار 018','office') as org \gset
insert into public.memberships(org_id,user_id,role) values (:'org', :'M', 'maint');
update public.memberships set all_props = role <> 'guard'; -- منذ 043 النطاق صريح
set role authenticated;
insert into public.records(org_id,col,id,prop_id,data) values
 (:'org','props','p1','p1','{"id":"p1"}'),(:'org','units','u1','p1','{"id":"u1","propId":"p1"}'),
 (:'org','tenants','n1',null,'{"id":"n1","name":"سالم","phone":"50000000","civil":"123"}'),
 (:'org','leases','l1','p1','{"id":"l1","unitId":"u1","tenantId":"n1","start":"2026-01-01","end":"","propId":"p1"}'),
 (:'org','txns','in1','p1','{"id":"in1","kind":"in","cat":"إيجار","leaseId":"l1","no":"ق 1/2026","propId":"p1"}'),
 (:'org','txns','out1','p1','{"id":"out1","kind":"out","cat":"رواتب","no":"ص 1/2026","propId":"p1"}'),
 (:'org','docs','d1','p1','{"id":"d1","propId":"p1"}');
insert into public.records(org_id,col,id,prop_id,data) values (:'org','maint','m0','p1','{"id":"m0","propId":"p1","unitId":"u1","status":"new"}'); -- منذ 043 الهاتف للوحدة التي عليها طلب مفتوح فقط
select set_config('request.jwt.claim.sub', :'M', false);
\echo === S5 maint sees only props, units, maint (3 rows)
select col, id from public.records where org_id=:'org' order by 1,2;
\echo === S5 contacts: u1 سالم 50000000
select * from public.maint_contacts(:'org');
\echo === S5 maint adds maintenance voucher and request (2 x INSERT 1), then sees it
insert into public.records(org_id,col,id,prop_id,data) values (:'org','maint','m1','p1','{"id":"m1","propId":"p1","unitId":"u1"}');
insert into public.records(org_id,col,id,prop_id,data) values (:'org','txns','mv1','p1','{"id":"mv1","kind":"out","cat":"صيانة","no":"ص 2/2026","propId":"p1","leaseId":""}');
select count(*) from public.records where org_id=:'org' and col='txns';
\echo === S5 same upsert again is fine (INSERT 1)
insert into public.records(org_id,col,id,prop_id,data) values (:'org','txns','mv1','p1','{"id":"mv1","kind":"out","cat":"صيانة","no":"ص 2/2026","propId":"p1","leaseId":""}') on conflict (org_id,col,id) do update set data = excluded.data;
\echo === S5 maint: receipt, other expense, voucher change, docs, lease (5 errors or 0 rows)
insert into public.records(org_id,col,id,prop_id,data) values (:'org','txns','x1','p1','{"id":"x1","kind":"in","cat":"إيجار","propId":"p1"}');
insert into public.records(org_id,col,id,prop_id,data) values (:'org','txns','x2','p1','{"id":"x2","kind":"out","cat":"رواتب","propId":"p1"}');
update public.records set data = data || '{"amount":99}' where org_id=:'org' and id='mv1';
insert into public.records(org_id,col,id,prop_id,data) values (:'org','docs','x3','p1','{"id":"x3"}');
insert into public.records(org_id,col,id,prop_id,data) values (:'org','leases','x4','p1','{"id":"x4","unitId":"u1"}');
\echo === S5 manager still sees all (10) and contacts is refused for manager
select set_config('request.jwt.claim.sub', :'A', false);
select count(*) from public.records where org_id=:'org';
select * from public.maint_contacts(:'org');
reset role;
\echo === S7 trial ended 3 days ago: write ok (UPDATE 1); 8 days ago: UPDATE 0 / error
update public.organizations set status='trial', trial_ends_at=now()-interval '3 days' where id=:'org';
set role authenticated;
update public.records set data = data || '{"note":"g"}' where org_id=:'org' and id='p1';
reset role;
update public.organizations set trial_ends_at=now()-interval '8 days' where id=:'org';
set role authenticated;
update public.records set data = data || '{"note":"h"}' where org_id=:'org' and id='p1';
insert into public.records(org_id,col,id,data) values (:'org','props','p9','{"id":"p9"}');
\echo === S7 still readable (9)
select count(*) from public.records where org_id=:'org';
reset role;
update public.organizations set status='active', units_limit=1, users_limit=2 where id=:'org';
\echo === S6 second unit refused; existing unit upsert fine
set role authenticated;
insert into public.records(org_id,col,id,prop_id,data) values (:'org','units','u2','p1','{"id":"u2","propId":"p1"}');
insert into public.records(org_id,col,id,prop_id,data) values (:'org','units','u1','p1','{"id":"u1","propId":"p1","no":"1"}') on conflict (org_id,col,id) do update set data = excluded.data;
reset role;
\echo === S6 third user refused
insert into auth.users(id,email) values ('00000000-0000-0000-0000-0000000018c1','c18@x');
insert into public.memberships(org_id,user_id,role) values (:'org','00000000-0000-0000-0000-0000000018c1','viewer');
update public.memberships set all_props = role <> 'guard'; -- منذ 043 النطاق صريح
\echo === S9 service_role cannot delete an organization (permission denied)
set role service_role;
delete from public.organizations where id=:'org';
reset role;
\echo === S10 setup code exists (1)
select count(*) from public.app_config where k='setup_code';
\echo === S13 grant alone shows nothing (0); after log_support_open shows rows (>0)
insert into public.support_grants(org_id,level,ends_at) values (:'org','view',now()+interval '1 day');
set role authenticated;
select set_config('request.jwt.claim.sub', :'S', false);
select count(*) from public.records where org_id=:'org';
select public.log_support_open(:'org');
select count(*) from public.records where org_id=:'org';
reset role;
