-- اختبار دالة توقيع من سجّل السند (026) على قاعدة تجريبية: psql -f supabase/test_signature.sql
-- المتوقع مكتوب قبل كل نتيجة، ولا يُشغَّل على القاعدة الفعلية.
\set ON_ERROR_STOP 0
update private.rec_modes set mode = 'log' where true; -- بيانات هذا الاختبار ناقصة عمداً، وفرض المخطط له اختباره test_record_enforce.sql
\set A '''00000000-0000-0000-0000-0000000000a1'''
\set M '''00000000-0000-0000-0000-0000000000a2'''
\set G '''00000000-0000-0000-0000-0000000000c1'''
\set B '''00000000-0000-0000-0000-0000000000b1'''
insert into auth.users(id,email) values (:A,'a@x'),(:M,'m@x'),(:G,'g@x'),(:B,'b@x');
select set_config('request.jwt.claim.sub',:A,false); select public.create_org('أ','office') as o \gset
insert into public.memberships(org_id,user_id,role,prop_ids) values (:'o',:M,'accountant','{}'),(:'o',:G,'guard','{}');
update public.memberships set all_props = role <> 'guard'; -- منذ 043 النطاق صريح
insert into public.account_private(user_id,signature) values (:A,'SIG-A'),(:M,'SIG-M') on conflict (user_id) do update set signature=excluded.signature;
set role authenticated;
select set_config('request.jwt.claim.sub',:M,false);
insert into public.records(org_id,col,id,prop_id,data) values (:'o','txns','t1','p1',jsonb_build_object('id','t1','kind','in','amount',10,'date','2026-12-24','byId',:M)),
 (:'o','txns','t2','p1',jsonb_build_object('id','t2','kind','in','amount',11,'date','2026-12-24','byId',:A)),
 (:'o','txns','t3','p1',jsonb_build_object('id','t3','kind','in','amount',12,'date','2026-12-24','byId',:M)),
 (:'o','leases','L1',null,jsonb_build_object('id','L1','start','2026-01-01','end','2026-02-01','unitId','u1','created',jsonb_build_object('byId',:M))),
 (:'o','leases','K1',null,jsonb_build_object('id','K1','start','2026-03-01','end','2026-03-02','unitId','u2','bk',jsonb_build_object('inT','2'),'created',jsonb_build_object('byId',:M)));
\echo 1 owner SIG-M
select public.doc_signature(:'o','txns','t1');
\echo 2 forged byId ignored, server seals the real creator: SIG-M
select public.doc_signature(:'o','txns','t2');
\echo 3 lease null, booking SIG-M
select public.doc_signature(:'o','leases','L1'); select public.doc_signature(:'o','leases','K1');
select set_config('request.jwt.claim.sub',:A,false);
\echo 4 manager SIG-M, note edit SIG-M, amount edit null
select public.doc_signature(:'o','txns','t1');
update public.records set data=data||'{"note":"x"}' where id='t1'; select public.doc_signature(:'o','txns','t1');
update public.records set data=data||'{"amount":99}' where id='t1'; select public.doc_signature(:'o','txns','t1');
\echo 5 guard no props null, outsider null, table denied, anon denied
select set_config('request.jwt.claim.sub',:G,false); select public.doc_signature(:'o','txns','t3');
select set_config('request.jwt.claim.sub',:B,false); select public.doc_signature(:'o','txns','t3');
select signature from public.account_private;
reset role; set role anon; select public.doc_signature(:'o','txns','t3'); reset role;
