-- فحص 072 على قاعدة محلية فقط (ليس على قاعدة الموقع). كل سطر يجب أن يبدأ بـ ok
begin;
create or replace function pg_temp.chk(n text, v boolean) returns void language plpgsql as $$ begin raise notice '% %', case when v then 'ok  ' else 'FAIL' end, n; end $$;
create or replace function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlerrm; end $$;
\set o '''fa000000-0000-0000-0000-000000000072'''
insert into public.organizations(id, name, status) values (:o, 'منشأة', 'active');
-- 1 المالك، 2 مدير، 3 محاسب
insert into auth.users(id, email) select ('f7200000-0000-0000-0000-00000000000' || n)::uuid, 'p72-' || n || '@x.t' from generate_series(1, 3) n;
insert into public.profiles(id, full_name) select ('f7200000-0000-0000-0000-00000000000' || n)::uuid, (array['المالك','المدير','المحاسب'])[n] from generate_series(1, 3) n on conflict (id) do update set full_name = excluded.full_name;
insert into public.memberships(org_id, user_id, role, all_props) select :o, ('f7200000-0000-0000-0000-00000000000' || n)::uuid, (array['manager','manager','accountant'])[n], true from generate_series(1, 3) n;
create or replace function pg_temp.uid(n int) returns text language sql as $$ select 'f7200000-0000-0000-0000-00000000000' || n $$;
create or replace function pg_temp.me(n int) returns void language sql as $$ select set_config('request.jwt.claim.sub', pg_temp.uid(n), true), set_config('request.jwt.claims', '{"sub":"' || pg_temp.uid(n) || '","role":"authenticated"}', true) $$;
create or replace function pg_temp.ins(c text, i text, d jsonb) returns text language sql as $$ select pg_temp.err(format('insert into public.records(org_id,col,id,data) values (%L,%L,%L,%L)', 'fa000000-0000-0000-0000-000000000072', c, i, d || jsonb_build_object('id', i))) $$;
create or replace function pg_temp.upd(c text, i text, d jsonb) returns text language plpgsql as $$ declare k int; begin update public.records set data = data || d where org_id = 'fa000000-0000-0000-0000-000000000072' and col = c and id = i; get diagnostics k = row_count; return case when k = 0 then 'لا صف' else '' end; exception when others then return sqlerrm; end $$;
create or replace function pg_temp.today() returns text language sql as $$ select to_char(now() at time zone 'Asia/Kuwait', 'YYYY-MM-DD') $$;
create or replace function pg_temp.tx(i text, k text, c text, a numeric, l text, more jsonb default '{}') returns text language sql as $$ select pg_temp.ins('txns', i, jsonb_build_object('kind',k,'cat',c,'amount',a,'date',pg_temp.today(),'propId','p1','unitId','u1','leaseId',l,'tenantId','t1','payee','x','no','') || more) $$;
create or replace function pg_temp.out(i text, a numeric, l text, more jsonb default '{}', c text default 'رد تأمين') returns text language sql as $$ select pg_temp.tx(i, 'out', c, a, l, more) $$;
create or replace function pg_temp.ap(i text, a numeric, l text) returns text language sql as $$ select pg_temp.ins('apr', i, jsonb_build_object('status','pending','cat','رد تأمين','amount',a,'date',pg_temp.today(),'propId','p1','unitId','u1','leaseId',l,'tenantId','t1','payee','x')) $$;
create or replace function pg_temp.d(i text) returns jsonb language sql as $$ select data from public.records where org_id = 'fa000000-0000-0000-0000-000000000072' and id = i $$;

select set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '', true);
select public.set_org_owner(:o, pg_temp.uid(1)::uuid);
select pg_temp.me(2); set local role authenticated;
select pg_temp.chk('بيانات', pg_temp.ins('props','p1','{"name":"ع","ptype":"inv"}') = '' and pg_temp.ins('units','u1','{"propId":"p1","no":"1","type":"شقة","floor":"1"}') = '' and pg_temp.ins('tenants','t1','{"name":"م"}') = '');
-- عقد قديم بتأمينه ثم تجديده
select pg_temp.chk('عقدان', pg_temp.ins('leases','l1','{"unitId":"u1","tenantId":"t1","start":"2024-01-01","end":"2024-12-31","rent":100,"deposit":200}') = '' and pg_temp.ins('leases','l2','{"unitId":"u1","tenantId":"t1","start":"2025-01-01","end":"2030-12-31","rent":100,"deposit":200,"from":"l1"}') = '');
select pg_temp.chk('تأمين العقد القديم', pg_temp.tx('in1','in','تأمين',200,'l1') = '');
select pg_temp.me(1);
select pg_temp.chk('المالك يضع الحد', pg_temp.err(format('select public.set_apr_limit(%L, 50)', :o)) = '');
select pg_temp.me(3);
select pg_temp.chk('تأمين العقد القديم محصّل للجديد', pg_temp.out('o1', 150, 'l2') = '' and not pg_temp.d('o1') ? 'over');
select pg_temp.chk('زيادة تحت الحد تمر وتُكتب', pg_temp.out('o2', 80, 'l2', '{"over":999}') = '' and (pg_temp.d('o2')->>'over')::numeric = 30);
reset role;
select pg_temp.chk('وفي سجل التدقيق', (select count(*) from public.audit_log where org_id = :o and action = 'refund_over' and row_key = 'o2' and (after->>'over')::numeric = 30) = 1);
set local role authenticated;
select pg_temp.chk('«الزيادة» لا تُغيَّر من المتصفح', pg_temp.upd('txns','o2','{"over":0,"note":"x"}') = '' and (pg_temp.d('o2')->>'over')::numeric = 30);
select pg_temp.chk('التجزئة تُرفض', pg_temp.out('o3', 25, 'l2') like '%فوق حد%');
select pg_temp.chk('رفع مبلغ سند قائم يُرفض', pg_temp.upd('txns','o2','{"amount":400}') <> '');
select pg_temp.chk('رد مدفوع مقدماً بلا مدفوع يُرفض', pg_temp.out('o4', 100, 'l2', '{}', 'رد مدفوع مقدماً') like '%فوق حد%');
select pg_temp.chk('طلب اعتماد للزيادة', pg_temp.ap('a1', 120, 'l2') = '' and (pg_temp.d('a1')->>'over')::numeric = 120);
select pg_temp.chk('المحاسب لا يعتمد طلبه', pg_temp.upd('apr','a1','{"status":"approved"}') <> '');
select pg_temp.chk('سند لطلب منتظر يُرفض', pg_temp.out('o5', 120, 'l2', '{"apr":"a1"}') like '%معتمد%');
select pg_temp.me(2);
select pg_temp.chk('المدير يعتمد', pg_temp.upd('apr','a1','{"status":"approved"}') = '');
select pg_temp.chk('السند على عقد آخر يُرفض', pg_temp.out('o6', 120, 'l1', '{"apr":"a1"}') like '%معتمد%');
select pg_temp.chk('السند المعتمد يُسجَّل بزيادته', pg_temp.out('o7', 120, 'l2', '{"apr":"a1"}') = '' and (pg_temp.d('o7')->>'over')::numeric = 120);
-- العربون: دفعات الحجز وحده
select pg_temp.chk('حجز ودفعته', pg_temp.ins('leases','b1','{"unitId":"u1","tenantId":"t1","start":"2031-01-01","end":"2031-01-02","rent":100,"bk":{}}') = '' and pg_temp.tx('in2','in','عربون حجز',40,'b1') = '');
select pg_temp.chk('رد العربون كاملاً يمر', pg_temp.out('o8', 40, 'b1', '{}', 'رد عربون') = '' and not pg_temp.d('o8') ? 'over');
select pg_temp.chk('ورده ثانية زيادة', pg_temp.out('o9', 60, 'b1', '{}', 'رد عربون') like '%فوق حد%');
select pg_temp.me(1);
select pg_temp.chk('إيقاف الحد', pg_temp.err(format('select public.set_apr_limit(%L, null)', :o)) = '');
select pg_temp.me(3);
select pg_temp.chk('بلا حد تمر وتُكتب الزيادة', pg_temp.out('o10', 60, 'b1', '{}', 'رد عربون') = '' and (pg_temp.d('o10')->>'over')::numeric = 60);
select pg_temp.chk('refund_check', (public.refund_check(:o, 'l2', 'رد تأمين', pg_temp.today())->>'avail')::numeric < 0);
rollback;
