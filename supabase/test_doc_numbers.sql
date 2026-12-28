-- اختبار ترقيم العقود والسندات (046) على قاعدة تجريبية: psql -f supabase/test_doc_numbers.sql
-- كل سطر في النتيجة يجب أن يكون t ، ولا يُشغَّل على القاعدة الفعلية. التزامن باتصالين في test_doc_numbers_parallel.sh
\set ON_ERROR_STOP 1
\set MG '00000000-0000-0000-0000-0000000046a1'
\set VW '00000000-0000-0000-0000-0000000046b1'
\set M2 '00000000-0000-0000-0000-0000000046c1'
\set P1 '46000000-0000-4000-8000-000000000001'
\pset format unaligned
\pset tuples_only on
insert into auth.users(id, email) select x::uuid, 'u' || right(x, 4) || '@46' from unnest(array[:'MG',:'VW',:'M2']) x;
insert into public.profiles(id, full_name) select id, email from auth.users where email like '%@46' on conflict (id) do nothing;
select set_config('request.jwt.claim.sub', :'M2', false); select public.create_org('المستلمة','office') as o2 \gset
select set_config('request.jwt.claim.sub', :'MG', false); select public.create_org('الترقيم','office') as org \gset
insert into public.memberships(org_id,user_id,role,all_props,prop_ids) values (:'org',:'VW','viewer',true,'{}');
select to_char(now(),'YYYY') as y \gset
create temp table want(n serial, t text, ok boolean, got text);
grant all on want to authenticated; grant all on sequence want_n_seq to authenticated;
create function pg_temp.is(p_t text, p_ok boolean, p_got text default null) returns void language sql as $$ insert into want(t, ok, got) values (p_t, coalesce(p_ok, false), p_got) $$;
create function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
create function pg_temp.up(o text, c text, i text, d text) returns text language sql as $$
  select format('insert into public.records(org_id,col,id,data) values (%L,%L,%L,%L) on conflict (org_id,col,id) do update set data = excluded.data', o, c, i, (d::jsonb || jsonb_build_object('id', i))::text) $$;
create function pg_temp.no(o text, c text, i text) returns text language sql as $$ select data->>'no' from public.records where org_id = o::uuid and col = c and id = i $$;
create function pg_temp.ls(u int, no text) returns text language sql as $$ select jsonb_build_object('no', no, 'unitId', 'u' || u, 'tenantId', 'n1', 'start', '2026-01-01', 'end', '2026-12-31', 'rent', 100)::text $$;
create function pg_temp.tx(k text, no text) returns text language sql as $$ select jsonb_build_object('no', no, 'kind', k, 'propId', '46000000-0000-4000-8000-000000000001', 'amount', 5, 'cat', 'أخرى', 'date', to_char(now() at time zone 'Asia/Kuwait','YYYY-MM-DD'))::text $$;

set role authenticated;
insert into public.records(org_id,col,id,data) values (:'org','props',:'P1',jsonb_build_object('id',:'P1','name','عقار','ptype','inv')),(:'org','tenants','n1','{"id":"n1","name":"م"}');
insert into public.records(org_id,col,id,data) select :'org','units','u'||i,jsonb_build_object('id','u'||i,'propId',:'P1','no',i::text) from generate_series(1,30) i;

\echo === 1) الرقم من الخادم، والتسلسل لكل نوع وسنة
select pg_temp.is('أول عقد', pg_temp.err(pg_temp.up(:'org','leases','l1',pg_temp.ls(1,'عقد ?/'||:'y'))) = '' and pg_temp.no(:'org','leases','l1') = 'عقد 1/'||:'y', pg_temp.no(:'org','leases','l1'));
select pg_temp.is('ثاني عقد بحرف آخر يكمل', pg_temp.err(pg_temp.up(:'org','leases','l2',pg_temp.ls(2,'ع ?/'||:'y'))) = '' and pg_temp.no(:'org','leases','l2') = 'ع 2/'||:'y', pg_temp.no(:'org','leases','l2'));
select pg_temp.is('سند قبض له تسلسله', pg_temp.err(pg_temp.up(:'org','txns','t1',pg_temp.tx('in','ق ?/'||:'y'))) = '' and pg_temp.no(:'org','txns','t1') = 'ق 1/'||:'y', pg_temp.no(:'org','txns','t1'));
select pg_temp.is('سند صرف له تسلسله', pg_temp.err(pg_temp.up(:'org','txns','t2',pg_temp.tx('out','ص ?/'||:'y'))) = '' and pg_temp.no(:'org','txns','t2') = 'ص 1/'||:'y', pg_temp.no(:'org','txns','t2'));
select pg_temp.is('إعادة إرسال السجل نفسه لا تغيّر رقمه ولا تستهلك رقماً', pg_temp.err(pg_temp.up(:'org','leases','l1',pg_temp.ls(1,'عقد ?/'||:'y'))) = '' and pg_temp.no(:'org','leases','l1') = 'عقد 1/'||:'y');
select pg_temp.is('دفعة من 5 عقود', pg_temp.err(format('insert into public.records(org_id,col,id,data) select %L,''leases'',''b''||i,(pg_temp.ls(i,%L)::jsonb||jsonb_build_object(''id'',''b''||i)) from generate_series(3,7) i', :'org', 'عقد ?/'||:'y')) = '');
select pg_temp.is('أرقام الدفعة 3 إلى 7', (select string_agg(data->>'no', ',' order by id) = format('عقد 3/%1$s,عقد 4/%1$s,عقد 5/%1$s,عقد 6/%1$s,عقد 7/%1$s', :'y') from public.records where org_id = :'org' and col = 'leases' and id like 'b%'));
select pg_temp.is('ساعة جهاز خاطئة لا تفتح سنة بعيدة', pg_temp.err(pg_temp.up(:'org','leases','l8',pg_temp.ls(8,'عقد ?/2044'))) = '' and pg_temp.no(:'org','leases','l8') = 'عقد 8/'||:'y', pg_temp.no(:'org','leases','l8'));

\echo === 2) الحفظ المرفوض لا يستهلك رقماً
select pg_temp.is('عقد على وحدة مؤجرة يُرفض', pg_temp.err(pg_temp.up(:'org','leases','x1',pg_temp.ls(1,'عقد ?/'||:'y'))) like '23P01%');
select pg_temp.is('والتالي بلا فجوة', pg_temp.err(pg_temp.up(:'org','leases','l9',pg_temp.ls(9,'عقد ?/'||:'y'))) = '' and pg_temp.no(:'org','leases','l9') = 'عقد 9/'||:'y', pg_temp.no(:'org','leases','l9'));

\echo === 3) الرقم المكتوب يدوياً
select pg_temp.is('مكرر يُرفض برسالة عربية', pg_temp.err(pg_temp.up(:'org','leases','m1',pg_temp.ls(10,'عقد 1/'||:'y'))) like '23505 رقم العقد «عقد 1/%» مستعمل لعقد آخر');
select pg_temp.is('ومكرر بأرقام عربية ومسافات', pg_temp.err(pg_temp.up(:'org','leases','m1',pg_temp.ls(10,' عقد  '||translate('1/'||:'y','0123456789','٠١٢٣٤٥٦٧٨٩')||' '))) like '23505 %مستعمل لعقد آخر');
select pg_temp.is('ومكرر عند تعديل عقد قائم', pg_temp.err(pg_temp.up(:'org','leases','l2',pg_temp.ls(2,'عقد 1/'||:'y'))) like '23505 %مستعمل لعقد آخر');
select pg_temp.is('رقم حر جديد يُقبل', pg_temp.err(pg_temp.up(:'org','leases','m2',pg_temp.ls(10,'A-77'))) = '');
select pg_temp.is('ثم يُرفض تكراره', pg_temp.err(pg_temp.up(:'org','leases','m3',pg_temp.ls(11,'a-77'))) like '23505 %');
select pg_temp.is('سند مكرر يرفضه الفهرس', pg_temp.err(pg_temp.up(:'org','txns','t3',pg_temp.tx('in','ق 1/'||:'y'))) like '23505 %records_doc_no%');
select pg_temp.is('رقم يدوي في التسلسل يُتخطى', pg_temp.err(pg_temp.up(:'org','leases','m4',pg_temp.ls(12,'عقد 10/'||:'y'))) = '' and pg_temp.err(pg_temp.up(:'org','leases','l13',pg_temp.ls(13,'عقد ?/'||:'y'))) = '' and pg_temp.no(:'org','leases','l13') = 'عقد 11/'||:'y', pg_temp.no(:'org','leases','l13'));
select pg_temp.is('الفحص المسبق', public.lease_no_used(:'org','عقد 1/'||:'y','') = 'used' and public.lease_no_used(:'org','عقد 1/'||:'y','l1') is null and public.lease_no_used(:'org','عقد 99/'||:'y','') is null);

\echo === 4) الملغي لا يعود رقمه
select pg_temp.is('إلغاء آخر عقد', pg_temp.err(format('update public.records set data = data || %L where org_id = %L and col = ''leases'' and id = ''l13''', '{"void":{"reason":"تجربة"}}', :'org')) = '');
select pg_temp.is('التالي بعده لا يأخذ رقمه', pg_temp.err(pg_temp.up(:'org','leases','l14',pg_temp.ls(13,'عقد ?/'||:'y'))) = '' and pg_temp.no(:'org','leases','l14') = 'عقد 12/'||:'y' and pg_temp.no(:'org','leases','l13') = 'عقد 11/'||:'y', pg_temp.no(:'org','leases','l14'));
select pg_temp.is('وكتابته يدوياً مرفوضة', pg_temp.err(pg_temp.up(:'org','leases','m5',pg_temp.ls(14,'عقد 11/'||:'y'))) like '23505 %لعقد ملغي، والرقم الملغي لا يُعاد استخدامه');
select pg_temp.is('والفحص المسبق يقول ملغي', public.lease_no_used(:'org','عقد 11/'||:'y','') = 'void');
select pg_temp.is('سند ملغي', pg_temp.err(format('update public.records set data = data || %L where org_id = %L and col = ''txns'' and id = ''t1''', '{"void":{"reason":"تجربة"}}', :'org')) = '' and pg_temp.err(pg_temp.up(:'org','txns','t4',pg_temp.tx('in','ق ?/'||:'y'))) = '' and pg_temp.no(:'org','txns','t4') = 'ق 2/'||:'y', pg_temp.no(:'org','txns','t4'));
select pg_temp.is('تعديل رقم آخر عقد لا يعيد رقمه للتسلسل', pg_temp.err(pg_temp.up(:'org','leases','l14',pg_temp.ls(13,'يدوي'))) = '' and pg_temp.err(pg_temp.up(:'org','leases','l15',pg_temp.ls(15,'عقد ?/'||:'y'))) = '' and pg_temp.no(:'org','leases','l15') = 'عقد 13/'||:'y', pg_temp.no(:'org','leases','l15'));

\echo === 5) الصلاحية والعزل
select set_config('request.jwt.claim.sub', :'VW', false) \g /dev/null
select pg_temp.is('المشاهد لا يفحص الأرقام', pg_temp.err(format('select public.lease_no_used(%L,''x'','''')', :'org')) like '42501%');
select pg_temp.is('ولا يقرأ العدّاد أحد من المتصفح', pg_temp.err('select * from private.doc_seq') like '42501%');
select set_config('request.jwt.claim.sub', :'M2', false) \g /dev/null
insert into public.records(org_id,col,id,data) values (:'o2','props','46000000-0000-4000-8000-000000000002','{"id":"46000000-0000-4000-8000-000000000002","name":"ع2","ptype":"inv"}'),(:'o2','tenants','n1','{"id":"n1","name":"م"}'),(:'o2','units','u1','{"id":"u1","propId":"46000000-0000-4000-8000-000000000002","no":"1"}');
select pg_temp.is('منشأة أخرى تبدأ من 1', pg_temp.err(pg_temp.up(:'o2','leases','z1',pg_temp.ls(1,'عقد ?/'||:'y'))) = '' and pg_temp.no(:'o2','leases','z1') = 'عقد 1/'||:'y');
reset role;

-- نقل عقد برقم مستعمل عند المستلمة: في test_transfer.sql
select case when ok then 't' else 'f' end || ' ' || t || case when ok then '' else '  << ' || coalesce(got,'') end from want order by n;
select count(*) filter (where not ok) = 0 and count(*) > 25 from want;
