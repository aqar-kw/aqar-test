-- اختبار مسار العضويات (042) على قاعدة تجريبية: psql -f supabase/test_members.sql
-- كل سطر في النتيجة يجب أن يكون t ، ولا يُشغَّل على القاعدة الفعلية.
\set ON_ERROR_STOP 1
\set A '00000000-0000-0000-0000-0000000042a1'
\set B '00000000-0000-0000-0000-0000000042b1'
\set C '00000000-0000-0000-0000-0000000042c1'
\set D '00000000-0000-0000-0000-0000000042d1'
\set N '00000000-0000-0000-0000-0000000042e1'
\set S '00000000-0000-0000-0000-0000000042f1'
\set X '00000000-0000-0000-0000-000000004201'
\set P1 '42000000-0000-4000-8000-000000000001'
\set P2 '42000000-0000-4000-8000-000000000002'
insert into auth.users(id, email) values (:'A','a42@x'),(:'B','b42@x'),(:'C','c42@x'),(:'D','d42@x'),(:'N','n42@x'),(:'S','s42@x'),(:'X','x42@x');
insert into public.profiles(id, full_name) select id, email from auth.users where email like '%42@x' on conflict (id) do update set full_name = excluded.full_name;
update public.profiles set is_super_admin = true where id = :'S';
select set_config('request.jwt.claim.sub', :'X', false);
select public.create_org('منشأة أخرى','office') as other \gset
select set_config('request.jwt.claim.sub', :'A', false);
select public.create_org('مكتب العضويات','office') as org \gset
insert into public.records(org_id,col,id,prop_id,data) values
 (:'org','props',:'P1',:'P1',jsonb_build_object('id',:'P1','name','عقار 1','ptype','inv')),
 (:'other','props',:'P2',:'P2',jsonb_build_object('id',:'P2','name','عقار غيرنا','ptype','inv'));
insert into public.memberships(org_id,user_id,role) values (:'org',:'B','accountant'),(:'org',:'C','viewer'),(:'org',:'D','maint');
update public.memberships set all_props = role <> 'guard'; -- منذ 043 النطاق صريح

create temp table want(n serial, t text, ok boolean, got text);
grant all on want to authenticated, service_role; grant all on sequence want_n_seq to authenticated, service_role;
create function pg_temp.try(p_t text, p_sql text, p_want text) returns void language plpgsql as $$
declare k bigint;
begin
  begin execute p_sql; get diagnostics k = row_count; insert into want(t, ok, got) values (p_t, p_want is null and k > 0, 'قُبل ' || k);
  exception when others then insert into want(t, ok, got) values (p_t, p_want is not null and position(p_want in sqlerrm || ' ' || sqlstate) > 0, sqlstate || ' ' || sqlerrm); end;
end $$;
create function pg_temp.upd(o text, u text, r text, a boolean, p text default '{}') returns text language sql as $$
  select format('select public.member_update(%L,%L,%L,%L,%L)', o, u, r, a, p) $$;
create function pg_temp.del(o text, u text) returns text language sql as $$ select format('select public.member_remove(%L,%L)', o, u) $$;
create function pg_temp.adm(by_ text, o text, u text, r text, p text default '{}') returns text language sql as $$
  select format('select public.member_add(%L,%L,%L,%L,%L,%L)', by_, o, u, r, p, p = '{}' and r <> 'guard') $$;
create function pg_temp.is(p_t text, p_ok boolean) returns void language sql as $$ insert into want(t, ok) values (p_t, p_ok) $$;

\echo === الكتابة المباشرة في الجدول مرفوضة حتى من المدير
set role authenticated;
select pg_temp.try('مدير يعدّل الجدول مباشرة', format('update public.memberships set role = ''manager'' where org_id = %L and user_id = %L', :'org', :'B'), '42501');
select pg_temp.try('مدير يوقف مباشرة', format('update public.memberships set active = false where org_id = %L and user_id = %L', :'org', :'B'), '42501');
select pg_temp.try('مدير يضيف مباشرة', format('insert into public.memberships(org_id,user_id,role) values (%L,%L,''viewer'')', :'org', :'N'), '42501');
select pg_temp.try('مدير يحذف مباشرة', format('delete from public.memberships where org_id = %L and user_id = %L', :'org', :'B'), '42501');
select pg_temp.try('الإضافة لا تُستدعى من المتصفح', pg_temp.adm(:'A', :'org', :'N', 'viewer'), '42501');
select pg_temp.try('ولا القلب المشترك', format('select private.member_apply(''update'',%L,%L,''manager'',true,''{}'',null,null)', :'org', :'B'), '42501');
select pg_temp.is('المدير يقرأ أعضاء منشأته', count(*) = 4) from public.memberships where org_id = :'org';

\echo === التعديل والإيقاف عبر المسار
select pg_temp.try('تغيير الدور', pg_temp.upd(:'org', :'B', 'viewer', true), null);
select pg_temp.is('تغيّر الدور فعلاً', role = 'viewer' and active) from public.memberships where org_id = :'org' and user_id = :'B';
select pg_temp.try('إيقاف', pg_temp.upd(:'org', :'C', 'viewer', false), null);
select pg_temp.is('صار موقوفاً', not active) from public.memberships where org_id = :'org' and user_id = :'C';
select pg_temp.try('إعادة تفعيل', pg_temp.upd(:'org', :'C', 'viewer', true), null);
select pg_temp.try('حارس بعقار من المنشأة', pg_temp.upd(:'org', :'C', 'guard', true, '{'||:'P1'||'}'), null);
select pg_temp.is('خُصص له العقار', prop_ids = array[:'P1']::uuid[]) from public.memberships where org_id = :'org' and user_id = :'C';
select pg_temp.try('حارس بعقار منشأة أخرى', pg_temp.upd(:'org', :'C', 'guard', true, '{'||:'P1'||','||:'P2'||'}'), 'ليس من عقارات منشأتك');
select pg_temp.try('حارس بلا عقار', pg_temp.upd(:'org', :'C', 'guard', true), 'عقاراً واحداً');
select pg_temp.try('دور غير معروف', pg_temp.upd(:'org', :'B', 'owner', true), 'اختر الدور');
select pg_temp.try('دور مستأجر', pg_temp.upd(:'org', :'B', 'tenant', true), 'اختر الدور');
select pg_temp.try('بلا دور', pg_temp.upd(:'org', :'B', null, true), 'اختر الدور');
select pg_temp.try('عضو منشأة أخرى', pg_temp.upd(:'org', :'X', 'viewer', true), 'ليس في منشأتك');
select pg_temp.try('منشأة أخرى', pg_temp.upd(:'other', :'X', 'viewer', true), 'لمدير المنشأة فقط');
select pg_temp.try('إزالة من منشأة أخرى', pg_temp.del(:'other', :'X'), 'لمدير المنشأة فقط');

\echo === آخر مدير
select pg_temp.try('خفض دور آخر مدير', pg_temp.upd(:'org', :'A', 'viewer', true), 'آخر مدير');
select pg_temp.try('إيقاف آخر مدير', pg_temp.upd(:'org', :'A', 'manager', false), 'آخر مدير');
select pg_temp.try('إزالة آخر مدير', pg_temp.del(:'org', :'A'), 'آخر مدير');
select pg_temp.try('حفظ المدير نفسه بلا تغيير', pg_temp.upd(:'org', :'A', 'manager', true), null);
select pg_temp.try('ترقية مدير ثانٍ', pg_temp.upd(:'org', :'B', 'manager', true), null);
select pg_temp.try('المدير لا يخفض نفسه وإن وُجد غيره', pg_temp.upd(:'org', :'A', 'viewer', true), 'يفعلها مدير آخر');
select pg_temp.try('خفض المدير الثاني', pg_temp.upd(:'org', :'B', 'viewer', true), null);

\echo === من ليس مديراً
select set_config('request.jwt.claim.sub', :'B', false);
select pg_temp.try('مشاهد يرفع نفسه', pg_temp.upd(:'org', :'B', 'manager', true), 'لمدير المنشأة فقط');
select pg_temp.try('مشاهد يزيل غيره', pg_temp.del(:'org', :'D'), 'لمدير المنشأة فقط');
select set_config('request.jwt.claim.sub', :'S', false);
select pg_temp.try('صاحب النظام لا يعدّل عضوية', pg_temp.upd(:'org', :'B', 'manager', true), 'لمدير المنشأة فقط');
select set_config('request.jwt.claim.sub', '', false);
select pg_temp.try('بلا دخول', pg_temp.del(:'org', :'D'), 'سجّل الدخول');
reset role; set role anon;
do $$ begin perform public.member_remove(null, null); raise exception 'bad'; exception when insufficient_privilege then null; end $$;
reset role;
-- مدير موقوف
insert into public.memberships(org_id,user_id,role,active) values (:'other',:'D','manager',false);
select set_config('request.jwt.claim.sub', :'D', false); set role authenticated;
select pg_temp.try('مدير موقوف', pg_temp.upd(:'other', :'X', 'viewer', true), 'لمدير المنشأة فقط');
reset role;

\echo === الإضافة من دالة الخادم
set role service_role; select set_config('request.jwt.claim.sub', '', false);
select pg_temp.try('إضافة بطلب المدير', pg_temp.adm(:'A', :'org', :'N', 'guard', '{'||:'P1'||'}'), null);
select set_config('request.jwt.claim.sub', '', false);
select pg_temp.try('إضافة مكررة', pg_temp.adm(:'A', :'org', :'N', 'viewer'), 'موجود في المنشأة');
select pg_temp.try('إضافة بطلب غير المدير', pg_temp.adm(:'B', :'org', :'X', 'viewer'), 'لمدير المنشأة فقط');
select pg_temp.try('إضافة بلا طالب', pg_temp.adm(null, :'org', :'X', 'viewer'), 'سجّل الدخول');
select pg_temp.try('إضافة صاحب النظام', pg_temp.adm(:'A', :'org', :'S', 'viewer'), 'صاحب النظام');
select pg_temp.try('إضافة حارس بعقار غيرنا', pg_temp.adm(:'A', :'org', :'X', 'guard', '{'||:'P2'||'}'), 'ليس من عقارات منشأتك');
select pg_temp.try('صاحب النظام يضيف بلا إذن دعم', pg_temp.adm(:'S', :'org', :'X', 'viewer'), 'لمدير المنشأة فقط');
reset role;
insert into public.support_grants(org_id, granted_by, level) values (:'org', :'A', 'full');
insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (:'org', :'S', 'support_open', 'organizations', :'org');
set role service_role;
select pg_temp.try('ويضيف بإذن «تحكم كامل»', pg_temp.adm(:'S', :'org', :'X', 'viewer'), null);
reset role;
-- صاحب النظام داخل منشأة (إدخال يدوي): لا يُدار منها
insert into public.memberships(org_id,user_id,role) values (:'org',:'S','viewer');
select set_config('request.jwt.claim.sub', :'A', false); set role authenticated;
select pg_temp.try('تعديل صاحب النظام', pg_temp.upd(:'org', :'S', 'accountant', true), 'صاحب النظام');
select pg_temp.try('إزالة صاحب النظام', pg_temp.del(:'org', :'S'), 'صاحب النظام');

\echo === الإزالة وحد الباقة والقراءة فقط
select pg_temp.try('إزالة عضو', pg_temp.del(:'org', :'D'), null);
select pg_temp.is('أُزيل فعلاً', count(*) = 0) from public.memberships where org_id = :'org' and user_id = :'D';
select pg_temp.try('إزالته مرة ثانية', pg_temp.del(:'org', :'D'), 'ليس في منشأتك');
reset role; update public.organizations set users_limit = 1 where id = :'org'; set role authenticated;
select pg_temp.try('إيقاف مع بلوغ الحد', pg_temp.upd(:'org', :'B', 'viewer', false), null);
select pg_temp.try('تفعيل فوق الحد', pg_temp.upd(:'org', :'B', 'viewer', true), 'حد المستخدمين');
reset role; update public.organizations set users_limit = null, status = 'readonly' where id = :'org'; set role authenticated;
select pg_temp.try('الحساب للقراءة فقط', pg_temp.del(:'org', :'B'), 'للقراءة فقط');
reset role;

\echo === سجل التدقيق: من ومتى ومن أي دور إلى أي دور، بلا سطور للمرفوض أو لما لم يتغير
select pg_temp.is('سجل تغيير الدور', count(*) = 1) from public.audit_log where org_id = :'org' and table_name = 'memberships' and action = 'update'
  and user_id = :'A' and before ->> 'user_id' = :'B' and before ->> 'role' = 'accountant' and after ->> 'role' = 'viewer';
select pg_temp.is('سجل الإيقاف', count(*) = 1) from public.audit_log where org_id = :'org' and table_name = 'memberships' and user_id = :'A' and before ->> 'user_id' = :'C' and before ->> 'active' = 'true' and after ->> 'active' = 'false';
select pg_temp.is('سجل الإزالة', count(*) = 1) from public.audit_log where org_id = :'org' and table_name = 'memberships' and action = 'delete' and user_id = :'A' and before ->> 'user_id' = :'D';
select pg_temp.is('سجل الإضافة باسم من أضاف', count(*) = 1) from public.audit_log where org_id = :'org' and table_name = 'memberships' and action = 'insert' and user_id = :'A' and after ->> 'user_id' = :'N';
select pg_temp.is('لا سطر لحفظ بلا تغيير', count(*) = 0) from public.audit_log where org_id = :'org' and table_name = 'memberships' and action = 'update' and before = after;

\echo === النتيجة (كلها t)
select t, ok, left(got, 100) as got from want order by n;
select count(*) filter (where ok) as "ناجح", count(*) filter (where ok is not true) as "فاشل" from want;
