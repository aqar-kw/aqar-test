-- فحص ملف 025 (صفحة «حسابي»): يعمل داخل عملية تُلغى في آخرها فلا يترك أثراً. أي فشل يوقفه بخطأ.
-- يحتاج صلاحية postgres وقاعدة فارغة طُبِّق عليها setup.sql.
\set ON_ERROR_STOP on
begin;
insert into auth.users(id, email) select ('a0000000-0000-4000-8000-00000000000' || i)::uuid, i || '@t' from generate_series(1, 5) i;
insert into public.profiles(id, full_name, is_super_admin) select ('a0000000-0000-4000-8000-00000000000' || i)::uuid, 'مستخدم ' || i, i = 5 from generate_series(1, 5) i;
-- المنشأة 1: 1 مدير، 2 محاسب، 3 حارس. المنشأة 2: 4 مدير. و5 صاحب النظام
insert into public.organizations(id, name) values ('b0000000-0000-4000-8000-000000000001', 'م1'), ('b0000000-0000-4000-8000-000000000002', 'م2');
insert into public.memberships(org_id, user_id, role) values ('b0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000001', 'manager'), ('b0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000002', 'accountant'),
  ('b0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000003', 'guard'), ('b0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000004', 'manager');
update public.memberships set all_props = role <> 'guard'; -- منذ 043 النطاق صريح
create temp table t_out(name text, ok boolean); grant all on t_out to authenticated;
create function pg_temp.denied(q text) returns boolean language plpgsql as $$ begin execute q; return false; exception when others then return true; end $$;
create function pg_temp.be(i int) returns void language sql as $$ select set_config('request.jwt.claim.sub', 'a0000000-0000-4000-8000-00000000000' || i, true), set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000' || i, 'role', 'authenticated')::text, true) $$;
create function pg_temp.photos() returns bigint language sql as $$ select count(*) from public.acc_photos(array(select ('a0000000-0000-4000-8000-00000000000' || i)::uuid from generate_series(1, 5) i)) $$;
insert into public.app_config(k, v) values ('security_mode', '"dev"') on conflict (k) do update set v = excluded.v;

set local role authenticated;
select pg_temp.be(3); select public.acc_save('{"name":" حارس جديد ","photo":"data:image/jpeg;base64,AAAA","signature":"data:image/png;base64,BBBB","idleMin":90}');
insert into t_out select 'الحارس يغيّر اسمه وحده', (select full_name from public.profiles where id = 'a0000000-0000-4000-8000-000000000003') = 'حارس جديد' and (select count(*) from public.profiles) = 1;
insert into t_out select 'حقول خاصة مرفوضة', pg_temp.denied($$select public.acc_save('{"custom":{"mode":{"mode":"prod"}}}')$$) and pg_temp.denied($$select public.acc_save('{"fields":{"is_super_admin":true}}')$$);
insert into t_out select 'سقف وضع التجربة 120', pg_temp.denied($$select public.acc_save('{"idleMin":121}')$$) and (public.acc_me() ->> 'idle_min')::int = 90;
insert into t_out select 'لا يغيّر السقف إلا صاحب النظام', pg_temp.denied($$select public.acc_set_idle_caps('{"default":60}')$$);
select pg_temp.be(1); insert into t_out select 'المدير يرى صورة موظفه', pg_temp.photos() = 1;
insert into t_out select 'المدير لا يرى توقيع موظفه', public.acc_sign_get() ->> 'signature' is null and pg_temp.denied('select * from public.account_private');
select pg_temp.be(2); insert into t_out select 'المحاسب لا يرى صورة زميله', pg_temp.photos() = 0;
select pg_temp.be(4); insert into t_out select 'مدير منشأة أخرى لا يرى الصورة', pg_temp.photos() = 0;
select pg_temp.be(5); insert into t_out select 'صاحب النظام يغيّر السقف', not pg_temp.denied($$select public.acc_set_idle_caps('{"dev":120,"prod":30,"default":30}')$$);
reset role; update public.app_config set v = '"prod"' where k = 'security_mode';
set local role authenticated; select pg_temp.be(3);
insert into t_out select 'وضع التشغيل ينزل بالمدة إلى 30', (public.acc_me() ->> 'idle_min')::int = 30 and (public.acc_me() ->> 'idle_cap')::int = 30 and pg_temp.denied($$select public.acc_save('{"idleMin":31}')$$);
reset role;
select name, case when ok then 'نجح' else 'فشل' end as result from t_out;
do $$ begin if exists (select 1 from t_out where ok is not true) then raise exception 'فشل فحص 025'; end if; end $$;
rollback;
