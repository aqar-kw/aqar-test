-- فحص 031 على قاعدة محلية (ليس على قاعدة الموقع). كل سطر يجب أن يبدأ بـ ok
begin;
create or replace function pg_temp.chk(n text, v boolean) returns void language plpgsql as $$ begin raise notice '% %', case when v then 'ok  ' else 'FAIL' end, n; end $$;
create or replace function pg_temp.as_user(n int) returns void language plpgsql as $$ begin
  perform set_config('request.jwt.claim.sub', case when n > 0 then 'f0000000-0000-0000-0000-00000000000' || n else '' end, true);
  perform set_config('request.jwt.claims', case when n > 0 then json_build_object('session_id', 'e0000000-0000-0000-0000-00000000000' || n)::text else '' end, true); end $$;
create or replace function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlerrm; end $$;
create temp view d as select (now() at time zone 'Asia/Kuwait')::date t; grant select on d to public;
insert into auth.users(id, email) select ('f0000000-0000-0000-0000-00000000000' || n)::uuid, 'p' || n || '@x.t' from generate_series(1, 6) n;
insert into public.profiles(id, full_name) select id, 'م' from auth.users where id::text like 'f000%' on conflict do nothing;
insert into auth.sessions(id, user_id) select ('e0000000-0000-0000-0000-00000000000' || n)::uuid, ('f0000000-0000-0000-0000-00000000000' || n)::uuid from generate_series(1, 6) n;
insert into public.organizations(id, name, status) values ('fa000000-0000-0000-0000-000000000001', 'منشأة أ', 'active'), ('fa000000-0000-0000-0000-000000000002', 'منشأة ب', 'active');
insert into public.memberships(org_id, user_id, role, prop_ids) values
  ('fa000000-0000-0000-0000-000000000001', 'f0000000-0000-0000-0000-000000000001', 'manager', '{}'), ('fa000000-0000-0000-0000-000000000001', 'f0000000-0000-0000-0000-000000000002', 'guard', '{fb000000-0000-0000-0000-000000000001}'),
  ('fa000000-0000-0000-0000-000000000001', 'f0000000-0000-0000-0000-000000000003', 'maint', '{}'), ('fa000000-0000-0000-0000-000000000002', 'f0000000-0000-0000-0000-000000000004', 'manager', '{}'),
  ('fa000000-0000-0000-0000-000000000001', 'f0000000-0000-0000-0000-000000000005', 'viewer', '{}'), ('fa000000-0000-0000-0000-000000000001', 'f0000000-0000-0000-0000-000000000006', 'accountant', '{}');
update public.memberships set all_props = role <> 'guard'; -- منذ 043 النطاق صريح
set local session_replication_role = replica;
insert into public.records(org_id, col, id, prop_id, data) select 'fa000000-0000-0000-0000-000000000001', x.c, x.i, x.p, x.d from d, lateral (values
  ('props', 'fb000000-0000-0000-0000-000000000001', 'fb000000-0000-0000-0000-000000000001', '{"name":"برج أ"}'::jsonb), ('props', 'fb000000-0000-0000-0000-000000000002', 'fb000000-0000-0000-0000-000000000002', '{"name":"برج ب"}'),
  ('units', 'u1', 'fb000000-0000-0000-0000-000000000001', '{"no":"1","propId":"fb000000-0000-0000-0000-000000000001"}'), ('units', 'u2', 'fb000000-0000-0000-0000-000000000002', '{"no":"2","propId":"fb000000-0000-0000-0000-000000000002"}'),
  ('leases', 'l1', null, jsonb_build_object('unitId', 'u1', 'start', t - 4, 'rent', 100)), ('leases', 'l2', null, jsonb_build_object('unitId', 'u2', 'start', t - 4, 'rent', 100)),
  ('leases', 'l3', null, jsonb_build_object('unitId', 'u2', 'start', t - 4, 'rent', 100)), ('txns', 't3', null, '{"leaseId":"l3","kind":"in","cat":"إيجار","amount":100}'),
  ('leases', 'l4', null, jsonb_build_object('unitId', 'u1', 'start', t - 1, 'rent', 100, 'pay', '{"g":3}'::jsonb)), ('leases', 'l5', null, jsonb_build_object('unitId', 'u1', 'start', t - 330, 'end', t + 30, 'rent', 0)),
  ('leases', 'l6', null, jsonb_build_object('unitId', 'u1', 'start', t - 330, 'end', t + 5, 'rent', 0)), ('leases', 'l7', null, jsonb_build_object('unitId', 'u1', 'start', t - 330, 'end', t + 15, 'rent', 0))) x(c, i, p, d);
set local session_replication_role = origin;
set local role authenticated;
do $$ begin for n in 1..5 loop perform pg_temp.as_user(n); perform public.acc_push_subscribe('https://fcm.googleapis.com/' || n, 'k', 'a', 'ua'); end loop; end $$;
select pg_temp.as_user(1);
select pg_temp.chk('الجهاز الجديد بكل الأنواع', public.acc_push_events('https://fcm.googleapis.com/1') = array['late','end','mnt','apr']);
select pg_temp.chk('جهاز غيري لا يظهر', public.acc_push_events('https://fcm.googleapis.com/2') is null);
select pg_temp.chk('المستخدم لا يقرأ المفاتيح ولا الطابور', pg_temp.err('select * from public.push_config') <> '' and pg_temp.err('select * from public.push_queue') <> '' and pg_temp.err('select public.push_keys()') <> '' and pg_temp.err($$select public.push_take('x')$$) <> '' and pg_temp.err($$select public.push_dead('{}')$$) <> '' and pg_temp.err('select private.push_daily()') <> '');
reset role;
select private.push_daily();
create temp view q as select right(user_id::text, 1) u, kind, title, body from public.push_queue where sent_at is null;
select pg_temp.chk('المدير: عقدان متأخران بلا المدفوع ولا الذي في مهلته', (select title || '|' || body from q where u = '1' and kind = 'late') = 'إيجار متأخر: عقدان|برج أ وحدة 1، برج ب وحدة 2');
select pg_temp.chk('الحارس: عقاره فقط', (select body from q where u = '2' and kind = 'late') = 'برج أ وحدة 1' and not exists (select 1 from q where u = '2' and kind <> 'late'));
select pg_temp.chk('نهاية العقد بعد 30 يوماً و5 أيام لا 15', (select title from q where u = '1' and kind = 'end') = 'ينتهي قريباً: عقدان');
select pg_temp.chk('فني الصيانة ومنشأة أخرى ومن لم يفعّل: لا شيء', not exists (select 1 from q where u in ('3', '4', '6')));
select private.push_daily();
select pg_temp.chk('لا تكرار في اليوم نفسه', (select count(*) from q) = 5);
update public.push_queue set ref = ref || ':أمس' where ref like 'day:%'; select private.push_daily();
select pg_temp.chk('لا تكرار في اليوم التالي', (select count(*) from q) = 5);
select pg_temp.as_user(1);
insert into public.records(org_id, col, id, prop_id, data) values ('fa000000-0000-0000-0000-000000000001', 'maint', 'm1', 'fb000000-0000-0000-0000-000000000001', '{"title":"تسريب ماء","unitId":"u1","status":"open"}');
select pg_temp.chk('الصيانة: للفني والمشاهد لا لمن سجّلها ولا للحارس', (select string_agg(u, '' order by u) from q where kind = 'mnt') = '35' and (select body from q where u = '3') = 'تسريب ماء · برج أ وحدة 1');
insert into public.records(org_id, col, id, prop_id, data) select 'fa000000-0000-0000-0000-000000000001', 'maint', 'n' || n, 'fb000000-0000-0000-0000-000000000001', '{"title":"x","status":"open"}' from generate_series(1, 4) n;
select pg_temp.chk('دفعة طلبات: إشعار واحد', (select count(*) from q where u = '3') = 2 and exists (select 1 from q where u = '3' and title = 'صيانة: 4 طلبات جديدة'));
update public.records set data = data || '{"cost":5}' where col = 'maint' and org_id = 'fa000000-0000-0000-0000-000000000001';
select pg_temp.chk('التعديل لا يرسل', (select count(*) from q where u = '3') = 2);
insert into public.account_profile(user_id, quiet_from, quiet_to) values ('f0000000-0000-0000-0000-000000000003', 0, 1440) on conflict (user_id) do update set quiet_from = 0, quiet_to = 1440;
delete from auth.sessions where user_id = 'f0000000-0000-0000-0000-000000000005';
select pg_temp.chk('السر الخاطئ مرفوض', pg_temp.err($$select public.push_take('x')$$) = 'denied');
create temp table tk as select x from jsonb_array_elements(public.push_take((select v from public.push_config where k = 'secret'))) x;
select pg_temp.chk('الهدوء والجهاز الخارج لا يصلهما', (select string_agg(distinct right(x->>'endpoint', 1), '') from tk) = '12');
select pg_temp.chk('ما أُخذ لا يؤخذ ثانية، والهادئ ينتظر', public.push_take((select v from public.push_config where k = 'secret')) = '[]' and (select count(*) from q) = 2);
select pg_temp.chk('المفاتيح تُحفظ أول مرة فقط', public.push_keys('https://a.b/functions/v1/push', 'P1', 'R1')->>'pub' = 'P1' and public.push_keys(null, 'P2', 'R2')->>'pub' = 'P1');
set local role authenticated; select pg_temp.as_user(4); select public.acc_push_subscribe('https://fcm.googleapis.com/1', 'k', 'a', 'ua');
select pg_temp.chk('الجهاز انتقل لمن دخل منه', public.acc_push_events('https://fcm.googleapis.com/1') is not null); select pg_temp.as_user(1); select pg_temp.chk('ولم يعد للأول', public.acc_push_events('https://fcm.googleapis.com/1') is null);
rollback;
