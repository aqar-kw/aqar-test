-- فحص 065 على قاعدة محلية فقط (ليس على قاعدة الموقع). كل سطر يجب أن يبدأ بـ ok
begin;
create or replace function pg_temp.chk(n text, v boolean) returns void language plpgsql as $$ begin raise notice '% %', case when v then 'ok  ' else 'FAIL' end, n; end $$;
create or replace function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlerrm; end $$;
create or replace function pg_temp.uid(n int) returns text language sql as $$ select 'f6500000-0000-0000-0000-00000000000' || n $$;
create or replace function pg_temp.me(n int) returns void language sql as $$ select set_config('request.jwt.claim.sub', pg_temp.uid(n), true), set_config('request.jwt.claims', '{"sub":"' || pg_temp.uid(n) || '","role":"authenticated"}', true) $$;
create or replace function pg_temp.ins(c text, i text, d jsonb) returns text language sql as $$ select pg_temp.err(format('insert into public.records(org_id,col,id,data) values (%L,%L,%L,%L)', 'fa000000-0000-0000-0000-000000000065', c, i, d || jsonb_build_object('id', i))) $$;
create or replace function pg_temp.upd(c text, i text, d jsonb) returns text language plpgsql as $$ declare k int; begin update public.records set data = data || d where org_id = 'fa000000-0000-0000-0000-000000000065' and col = c and id = i; get diagnostics k = row_count; return case when k = 0 then 'لا صف' else '' end; exception when others then return sqlerrm; end $$;
create or replace function pg_temp.today() returns text language sql as $$ select to_char(now() at time zone 'Asia/Kuwait', 'YYYY-MM-DD') $$;
create or replace function pg_temp.tx(i text, a numeric, v text, more jsonb default '{}') returns text language sql as $$ select pg_temp.ins('txns', i, jsonb_build_object('kind','out','cat','صيانة','amount',a,'date',pg_temp.today(),'propId','aaaaaaaa-0000-0000-0000-000000000001','vendorId',v,'payee','x','no','') || more) $$;
create or replace function pg_temp.ap(i text, a numeric, v text, s text default 'pending') returns text language sql as $$ select pg_temp.ins('apr', i, jsonb_build_object('status',s,'cat','صيانة','amount',a,'date',pg_temp.today(),'propId','aaaaaaaa-0000-0000-0000-000000000001','vendorId',v,'payee','x')) $$;
create or replace function pg_temp.d(i text) returns jsonb language sql as $$ select data from public.records where org_id = 'fa000000-0000-0000-0000-000000000065' and id = i $$;
\set o '''fa000000-0000-0000-0000-000000000065'''
\set P1 '''aaaaaaaa-0000-0000-0000-000000000001'''
insert into public.organizations(id, name, status) values (:o, 'منشأة', 'active');
insert into auth.users(id, email) select ('f6500000-0000-0000-0000-00000000000' || n)::uuid, 'p65-' || n || '@x.t' from generate_series(1, 6) n;
insert into public.profiles(id, full_name) select ('f6500000-0000-0000-0000-00000000000' || n)::uuid, (array['المالك','المدير','المحاسب','الصيانة','المشاهد','الحارس'])[n] from generate_series(1, 6) n on conflict (id) do update set full_name = excluded.full_name;
insert into public.memberships(org_id, user_id, role, all_props) select :o, ('f6500000-0000-0000-0000-00000000000' || n)::uuid, (array['manager','manager','accountant','maint','viewer','guard'])[n], true from generate_series(1, 6) n;
create or replace function pg_temp.p1() returns text language sql as $$ select 'aaaaaaaa-0000-0000-0000-000000000001'::text $$;
create or replace function pg_temp.mc(i text, a numeric, more jsonb default '{}') returns text language sql as $$ select pg_temp.ins('mctr', i, jsonb_build_object('propId',pg_temp.p1(),'type','lift','vendorId','v1','vendor','م','amount',a,'start','2027-01-01','end','2027-12-31','visits',4,'pay','q') || more) $$;
create or replace function pg_temp.v(i text, a numeric, m text, n int, more jsonb default '{}') returns text language sql as $$ select pg_temp.ins('txns', i, jsonb_build_object('kind','out','cat','صيانة','amount',a,'date',pg_temp.today(),'propId',pg_temp.p1(),'vendorId','v1','payee','م','no','','mcId',m,'mcInst',n) || more) $$;
create or replace function pg_temp.mt(i text, more jsonb default '{}') returns text language sql as $$ select pg_temp.ins('maint', i, jsonb_build_object('title','زيارة','propId',pg_temp.p1(),'status','done','date',pg_temp.today()) || more) $$;

select pg_temp.me(2); set local role authenticated;
select pg_temp.chk('عقاران ومورد', pg_temp.ins('props',:P1,'{"name":"أ","ptype":"inv"}') = '' and pg_temp.ins('props','aaaaaaaa-0000-0000-0000-000000000002','{"name":"ب","ptype":"inv"}') = '' and pg_temp.ins('vendors','v1','{"name":"م"}') = '' and pg_temp.ins('vendors','v2','{"name":"ن"}') = '');
select pg_temp.chk('أصل', pg_temp.ins('assets','s1',jsonb_build_object('propId',:P1,'name','مصعد','type','lift')) = '');
select pg_temp.chk('أصل العقار الثاني', pg_temp.ins('assets','s2','{"propId":"aaaaaaaa-0000-0000-0000-000000000002","name":"مصعد","type":"lift"}') = '');
select pg_temp.chk('نوع يضيفه المكتب', pg_temp.ins('mtypes','t1','{"name":"بوابات"}') = '');
select pg_temp.chk('أصل بلا اسم يُرفض', pg_temp.ins('assets','s3',jsonb_build_object('propId',:P1,'type','lift')) <> '');
select pg_temp.chk('عقد بأصله', pg_temp.mc('c1', 400, '{"assetIds":["s1"]}') = '');
select pg_temp.chk('أصل من عقار آخر يُرفض', pg_temp.mc('c9', 400, '{"assetIds":["s2"]}') like '%عقار آخر%');
select pg_temp.chk('نهاية قبل البداية', pg_temp.mc('c9', 400, '{"end":"2026-01-01"}') <> '');
select pg_temp.chk('زيارة تحت العقد بأصلها', pg_temp.mt('m1', '{"mcId":"c1","assetId":"s1"}') = '');
select pg_temp.chk('أصل لا يُنقل وهو مرتبط', pg_temp.upd('assets','s1','{"propId":"aaaaaaaa-0000-0000-0000-000000000002"}') like '%مرتبط%');
select pg_temp.chk('تجديد', pg_temp.mc('c2', 500, '{"prevId":"c1","start":"2028-01-01","end":"2028-12-31"}') = '');
select pg_temp.chk('لا تجديد ثانٍ للفترة نفسها', pg_temp.mc('c3', 500, '{"prevId":"c1"}') <> '');
select pg_temp.chk('قسط', pg_temp.v('x1', 100, 'c1', 1) = '');
select pg_temp.chk('القسط نفسه لا يتكرر', pg_temp.v('x2', 100, 'c1', 1) <> '');
select pg_temp.chk('لا يزيد على قيمة العقد', pg_temp.v('x2', 301, 'c1', 2) like '%يزيد على قيمته%');
select pg_temp.chk('مورد غير مورد العقد', pg_temp.v('x2', 100, 'c1', 2, '{"vendorId":"v2"}') like '%مورد%');
select pg_temp.chk('السند لا يُفصل', pg_temp.upd('txns','x1','{"mcId":""}') <> '');
select pg_temp.chk('القيمة لا تقل عن المصروف', pg_temp.upd('mctr','c1','{"amount":50}') like '%أقل مما صُرف%');
select pg_temp.chk('المورد لا يتغير وعليه سندات', pg_temp.upd('mctr','c1','{"vendorId":"v2"}') like '%لا يتغير%');

-- فوق الحد
reset role; select set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '', true); select public.set_org_owner(:o, pg_temp.uid(1)::uuid); select pg_temp.me(1); set local role authenticated; select public.set_apr_limit(:o, 300);
select pg_temp.me(3);
select pg_temp.chk('المحاسب يسجّل عقداً', pg_temp.mc('c4', 1200) = '');
select pg_temp.chk('قسط قبل اعتماد العقد يُرفض', pg_temp.v('y1', 100, 'c4', 1) like '%يُعتمد العقد%');
select pg_temp.chk('طلب بقسط لا بقيمة العقد يُرفض', pg_temp.ins('apr','a0',jsonb_build_object('status','pending','cat','صيانة','amount',100,'date',pg_temp.today(),'propId',:P1,'vendorId','v1','payee','م','mcId','c4')) like '%قيمة العقد كلها%');
select pg_temp.chk('طلب اعتماد العقد', pg_temp.ins('apr','a1',jsonb_build_object('status','pending','cat','صيانة','amount',1200,'date',pg_temp.today(),'propId',:P1,'vendorId','v1','payee','م','mcId','c4')) = '');
select pg_temp.me(2);
select pg_temp.chk('المدير يعتمده', pg_temp.upd('apr','a1','{"status":"approved"}') = '');
select pg_temp.me(3);
select pg_temp.chk('قسط بعد الاعتماد', pg_temp.v('y1', 600, 'c4', 1) = '');
select pg_temp.chk('أقساط المعتمد لا تُحسب في حد اليوم', pg_temp.ins('txns','z1',jsonb_build_object('kind','out','cat','صيانة','amount',200,'date',pg_temp.today(),'propId',:P1,'vendorId','v1','payee','م','no','')) = '');
select pg_temp.me(2);
select pg_temp.chk('رفع القيمة بعد الاعتماد', pg_temp.upd('mctr','c4','{"amount":2000}') = '');
select pg_temp.chk('يلزمه اعتماد جديد', pg_temp.v('y2', 100, 'c4', 2) like '%يُعتمد العقد%');
select pg_temp.chk('عقد جديد وطلبه', pg_temp.mc('c5', 900) = '' and pg_temp.ins('apr','a2',jsonb_build_object('status','pending','cat','صيانة','amount',900,'date',pg_temp.today(),'propId',:P1,'vendorId','v1','payee','م','mcId','c5')) = '');
select pg_temp.chk('إلغاء العقد يلغي طلبه', pg_temp.upd('mctr','c5','{"void":{"reason":"خطأ"}}') = '' and pg_temp.d('a2')->>'status' = 'cancelled');

-- الأدوار
select pg_temp.me(4);
select pg_temp.chk('الصيانة لا تقرأ العقود من الجدول', (select count(*) from public.records where org_id = :o and col = 'mctr') = 0);
select pg_temp.chk('وتراها بلا قيمة', (select count(*) from public.mctr_public(:o)) = 4 + 0 * 1 and not exists (select 1 from public.mctr_public(:o) q where q.data ? 'amount' or q.data ? 'pay'));
select pg_temp.chk('تقرأ الأصول والأنواع', (select count(*) from public.records where org_id = :o and col in ('assets','mtypes')) = 3);
select pg_temp.chk('لا تسجّل عقداً', pg_temp.mc('c6', 10) <> '');
select pg_temp.chk('تسجّل زيارة تحت العقد', pg_temp.mt('m2', '{"mcId":"c1"}') = '');
select pg_temp.chk('وتضيف أصلاً', pg_temp.ins('assets','s4',jsonb_build_object('propId',:P1,'name','مكيف','type','ac')) = '');
select pg_temp.me(5);
select pg_temp.chk('المشاهد يقرأ ولا يكتب', (select count(*) from public.records where org_id = :o and col = 'mctr') = 4 and pg_temp.mc('c6', 10) <> '');
select pg_temp.me(6);
select pg_temp.chk('الحارس لا يرى العقود', (select count(*) from public.records where org_id = :o and col = 'mctr') = 0 and pg_temp.err(format('select * from public.mctr_public(%L)', :o)) <> '');
reset role;
rollback;
