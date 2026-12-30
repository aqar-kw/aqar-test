-- فحص 061 على قاعدة محلية (ليس على قاعدة الموقع). كل سطر يجب أن يبدأ بـ ok
begin;
create or replace function pg_temp.chk(n text, v boolean) returns void language plpgsql as $$ begin raise notice '% %', case when v then 'ok  ' else 'FAIL' end, n; end $$;
create or replace function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlerrm; end $$;
\set o '''fa000000-0000-0000-0000-000000000061'''
insert into public.organizations(id, name, status) values (:o, 'منشأة', 'active'), ('fa000000-0000-0000-0000-000000000062', 'أخرى', 'active');
insert into auth.users(id, email) select ('f6100000-0000-0000-0000-00000000000' || n)::uuid, 'p61-' || n || '@x.t' from generate_series(1, 4) n;
insert into public.profiles(id, full_name) select ('f6100000-0000-0000-0000-00000000000' || n)::uuid, (array['المدير','محاسب','محاسب محدود','مدير آخر'])[n] from generate_series(1, 4) n on conflict (id) do update set full_name = excluded.full_name;
insert into public.memberships(org_id, user_id, role, all_props) values (:o, 'f6100000-0000-0000-0000-000000000001', 'manager', true), (:o, 'f6100000-0000-0000-0000-000000000002', 'accountant', true), (:o, 'f6100000-0000-0000-0000-000000000003', 'accountant', false), ('fa000000-0000-0000-0000-000000000062', 'f6100000-0000-0000-0000-000000000004', 'manager', true);
create or replace function pg_temp.me(n text) returns void language sql as $$ select set_config('request.jwt.claim.sub', 'f6100000-0000-0000-0000-00000000000' || n, true), set_config('request.jwt.claims', '{"sub":"f6100000-0000-0000-0000-00000000000' || n || '","role":"authenticated"}', true) $$;
create or replace function pg_temp.issue(i text, v int, why text) returns text language sql as $$ select pg_temp.err(format('select public.owner_statement_issue(%L, %L, %L, %L, %L, %s, %L, %L)', 'fa000000-0000-0000-0000-000000000061', i, 'k', 'المالك', '2026-11', v, '{"T":{"net":10}}', why)) $$;
create or replace function pg_temp.n() returns bigint language sql as $$ select count(*) from public.owner_statements where org_id = 'fa000000-0000-0000-0000-000000000061' $$;

select pg_temp.me('2'); set local role authenticated;
select pg_temp.chk('المحاسب لا يصدر', pg_temp.issue('id-0001', 1, '') like '%المدير%');
select pg_temp.me('1');
select pg_temp.chk('المدير يصدر', pg_temp.issue('id-0001', 1, '') = '');
select pg_temp.chk('الإرسال المعاد لا يكرر', pg_temp.issue('id-0001', 1, '') = '' and pg_temp.n() = 1);
select pg_temp.chk('إعادة الإصدار بلا سبب تُرفض', pg_temp.issue('id-0002', 2, ' ') like '%سبب%');
select pg_temp.chk('رقم نسخة قديم يُرفض', pg_temp.issue('id-0003', 1, 'تصحيح') like '%جهاز آخر%');
select pg_temp.chk('إعادة الإصدار بسبب', pg_temp.issue('id-0002', 2, 'سند متأخر') = '' and pg_temp.n() = 2);
select pg_temp.chk('لا تعديل', pg_temp.err($q$update public.owner_statements set data = '{}'$q$) <> '');
select pg_temp.chk('لا حذف', pg_temp.err($q$delete from public.owner_statements$q$) <> '' and pg_temp.n() = 2);
select pg_temp.chk('لا إضافة مباشرة', pg_temp.err($q$insert into public.owner_statements(org_id,id,owner_key,owner_name,month,ver,data) values ('fa000000-0000-0000-0000-000000000061','id-9999','k','x','2026-11',9,'{}')$q$) <> '');
select pg_temp.me('2'); select pg_temp.chk('المحاسب العام يقرأ', pg_temp.n() = 2);
select pg_temp.me('3'); select pg_temp.chk('المحاسب المحدد بعقارات لا يقرأ', pg_temp.n() = 0);
select pg_temp.me('4'); select pg_temp.chk('منشأة أخرى لا تقرأ ولا تصدر', pg_temp.n() = 0 and pg_temp.issue('id-0004', 3, 'x') <> '');
select pg_temp.me('1'); select public.set_org_print(:o, '{"own":{"pct":5,"base":"rent"}}');
reset role; update public.memberships set perms = '{"ops":{"settings.edit":true}}' where user_id = 'f6100000-0000-0000-0000-000000000002'; set local role authenticated;
select pg_temp.me('2'); select pg_temp.err(format('select public.set_org_print(%L, %L)', :o, '{"own":{"pct":50},"nm":"x"}'));
reset role;
select pg_temp.chk('النسبة لا يغيرها غير المدير', (select print_cfg->'own'->>'pct' from public.organizations where id = :o) = '5');
select pg_temp.chk('سجل التدقيق', (select count(*) from public.audit_log where org_id = :o and action like 'owner_statement%') = 2);
rollback;
