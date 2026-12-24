-- فحص العزل في محرك «حسابي»: يعمل داخل عملية تُلغى في آخرها، فلا يترك أثراً.
-- يحتاج صلاحية postgres وقاعدة طُبِّق عليها 001_account_engine.sql. أي فشل يوقف الملف بخطأ واضح.
\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('aaaaaaaa-0000-4000-8000-000000000001'), ('bbbbbbbb-0000-4000-8000-000000000002');
create temp table t_out(name text, ok boolean); grant all on t_out to authenticated, anon;
create function pg_temp.denied(q text) returns boolean language plpgsql as $$ begin execute q; return false; exception when others then return true; end $$;
create or replace function acc_hooks.on_save(p_user uuid, p jsonb) returns void language plpgsql set search_path = '' as $$
begin if p ->> 'name' = 'فشل' then raise exception 'x'; end if; end $$;

-- المستخدم أ يحفظ
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-4000-8000-000000000001","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'aaaaaaaa-0000-4000-8000-000000000001', true);
select public.acc_save('{"name":"مستخدم أ","photo":"data:image/jpeg;base64,AAAA","idleMin":20,"signature":"data:image/png;base64,BBBB","signMode":"manual"}');
insert into t_out select 'صاحب الحساب يقرأ صورته ومدته', public.acc_me() ->> 'photo' = 'data:image/jpeg;base64,AAAA' and (public.acc_me() ->> 'idle_min')::int = 20;
insert into t_out select 'صاحب الحساب يقرأ توقيعه', public.acc_sign_get() ->> 'signature' = 'data:image/png;base64,BBBB' and public.acc_sign_get() ->> 'mode' = 'manual';
select public.acc_save('{"stamp":"data:image/png;base64,CCCC"}');
insert into t_out select 'حفظ حقل لا يمسح غيره', public.acc_sign_get() ->> 'signature' = 'data:image/png;base64,BBBB' and public.acc_me() ->> 'photo' is not null;
insert into t_out select 'سقف الخمول مطبق في القاعدة', pg_temp.denied($$select public.acc_save('{"idleMin":600}')$$) and pg_temp.denied($$select public.acc_save('{"idleMin":1}')$$);
insert into t_out select 'صورة غير صالحة مرفوضة', pg_temp.denied($$select public.acc_save('{"photo":"javascript:alert(1)"}')$$) and pg_temp.denied($$select public.acc_save('{"photo":"data:image/svg+xml;base64,AAAA"}')$$);
insert into t_out select 'حقل غير معروف مرفوض', pg_temp.denied($$select public.acc_save('{"user_id":"x"}')$$);
insert into t_out select 'فشل جزء يلغي الكل', pg_temp.denied($$select public.acc_save('{"name":"فشل","idleMin":33}')$$) and (public.acc_me() ->> 'idle_min')::int = 20;
insert into t_out select 'المستخدم لا يغيّر سقف الخمول', pg_temp.denied($$select public.acc_set_idle_caps('{"default":1440}')$$);
select public.acc_push_subscribe('https://push.example/1', 'k', 'a', 'ua'); select public.acc_push_set_events('https://push.example/1', array['new']);
reset role; insert into public.login_attempts(ident, ok, user_id) values ('a', true, 'aaaaaaaa-0000-4000-8000-000000000001');

-- المستخدم ب لا يصل إلى شيء من أ
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"bbbbbbbb-0000-4000-8000-000000000002","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'bbbbbbbb-0000-4000-8000-000000000002', true);
insert into t_out select 'ب لا يرى توقيع أ', public.acc_sign_get() ->> 'signature' is null;
insert into t_out select 'ب لا يرى صورة أ', not exists (select 1 from public.acc_photos(array['aaaaaaaa-0000-4000-8000-000000000001']::uuid[]));
insert into t_out select 'ب لا يرى سجل دخول أ', not exists (select 1 from public.acc_logins(100));
insert into t_out select 'ب لا يقرأ الجداول مباشرة', pg_temp.denied('select * from public.account_private') and pg_temp.denied('select * from public.account_profile') and pg_temp.denied('select * from public.account_push') and pg_temp.denied('select * from public.login_attempts') and pg_temp.denied('select * from public.account_config');
insert into t_out select 'ب لا يكتب في الجداول مباشرة', pg_temp.denied($$update public.account_private set signature = null$$) and pg_temp.denied($$insert into public.account_profile(user_id) values ('bbbbbbbb-0000-4000-8000-000000000002')$$) and pg_temp.denied('delete from public.account_push');
insert into t_out select 'ب لا يستدعي دوال النظام الداخلية', pg_temp.denied($$select acc_hooks.on_save('aaaaaaaa-0000-4000-8000-000000000001','{}')$$);
insert into t_out select 'ب لا يعدّل إشعارات جهاز أ', pg_temp.denied($$select public.acc_push_set_events('https://push.example/1', '{}')$$) and public.acc_push_events('https://push.example/1') is null;
select public.acc_push_unsubscribe('https://push.example/1');
select public.acc_save('{"signature":null,"name":"مستخدم ب"}');
reset role;
insert into t_out select 'محاولات ب لم تغيّر شيئاً عند أ', (select signature from public.account_private where user_id = 'aaaaaaaa-0000-4000-8000-000000000001') = 'data:image/png;base64,BBBB' and exists (select 1 from public.account_push where user_id = 'aaaaaaaa-0000-4000-8000-000000000001' and events = '{new}');

-- الزائر بلا دخول
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true), set_config('request.jwt.claim.sub', '', true);
insert into t_out select 'الزائر ممنوع من كل الدوال', pg_temp.denied('select public.acc_me()') and pg_temp.denied('select public.acc_sign_get()') and pg_temp.denied($$select public.acc_save('{}')$$) and pg_temp.denied('select * from public.acc_logins(5)');
reset role;
select name, case when ok then 'نجح' else 'فشل' end as result from t_out;
do $$ begin if exists (select 1 from t_out where ok is not true) then raise exception 'فشل فحص العزل'; end if; end $$;
rollback;
