-- فحص 067 على قاعدة محلية فقط (ليس على قاعدة الموقع). كل سطر يجب أن يبدأ بـ ok
begin;
create or replace function pg_temp.chk(n text, v boolean) returns void language plpgsql as $$ begin raise notice '% %', case when v then 'ok  ' else 'FAIL' end, n; end $$;
create or replace function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlerrm; end $$;
create or replace function pg_temp.uid(n int) returns text language sql as $$ select 'f6500000-0000-0000-0000-00000000000' || n $$;
create or replace function pg_temp.me(n int) returns void language sql as $$ select set_config('request.jwt.claim.sub', pg_temp.uid(n), true), set_config('request.jwt.claims', '{"sub":"' || pg_temp.uid(n) || '","role":"authenticated"}', true) $$;
create or replace function pg_temp.ins(c text, i text, d jsonb) returns text language sql as $$ select pg_temp.err(format('insert into public.records(org_id,col,id,data) values (%L,%L,%L,%L)', 'fa000000-0000-0000-0000-000000000067', c, i, d || jsonb_build_object('id', i))) $$;
create or replace function pg_temp.upd(c text, i text, d jsonb) returns text language plpgsql as $$ declare k int; begin update public.records set data = data || d where org_id = 'fa000000-0000-0000-0000-000000000067' and col = c and id = i; get diagnostics k = row_count; return case when k = 0 then 'لا صف' else '' end; exception when others then return sqlerrm; end $$;
create or replace function pg_temp.today() returns text language sql as $$ select to_char(now() at time zone 'Asia/Kuwait', 'YYYY-MM-DD') $$;
create or replace function pg_temp.d(i text) returns jsonb language sql as $$ select data from public.records where org_id = 'fa000000-0000-0000-0000-000000000067' and id = i $$;
\set o '''fa000000-0000-0000-0000-000000000067'''
\set P1 '''aaaaaaaa-0000-0000-0000-000000000001'''
insert into public.organizations(id, name, status) values (:o, 'منشأة', 'active');
insert into auth.users(id, email) select ('f6500000-0000-0000-0000-00000000000' || n)::uuid, 'p65-' || n || '@x.t' from generate_series(1, 6) n;
insert into public.profiles(id, full_name) select ('f6500000-0000-0000-0000-00000000000' || n)::uuid, (array['المالك','المدير','المحاسب','الصيانة','المشاهد','الحارس'])[n] from generate_series(1, 6) n on conflict (id) do update set full_name = excluded.full_name;
insert into public.memberships(org_id, user_id, role, all_props) select :o, ('f6500000-0000-0000-0000-00000000000' || n)::uuid, (array['manager','manager','accountant','maint','viewer','guard'])[n], true from generate_series(1, 6) n;

create or replace function pg_temp.st(q text) returns jsonb language sql as $$ select coalesce((select data from public.records where org_id = 'fa000000-0000-0000-0000-000000000067' and id = q), '{}') $$;

create or replace function pg_temp.n() returns int language sql as $$ select count(*)::int from public.records where org_id = 'fa000000-0000-0000-0000-000000000067' and col = 'msgs' $$;
create or replace function pg_temp.msg(i text, more jsonb default '{}') returns text language sql as $$ select pg_temp.ins('msgs', i, jsonb_build_object('tenantId','t1','leaseId','L1','unitId','u1','propId','aaaaaaaa-0000-0000-0000-000000000001','kind','claim','ch','wa','amount',200,'age',5,'by','س','at','2000-01-01T00:00:00.000Z') || more) $$;
select pg_temp.me(2); set local role authenticated;
select pg_temp.chk('تجهيز', pg_temp.ins('props',:P1,'{"name":"أ","ptype":"inv"}') = '' and pg_temp.ins('units','u1',jsonb_build_object('propId',:P1,'no','1')) = ''
  and pg_temp.ins('tenants','t1','{"name":"فرد","kind":"فرد"}') = '' and pg_temp.ins('leases','L1','{"unitId":"u1","tenantId":"t1","start":"2027-01-01","rent":200}') = '');
select pg_temp.chk('المدير يسجل مراسلة', pg_temp.msg('m1') = '');
select pg_temp.chk('الخادم يختم المرسل والوقت', pg_temp.d('m1') ->> 'byId' = pg_temp.uid(2) and pg_temp.d('m1') ->> 'at' > '2026');
select pg_temp.chk('المسجلة لا تتغير', pg_temp.upd('msgs','m1','{"amount":1,"kind":"rem"}') = '' and pg_temp.d('m1') ->> 'amount' = '200' and pg_temp.d('m1') ->> 'kind' = 'claim');
select pg_temp.chk('نوع غير معروف يُرفض', pg_temp.msg('m2','{"kind":"x"}') <> '');
select pg_temp.chk('بلا مستأجر يُرفض', pg_temp.ins('msgs','m3','{"kind":"rem","ch":"wa"}') <> '');
reset role; select pg_temp.me(3); set local role authenticated;
select pg_temp.chk('المحاسب يسجل ويقرأ', pg_temp.msg('m4') = '' and pg_temp.n() = 2);
-- الحارس لا يرى إلا عقاراته المسندة
reset role; update public.memberships set prop_ids = array[:P1::uuid] where org_id = :o and role = 'guard';
select pg_temp.me(6); set local role authenticated;
select pg_temp.chk('الحارس يسجل', pg_temp.msg('m5') = '');
reset role; select pg_temp.me(5); set local role authenticated;
select pg_temp.chk('المشاهد لا يسجل', pg_temp.msg('m6') <> '');
select pg_temp.chk('المشاهد يقرأ', pg_temp.n() = 3);
reset role; select pg_temp.me(4); set local role authenticated;
select pg_temp.chk('الصيانة لا ترى ولا تسجل', pg_temp.n() = 0 and pg_temp.msg('m7') <> '');
reset role;
update public.memberships set all_props = false, prop_ids = '{}' where org_id = :o and role in ('accountant','guard');
select pg_temp.me(3); set local role authenticated;
select pg_temp.chk('محاسب خارج العقار لا يرى ولا يسجل', pg_temp.n() = 0 and pg_temp.msg('m8') <> '');
reset role;
rollback;
