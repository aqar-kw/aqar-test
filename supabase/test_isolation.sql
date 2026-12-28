\set ON_ERROR_STOP 0
update private.rec_modes set mode = 'log' where true; -- بيانات هذا الاختبار ناقصة عمداً، وفرض المخطط له اختباره test_record_enforce.sql
insert into auth.users values
 ('00000000-0000-0000-0000-00000000000a','a@x'),('00000000-0000-0000-0000-00000000000b','b@x'),
 ('00000000-0000-0000-0000-00000000000c','g@x'),('00000000-0000-0000-0000-00000000000d','s@x'),
 ('00000000-0000-0000-0000-00000000000e','v@x');
insert into public.profiles(id,is_super_admin) values ('00000000-0000-0000-0000-00000000000d',true);

set role authenticated;
-- A ينشئ منشأة 1
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000a',false);
reset role;
select public.create_org('مكتب أ','office') as org1 \gset
set role authenticated;
insert into public.properties(id,org_id,name) values ('10000000-0000-0000-0000-000000000001',:'org1','عمارة 1'),('10000000-0000-0000-0000-000000000002',:'org1','عمارة 2');
insert into public.txns(org_id,no,kind,amount,date,prop_id) values (:'org1','ق-1','in',100,current_date,'10000000-0000-0000-0000-000000000001'),(:'org1','ق-2','in',200,current_date,'10000000-0000-0000-0000-000000000002'),(:'org1','ص-1','out',50,current_date,'10000000-0000-0000-0000-000000000001');
reset role; -- منذ 042 لا يُكتب في الجدول مباشرة بدور المستخدم
insert into public.memberships(org_id,user_id,role,prop_ids) values (:'org1','00000000-0000-0000-0000-00000000000c','guard','{10000000-0000-0000-0000-000000000001}'),(:'org1','00000000-0000-0000-0000-00000000000e','viewer','{}');
update public.memberships set all_props = role <> 'guard'; -- منذ 043 النطاق صريح
set role authenticated;
-- B ينشئ منشأة 2
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000b',false);
reset role;
select public.create_org('مالك ب') as org2 \gset
set role authenticated;
insert into public.properties(org_id,name) values (:'org2','فيلا ب');
\echo === B sees from org1 (expect 0 0 0 0)
select (select count(*) from public.properties where org_id=:'org1') props,(select count(*) from public.txns where org_id=:'org1') txns,(select count(*) from public.organizations where id=:'org1') orgs,(select count(*) from public.memberships where org_id=:'org1') memb;
\echo === B tries insert into org1 (expect error)
insert into public.properties(org_id,name) values (:'org1','اختراق');
\echo === B tries update org1 rows (expect UPDATE 0)
update public.properties set name='x' where org_id=:'org1';
\echo === B tries to make himself super admin (expect permission denied)
update public.profiles set is_super_admin=true where id='00000000-0000-0000-0000-00000000000b';
\echo === B tries to join org1 as manager (expect error)
insert into public.memberships(org_id,user_id,role) values (:'org1','00000000-0000-0000-0000-00000000000b','manager');
\echo === B calls next_no on org1 (expect error)
select public.next_no(:'org1','in');
\echo === guard G: props visible (expect 1), txns visible (expect 1 in from prop1)
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000c',false);
select (select count(*) from public.properties) props,(select count(*) from public.txns) txns;
\echo === guard inserts receipt prop2 (expect error) then prop1 (expect ok)
insert into public.txns(org_id,no,kind,amount,date,prop_id) values (:'org1','ق-9','in',10,current_date,'10000000-0000-0000-0000-000000000002');
insert into public.txns(org_id,no,kind,amount,date,prop_id) values (:'org1','ق-10','in',10,current_date,'10000000-0000-0000-0000-000000000001');
\echo === viewer: sees 2 props, insert fails
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000e',false);
select count(*) from public.properties;
insert into public.properties(org_id,name) values (:'org1','x');
\echo === super admin without grant: orgs 2, props 0, txns 0
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000d',false);
select (select count(*) from public.organizations) orgs,(select count(*) from public.properties) props,(select count(*) from public.txns) txns;
\echo === A grants support 24h; super admin sees org1 props (2), not org2
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000a',false);
insert into public.support_grants(org_id,ends_at) values (:'org1', now()+interval '24 hours');
\echo === A edits receipt amount (expect locked error), voids it (expect ok), deletes (expect 0)
update public.txns set amount=999 where no='ق-1';
update public.txns set void_reason='خطأ', void_at=now(), void_by=auth.uid() where no='ق-1';
delete from public.txns where no='ق-2';
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000d',false);
select (select count(*) from public.properties where org_id=:'org1') org1_props,(select count(*) from public.properties where org_id=:'org2') org2_props;
\echo === 047: كتابتان متزامنتان على السجل نفسه: الأولى تُقبل، والثانية على الإصدار القديم (expect INSERT 0 1 ثم KT409)، ويبقى تعديل الأولى (expect الأول | 2)
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000a',false);
insert into public.records(org_id,col,id,data,base_rev,wid) values (:'org1','tenants','cc1','{"id":"cc1","name":"مستأجر"}',0,'a0');
insert into public.records(org_id,col,id,data,base_rev,wid) values (:'org1','tenants','cc1','{"id":"cc1","name":"الأول"}',1,'a1') on conflict (org_id,col,id) do update set data = excluded.data, base_rev = excluded.base_rev, wid = excluded.wid;
insert into public.records(org_id,col,id,data,base_rev,wid) values (:'org1','tenants','cc1','{"id":"cc1","name":"الثاني"}',1,'a2') on conflict (org_id,col,id) do update set data = excluded.data, base_rev = excluded.base_rev, wid = excluded.wid;
select data->>'name' as name, rev from public.records where org_id = :'org1' and id = 'cc1';
\echo === ومنشأة أخرى لا تعدّله ولا تعرف من عدّله (expect error ثم {})
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000b',false);
insert into public.records(org_id,col,id,data,base_rev,wid) values (:'org1','tenants','cc1','{"id":"cc1","name":"اختراق"}',2,'b1') on conflict (org_id,col,id) do update set data = excluded.data, base_rev = excluded.base_rev, wid = excluded.wid;
select public.rec_conflict_info(:'org1','tenants','{cc1}')->'rows' as rows;
\echo === readonly org: A insert fails
reset role;
update public.organizations set status='readonly' where id=:'org1';
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-00000000000a',false);
insert into public.properties(org_id,name) values (:'org1','x');
select count(*) as a_still_reads from public.properties;
\echo === anon sees nothing
reset role; set role anon;
select count(*) from public.properties;
reset role;
select count(*) audit_rows from public.audit_log;
