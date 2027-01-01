-- اختبار مخطط السجلات بوضع التسجيل فقط (039) على قاعدة تجريبية: psql -f supabase/test_record_schema.sql
-- المتوقع مكتوب في كل سطر === ، ولا يُشغَّل على القاعدة الفعلية.
\set ON_ERROR_STOP 1
update private.rec_modes set mode = 'log' where true; -- بيانات هذا الاختبار ناقصة عمداً، وفرض المخطط له اختباره test_record_enforce.sql
insert into auth.users(id, email) values ('00000000-0000-0000-0000-0000000039a1','a39@x'),('00000000-0000-0000-0000-0000000039b1','b39@x'),('00000000-0000-0000-0000-0000000039c1','c39@x'),('00000000-0000-0000-0000-0000000039d1','d39@x');
insert into public.profiles(id, is_super_admin) values ('00000000-0000-0000-0000-0000000039d1', true) on conflict (id) do update set is_super_admin = true;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000039a1',false);
select public.create_org('مكتب المخطط','office') as org \gset
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000039b1',false);
select public.create_org('مكتب آخر','office') as org2 \gset
insert into public.memberships(org_id,user_id,role,prop_ids) values (:'org','00000000-0000-0000-0000-0000000039c1','accountant','{}');
update public.memberships set all_props = role <> 'guard'; -- منذ 043 النطاق صريح
create temp table want(t text, ok boolean);
grant all on want to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000039a1',false);

\echo === 1) سجلات سليمة: لا مخالفات (العقد قبل وحدته في الطلب نفسه)
insert into public.records(org_id,col,id,data) values
 (:'org','leases','l1','{"id":"l1","no":"ع-1","unitId":"u1","tenantId":"n1","start":"2026-01-01","end":"2026-12-31","per":"m","rent":250.500,"deposit":250,"adj":[{"id":"a","sign":-1,"a":20,"desc":"خصم","from":"2026-02-01","n":3}],"created":{"by":"م","byId":"x","at":"2026-01-01T10:00:00.000Z"}}'),
 (:'org','props','p1','{"id":"p1","name":"عمارة 1","ptype":"res","cat":"سكني","blds":[{"id":"b1","name":"A"}],"costs":{"elec":"tenant"},"sharedParking":[{"loc":"B1","n":60}]}'),
 (:'org','units','u1','{"id":"u1","propId":"p1","bld":"b1","no":"1","floor":"1","type":"شقة","rent":250,"area":90,"svc":true,"dispute":null}'),
 (:'org','tenants','n1','{"id":"n1","name":"مستأجر","kind":"فرد","civil":"","phone":"99999999"}'),
 (:'org','txns','t1','{"id":"t1","kind":"in","cat":"إيجار","amount":250.5,"date":"2026-01-02","propId":"p1","unitId":"u1","leaseId":"l1","tenantId":"n1","at":"2026-01-02T10:00:00.000Z"}'),
 (:'org','maint','m1','{"id":"m1","title":"تكييف","propId":"p1","unitId":"","status":"open","cat":"تكييف","block":"لا","date":"2026-01-05","cost":0}'),
 (:'org','docs','l-l1','{"id":"l-l1","src":"l","ref":"l1","ver":1,"type":"contract","files":[],"log":[{"t":"طباعة","n":"","by":"م","at":"2026-01-02"}],"printed":{"n":1,"first":"2026-01-02T10:00:00.000Z"}}');
insert into want select 'سليم', count(*) = 0 from public.record_issues where col <> 'gate'; -- بوابة الأوراق (066) لها اختبارها

\echo === 2) كل قاعدة تُسجَّل والحفظ ينجح
insert into public.records(org_id,col,id,data) values
 (:'org','units','x1','{"id":"x1","propId":"p1","no":"9","type":"قصر","rent":"300","area":"","foo":1,"util":{"mode":"zz","new":2}}'),
 (:'org','leases','x2','{"id":"x2","unitId":"none","tenantId":"n1","start":"2026-05-01","end":"2026-04-01","rent":-5,"extras":[{"id":"e","amount":-1,"date":"2026-02-30"},{"id":"f","amount":-2,"date":"2026-02-01"}]}'),
 (:'org','txns','x3','{"id":"x3","kind":"in","cat":"صيانة","amount":5,"date":"2026-01-02","leaseId":"l1","unitId":"x1","propId":"p1"}'),
 (:'org','tenants','x4','{"id":"zz","phone":5}'),
 (:'org','maint','x5','[1,2]');
insert into public.records(org_id,col,id,data) select :'org','tenants','x6', jsonb_build_object('id','x6','name',repeat('ا',200),'notes',repeat('ن',400000));
insert into want select 'حُفظت كلها', count(*) = 6 from public.records where id like 'x%';
select rec_id, field, rule, title, detail, link_to from public.record_issues where col <> 'gate' order by 1, 2, 3;
insert into want select 'المخالفات كما هو متوقع', string_agg(rec_id || '.' || field || '=' || rule, ' ' order by rec_id collate "C", field collate "C", rule) =
 'x1.area=empty x1.foo=unknown x1.rent=type x1.type=value x1.util.mode=value x1.util.new=unknown x2.end=order x2.extras.amount=range x2.extras.date=date x2.rent=range x2.unitId=link x3.cat=match x3.unitId=match x4.id=match x4.name=missing x4.phone=type x5.-=type x6.-=size' from public.record_issues where col <> 'gate';

\echo === 3) رابط ناقص يزول حين يصل السجل، والتصحيح يُختم ولا يُمحى، والعودة للمخالفة تفتحها
insert into public.records(org_id,col,id,data) values (:'org','units','none','{"id":"none","propId":"p1","no":"77"}');
insert into want select 'الرابط زال', count(*) = 0 from public.record_issues where rec_id = 'x2' and rule = 'link';
insert into public.records(org_id,col,id,data) values (:'org','units','x1','{"id":"x1","propId":"p1","no":"9","type":"شقة","rent":300}') on conflict (org_id,col,id) do update set data = excluded.data;
insert into want select 'خُتم التصحيح', count(*) = 6 and bool_and(fixed_at is not null) from public.record_issues where rec_id = 'x1';
update public.records set data = data || '{"rent":"300"}' where org_id = :'org' and id = 'x1';
insert into want select 'فُتحت من جديد', count(*) = 1 from public.record_issues where rec_id = 'x1' and fixed_at is null and rule = 'type';

\echo === 4) الفحص الشامل يعطي العدد نفسه، ولا يكتب المستخدم في السجل
select public.check_records(:'org') as n \gset
insert into want select 'الفحص الشامل', :n = count(*) from public.record_issues where fixed_at is null and col <> 'gate';
do $$ begin insert into public.record_issues(org_id,col,rec_id,field,rule) select org_id,'x','x','x','type' from public.records limit 1; raise exception 'BAD'; exception when insufficient_privilege then null; end $$;
do $$ begin delete from public.record_issues where true; raise exception 'BAD'; exception when insufficient_privilege then null; end $$;

\echo === 5) غير المدير لا يرى شيئاً: محاسب، منشأة أخرى، صاحب النظام بلا إذن
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000039c1',false);
insert into want select 'المحاسب', count(*) = 0 from public.record_issues;
update public.records set data = data || '{"note":5}' where org_id = :'org' and id = 'x3';
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000039b1',false);
insert into want select 'منشأة أخرى', count(*) = 0 from public.record_issues;
\set ON_ERROR_STOP 0
\echo (المتوقع: not allowed)
select public.check_records(:'org');
\set ON_ERROR_STOP 1
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000039d1',false);
insert into want select 'صاحب النظام بلا إذن', count(*) = 0 from public.record_issues;
reset role;
insert into want select 'حفظ المحاسب سُجّل', count(*) = 1 from public.record_issues where rec_id = 'x3' and field = 'note' and rule = 'type' and by_id = '00000000-0000-0000-0000-0000000039c1';

\echo === 6) عطل داخل الفحص نفسه أو انتهاء مهلته لا يوقف الحفظ
begin;
alter table public.record_issues rename to record_issues_off;
set local role authenticated; select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000039a1',true);
insert into public.records(org_id,col,id,data) values (:'org','units','y1','{"id":"y1","rent":"5"}');
insert into want select 'عطل الفحص', count(*) = 1 from public.records where id = 'y1';
reset role; alter table public.record_issues_off rename to record_issues;
commit;
begin;
create or replace function private.rec_log(p_rows public.records[], p_found jsonb default null) returns int language plpgsql as $$ begin perform pg_sleep(3); return 0; end $$;
set local statement_timeout = '300ms'; set local role authenticated; select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-0000000039a1',true);
insert into public.records(org_id,col,id,data) values (:'org','units','y2','{"id":"y2","rent":"5"}');
reset role; set local statement_timeout = 0;
do $$ begin if not exists (select 1 from public.records where id = 'y2') then raise exception 'BAD: timeout lost the save'; end if; end $$;
rollback;

\echo === 7) حذف سجل تجريبي يحذف مخالفاته
insert into public.records(org_id,col,id,data) values (:'org','units','z1','{"id":"z1","demo":1,"rent":"5"}');
insert into want select 'تجريبي مُعلَّم', bool_and(demo) and count(*) > 0 from public.record_issues where rec_id = 'z1';
delete from public.records where org_id = :'org' and id = 'z1';
insert into want select 'حُذفت مخالفاته', count(*) = 0 from public.record_issues where rec_id = 'z1';

\echo === النتيجة (كلها t)
select * from want;
do $$ begin if exists (select 1 from want where ok is not true) then raise exception 'FAILED'; end if; end $$;
\echo نجح الاختبار
