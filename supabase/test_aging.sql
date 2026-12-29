-- فحص 060 على قاعدة محلية (ليس على قاعدة الموقع). كل سطر يجب أن يبدأ بـ ok
begin;
create or replace function pg_temp.chk(n text, v boolean) returns void language plpgsql as $$ begin raise notice '% %', case when v then 'ok  ' else 'FAIL' end, n; end $$;
create or replace function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlerrm; end $$;
\set o '''fa000000-0000-0000-0000-000000000060'''
insert into public.organizations(id, name, status) values (:o, 'منشأة', 'active');
insert into auth.users(id, email) values ('f6000000-0000-0000-0000-000000000001', 'p60@x.t'), ('f6000000-0000-0000-0000-000000000002', 'q60@x.t');
insert into public.profiles(id, full_name) values ('f6000000-0000-0000-0000-000000000001', 'المدير'), ('f6000000-0000-0000-0000-000000000002', 'محاسب') on conflict (id) do update set full_name = excluded.full_name;
insert into public.memberships(org_id, user_id, role, all_props) values (:o, 'f6000000-0000-0000-0000-000000000001', 'manager', true), (:o, 'f6000000-0000-0000-0000-000000000002', 'accountant', true);
create or replace function pg_temp.me(n text) returns void language sql as $$ select set_config('request.jwt.claim.sub', 'f6000000-0000-0000-0000-00000000000' || n, true), set_config('request.jwt.claims', '{"sub":"f6000000-0000-0000-0000-00000000000' || n || '","role":"authenticated"}', true) $$;
create or replace function pg_temp.add(c text, i text, j jsonb) returns text language sql as $$ select pg_temp.err(format('insert into public.records(org_id, col, id, data) values (%L, %L, %L, %L)', 'fa000000-0000-0000-0000-000000000060', c, i, j || jsonb_build_object('id', i))) $$;
create or replace function pg_temp.up(c text, i text, j jsonb) returns text language sql as $$ select pg_temp.err(format('update public.records set data = data || %L where org_id = %L and col = %L and id = %L', j, 'fa000000-0000-0000-0000-000000000060', c, i)) $$;
create or replace function pg_temp.late(i text) returns numeric language sql security definer as $$ select q.amount from public.records r, lateral private.lease_late(r.org_id, r.id, r.data, null, 3, '{"d":0,"g":5}', 0) q where r.org_id = 'fa000000-0000-0000-0000-000000000060' and r.col = 'leases' and r.id = i $$;
create or replace function pg_temp.pay(i text, l text, amt numeric, extra jsonb default '{}') returns text language sql as $$ select pg_temp.add('txns', i, '{"no":"ق ?/2026","kind":"in","cat":"إيجار","date":"2026-12-29","at":"2026-12-30T00:00:00Z","unitId":"u1","propId":"p","tenantId":"t","method":"شيك"}'::jsonb || jsonb_build_object('amount', amt, 'leaseId', l) || extra) $$;
-- تواريخ منسوبة إلى اليوم حتى يبقى الفحص صحيحاً متى شُغّل
\set today '(now() at time zone ''Asia/Kuwait'')::date'
create temp table d as select :today t, (date_trunc('month', :today) - interval '4 months')::date m4, private.due_last(date_trunc('month', :today)::date, '{"d":0,"g":5}') >= :today w; grant select on d to public;

select pg_temp.me('1');
set local role authenticated;
select pg_temp.chk('البيانات', concat(
  pg_temp.add('props', 'p', '{"name":"عمارة","ptype":"inv","area":"حولي"}'), pg_temp.add('units', 'u1', '{"no":"1","propId":"p"}'), pg_temp.add('units', 'u2', '{"no":"2","propId":"p"}'), pg_temp.add('tenants', 't', '{"name":"سالم"}'),
  pg_temp.add('leases', 'L1', jsonb_build_object('no','ع ?/2026','unitId','u1','tenantId','t','start',m4,'end',(m4 + interval '2 years' - interval '1 day')::date,'per','m','rent',200)),
  pg_temp.add('leases', 'L2', jsonb_build_object('no','ع ?/2026','unitId','u2','tenantId','t','start',t + 1,'end',t + 364,'per','m','rent',200))) = '') from d;

-- خمس دفعات حلّت (أربعة أشهر مضت وشهر الجاري)، ودفع 250
select pg_temp.pay('r1', 'L1', 250);
select pg_temp.chk('متأخر بعد دفعة جزئية', pg_temp.late('L1') = 750 - case when w then 200 else 0 end) from d;
-- مستحق إضافي قديم مع إيجار مقدّم: يظهر متأخراً
select pg_temp.chk('إضافي', pg_temp.up('leases', 'L2', jsonb_build_object('extras', jsonb_build_array(jsonb_build_object('id','e1','date', t - 10,'amount',100,'desc','إصلاح','src','maint')))) = '') from d;
select pg_temp.pay('r2', 'L2', 200);
select pg_temp.chk('المستحق الإضافي لا يغطيه إيجار مقدّم', pg_temp.late('L2') = 100);

-- شيك: لم تمضِ مهلته يغطي، ومضت فيعود
create temp table base as select pg_temp.late('L1') v; grant select on base to public;
select pg_temp.chk('تسجيل الشيك', pg_temp.up('leases', 'L1', jsonb_build_object('chqs', jsonb_build_array(jsonb_build_object('id','c1','no','100','bank','بنك','amount',200,'due', t - 2)))) = '') from d;
select pg_temp.chk('في مهلته لا يعد متأخراً', pg_temp.late('L1') = v - 200) from base;
select pg_temp.up('leases', 'L1', jsonb_build_object('chqs', jsonb_build_array(jsonb_build_object('id','c1','no','100','bank','بنك','amount',200,'due', t - 9)))) from d;
select pg_temp.chk('مضت مهلته فيعود متأخراً', pg_temp.late('L1') = v) from base;
select pg_temp.up('leases', 'L1', jsonb_build_object('chqs', jsonb_build_array(jsonb_build_object('id','c1','no','100','bank','بنك','amount',200,'due', t + 9)))) from d;
select pg_temp.chk('لا يُحصَّل قبل موعده', pg_temp.pay('r3', 'L1', 200, '{"chq":"c1"}') like '%لم يحل%');
select pg_temp.up('leases', 'L1', jsonb_build_object('chqs', jsonb_build_array(jsonb_build_object('id','c1','no','100','bank','بنك','amount',200,'due', t)))) from d;
select pg_temp.chk('مبلغ مخالف يُرفض', pg_temp.pay('r4', 'L1', 150, '{"chq":"c1"}') like '%لا يطابق%');
select pg_temp.chk('التحصيل', pg_temp.pay('r5', 'L1', 200, '{"chq":"c1"}') = '');
select pg_temp.chk('مرة واحدة', pg_temp.late('L1') = v - 200) from base;
select pg_temp.chk('لا سند ثانٍ للشيك', pg_temp.pay('r6', 'L1', 200, '{"chq":"c1"}') like '%records_txn_chq%');

-- رسوم الارتجاع
select pg_temp.up('leases', 'L2', '{"chqs":[{"id":"c2","no":"7","bank":"بنك","amount":200,"due":"2026-01-01","bd":"2026-01-02","why":"رصيد"}]}');
create or replace function pg_temp.fee(a numeric, n text) returns text language sql as $$ select pg_temp.up('leases', 'L2', jsonb_build_object('extras', (select data->'extras' from public.records where org_id = 'fa000000-0000-0000-0000-000000000060' and col = 'leases' and id = 'L2') || jsonb_build_array(jsonb_build_object('id', n, 'date', '2026-01-02', 'amount', a, 'desc', 'رسوم', 'src', 'chq', 'ref', 'c2')))) $$;
select pg_temp.chk('بلا إعداد لا رسوم', pg_temp.fee(5, 'f1') like '%المدير%');
select pg_temp.me('2');
select pg_temp.chk('حفظ المحاسب', pg_temp.err(format('select public.set_org_print(%L, %L)', 'fa000000-0000-0000-0000-000000000060', '{"chqFee":9}')) is not null);
reset role;
select pg_temp.chk('المحاسب لا يضع الرسوم', coalesce((select print_cfg->>'chqFee' from public.organizations where id = :o), '') = '');
select pg_temp.me('1'); set local role authenticated;
select pg_temp.err(format('select public.set_org_print(%L, %L)', 'fa000000-0000-0000-0000-000000000060', '{"chqFee":5,"chq":{"warn":3,"old":30}}'));
reset role;
select pg_temp.chk('المدير يضعها', (select print_cfg->>'chqFee' from public.organizations where id = :o) = '5');
select pg_temp.me('1'); set local role authenticated;
select pg_temp.chk('مبلغ غير المضبوط يُرفض', pg_temp.fee(6, 'f2') <> '');
select pg_temp.chk('المضبوط يُقبل', pg_temp.fee(5, 'f3') = '');
select pg_temp.chk('مرة واحدة للشيك', pg_temp.fee(5, 'f4') like '%مرة%');

-- العقد الموقّع يقبل الشيكات
reset role;
insert into public.records(org_id, col, id, data) values (:o, 'docs', 'sd', '{"id":"sd","ref":"L1","src":"l","type":"contract","signed":{"at":"x"}}');
select pg_temp.me('1'); set local role authenticated;
select pg_temp.chk('شيك على عقد موقّع', pg_temp.up('leases', 'L1', '{"chqs":[{"id":"c9","no":"9","bank":"بنك","amount":200,"due":"2027-01-01"}]}') = '');
select pg_temp.chk('وبنوده تبقى مقفلة', pg_temp.up('leases', 'L1', '{"rent":1}') like '%موقّع%');
rollback;
