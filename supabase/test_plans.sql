-- اختبار ملف 075 على قاعدة تجريبية مؤقتة فقط: psql -f supabase/test_plans.sql (المتوقع في سطر ===)
\set ON_ERROR_STOP 0
update private.rec_modes set mode = 'log' where true; -- بيانات هذا الاختبار ناقصة عمداً
\set A '00000000-0000-0000-0000-0000000075a1'
\set S '00000000-0000-0000-0000-0000000075d1'
\set C '00000000-0000-0000-0000-0000000075c1'
insert into auth.users(id,email) values (:'A','a75@x'),(:'S','s75@x'),(:'C','c75@x');
insert into public.profiles(id,is_super_admin) values (:'S',true) on conflict (id) do update set is_super_admin = true;
select set_config('request.jwt.claim.sub', :'A', false);
select public.create_org('اختبار 075','office') as org \gset
insert into public.memberships(org_id,user_id,role) values (:'org', :'C', 'accountant');
update public.memberships set all_props = true;
select id as start from public.plans where code='start' \gset
select id as pro from public.plans where code='pro' \gset
set role anon;
\echo === anon reads plans (4, no prices)
select jsonb_array_length(public.public_plans()->'plans'), public.public_plans()->'plans'->0->'month';
\echo === anon cannot read my_subscription (error)
select public.my_subscription(:'org');
set role authenticated;
\echo === manager cannot define or assign plans (3 errors)
select public.sa_plan_save(null, '{"name":"x"}');
select public.sa_set_subscription(:'org', :'pro', 'month', null, null);
select public.sa_decide_request(gen_random_uuid(), true);
\echo === manager cannot touch plan columns directly (UPDATE 0, permission error on requests)
update public.organizations set units_limit = 9999 where id = :'org';
select * from public.plan_requests;
select set_config('request.jwt.claim.sub', :'S', false);
\echo === owner defines a tiny plan and assigns it
select public.sa_plan_save(null, '{"name":"اختبار","units":"2","users":"2","month":"","year":""}') as tiny \gset
select public.sa_set_subscription(:'org', :'tiny', 'month', date '2027-01-01', null);
select set_config('request.jwt.claim.sub', :'A', false);
\echo === subscription: اختبار 2/2, used 0 units 2 users, renews 2027-02-01
select s->'plan'->>'name', s->'limits', s->'used', s->>'renews' from public.my_subscription(:'org') s;
insert into public.records(org_id,col,id,prop_id,data) values (:'org','props','p1','p1','{"id":"p1"}'),
 (:'org','units','u1','p1','{"id":"u1","propId":"p1"}'),(:'org','units','u2','p1','{"id":"u2","propId":"p1"}');
\echo === third unit refused, editing an existing one is fine (error, INSERT 0 1)
insert into public.records(org_id,col,id,prop_id,data) values (:'org','units','u3','p1','{"id":"u3","propId":"p1"}');
insert into public.records(org_id,col,id,prop_id,data) values (:'org','units','u1','p1','{"id":"u1","propId":"p1","no":"1"}') on conflict (org_id,col,id) do update set data = excluded.data;
reset role;
\echo === restore of an archived unit over the limit is refused (UPDATE 1, INSERT 1, error)
update public.records set data = data || '{"void":{"at":"x"}}' where org_id=:'org' and id='u2';
insert into public.records(org_id,col,id,prop_id,data) values (:'org','units','u3','p1','{"id":"u3","propId":"p1"}');
update public.records set data = data - 'void' where org_id=:'org' and id='u2';
\echo === third user refused (error)
insert into public.memberships(org_id,user_id,role) values (:'org', :'S', 'viewer');
set role authenticated;
select set_config('request.jwt.claim.sub', :'C', false);
\echo === accountant reads but cannot request (اختبار, error)
select public.my_subscription(:'org')->'plan'->>'name';
select public.request_plan(:'org', :'pro', 'year');
select set_config('request.jwt.claim.sub', :'A', false);
\echo === manager requests pro yearly; second request replaces the first
select public.request_plan(:'org', :'start', 'month', 'أول');
select public.request_plan(:'org', :'pro', 'year', 'ثان');
select set_config('request.jwt.claim.sub', :'S', false);
\echo === owner sees one open request and approves it
select plan, current_plan, cycle, note from public.sa_plan_requests() where org_id = :'org';
select public.sa_decide_request(id, true) from public.sa_plan_requests() where org_id = :'org';
select set_config('request.jwt.claim.sub', :'A', false);
\echo === now المحترف 300/15 yearly, request done
select s->'plan'->>'name', s->'limits', s->>'cycle', s->'request'->>'status' from public.my_subscription(:'org') s;
insert into public.records(org_id,col,id,prop_id,data) values (:'org','units','u4','p1','{"id":"u4","propId":"p1"}');
select set_config('request.jwt.claim.sub', :'S', false);
\echo === editing a plan moves its customers (5)
select public.sa_plan_save(:'pro', '{"name":"المحترف","units":"5","users":"15"}') is not null;
reset role;
select units_limit from public.organizations where id=:'org';
\echo === downgrade below usage keeps data, blocks adding (3 units kept, error)
set role authenticated;
select public.sa_set_subscription(:'org', :'tiny', 'month', null, null);
select set_config('request.jwt.claim.sub', :'A', false);
select count(*) from public.records where org_id=:'org' and col='units' and not (data ? 'void');
insert into public.records(org_id,col,id,prop_id,data) values (:'org','units','u5','p1','{"id":"u5","propId":"p1"}');
\echo === read-only account can still request an upgrade (no error)
reset role;
update public.organizations set status='readonly' where id=:'org';
set role authenticated;
select public.request_plan(:'org', :'pro', 'month');
reset role;
select public.sa_plan_save(:'pro', '{"name":"المحترف","units":"300","users":"15"}') from (select set_config('request.jwt.claim.sub', :'S', false)) x;
\echo === 076: USD price saved; Kuwait sees KWD, another country sees USD
select public.sa_plan_save(:'pro', '{"name":"المحترف","units":"300","users":"15","month":"","year":"","monthUsd":"5","yearUsd":""}') is not null from (select set_config('request.jwt.claim.sub', :'S', false)) x;
update public.organizations set status='active' where id=:'org';
set role authenticated;
select set_config('request.jwt.claim.sub', :'A', false);
select s->>'cur', s->'plans'->2->>'monthUsd' from public.my_subscription(:'org') s;
reset role;
update public.organizations set print_cfg = coalesce(print_cfg,'{}') || '{"loc":{"c":"SA"}}' where id=:'org';
set role authenticated;
select s->>'cur' from public.my_subscription(:'org') s;
reset role;
\echo === 076: an older page without USD keys keeps the USD price (5.00)
select public.sa_plan_save(:'pro', '{"name":"المحترف","units":"300","users":"15"}') is not null from (select set_config('request.jwt.claim.sub', :'S', false)) x;
select price_month_usd from public.plans where id=:'pro';
