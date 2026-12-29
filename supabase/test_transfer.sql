-- اختبار نقل العقار (017) على قاعدة تجريبية فارغة: psql -f supabase/test_transfer.sql
-- كل سطر يجب أن يكون t. ولا يُشغَّل على القاعدة الفعلية.
\set ON_ERROR_STOP 1
update private.rec_modes set mode = 'log' where true; -- بيانات هذا الاختبار ناقصة عمداً، وفرض المخطط له اختباره test_record_enforce.sql
\set A '00000000-0000-0000-0000-0000000000a1'
\set B '00000000-0000-0000-0000-0000000000b1'
\set V '00000000-0000-0000-0000-0000000000e1'
insert into auth.users values (:'A','a@x'),(:'B','b@x'),(:'V','v@x');
insert into public.profiles(id,full_name) values (:'A','مدير أ'),(:'B','مدير ب');
insert into public.organizations(name,status) values ('مكتب أ','trial') returning id as o1 \gset
insert into public.organizations(name,status) values ('مكتب ب','trial') returning id as o2 \gset
insert into public.memberships(org_id,user_id,role) values (:'o1',:'A','manager'),(:'o2',:'B','manager'),(:'o1',:'V','viewer'),(:'o2',:'V','accountant');
update public.memberships set all_props = role <> 'guard'; -- منذ 043 النطاق صريح
-- يعيد نص الخطأ، أو ok
create function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return 'ok'; exception when others then return sqlerrm; end $$;
create function pg_temp.asu(u text) returns void language sql as $$ select set_config('request.jwt.claim.sub', u, false) $$;
insert into public.records(org_id,col,id,data) values
 (:'o1','props','p1','{"id":"p1","name":"عمارة النقل","area":"حولي","owner":"مالك","notes":"سر داخلي","blds":[{"id":"b1","name":"A"}],"moved":{"date":"2026-12-01","to":"ب","arr":"new","dep":"new","note":"سر"}}'),
 (:'o1','units','u1','{"id":"u1","propId":"p1","no":"101","bld":"b1","split":{"at":"2026-01-01"},"notes":"سر"}'),
 (:'o1','units','u1a','{"id":"u1a","propId":"p1","no":"101أ","parentId":"u1","dispute":{"stage":"محكمة","lawyer":"سر","log":[1]}}'),
 (:'o1','units','u2','{"id":"u2","propId":"p1","no":"102"}'),
 (:'o1','units','u3','{"id":"u3","propId":"p1","no":"103"}'),
 (:'o1','units','u9','{"id":"u9","propId":"p9","no":"9"}'),
 (:'o1','tenants','t1','{"id":"t1","name":"مستأجر ١","civil":"280000000001","notes":"سر"}'),
 (:'o1','tenants','t2','{"id":"t2","name":"مستأجر ٢","phone":"+965 90000000","notes":"سر"}'),
 (:'o1','tenants','t3','{"id":"t3","name":"قديم"}'),
 (:'o1','leases','l1','{"id":"l1","no":"ع 1/2026","unitId":"u1a","tenantId":"t1","start":"2026-01-01","end":"2027-01-01","rent":100,"deposit":100,"tax":{"r":5,"from":"2027-01-01","x":"سر"},"extras":[{"id":"x","date":"2026-11-01","amount":5},{"id":"y","date":"2026-12-20","amount":7}]}'),
 (:'o1','leases','l2','{"id":"l2","no":"ع 2/2026","unitId":"u2","tenantId":"t2","start":"2026-01-01","rent":200,"deposit":50,"depAt":"owner","adj":[{"id":"a1","sign":-1,"a":10,"desc":"خصم","from":"2026-01-01","by":"موظف أ"},{"id":"a2","sign":1,"a":5,"desc":"محذوف","from":"2026-01-01","void":{"by":"x"}}]}'),
 (:'o1','leases','l3','{"id":"l3","no":"ع 3/2026","unitId":"u3","tenantId":"t3","start":"2025-01-01","end":"2026-06-01","rent":200,"evicted":{"date":"2026-06-01"}}'),
 (:'o1','leases','l4','{"id":"l4","no":"ح 5/2026","unitId":"u3","tenantId":"t1","start":"2026-12-24","end":"2026-12-25","rent":60,"bk":{"per":"d","inT":"16:00"}}'),
 (:'o1','txns','x1','{"id":"x1","kind":"in","leaseId":"l1","propId":"p1","amount":100,"date":"2026-11-01"}'),
 (:'o1','maint','m1','{"id":"m1","propId":"p1","unitId":"u2","title":"تصليح","status":"new","cost":"9","note":"سر"}'),
 (:'o1','maint','m2','{"id":"m2","propId":"p1","title":"تم","status":"done"}'),
 (:'o1','docs','l-l1',jsonb_build_object('id','l-l1','src','l','ref','l1','type','contract','ver',1,'code','VRF-1','signed','{"by":"أ"}'::jsonb,'cust','{"where":"سر"}'::jsonb,'log','[{"n":"سر"}]'::jsonb,
   'files',jsonb_build_array(jsonb_build_object('id','f1','name','a.pdf','type','application/pdf','path',:'o1'||'/p1/l-l1/f1.pdf','data','data:text/html;base64,PHNjcmlwdD4='),jsonb_build_object('id','f2','path',:'o2'||'/zz/x/f2.pdf'),jsonb_build_object('id','f3','off',1,'path',:'o1'||'/p1/l-l1/f3.pdf'),
   -- ملفات ملوثة (0.62.0): صفحة داخل السجل، وصورة SVG في المخزن، ومسار بلا ملف
   jsonb_build_object('id','f4','name','x.html','type','text/html','data','data:text/html;base64,PHNjcmlwdD4='),jsonb_build_object('id','f5','type','image/png','path',:'o1'||'/p1/l-l1/f5.png'),jsonb_build_object('id','f6','path',:'o1'||'/p1/l-l1/none.pdf')))),
 (:'o2','tenants','k1','{"id":"k1","name":"مسجل عند ب","civil":"٢٨٠٠٠٠٠٠٠٠٠١"}'),
 (:'o2','leases','kb','{"id":"kb","no":"ح 8/2026","unitId":"zz","start":"2026-01-01","end":"2026-01-02","bk":{"per":"d"}}'),
 -- 046: رقم مستعمل عند المستلمة
 (:'o2','leases','kc','{"id":"kc","no":"ع 2/2026","unitId":"zy","start":"2026-01-01","end":"2026-01-02"}');
insert into storage.objects(bucket_id,name,metadata) values ('docs',:'o1'||'/p1/l-l1/f1.pdf','{"mimetype":"application/pdf"}'),('docs',:'o1'||'/p1/l-l1/f3.pdf','{"mimetype":"application/pdf"}'),('docs',:'o1'||'/p1/other.pdf','{"mimetype":"application/pdf"}'),
 ('docs',:'o1'||'/p1/l-l1/f5.png','{"mimetype":"image/svg+xml"}');
select (now() + interval '1 second')::text as seen \gset
\set bal '{"l1":25,"l2":-200,"l4":-20}'
set role authenticated;
\pset tuples_only on
\pset format unaligned
\echo === الصلاحيات
select pg_temp.asu(:'V');
select pg_temp.err(format('select public.transfer_create(%L,%L,%L,%L)',:'o1','p1',:'bal',:'seen')) = 'not allowed';
select pg_temp.asu(:'B');
select pg_temp.err(format('select public.transfer_create(%L,%L,%L,%L)',:'o1','p1',:'bal',:'seen')) = 'not allowed';
select pg_temp.err(format('select public.transfer_status(%L,%L)',:'o1','p1')) = 'not allowed';
select pg_temp.err('select * from private.prop_transfers') like 'permission denied%';
select pg_temp.err(format('select private.xfer_leases(%L,%L,%L)',:'o1','p1','2026-12-01')) like 'permission denied%';
\echo === الرمز: أرصدة قديمة أو ناقصة، ثم رمز سليم، والجديد يلغي القديم
select pg_temp.asu(:'A');
select pg_temp.err(format('select public.transfer_create(%L,%L,%L,%L)',:'o1','p1',:'bal','2020-01-01')) = 'xfer: stale';
select pg_temp.err(format('select public.transfer_create(%L,%L,%L,%L)',:'o1','p1','{"l1":25}',:'seen')) = 'xfer: stale';
select public.transfer_create(:'o1','p1',:'bal',:'seen')->>'code' as c0 \gset
select public.transfer_create(:'o1','p1',:'bal',:'seen')->>'code' as c1 \gset
select length(:'c1') = 12 and :'c0' <> :'c1';
select pg_temp.err(format('select public.transfer_preview(%L,%L)',:'o1',:'c1')) = 'xfer: same org';
\echo === المستلمة: المحاسب ممنوع، والملغى والخطأ مرفوضان، والملخص صحيح
select pg_temp.asu(:'V');
select pg_temp.err(format('select public.transfer_preview(%L,%L)',:'o2',:'c1')) = 'not allowed';
select pg_temp.asu(:'B');
select pg_temp.err(format('select public.transfer_preview(%L,%L)',:'o2',:'c0')) = 'xfer: canceled';
select pg_temp.err(format('select public.transfer_preview(%L,%L)',:'o2','AAAA')) = 'xfer: not found';
select public.transfer_preview(:'o2', lower(substr(:'c1',1,4))||'-'||substr(:'c1',5)) as pv \gset
select :'pv'::jsonb @> '{"name":"عمارة النقل","units":4,"leases":2,"bks":1,"due":25,"pre":220,"dep":100,"maint":1,"docs":1,"linked":1,"from":"مكتب أ"}';
select count(*) = 0 from public.records where org_id = :'o1';
\echo === تغيّر سند بعد الرمز: يُرفض القبول، ورمز جديد يعمل
select pg_temp.asu(:'A');
reset role; update public.records set data = data || '{"amount":90}' where org_id=:'o1' and id='x1';
set role authenticated;
select pg_temp.asu(:'B');
select pg_temp.err(format('select public.transfer_accept(%L,%L,%L)',:'o2',:'c1','')) = 'xfer: changed';
select pg_temp.asu(:'A');
select (public.transfer_status(:'o1','p1')->>'stale')::boolean;
select public.transfer_create(:'o1','p1',:'bal',(clock_timestamp()+interval '1 second'))->>'code' as c1 \gset
\echo === القبول: اسم موجود، ثم نسخ كامل
reset role; insert into public.records(org_id,col,id,data) values (:'o2','props','q','{"id":"q","name":"عمارة النقل"}'); set role authenticated;
select pg_temp.asu(:'B');
select pg_temp.err(format('select public.transfer_accept(%L,%L,%L)',:'o2',:'c1','')) = 'xfer: name exists';
\echo === عملتان مختلفتان (021)
select public.set_org_print(:'o2', '{"loc":{"c":"EG","cur":"EGP","sy":"ar"}}');
select pg_temp.err(format('select public.transfer_accept(%L,%L,%L)',:'o2',:'c1','x')) = 'xfer: currency' and pg_temp.err(format('select public.transfer_preview(%L,%L)',:'o2',:'c1')) = 'xfer: currency';
select public.set_org_print(:'o2', '{"loc":{"c":"KW","cur":"KWD","sy":"code"}}');
select public.transfer_accept(:'o2',:'c1','عمارة منقولة')->>'prop' as np \gset
select count(*) = 1 from public.records where org_id=:'o2' and col='props' and id=:'np' and data->>'name'='عمارة منقولة' and data->'got'->>'from'='مكتب أ' and data->'got'->>'files'='1' and data->'hist'->0->>'to'='2026-12-01';
select count(*) = 4 from public.records where org_id=:'o2' and col='units' and prop_id=:'np';
select a.data->>'parentId' = b.id and a.data->'dispute' = '{"stage":"محكمة"}' from public.records a, public.records b where a.org_id=:'o2' and b.org_id=:'o2' and a.data->>'no'='101أ' and b.data->>'no'='101';
select count(*) = 3 from public.records where org_id=:'o2' and col='leases' and prop_id=:'np';
-- 038: أسطر الخصم والإضافي السارية تنتقل بلا أسماء
select data->'adj' = '[{"id":"a1","sign":-1,"a":10,"desc":"خصم","from":"2026-01-01"}]'::jsonb from public.records where org_id=:'o2' and col='leases' and prop_id=:'np' and data->>'rent'='200' and data ? 'depAt';
select data->>'tenantId'='k1' and data->>'mgFrom'='2026-12-01' and data->>'prevDue'='25.000' and not data ? 'depAt' and jsonb_array_length(data->'extras')=1 from public.records where org_id=:'o2' and data->>'no'='ع 1/2026';
select (data->'tax' = '{"r":5,"from":"2027-01-01"}') and (select count(*) = 1 from public.records where org_id=:'o2' and data ? 'tax') from public.records where org_id=:'o2' and data->>'no'='ع 1/2026';
-- 046: العقد المنقول برقم مستعمل عند المستلمة يأخذ التالي ويبقى رقم الورق مرجعاً، وعقدها لا يتغير، والرقم غير المستعمل يبقى
select data->>'prevPaid'='200.000' and data->>'depAt'='owner' and data->>'no' ~ '^ع [0-9]+/[0-9]{4}$' and data->>'no' <> 'ع 2/2026' from public.records where org_id=:'o2' and data->>'oldNo'='ع 2/2026';
select data->>'no'='ع 2/2026' and not data ? 'oldNo' from public.records where org_id=:'o2' and id='kc';
select count(*) = 1 from public.records where org_id=:'o2' and data ? 'oldNo';
select data->>'no'='ح 9/2026' and not data ? 'mgFrom' and data->'bk'->>'inT'='16:00' from public.records where org_id=:'o2' and data ? 'bk' and id<>'kb';
select count(*) = 2 from public.records where org_id=:'o2' and col='tenants';
select count(*) = 1 from public.records where org_id=:'o2' and col='maint';
select count(*) = 0 from public.records where org_id=:'o2' and col='txns';
select count(*) = 0 from public.records where org_id=:'o2' and data::text like '%سر%';
select jsonb_array_length(data->'files')=1 and data->>'code'='VRF-1' and data->'snap'->>'tenantId'='k1' from public.records where org_id=:'o2' and col='docs';
\echo === المستند الملوث: لا ينتقل إلا ملف المخزن السليم، بلا أي محتوى داخل السجل، ويُذكر عدد ما لم ينتقل (041)
select data->'files'->0->>'type'='application/pdf' and data->'files'->0->>'path' like :'o2'||'/%.pdf' and not data->'files'->0 ? 'data' and data->'log'->0->>'n' like '%لم تنتقل: 4 %' from public.records where org_id=:'o2' and col='docs';
select count(*)=0 from public.records where org_id=:'o2' and data::text ~* 'data:|text/html|svg';
\echo === الرمز لمرة واحدة، والملفات تُقرأ حتى تُنسخ فقط
select pg_temp.err(format('select public.transfer_accept(%L,%L,%L)',:'o2',:'c1','x')) = 'xfer: accepted';
select count(*) = 1 from storage.objects;
select path_to as pt from public.transfer_files(:'o2',:'np') \gset
insert into storage.objects(bucket_id,name) values ('docs',:'pt');
select public.transfer_files_done(:'o2',:'np',array[:'pt']) = 0;
select count(*) = 1 from storage.objects;
select not data->'got' ? 'files' from public.records where org_id=:'o2' and id=:'np';
\echo === المسلِّمة: علامة الاستلام، ولا تراجع بعدها، وباقي سجلاتها كما هي
select pg_temp.asu(:'A');
select data->'moved'->'acc'->>'org'='مكتب ب' from public.records where org_id=:'o1' and id='p1';
select pg_temp.err(format('update public.records set data = data - %L where org_id=%L and id=%L','moved',:'o1','p1')) = 'transferred property is locked';
select pg_temp.err(format('select public.transfer_create(%L,%L,%L,%L)',:'o1','p1',:'bal','2030-01-01')) = 'xfer: already accepted';
select public.transfer_status(:'o1','p1')->>'status' = 'accepted';
select count(*) = 1 from public.audit_log where org_id=:'o1' and action='transfer_out';
\echo === الرفض وانتهاء المدة
reset role; insert into public.records(org_id,col,id,data) values (:'o1','props','p2','{"id":"p2","name":"ثانية","moved":{"date":"2026-12-01","arr":"old","dep":"keep"}}'); set role authenticated;
select public.transfer_create(:'o1','p2','{}',clock_timestamp()+interval '1 second')->>'code' as c2 \gset
reset role; update private.prop_transfers set expires_at = now() - interval '1 minute' where code=:'c2'; set role authenticated;
select pg_temp.asu(:'B'); select pg_temp.err(format('select public.transfer_accept(%L,%L,%L)',:'o2',:'c2','')) = 'xfer: expired';
select pg_temp.asu(:'A'); select public.transfer_create(:'o1','p2','{}',clock_timestamp()+interval '1 second')->>'code' as c2 \gset
select pg_temp.asu(:'B'); select public.transfer_reject(:'o2',:'c2');
select pg_temp.asu(:'A'); select public.transfer_status(:'o1','p2')->>'status' = 'rejected';
reset role;
\echo === الهوية: الجواز يُقارن بحروفه (024)
select private.xfer_civil('{"civil":"A1234567"}') <> private.xfer_civil('{"civil":"b1234567"}');
select private.xfer_civil('{"civil":"٢٨٠-0"}') = '2800';
