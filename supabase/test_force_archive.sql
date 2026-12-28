-- اختبار الأرشفة القسرية (048) على قاعدة تجريبية: psql -f supabase/test_force_archive.sql
-- كل سطر في النتيجة يجب أن يكون t ، ولا يُشغَّل على القاعدة الفعلية.
\set ON_ERROR_STOP 1
\set MG '00000000-0000-0000-0000-0000000048a1'
\set AC '00000000-0000-0000-0000-0000000048b1'
\set X2 '00000000-0000-0000-0000-0000000048c1'
\set SA '00000000-0000-0000-0000-0000000048d1'
\set P1 '48000000-0000-4000-8000-000000000001'
\set P2 '48000000-0000-4000-8000-000000000002'
\pset format unaligned
\pset tuples_only on
insert into auth.users(id, email) select x::uuid, 'u' || right(x, 4) || '@48' from unnest(array[:'MG',:'AC',:'X2',:'SA']) x;
insert into public.profiles(id, full_name) values (:'MG','المدير'),(:'AC','المحاسب'),(:'X2','غريب'),(:'SA','الدعم') on conflict (id) do update set full_name = excluded.full_name;
update public.profiles set is_super_admin = true where id = :'SA';
select set_config('request.jwt.claim.sub', :'X2', false); select public.create_org('أخرى','office') as o2 \gset
select set_config('request.jwt.claim.sub', :'MG', false); select public.create_org('الأرشفة','office') as org \gset
-- المحاسب مُنح إلغاء وأرشفة العقارات والمستأجرين، ومع ذلك لا يؤرشف قسراً
insert into public.memberships(org_id,user_id,role,all_props,prop_ids,perms) values (:'org',:'AC','accountant',true,'{}','{"ops":{"props.void":true,"people.void":true,"props.edit":true,"props.create":true}}');
insert into public.support_grants(org_id, level, granted_by) values (:'org', 'full', :'MG');
create temp table want(n serial, t text, ok boolean, got text);
grant all on want to authenticated; grant all on sequence want_n_seq to authenticated;
create function pg_temp.is(p_t text, p_ok boolean, p_got text default null) returns void language sql as $$ insert into want(t, ok, got) values (p_t, coalesce(p_ok, false), p_got) $$;
create function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
create function pg_temp.no(p_t text, q text, p_part text) returns void language plpgsql as $$ declare e text := pg_temp.err(q); begin insert into want(t, ok, got) values (p_t, position(p_part in e) > 0, e); end $$;
create function pg_temp.yes(p_t text, q text) returns void language plpgsql as $$ declare e text := pg_temp.err(q); begin insert into want(t, ok, got) values (p_t, e = '', e); end $$;
create function pg_temp.up(o text, c text, i text, d jsonb) returns text language sql as $$
  select format('insert into public.records(org_id,col,id,data,base_rev,wid) values (%L,%L,%L,%L,0,%L) on conflict (org_id,col,id) do update set data = excluded.data, base_rev = %s, wid = excluded.wid', o, c, i, (d || jsonb_build_object('id', i))::text, md5(d::text),
    coalesce((select r.rev from public.records r where r.org_id = o::uuid and r.col = c and r.id = i), 0)) $$;
create function pg_temp.arch(o text, c text, i text, r text) returns text language sql as $$ select format('select public.force_archive(%L,%L,%L,%L)', o, c, i, r) $$;
create function pg_temp.back(o text, c text, i text) returns text language sql as $$ select format('select public.force_restore(%L,%L,%L)', o, c, i) $$;
create function pg_temp.live(o text) returns text language sql as $$ select string_agg(id, ' ' order by id) from public.records where org_id = o::uuid and not data ? 'void' $$;
create function pg_temp.snap(o text) returns text language sql as $$ select md5(string_agg(col || id || data::text, '|' order by col, id)) from public.records where org_id = o::uuid $$;
create function pg_temp.today(k int default 0) returns text language sql as $$ select to_char((now() at time zone 'Asia/Kuwait') + make_interval(days => k), 'YYYY-MM-DD') $$;

set role authenticated;
do $$ begin end $$;
select count(pg_temp.err(pg_temp.up(:'org', v.c, v.i, v.d))) from (values
  ('props', :'P1', '{"name":"الخطأ","ptype":"inv"}'::jsonb), ('props', :'P2', '{"name":"الصحيح","ptype":"inv"}'),
  ('units','a1',jsonb_build_object('propId',:'P1','no','1')), ('units','a2',jsonb_build_object('propId',:'P1','no','2')), ('units','b1',jsonb_build_object('propId',:'P2','no','1')),
  ('units','b2',jsonb_build_object('propId',:'P2','no','2','split','{"at":"2026-01-01","by":"م"}'::jsonb)), ('units','b2a',jsonb_build_object('propId',:'P2','no','2A','parentId','b2')),
  ('tenants','n1','{"name":"سالم","civil":"290010112345"}'), ('tenants','n2','{"name":"خالد"}'),
  ('leases','l1',jsonb_build_object('no','ع 1/2026','unitId','a1','tenantId','n1','start',pg_temp.today(-60),'rent',300)),
  ('leases','l2',jsonb_build_object('no','ع 2/2026','unitId','b1','tenantId','n1','start',pg_temp.today(-60),'rent',200)),
  ('leases','l3',jsonb_build_object('no','ع 3/2026','unitId','a2','tenantId','n2','start',pg_temp.today(-60),'rent',100)),
  ('leases','l0',jsonb_build_object('no','ع 9/2026','unitId','a2','tenantId','n2','start',pg_temp.today(-400),'end',pg_temp.today(-300),'rent',100,'void','{"reason":"ملغى من قبل","by":"م","at":"2026-01-01T00:00:00Z"}'::jsonb)),
  ('txns','t1',jsonb_build_object('no','ق 1/2026','kind','in','propId',:'P1','unitId','a1','leaseId','l1','tenantId','n1','amount',300,'cat','إيجار','date',pg_temp.today())),
  ('txns','t2',jsonb_build_object('no','ق 2/2026','kind','in','propId',:'P2','unitId','b1','leaseId','l2','tenantId','n1','amount',200,'cat','إيجار','date',pg_temp.today())),
  ('txns','t3',jsonb_build_object('no','ص 1/2026','kind','out','propId',:'P1','amount',40,'cat','نظافة','date',pg_temp.today())),
  ('maint','m1',jsonb_build_object('no','ط 1/2026','title','تكييف','propId',:'P1','unitId','a1','status','open'))) v(c, i, d);
select pg_temp.is('البيانات دخلت كلها', (select count(*) from public.records where org_id = :'org') = 17, (select count(*)::text from public.records where org_id = :'org'));
select pg_temp.snap(:'org') as s0 \gset
select pg_temp.live(:'org') as live0 \gset

\echo === 1) المعاينة لا تغيّر شيئاً
select public.archive_plan(:'org','props',:'P1')::text as pl \gset
select pg_temp.is('أعداد العقار', :'pl'::jsonb -> 'n' @> '{"units":2,"leases":2,"live":2,"ins":1,"inSum":300,"outs":1,"outSum":40,"maint":1,"books":0}' and :'pl'::jsonb ->> 'block' is null, :'pl');
select pg_temp.is('لم يتغير شيء', pg_temp.snap(:'org') = :'s0');

\echo === 2) غير المدير
select set_config('request.jwt.claim.sub', :'AC', false);
select pg_temp.no('المحاسب: الأرشفة القسرية', pg_temp.arch(:'org','props',:'P1','خطأ في الإدخال'), '42501');
select pg_temp.no('المحاسب: المعاينة', format('select public.archive_plan(%L,%L,%L)', :'org','props',:'P1'), '42501');
select pg_temp.no('المحاسب: حفظ مباشر يؤرشف وحدة عليها عقد', format('update public.records set data = data || ''{"void":{"reason":"س","arch":1}}'', base_rev = rev where org_id = %L and id = ''a1''', :'org'), 'لمدير المنشأة فقط');
select pg_temp.no('المحاسب: مستأجر عليه عقد', format('update public.records set data = data || ''{"void":{"reason":"س","arch":1}}'', base_rev = rev where org_id = %L and id = ''n1''', :'org'), 'لمدير المنشأة فقط');
select pg_temp.no('المحاسب: عقار عليه حركات', format('update public.records set data = data || ''{"void":{"reason":"س","arch":1}}'', base_rev = rev where org_id = %L and id = %L', :'org', :'P1'), 'لمدير المنشأة فقط');
select pg_temp.no('المحاسب: يكتب علامة الأرشفة القسرية بنفسه', format('update public.records set data = data || ''{"void":{"reason":"س","arch":1,"root":"leases:l3"}}'', base_rev = rev where org_id = %L and id = ''l3''', :'org'), '42501');
select set_config('request.jwt.claim.sub', :'X2', false);
select pg_temp.no('مدير منشأة أخرى', pg_temp.arch(:'org','props',:'P1','خطأ في الإدخال'), '42501');
select set_config('request.jwt.claim.sub', :'SA', false); select public.log_support_open(:'org') is not null as x \gset
select pg_temp.no('الدعم الفني ولو بتحكم كامل', pg_temp.arch(:'org','props',:'P1','خطأ في الإدخال'), '42501');
set role anon; select pg_temp.err(pg_temp.arch(:'org','props',:'P1','خطأ في الإدخال')) as e \gset
set role authenticated; select pg_temp.is('زائر بلا دخول', :'e' like '42501%', :'e');
select pg_temp.is('ولم يتغير شيء بعد كل المحاولات', pg_temp.snap(:'org') = :'s0');

\echo === 3) الموانع
select set_config('request.jwt.claim.sub', :'MG', false);
select pg_temp.no('بلا سبب', pg_temp.arch(:'org','props',:'P1','  '), 'اكتب سبب');
select pg_temp.no('الوحدة المقسمة', pg_temp.arch(:'org','units','b2','خطأ في الإدخال'), 'ألغِ التقسيم');
select pg_temp.is('والمعاينة تقولها قبل التأكيد', public.archive_plan(:'org','units','b2') ->> 'block' like '%مقسمة%');
select pg_temp.no('نوع آخر', pg_temp.arch(:'org','txns','t1','خطأ في الإدخال'), 'نوع السجل');
select pg_temp.no('سجل غير موجود', pg_temp.arch(:'org','units','zz','خطأ في الإدخال'), 'غير موجود');

\echo === 4) أرشفة العقار
select pg_temp.yes('العقار', pg_temp.arch(:'org','props',:'P1','أُدخل مرتين'));
select pg_temp.is('اختفى مع وحداته وعقوده وسنداته وصيانته فقط', pg_temp.live(:'org') = :'P2' || ' b1 b2 b2a l2 n1 n2 t2', pg_temp.live(:'org'));
select pg_temp.is('كل ما أُرشف يحمل السبب والاسم والوقت', (select count(*) from public.records where org_id = :'org' and data -> 'void' ->> 'root' = 'props:' || :'P1' and data -> 'void' ->> 'reason' = 'أُدخل مرتين' and data -> 'void' ->> 'by' = 'المدير' and data -> 'void' ->> 'byId' = :'MG' and data -> 'void' ->> 'at' is not null) = 8);
select pg_temp.is('والملغى من قبل بقي بسببه', (select data -> 'void' ->> 'reason' from public.records where org_id = :'org' and id = 'l0') = 'ملغى من قبل');
select pg_temp.is('سجل التدقيق', exists (select 1 from public.audit_log where org_id = :'org' and action = 'force_archive' and user_id = :'MG' and row_key = :'P1' and after ->> 'name' = 'العقار الخطأ' and after ->> 'reason' = 'أُدخل مرتين' and after -> 'n' ->> 'inSum' = '300'));
select pg_temp.no('أرشفة ثانية', pg_temp.arch(:'org','props',:'P1','أُدخل مرتين'), 'مؤرشف من قبل');
select pg_temp.no('سند جديد على عقد مؤرشف', pg_temp.up(:'org','txns','t9',jsonb_build_object('no','ق 9/2026','kind','in','propId',:'P1','unitId','a1','leaseId','l1','tenantId','n1','amount',5,'cat','إيجار','date',pg_temp.today())), 'مؤرشف، فلا يُسجَّل');
select pg_temp.no('عقد جديد على وحدة مؤرشفة', pg_temp.up(:'org','leases','l9',jsonb_build_object('no','ع 19/2026','unitId','a2','tenantId','n2','start',pg_temp.today(),'rent',5)), 'مؤرشف، فلا يُسجَّل');
select pg_temp.no('وحدة جديدة في عقار مؤرشف', pg_temp.up(:'org','units','a9',jsonb_build_object('propId',:'P1','no','9')), 'مؤرشف، فلا يُسجَّل');
select pg_temp.no('استرجاع بحفظ مباشر ولو من المدير', format('update public.records set data = data - ''void'', base_rev = rev where org_id = %L and id = ''l1''', :'org'), 'الأرشفة القسرية');
select set_config('request.jwt.claim.sub', :'AC', false);
select pg_temp.no('المحاسب: الاسترجاع', pg_temp.back(:'org','props',:'P1'), '42501');
select pg_temp.no('المحاسب: استرجاع بحفظ مباشر', format('update public.records set data = data - ''void'', base_rev = rev where org_id = %L and id = %L', :'org', :'P1'), '42501');
select pg_temp.is('المحاسب لا يقرأ سجل التدقيق', (select count(*) from public.audit_log where org_id = :'org') = 0);

\echo === 5) الاسترجاع كما كان
select set_config('request.jwt.claim.sub', :'MG', false);
select pg_temp.no('وحدة أُرشفت مع عقارها لا ترجع وحدها', pg_temp.back(:'org','units','a1'), 'أُرشف هذا السجل مع غيره');
select pg_temp.yes('استرجاع العقار', pg_temp.back(:'org','props',:'P1'));
select pg_temp.is('كل السجلات كما كانت حرفاً بحرف', pg_temp.snap(:'org') = :'s0');
select pg_temp.is('والاسترجاع في سجل التدقيق', exists (select 1 from public.audit_log where org_id = :'org' and action = 'force_restore' and after ->> 'by' = 'المدير' and after ->> 'reason' = 'أُدخل مرتين'));

\echo === 6) المستأجر والوحدة
select pg_temp.yes('المستأجر سالم', pg_temp.arch(:'org','tenants','n1','اسم مكرر'));
select pg_temp.is('ذهبت عقوده وسنداته، وبقيت الوحدتان والصيانة', pg_temp.live(:'org') = :'P1' || ' ' || :'P2' || ' a1 a2 b1 b2 b2a l3 m1 n2 t3', pg_temp.live(:'org'));
reset role; select pg_temp.is('رقم هويته محفوظ', (select civil from private.tenant_ids where org_id = :'org' and tenant_id = 'n1') = '290010112345'); set role authenticated;
select pg_temp.yes('الوحدة تُؤجَّر من جديد', pg_temp.up(:'org','leases','l5',jsonb_build_object('no','ع 5/2026','unitId','a1','tenantId','n2','start',pg_temp.today(),'rent',5)));
select pg_temp.no('فلا يرجع عقده المتداخل', pg_temp.back(:'org','tenants','n1'), 'يتداخل مع العقد ع 5/2026');
select pg_temp.is('ولم يرجع نصفه', pg_temp.live(:'org') = :'P1' || ' ' || :'P2' || ' a1 a2 b1 b2 b2a l3 l5 m1 n2 t3', pg_temp.live(:'org'));
select pg_temp.yes('أرشفة الوحدة وعليها العقد الجديد', pg_temp.arch(:'org','units','a1','وحدة خاطئة'));
select pg_temp.no('المستأجر مرتبط بوحدة مؤرشفة', pg_temp.back(:'org','tenants','n1'), 'الوحدة 1 في الخطأ ما زال مؤرشفاً');
select pg_temp.yes('وحدة بالرقم نفسه', pg_temp.up(:'org','units','a3',jsonb_build_object('propId',:'P1','no','1')));
select pg_temp.no('رقم الوحدة مستعمل', pg_temp.back(:'org','units','a1'), 'بالرقم نفسه');
select pg_temp.yes('بعد تغيير الرقم', pg_temp.up(:'org','units','a3',jsonb_build_object('propId',:'P1','no','3')));
select pg_temp.yes('ترجع الوحدة', pg_temp.back(:'org','units','a1'));
select pg_temp.yes('وبعد إلغاء العقد الأحدث', format('update public.records set data = data || ''{"void":{"reason":"خطأ"}}'', base_rev = rev where org_id = %L and id = ''l5''', :'org'));
select pg_temp.yes('يرجع المستأجر', pg_temp.back(:'org','tenants','n1'));
select pg_temp.is('بعقوده وسنداته', pg_temp.live(:'org') = :'live0' || '' or pg_temp.live(:'org') = replace(:'live0', ' a2 ', ' a2 a3 '), pg_temp.live(:'org'));

\echo === 7) العقد المرتبط بعقد آخر، والعقار المنقول، والشقة المقسمة
select pg_temp.yes('عقد الشقة المقسمة كاملة يُقبل', pg_temp.up(:'org','leases','l6',jsonb_build_object('no','ع 6/2026','unitId','b2','tenantId','n2','start',pg_temp.today(),'rent',5,'from','l3')));
select pg_temp.no('عقد انتقل من وحدة إلى أخرى', pg_temp.arch(:'org','units','a2','وحدة خاطئة'), 'تغيّر رصيد الآخر');
select pg_temp.is('ومع المستأجر نفسه لا مانع', public.archive_plan(:'org','tenants','n2') ->> 'block' is null);
select pg_temp.yes('نقل العقار', format('update public.records set data = data || jsonb_build_object(''moved'', jsonb_build_object(''date'', %L::text, ''to'', ''غيرنا'')), base_rev = rev where org_id = %L and id = %L', pg_temp.today(5), :'org', :'P1'));
select pg_temp.no('العقار المنقول', pg_temp.arch(:'org','props',:'P1','خطأ في الإدخال'), 'تراجع عن النقل');
select pg_temp.no('ومستأجر عليه عقد فيه', pg_temp.arch(:'org','tenants','n1','اسم مكرر'), 'المنقول إلى إدارة أخرى');

reset role;
select pg_temp.is('لا خانة غير معروفة', not exists (select 1 from public.record_issues where org_id = :'org' and rule = 'unknown'), (select string_agg(field, ',') from public.record_issues where org_id = :'org'));
select ok, t, case when not ok then got end from want order by n;
select count(*) filter (where ok) || ' من ' || count(*) from want;
