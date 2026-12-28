-- اختبار حماية التعديل المتزامن (047) على قاعدة تجريبية: psql -f supabase/test_edit_guard.sql
-- كل سطر في النتيجة يجب أن يكون t ، ولا يُشغَّل على القاعدة الفعلية. التزامن باتصالين في test_edit_guard_parallel.sh
\set ON_ERROR_STOP 1
\set MG '00000000-0000-0000-0000-0000000047a1'
\set AC '00000000-0000-0000-0000-0000000047b1'
\set M2 '00000000-0000-0000-0000-0000000047c1'
\set SA '00000000-0000-0000-0000-0000000047d1'
\set P1 '47000000-0000-4000-8000-000000000001'
\pset format unaligned
\pset tuples_only on
insert into auth.users(id, email) select x::uuid, 'u' || right(x, 4) || '@47' from unnest(array[:'MG',:'AC',:'M2',:'SA']) x;
insert into public.profiles(id, full_name) values (:'MG','المدير'),(:'AC','المحاسب'),(:'M2','غريب'),(:'SA','الدعم') on conflict (id) do update set full_name = excluded.full_name;
update public.profiles set is_super_admin = true where id = :'SA';
select set_config('request.jwt.claim.sub', :'M2', false); select public.create_org('أخرى','office') as o2 \gset
select set_config('request.jwt.claim.sub', :'MG', false); select public.create_org('التزامن','office') as org \gset
insert into public.memberships(org_id,user_id,role,all_props,prop_ids) values (:'org',:'AC','accountant',true,'{}');
update private.edit_guard set seen = false, on_ = true where one;
create temp table want(n serial, t text, ok boolean, got text);
grant all on want to authenticated; grant all on sequence want_n_seq to authenticated;
create function pg_temp.is(p_t text, p_ok boolean, p_got text default null) returns void language sql as $$ insert into want(t, ok, got) values (p_t, coalesce(p_ok, false), p_got) $$;
create function pg_temp.err(q text) returns text language plpgsql as $$ declare d text; begin execute q; return ''; exception when others then get stacked diagnostics d = pg_exception_detail; return sqlstate || ' ' || sqlerrm || ' ' || coalesce(d, ''); end $$;
create function pg_temp.as_(u text) returns void language sql as $$ select set_config('request.jwt.claim.sub', u, false) $$;
-- كما يرسلها التطبيق: upsert ومعه base_rev وwid
create function pg_temp.up(o text, c text, i text, d jsonb, b int, w text) returns text language sql as $$
  select format('insert into public.records(org_id,col,id,data,base_rev,wid) values (%L,%L,%L,%L,%L,%L) on conflict (org_id,col,id) do update set data = excluded.data, base_rev = excluded.base_rev, wid = excluded.wid', o, c, i, (d || jsonb_build_object('id', i))::text, b, w) $$;
-- وكما كانت ترسلها الإصدارات القديمة
create function pg_temp.old_up(o text, c text, i text, d jsonb) returns text language sql as $$
  select format('insert into public.records(org_id,col,id,data) values (%L,%L,%L,%L) on conflict (org_id,col,id) do update set data = excluded.data', o, c, i, (d || jsonb_build_object('id', i))::text) $$;
create function pg_temp.g(o text, c text, i text) returns text language sql as $$ select rev || ' ' || coalesce(base_rev::text, '-') || ' ' || coalesce(data->>'notes', '') from public.records where org_id = o::uuid and col = c and id = i $$;
create temp table d(col text, id text, data jsonb); grant select on d to authenticated;
insert into d values ('props',:'P1','{"name":"عقار","ptype":"inv"}'),('units','u1',jsonb_build_object('propId',:'P1','no','1')),('tenants','n1','{"name":"م"}'),
  ('leases','l1',jsonb_build_object('no','ع 1/2026','unitId','u1','tenantId','n1','start','2026-01-01','rent',300)),
  ('txns','t1',jsonb_build_object('no','ق 1/2026','kind','in','propId',:'P1','amount',5,'cat','أخرى','date',to_char(now() at time zone 'Asia/Kuwait','YYYY-MM-DD'))),
  ('maint','m1',jsonb_build_object('title','تكييف','propId',:'P1','status','open'));

set role authenticated;
\echo === 0) قبل أول حفظ من الإصدار الجديد تبقى الصفحات القديمة تعمل
select pg_temp.is('إضافة من صفحة قديمة', pg_temp.err(pg_temp.old_up(:'org','tenants','n0','{"name":"قديم"}')) = '' and pg_temp.g(:'org','tenants','n0') = '1 - ');
select pg_temp.is('وتعديلها', pg_temp.err(pg_temp.old_up(:'org','tenants','n0','{"name":"قديم","notes":"أ"}')) = '' and pg_temp.g(:'org','tenants','n0') = '2 - أ', pg_temp.g(:'org','tenants','n0'));

\echo === 1) الأنواع الستة: تعديلان على الإصدار نفسه، والثاني يُرفض ولا يمسح الأول
select pg_temp.is(col || ': إضافة', pg_temp.err(pg_temp.up(:'org', col, id, data, 0, 'w0')) = '' and pg_temp.g(:'org', col, id) = '1 - ', pg_temp.g(:'org', col, id)) from d;
select pg_temp.is(col || ': تعديل المدير', pg_temp.err(pg_temp.up(:'org', col, id, data || case when col='txns' then '{"note":"أول"}' else '{"notes":"أول"}' end::jsonb, 1, 'w1')) = '' and pg_temp.g(:'org', col, id) like '2 - %', pg_temp.g(:'org', col, id)) from d;
create temp table before as select col, id, data, rev from public.records where org_id = :'org';
select pg_temp.as_(:'AC') \g /dev/null
select pg_temp.is(col || ': تعديل المحاسب على الإصدار 1 يُرفض', pg_temp.err(pg_temp.up(:'org', col, id, data || '{"notes":"ثان"}', 1, 'w2')) like 'KT409 عُدّل هذا السجل بعد أن فتحته%"rev": 2%', pg_temp.err(pg_temp.up(:'org', col, id, data || '{"notes":"ثان"}', 1, 'w2'))) from d where col not in ('props','units');
select pg_temp.as_(:'MG') \g /dev/null
select pg_temp.is(col || ': والمدير نفسه من جهاز آخر يُرفض', pg_temp.err(pg_temp.up(:'org', col, id, data || '{"notes":"ثان"}', 1, 'w3')) like 'KT409 %"me": true%') from d;
select pg_temp.is('لم يتغير أي سجل', count(*) = 7) from before b join public.records r using (col, id) where r.org_id = :'org' and r.data = b.data and r.rev = b.rev;
select pg_temp.is('من عدّل ومتى وأسماء الخانات', x->'rows'->'l1'->>'by' = 'المدير' and x->'rows'->'l1'->>'at' <> '' and x->'titles'->>'rent' = 'الإيجار', x::text) from public.rec_conflict_info(:'org','leases','{l1}') x;

\echo === 2) بعد التحميل يُقبل التعديل، والتعديل العادي لا يتأثر
select pg_temp.as_(:'AC') \g /dev/null
select pg_temp.is('العقد على أحدث إصدار', pg_temp.err(pg_temp.up(:'org','leases','l1',data || '{"notes":"أول","rent":350}',2,'w4')) = '' and pg_temp.g(:'org','leases','l1') = '3 - أول') from d where col = 'leases';
select pg_temp.is('ثم تعديل ثان متتابع', pg_temp.err(pg_temp.up(:'org','leases','l1',data || '{"notes":"تابع","rent":350}',3,'w5')) = '' and pg_temp.g(:'org','leases','l1') = '4 - تابع') from d where col = 'leases';

\echo === 3) إعادة الإرسال بعد ضياع الرد ليست تعارضاً
select pg_temp.is('التعديل نفسه مرة ثانية', pg_temp.err(pg_temp.up(:'org','leases','l1',data || '{"notes":"تابع","rent":350}',3,'w5')) = '' and pg_temp.g(:'org','leases','l1') = '4 - تابع', pg_temp.g(:'org','leases','l1')) from d where col = 'leases';
select pg_temp.is('والإضافة نفسها مرة ثانية', pg_temp.err(pg_temp.up(:'org','tenants','n5','{"name":"خ"}',0,'a')) = '' and pg_temp.err(pg_temp.up(:'org','tenants','n5','{"name":"خ"}',0,'a')) = '' and pg_temp.g(:'org','tenants','n5') = '1 - ');
select pg_temp.is('وإضافة برقم سجل موجود لغيره تُرفض', pg_temp.err(pg_temp.up(:'org','tenants','n1','{"name":"س"}',0,'b')) like 'KT409%');
select pg_temp.is('البصمة نفسها من مستخدم آخر تُرفض', set_config('request.jwt.claim.sub', :'MG', false) <> '' and pg_temp.err(pg_temp.up(:'org','leases','l1',data || '{"notes":"غير"}',3,'w5')) like 'KT409%"me": false%') from d where col = 'leases';

\echo === 4) الأرشفة والإلغاء مع التعديل
select pg_temp.is('أرشفة على إصدار قديم تُرفض', pg_temp.err(pg_temp.up(:'org','tenants','n1','{"name":"م","void":{"reason":"أرشفة"}}',1,'v1')) like 'KT409%');
select pg_temp.is('وعلى الأحدث تُقبل', pg_temp.err(pg_temp.up(:'org','tenants','n5','{"name":"خ","void":{"reason":"أرشفة"}}',1,'v2')) = '');
select pg_temp.is('وتعديل ما أرشفه غيرك يُرفض', pg_temp.err(pg_temp.up(:'org','tenants','n5','{"name":"خ2"}',1,'v3')) like 'KT409%' and (select data ? 'void' from public.records where org_id = :'org' and id = 'n5'));
select pg_temp.is('وتعديل ما لم يعد موجوداً يُرفض', pg_temp.err(pg_temp.up(:'org','tenants','gone','{"name":"خ"}',4,'v4')) like 'KT409%"gone":true%');

\echo === 5) دفعة فيها سجل متعارض لا يُحفظ منها شيء (والتطبيق يقسمها)
select pg_temp.is('الدفعة', pg_temp.err(format('insert into public.records(org_id,col,id,data,base_rev,wid) values (%1$L,''tenants'',''n0'',''{"id":"n0","name":"ج"}'',2,''x''),(%1$L,''tenants'',''n1'',''{"id":"n1","name":"ج"}'',1,''x'') on conflict (org_id,col,id) do update set data = excluded.data, base_rev = excluded.base_rev, wid = excluded.wid', :'org')) like 'KT409%' and pg_temp.g(:'org','tenants','n0') = '2 - أ');

\echo === 6) الرقم يكتبه الخادم وحده، والمستندات خارج الفحص
select pg_temp.is('رقم الإصدار من المتصفح يُتجاهل', pg_temp.err(format('update public.records set rev = 90, base_rev = 2, wid = ''z'', data = data || ''{"notes":"ب"}'' where org_id = %L and id = ''n0''', :'org')) = '' and pg_temp.g(:'org','tenants','n0') = '3 - ب', pg_temp.g(:'org','tenants','n0'));
select pg_temp.is('مستند', pg_temp.err(pg_temp.up(:'org','docs','q1',jsonb_build_object('type','other','title','ورقة','propId',:'P1','src','','no','م 1/2026'),0,'')) = '' and pg_temp.err(pg_temp.up(:'org','docs','q1',jsonb_build_object('type','other','title','ورقة 2','propId',:'P1','src','','no','م 1/2026'),0,'')) = '', pg_temp.err(pg_temp.up(:'org','docs','q1',jsonb_build_object('type','other','title','ورقة 2','propId',:'P1','src','','no','م 1/2026'),0,'')));
reset role;
update public.records set data = data || '{"notes":"خادم"}' where org_id = :'org' and id = 'n0';
select pg_temp.is('تعديل الخادم يزيد الإصدار', pg_temp.g(:'org','tenants','n0') = '4 - خادم');
update public.records set data = data where org_id = :'org' and id = 'n0';
select pg_temp.is('وما لم يغيّر شيئاً لا يزيده', pg_temp.g(:'org','tenants','n0') = '4 - خادم');
set role authenticated;
select pg_temp.is('والتعديل فوقه بلا تحميل يُرفض', pg_temp.err(pg_temp.up(:'org','tenants','n0','{"name":"قديم"}',3,'y')) like 'KT409%');

\echo === 7) الصفحات القديمة بعد وصول الإصدار الجديد
select pg_temp.is('إضافتها تُقبل', pg_temp.err(pg_temp.old_up(:'org','tenants','n9','{"name":"ق"}')) = '');
select pg_temp.is('وتعديلها يُرفض برسالة', pg_temp.err(pg_temp.old_up(:'org','tenants','n9','{"name":"ق2"}')) like 'P0001 هذه الصفحة من إصدار قديم%');

\echo === 8) العزل والمفتاح
select pg_temp.as_(:'M2') \g /dev/null
select pg_temp.is('غريب لا يعدّل ولو عرف الإصدار', pg_temp.err(pg_temp.up(:'org','leases','l1',data,4,'h')) <> '') from d where col = 'leases';
select pg_temp.is('ولا يعرف من عدّل', public.rec_conflict_info(:'org','leases','{l1}')->'rows' = '{}' and private.editor_name(:'org', :'MG') is null);
select pg_temp.is('ولا يوقف الفحص', pg_temp.err('select public.set_edit_guard(false)') like '42501%' and pg_temp.err('update private.edit_guard set on_ = false') like '42501%');
select pg_temp.as_(:'SA') \g /dev/null
select pg_temp.is('صاحب النظام يوقفه', public.set_edit_guard(false) = false);
select pg_temp.is('ويظهر موقوفاً', public.edit_guard() = false);
select pg_temp.as_(:'MG') \g /dev/null
select pg_temp.is('فيُحفظ الأخير كما كان', pg_temp.err(pg_temp.up(:'org','tenants','n1','{"name":"م","notes":"موقوف"}',1,'k')) = '' and pg_temp.g(:'org','tenants','n1') = '3 - موقوف');
select pg_temp.as_(:'SA') \g /dev/null
select pg_temp.is('ويشغّله', public.set_edit_guard(true));
select pg_temp.as_(:'MG') \g /dev/null
select pg_temp.is('فيعود الرفض', pg_temp.err(pg_temp.up(:'org','tenants','n1','{"name":"م"}',1,'k2')) like 'KT409%');
reset role;
select case when ok then 't' else 'f' end || ' ' || t || case when ok then '' else '  << ' || coalesce(got,'') end from want order by n;
select count(*) filter (where not ok) = 0 and count(*) > 45 from want;
