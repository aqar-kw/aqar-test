-- فحص ملف 027 (الأجهزة وسجل النشاط): يعمل داخل عملية تُلغى في آخرها. يحتاج صلاحية postgres وقاعدة فارغة طُبِّق عليها setup.sql.
\set ON_ERROR_STOP on
begin;
insert into auth.users(id, email) select ('a0000000-0000-4000-8000-00000000000' || i)::uuid, i || '@phone.t' from generate_series(1, 5) i;
insert into public.profiles(id, full_name, phone, is_super_admin) select ('a0000000-0000-4000-8000-00000000000' || i)::uuid, 'مستخدم ' || i, '9650000000' || i, i = 5 from generate_series(1, 5) i;
-- المنشأة 1: 1 مدير، 2 محاسب، 3 حارس. المنشأة 2: 4 مدير، والمستخدم 2 مدير فيها أيضاً. و5 صاحب النظام
insert into public.organizations(id, name) values ('b0000000-0000-4000-8000-000000000001', 'م1'), ('b0000000-0000-4000-8000-000000000002', 'م2');
insert into public.memberships(org_id, user_id, role) values ('b0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000001', 'manager'), ('b0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000002', 'accountant'),
  ('b0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000003', 'guard'), ('b0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000004', 'manager'), ('b0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000002', 'manager');
update public.memberships set all_props = role <> 'guard'; -- منذ 043 النطاق صريح
insert into public.records(org_id, col, id, data) values ('b0000000-0000-4000-8000-000000000001', 'props', 'p1', '{"name":"ع"}');
-- جلسات: للمدير 11 و12 و13، وللحارس 31، وللمحاسب 21
insert into auth.sessions(id, user_id, created_at, user_agent) select ('c0000000-0000-4000-8000-0000000000' || n)::uuid, ('a0000000-0000-4000-8000-00000000000' || left(n, 1))::uuid, now(), 'Deno' from unnest(array['11','12','13','21','31']) n;
create temp table t_out(name text, ok boolean); grant all on t_out to authenticated, anon;
create function pg_temp.denied(q text) returns boolean language plpgsql as $$ begin execute q; return false; exception when others then return true; end $$;
create function pg_temp.be(u int, s text) returns void language sql as $$ select set_config('request.jwt.claim.sub', 'a0000000-0000-4000-8000-00000000000' || u, true),
  set_config('request.jwt.claims', (json_build_object('sub', 'a0000000-0000-4000-8000-00000000000' || u, 'role', 'authenticated')::jsonb || case when s is null then '{}' else jsonb_build_object('session_id', 'c0000000-0000-4000-8000-0000000000' || s) end)::text, true),
  set_config('request.headers', '{"x-forwarded-for":"192.0.2.9, 10.0.0.1"}', true) $$;
set local role authenticated;
select pg_temp.be(1, '11'); insert into t_out select 'أول جهاز معروف بلا تنبيه', public.acc_beat('dev-a', 'UA-A') -> 'fresh' = '[]';
select pg_temp.be(1, '12'); insert into t_out select 'الجهاز الجديد لا يرى تنبيهاً عن نفسه', public.acc_beat('dev-b', 'UA-B') -> 'fresh' = '[]';
insert into t_out select 'ولا يؤكد نفسه', pg_temp.denied($$select public.acc_device_known('dev-b')$$);
select pg_temp.be(1, '11'); insert into t_out select 'الجهاز المعروف يُنبَّه بالجديد وعنوانه', (public.acc_beat('dev-a', 'UA-A') -> 'fresh' -> 0 ->> 'device') = 'dev-b' and (public.acc_beat('dev-a', 'UA-A') -> 'fresh' -> 0 ->> 'ip') = '192.0.2.9';
insert into t_out select 'القائمة: 3 أجهزة وهذا أولها', (select count(*) from public.acc_devices()) = 3 and (select current and device = 'dev-a' and ua = 'UA-A' from public.acc_devices() limit 1);
select public.acc_device_name('dev-b', 'هاتف المكتب'); insert into t_out select 'التسمية', exists (select 1 from public.acc_devices() where name = 'هاتف المكتب');
insert into t_out select 'لا يُخرج جلسة غيره', public.acc_devices_end(array['c0000000-0000-4000-8000-000000000031']::uuid[]) = 0;
insert into t_out select 'خروج من المحدد', public.acc_devices_end(array['c0000000-0000-4000-8000-000000000012']::uuid[]) = 1;
insert into t_out select 'وبقي غيره', (select count(*) from public.acc_devices()) = 2;
insert into t_out select 'هذا الجهاز لا يخرج بالقائمة', public.acc_devices_end(array['c0000000-0000-4000-8000-000000000011']::uuid[]) = 0;
insert into t_out select 'هذا الجهاز يقرأ', (select count(*) from public.records) = 1 and not pg_temp.denied('select public.acc_check_session()');
select pg_temp.be(1, '12'); insert into t_out select 'الجهاز المُخرَج مرفوض فوراً ولا يقرأ', pg_temp.denied('select public.acc_check_session()') and (select count(*) from public.records) = 0;
insert into t_out select 'ولا يكتب', pg_temp.denied($$insert into public.records(org_id, col, id, data) values ('b0000000-0000-4000-8000-000000000001', 'props', 'p2', '{}')$$);
select pg_temp.be(1, null); insert into t_out select 'رمز بلا رقم جلسة يعمل كما كان', not pg_temp.denied('select public.acc_check_session()') and (select count(*) from public.records) = 1;
select pg_temp.be(1, '11'); insert into t_out select '«لست أنا» ينسى الجهاز', public.acc_device_reject('dev-b') = 0 and public.acc_beat('dev-a', 'UA-A') -> 'fresh' = '[]';
insert into t_out select 'خروج من كل الأجهزة الأخرى', public.acc_devices_end(null) = 1;
insert into t_out select 'وبقي هذا الجهاز وحده', (select count(*) from public.acc_devices()) = 1;
insert into t_out select 'المدير لا يُخرج مديراً لمنشأة أخرى', pg_temp.denied($$select public.acc_user_end('a0000000-0000-4000-8000-000000000002')$$) and pg_temp.denied($$select public.acc_user_end('a0000000-0000-4000-8000-000000000005')$$);
insert into t_out select 'المدير يُخرج موظفه', public.acc_user_end('a0000000-0000-4000-8000-000000000003') = 1;
select pg_temp.be(3, null); insert into t_out select 'الموظف لا يُخرج مديره', pg_temp.denied($$select public.acc_user_end('a0000000-0000-4000-8000-000000000001')$$);
insert into t_out select 'سجل الموظف فيه إخراجه', (select kind from public.acc_activity() limit 1) = 'admin_out';
select public.acc_save('{"nameEn":"Ali Hasan","quiet":[1320,420]}');
insert into t_out select 'الاسم بالإنجليزية ووقت الهدوء', public.acc_me() ->> 'name_en' = 'Ali Hasan' and public.acc_me() -> 'quiet' = '[1320, 420]' and pg_temp.denied($$select public.acc_save('{"nameEn":"علي"}')$$) and pg_temp.denied($$select public.acc_save('{"quiet":[5,5]}')$$) and public.acc_save('{"quiet":null}') -> 'quiet' = 'null';
select public.acc_close_request(true, 'تركت العمل');
insert into t_out select 'الموظف لا يرى الطلبات', (select count(*) from public.acc_close_list()) = 0 and public.acc_me() ->> 'close_at' is not null;
select pg_temp.be(1, '11'); insert into t_out select 'المدير يرى طلب الإغلاق', (select note from public.acc_close_list()) = 'تركت العمل';
select pg_temp.be(4, null); insert into t_out select 'ومدير منشأة أخرى لا يراه', (select count(*) from public.acc_close_list()) = 0;
insert into t_out select 'الجداول مغلقة', pg_temp.denied('select * from public.account_sessions') and pg_temp.denied('select * from public.account_activity') and pg_temp.denied('select * from public.account_devices') and pg_temp.denied('select * from public.account_close');
reset role; update auth.users set encrypted_password = 'x' where id = 'a0000000-0000-4000-8000-000000000001'; update auth.users set email = '2222@phone.t' where id = 'a0000000-0000-4000-8000-000000000001'; update public.profiles set phone = '96500000099' where id = 'a0000000-0000-4000-8000-000000000001';
set local role authenticated; select pg_temp.be(1, '11'); select public.acc_activity_tag();
insert into t_out select 'كلمة السر والجوال في السجل بجهازهما، بلا البريد الداخلي', (select count(*) from public.acc_activity() where kind in ('password','phone') and device = 'dev-a') = 2 and not exists (select 1 from public.acc_activity() where kind = 'email') and public.acc_me() ->> 'pw_at' is not null;
set local role anon; insert into t_out select 'الزائر', false where not pg_temp.denied('select public.acc_devices()');
reset role;
select name, case when ok then 'نجح' else 'فشل' end as result from t_out;
do $$ begin if exists (select 1 from t_out where ok is not true) then raise exception 'فشل فحص 027'; end if; end $$;
rollback;
