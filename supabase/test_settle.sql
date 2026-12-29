-- فحص 057 على قاعدة محلية (ليس على قاعدة الموقع). كل سطر يجب أن يبدأ بـ ok
begin;
create or replace function pg_temp.chk(n text, v boolean) returns void language plpgsql as $$ begin raise notice '% %', case when v then 'ok  ' else 'FAIL' end, n; end $$;
create or replace function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlerrm; end $$;
\set o '''fa000000-0000-0000-0000-000000000057'''
insert into public.organizations(id, name, status) values (:o, 'منشأة', 'active');
insert into auth.users(id, email) values ('f5700000-0000-0000-0000-000000000001', 'p57@x.t'), ('f5700000-0000-0000-0000-000000000002', 'q57@x.t');
insert into public.profiles(id, full_name) values ('f5700000-0000-0000-0000-000000000001', 'المدير'), ('f5700000-0000-0000-0000-000000000002', 'محاسب') on conflict (id) do update set full_name = excluded.full_name;
insert into public.memberships(org_id, user_id, role, all_props) values (:o, 'f5700000-0000-0000-0000-000000000001', 'manager', true), (:o, 'f5700000-0000-0000-0000-000000000002', 'accountant', true);
create or replace function pg_temp.me(n text) returns void language sql as $$ select set_config('request.jwt.claim.sub', 'f5700000-0000-0000-0000-00000000000' || n, true), set_config('request.jwt.claims', '{"sub":"f5700000-0000-0000-0000-00000000000' || n || '","role":"authenticated"}', true) $$;
create or replace function pg_temp.add(c text, i text, j jsonb) returns text language sql as $$ select pg_temp.err(format('insert into public.records(org_id, col, id, data) values (%L, %L, %L, %L)', 'fa000000-0000-0000-0000-000000000057', c, i, j || jsonb_build_object('id', i))) $$;
create or replace function pg_temp.up(c text, i text, j jsonb) returns text language sql as $$ select pg_temp.err(format('update public.records set data = data || %L where org_id = %L and col = %L and id = %L', j, 'fa000000-0000-0000-0000-000000000057', c, i)) $$;
create or replace function pg_temp.d(c text, i text) returns jsonb language sql security definer as $$ select data from public.records where org_id = 'fa000000-0000-0000-0000-000000000057' and col = c and id = i $$;

select pg_temp.me('1');
set local role authenticated;
select 'seed', concat(
  pg_temp.add('props', 'p', '{"name":"عمارة","ptype":"inv","area":"حولي"}'), pg_temp.add('units', 'u1', '{"no":"1","propId":"p"}'), pg_temp.add('tenants', 't', '{"name":"سالم"}'),
  pg_temp.add('leases', 'L1', '{"no":"ع ?/2026","unitId":"u1","tenantId":"t","start":"2026-10-01","end":"2026-12-20","per":"m","rent":300,"deposit":400,"pro":1,"evicted":{"date":"2026-12-20"}}'),
  pg_temp.add('txns', 'r1', '{"no":"ق ?/2026","kind":"in","cat":"إيجار","amount":550,"date":"2026-11-01","leaseId":"L1","tenantId":"t","unitId":"u1","propId":"p","method":"نقدي"}'),
  pg_temp.add('txns', 'dp', '{"no":"ق ?/2026","kind":"in","cat":"تأمين","amount":350,"date":"2026-10-01","leaseId":"L1","tenantId":"t","unitId":"u1","propId":"p","method":"نقدي"}'));
reset role;
create temp table k(p jsonb); grant all on k to public;
-- مثال الخطة: متأخر 243.548 + كهرباء 15 + تلفية 40، تأمين 350
insert into k select jsonb_build_object('id', 'fin-0001', 'util', 15, 'utilRef', 'ف-77', 'method', 'نقدي', 'refund', 51.452, 'remain', 0, 'prefix', '{"in":"ق","out":"ص"}'::jsonb,
  'damages', '[{"id":"d1","desc":"كسر باب","amount":40,"file":"ph01"}]'::jsonb,
  'leases', '[{"id":"L1","bal":243.548,"held":350,"paid":550}]'::jsonb,
  'vouchers', '[{"id":"v-01","kind":"out","cat":"رد تأمين","leaseId":"L1","amount":298.548,"by":"مقاصة من التأمين"},{"id":"v-02","kind":"out","cat":"رد تأمين","leaseId":"L1","amount":51.452,"by":""},{"id":"v-03","kind":"in","cat":"إيجار","leaseId":"L1","amount":243.548,"by":"مقاصة من التأمين"},{"id":"v-04","kind":"in","cat":"مستحقات إضافية","leaseId":"L1","amount":55,"by":"مقاصة من التأمين"}]'::jsonb,
  'doc', jsonb_build_object('id', 'doc-0001', 'no', 'م 1/2026', 'title', 'إقرار المخالصة النهائية', 'date', '2026-12-29', 'code', 'VRF-1', 'paras', '[{"type":"text","text":"سند ⟦v-02⟧"}]'::jsonb, 'signs', '[]'::jsonb,
    'files', '[{"id":"ph01","name":"a.jpg","type":"image/jpeg","size":10,"path":"fa000000-0000-0000-0000-000000000057/p/doc-0001/ph01.jpg"}]'::jsonb));
create or replace function pg_temp.go(j jsonb) returns text language sql as $$ select pg_temp.err(format('select public.settle_lease(%L, %L, %L)', 'fa000000-0000-0000-0000-000000000057', 'L1', j)) $$;
select pg_temp.me('2'); set local role authenticated;
select pg_temp.chk('المحاسب يحفظ المسودة', pg_temp.up('leases', 'L1', '{"ho":{"fin":{"util":15,"utilRef":"ف-77","damages":[{"id":"d1","desc":"كسر باب","amount":40}]}}}') = '');
select pg_temp.chk('المحاسب لا يعتمد', pg_temp.go(p) like '%المدير فقط%') from k;
select pg_temp.chk('ولا يكتب المخالصة بنفسه', pg_temp.up('leases', 'L1', '{"fin":{"id":"x-000"}}') like '%من شاشتها%');
select pg_temp.me('1');
select pg_temp.chk('تلفية بلا صورة تُرفض', pg_temp.go(p || '{"damages":[{"id":"d1","desc":"x","amount":40}]}') like '%صورة%') from k;
select pg_temp.chk('فاتورة بلا مرجع تُرفض', pg_temp.go(p - 'utilRef') like '%مرجع%') from k;
select pg_temp.chk('مبلغ معاد مغشوش يُرفض', pg_temp.go(p || '{"refund":100}') <> '') from k;
select pg_temp.chk('تأمين أقل من المحتفظ به يُرفض', pg_temp.go(jsonb_set(p, '{vouchers,1,amount}', '1')) like '%التأمين%') from k;
select pg_temp.chk('مدفوع قديم يُرفض', pg_temp.go(jsonb_set(p, '{leases,0,paid}', '0')) like '%تغيّرت%') from k;
select pg_temp.chk('المدير يعتمد', pg_temp.go(p) = '') from k;
select pg_temp.chk('إعادة الإرسال لا تكرر', pg_temp.go(p) = '') from k;
select pg_temp.chk('أربعة سندات بأرقام الخادم', (select count(*) = 4 and bool_and(data->>'no' ~ ' \d+/\d{4}$') from public.records where org_id = :o and col = 'txns' and data->>'fin' = 'fin-0001'));
select pg_temp.chk('رقم السند في الإقرار', pg_temp.d('docs', 'doc-0001')->'paras'->0->>'text' = 'سند ' || (pg_temp.d('txns', 'v-02')->>'no'));
select pg_temp.chk('العقد يحمل النتيجة', (pg_temp.d('leases', 'L1')->'fin') @> '{"refund":51.452,"remain":0,"held":350,"applied":298.548,"due":298.548}' and not pg_temp.d('leases', 'L1')->'ho' ? 'fin');
reset role; select pg_temp.chk('التأمين صفر', private.fin_held(:o, 'L1', pg_temp.d('leases', 'L1')) = 0); set local role authenticated;
select pg_temp.me('2');
select pg_temp.chk('المحاسب لا يعدّل العقد', pg_temp.up('leases', 'L1', '{"rent":1}') <> '');
select pg_temp.chk('ولا يلغي سندها', pg_temp.up('txns', 'v-02', '{"void":{"reason":"x"}}') <> '');
select pg_temp.up('docs', 'doc-0001', '{"paras":[]}');
select pg_temp.chk('ولا يغيّر الإقرار', jsonb_array_length(pg_temp.d('docs', 'doc-0001')->'paras') = 1);
select pg_temp.chk('ولا يلغيها', pg_temp.err($$select public.settle_cancel('fa000000-0000-0000-0000-000000000057', 'L1', 'x')$$) like '%المدير فقط%');
select pg_temp.me('1');
select pg_temp.chk('والمدير نفسه لا يعدّلها', pg_temp.up('leases', 'L1', '{"rent":1}') like '%لا تتعدل%' and pg_temp.up('txns', 'v-02', '{"amount":1}') like '%لا تتعدل%' and pg_temp.up('txns', 'v-02', '{"void":{"reason":"x"}}') like '%لا تتعدل%' and pg_temp.up('docs', 'doc-0001', '{"void":{"reason":"x"}}') <> '');
select pg_temp.chk('صورة التلفية لا تُستبعد', pg_temp.up('docs', 'doc-0001', '{"files":[]}') <> '');
select pg_temp.chk('طباعة السند تُسجَّل', pg_temp.up('txns', 'v-02', '{"printed":{"at":"2026-12-29"}}') = '');
select pg_temp.chk('لا رد تأمين بعدها', pg_temp.add('txns', 'z-01', '{"no":"ص ?/2026","kind":"out","cat":"رد تأمين","amount":1,"date":"2026-12-29","leaseId":"L1","tenantId":"t","unitId":"u1","propId":"p"}') <> '');
select pg_temp.chk('الإلغاء بلا سبب يُرفض', pg_temp.err($$select public.settle_cancel('fa000000-0000-0000-0000-000000000057', 'L1', ' ')$$) like '%سبب%');
select pg_temp.chk('المدير يلغي', pg_temp.err($$select public.settle_cancel('fa000000-0000-0000-0000-000000000057', 'L1', 'خطأ في التلفية')$$) = '');
select pg_temp.chk('السندات ملغاة والعقد مفتوح والمسودة عادت', (select bool_and(data ? 'void') from public.records where org_id = :o and col = 'txns' and data->>'fin' = 'fin-0001')
  and not pg_temp.d('leases', 'L1') ? 'fin' and pg_temp.d('leases', 'L1')->'ho'->'fin'->>'utilRef' = 'ف-77' and pg_temp.d('leases', 'L1')->'ho'->'fin'->'damages'->0->'file'->>'path' like '%ph01.jpg' and jsonb_array_length(pg_temp.d('leases', 'L1')->'finLog') = 1
  and (select bool_and(e ? 'void') from jsonb_array_elements(pg_temp.d('leases', 'L1')->'extras') e) and pg_temp.d('docs', 'doc-0001') ? 'void');
select pg_temp.chk('إعادة الإصدار بأرقام جديدة', pg_temp.go(replace(replace(p::text, 'v-0', 'w-0'), '0001', '0002')::jsonb) = '') from k;
reset role;
select pg_temp.chk('لا رقم مكرر', (select count(*) = count(distinct data->>'no') from public.records where org_id = :o and col = 'txns'));
select pg_temp.chk('سجل التدقيق', (select string_agg(action, ',' order by id) from public.audit_log where org_id = :o and action like 'settle%') = 'settle,settle_cancel,settle');
select pg_temp.chk('لا مخالفات في المخطط', not exists (select 1 from private.rec_find((select array_agg(r) from public.records r where r.org_id = :o))));
select pg_temp.chk('المتأخر في القاعدة صفر', not exists (select 1 from private.push_late(:o)));
rollback;
