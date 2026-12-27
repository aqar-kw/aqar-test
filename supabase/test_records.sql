-- اختبار عزل جدول السجلات (006) على قاعدة تجريبية: psql -f supabase/test_records.sql
-- المتوقع مكتوب في كل سطر === ، ولا يُشغَّل على القاعدة الفعلية.
\set ON_ERROR_STOP 0
update private.rec_modes set mode = 'log' where true; -- بيانات هذا الاختبار ناقصة عمداً، وفرض المخطط له اختباره test_record_enforce.sql
insert into auth.users values
 ('00000000-0000-0000-0000-0000000000a1','a@x'),('00000000-0000-0000-0000-0000000000b1','b@x'),
 ('00000000-0000-0000-0000-0000000000c1','g@x'),('00000000-0000-0000-0000-0000000000d1','s@x'),
 ('00000000-0000-0000-0000-0000000000e1','v@x');
insert into public.profiles(id,is_super_admin) values ('00000000-0000-0000-0000-0000000000d1',true);
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000a1',false);
reset role;
select public.create_org('مكتب أ','office') as org1 \gset
set role authenticated;
insert into public.records(org_id,col,id,prop_id,data) values
 (:'org1','props','p1','p1','{"id":"p1","name":"عمارة 1"}'),(:'org1','props','p2','p2','{"id":"p2","name":"عمارة 2"}'),
 (:'org1','units','u1','p1','{"id":"u1"}'),(:'org1','txns','t1','p1','{"id":"t1","photo":"data:x"}'),
 (:'org1','txns','t2','p2','{"id":"t2"}'),(:'org1','tenants','n1',null,'{"id":"n1"}');
reset role;
insert into public.memberships(org_id,user_id,role,prop_ids) values (:'org1','00000000-0000-0000-0000-0000000000c1','guard','{}'),(:'org1','00000000-0000-0000-0000-0000000000e1','viewer','{}');
update public.memberships set all_props = role <> 'guard'; -- منذ 043 النطاق صريح
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000b1',false);
reset role;
select public.create_org('مالك ب') as org2 \gset
set role authenticated;
\echo === B sees org1 records (expect 0)
select count(*) from public.records where org_id=:'org1';
\echo === B inserts into org1 (expect RLS error)
insert into public.records(org_id,col,id,data) values (:'org1','props','x','{}');
\echo === B updates/deletes org1 (expect UPDATE 0 / DELETE 0)
update public.records set data='{}' where org_id=:'org1';
delete from public.records where org_id=:'org1';
\echo === B moves own record into org1 (expect error)
insert into public.records(org_id,col,id,data) values (:'org2','props','b1','{}');
update public.records set org_id=:'org1' where id='b1';
\echo === super admin without grant sees (expect 0), counts work (expect 2 orgs rows)
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000d1',false);
select count(*) from public.records;
select count(*) from public.org_counts();
\echo === (007) super admin without grant: records audit rows of org1 (expect 0), admin rows like create_org still visible (expect >0)
select count(*) from public.audit_log where org_id=:'org1' and table_name like 'records.%';
select count(*) > 0 from public.audit_log where org_id=:'org1' and table_name not like 'records.%';
\echo === super admin log_support_open without grant (expect error)
select public.log_support_open(:'org1');
\echo === A grants view
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000a1',false);
insert into public.support_grants(org_id,level,ends_at) values (:'org1','view',now()+interval '1 day');
\echo === SA with view: log ok then sees 6 (018: nothing before logging), update fails (UPDATE 0), delete 0
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000d1',false);
select public.log_support_open(:'org1');
select count(*) from public.records;
\echo === (007) SA with grant reads records audit of org1 (expect > 0 = t)
select count(*) > 0 from public.audit_log where org_id=:'org1' and table_name like 'records.%';
update public.records set data='{"x":1}' where org_id=:'org1' and id='p1';
delete from public.records where org_id=:'org1';
\echo === A upgrades to edit: SA updates (UPDATE 1), delete (DELETE 0)
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000a1',false);
update public.support_grants set level='edit' where org_id=:'org1';
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000d1',false);
update public.records set data='{"id":"p1","name":"معدل"}' where org_id=:'org1' and id='p1';
delete from public.records where org_id=:'org1' and id='t2';
\echo === A revokes: SA sees 0
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000a1',false);
update public.support_grants set revoked_at=now() where org_id=:'org1';
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000d1',false);
select count(*) from public.records;
\echo === (007) after revoke SA records audit of org1 (expect 0); manager A still reads it (checked below)
select count(*) from public.audit_log where org_id=:'org1' and table_name like 'records.%';
\echo === guard with no props: sees nothing (043: no leases, expect 0)
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000c1',false);
select count(*) from public.records;
reset role; update public.memberships set prop_ids='{}' where false; set role authenticated;
\echo === viewer: sees 6, insert fails
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000e1',false);
select count(*) from public.records;
insert into public.records(org_id,col,id,data) values (:'org1','txns','v1','{}');
\echo === manager A sees support_open log (expect 1) and audit has no photo (expect null)
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000a1',false);
select count(*) from public.audit_log where action='support_open';
select after->'photo' from public.audit_log where row_key='t1' and action='insert';
\echo === (007) manager A reads records audit of own org (expect t)
select count(*) > 0 from public.audit_log where org_id=:'org1' and table_name like 'records.%';
reset role;
-- ===== 011: نطاق الحارس ورقم السند التالي =====
update public.memberships set prop_ids='{10000000-0000-0000-0000-000000000001}' where user_id='00000000-0000-0000-0000-0000000000c1';
insert into public.records(org_id,col,id,prop_id,data) values
 (:'org1','txns','g0',null,'{"id":"g0","no":"ص 7/2026"}'),
 (:'org1','txns','g1','10000000-0000-0000-0000-000000000001','{"id":"g1","no":"ق 88/2026","kind":"in","propId":"10000000-0000-0000-0000-000000000001"}');
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000c1',false);
\echo === (011) guard sees own receipt g1 only (043, expect g1)
select string_agg(id, ',' order by id) from public.records;
\echo === (011) guard writes txn without prop, then spoofs prop_id (expect 2 scope errors)
insert into public.records(org_id,col,id,data) values (:'org1','txns','x1','{}');
insert into public.records(org_id,col,id,prop_id,data) values (:'org1','txns','x2','10000000-0000-0000-0000-000000000001','{"propId":"p2"}');
\echo === (011) guard writes txn in own prop, and a tenant (043: expect INSERT 1, then scope error)
insert into public.records(org_id,col,id,prop_id,data) values (:'org1','txns','x3',null,'{"kind":"in","propId":"10000000-0000-0000-0000-000000000001"}');
insert into public.records(org_id,col,id,data) values (:'org1','tenants','x4','{}');
\echo === (011) next numbers for guard (expect 89, 8, 1)
select public.next_doc_no(:'org1','ق','2026'), public.next_doc_no(:'org1','ص','2026'), public.next_doc_no(:'org1','ح','2026');
\echo === (011) viewer and outsider B ask for number (expect 2 errors)
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000e1',false);
select public.next_doc_no(:'org1','ق','2026');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000b1',false);
select public.next_doc_no(:'org1','ق','2026');
reset role;

-- ===== 015: فتح المنشآت، وقفل السند، وتداخل العقود =====
update public.memberships set role='accountant' where user_id='00000000-0000-0000-0000-0000000000e1';
insert into public.records(org_id,col,id,data) values
 (:'org1','units','m1','{"id":"m1","propId":"p1","split":true}'),(:'org1','units','m1a','{"id":"m1a","propId":"p1","parentId":"m1"}'),
 (:'org1','txns','old','{"id":"old","kind":"in","amount":100,"no":"ق 1/2020","at":"2020-01-01T10:00:00Z","propId":"p1"}'),
 (:'org1','txns','new',jsonb_build_object('id','new','kind','in','amount',100,'no','ق 2/2026','at',to_char(now() at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"'),'propId','p1'));
set role authenticated;
\echo === (015) signed-in user opens org (expect permission denied)
select public.create_org('غريب');
\echo === (015) accountant: old receipt amount, void (expect 2 errors), then note, and void of today receipt (expect UPDATE 1 twice)
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000e1',false);
update public.records set data=data||'{"amount":5}' where id='old';
update public.records set data=data||'{"void":{"reason":"x"}}' where id='old';
update public.records set data=data||'{"note":"بيان"}' where id='old';
update public.records set data=data||'{"void":{"reason":"x"}}' where id='new';
\echo === (015) manager voids old receipt (expect UPDATE 1)
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000000a1',false);
update public.records set data=data||'{"void":{"reason":"x"}}' where id='old';
\echo === (015) lease on parent ok (INSERT 1), sub unit same period and same unit (expect 2 overlap errors), later period ok (INSERT 1)
insert into public.records(org_id,col,id,data) values (:'org1','leases','L1','{"id":"L1","unitId":"m1","start":"2026-01-01","end":"2026-06-30"}');
insert into public.records(org_id,col,id,data) values (:'org1','leases','L2','{"id":"L2","unitId":"m1a","start":"2026-06-30","end":""}');
insert into public.records(org_id,col,id,data) values (:'org1','leases','L3','{"id":"L3","unitId":"m1","start":"2025-01-01","end":""}');
insert into public.records(org_id,col,id,data) values (:'org1','leases','L4','{"id":"L4","unitId":"m1a","start":"2026-07-01","end":"2026-12-31"}');
\echo === (015) upsert same lease with note (INSERT 1), extend L1 over L4 (expect error), evict L1 (UPDATE 1), cancel L4 then extend L1 (UPDATE 1 twice), un-cancel L4 (expect error)
insert into public.records(org_id,col,id,data) values (:'org1','leases','L1','{"id":"L1","unitId":"m1","start":"2026-01-01","end":"2026-06-30","notes":"x"}') on conflict (org_id,col,id) do update set data=excluded.data;
insert into public.records(org_id,col,id,data) values (:'org1','leases','L1','{"id":"L1","unitId":"m1","start":"2026-01-01","end":"2026-08-30"}') on conflict (org_id,col,id) do update set data=excluded.data;
update public.records set data=data||'{"end":"2026-03-01"}' where id='L1';
update public.records set data=data||'{"void":{"reason":"x"}}' where id='L4';
update public.records set data=data||'{"end":""}' where id='L1';
update public.records set data=data-'void' where id='L4';
reset role;
