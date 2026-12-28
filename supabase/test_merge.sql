-- اختبار منع التكرار ودمج المكرر (049) على قاعدة تجريبية: psql -f supabase/test_merge.sql
-- كل سطر في النتيجة يجب أن يكون t ، ولا يُشغَّل على القاعدة الفعلية.
\set ON_ERROR_STOP 1
\set MG '00000000-0000-0000-0000-0000000049a1'
\set AC '00000000-0000-0000-0000-0000000049b1'
\set X2 '00000000-0000-0000-0000-0000000049c1'
\set SA '00000000-0000-0000-0000-0000000049d1'
\set A2 '00000000-0000-0000-0000-0000000049e1'
\set P1 '49000000-0000-4000-8000-000000000001'
\set P2 '49000000-0000-4000-8000-000000000002'
\set P3 '49000000-0000-4000-8000-000000000003'
\pset format unaligned
\pset tuples_only on
insert into auth.users(id, email) select x::uuid, 'u' || right(x, 4) || '@49' from unnest(array[:'MG',:'AC',:'X2',:'SA',:'A2']) x;
insert into public.profiles(id, full_name) values (:'MG','المدير'),(:'AC','المحاسب'),(:'X2','غريب'),(:'SA','الدعم'),(:'A2','محاسب محدد') on conflict (id) do update set full_name = excluded.full_name;
update public.profiles set is_super_admin = true where id = :'SA';
select set_config('request.jwt.claim.sub', :'X2', false); select public.create_org('أخرى','office') as o2 \gset
select set_config('request.jwt.claim.sub', :'MG', false); select public.create_org('الدمج','office') as org \gset
insert into public.memberships(org_id,user_id,role,all_props,prop_ids,perms) values (:'org',:'AC','accountant',true,'{}','{"ops":{"props.void":true,"people.void":true,"props.edit":true,"props.create":true}}'),
  (:'org',:'A2','accountant',false,array[:'P2'::uuid],'{}');
insert into public.support_grants(org_id, level, granted_by) values (:'org', 'full', :'MG');
select set_config('request.jwt.claim.sub', '', false); select public.set_dup_guard(true) as x \gset
select set_config('request.jwt.claim.sub', :'MG', false);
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
create function pg_temp.mg(o text, c text, k text, d text) returns text language sql as $$ select format('select public.merge_records(%L,%L,%L,%L,(public.merge_plan(%L,%L,%L,%L) ->> ''sig''),''اختبار'')', o, c, k, d, o, c, k, d) $$;
create function pg_temp.un(o text, c text, d text) returns text language sql as $$ select format('select public.merge_undo(%L,%L,%L,true)', o, c, d) $$;
create function pg_temp.of(o text, c text, t text) returns text language sql as $$ select string_agg(id || case when private.is_void(data) then '×' else '' end, ' ' order by id) from public.records where org_id = o::uuid and col = c and (data ->> 'tenantId' = t or prop_id = t) $$;
create function pg_temp.f(o text, i text, p text[]) returns text language sql as $$ select data #>> p from public.records where org_id = o::uuid and id = i $$;
grant execute on function private.is_void(jsonb) to authenticated;

set role authenticated;
\echo === 1) منع التكرار
select pg_temp.yes('الأول', pg_temp.up(:'org','tenants','n1','{"name":"سالم أحمد","phone":"99001122","civil":"290010112345"}'));
select pg_temp.no('الاسم والهاتف بكتابة أخرى بلا قرار', pg_temp.up(:'org','tenants','n9','{"name":"سالم  احمد","phone":"+965 99001122"}'), 'KT410 المستأجر مسجَّل من قبل باسم «سالم أحمد»');
select pg_temp.no('الهوية نفسها باسم آخر', pg_temp.up(:'org','tenants','n9','{"name":"س. أحمد","phone":"55001122","civil":"290010112345"}'), 'KT410');
select pg_temp.no('قرار بلا سبب', pg_temp.up(:'org','tenants','n9','{"name":"سالم أحمد","phone":"99001122","dupOk":{"of":["n1"],"reason":" "}}'), 'KT410');
select pg_temp.no('قرار عن سجل آخر', pg_temp.up(:'org','tenants','n9','{"name":"سالم أحمد","phone":"99001122","dupOk":{"of":["zz"],"reason":"أخوان"}}'), 'KT410');
select pg_temp.no('«خارج نطاقي» ممن يراه', pg_temp.up(:'org','tenants','n9','{"name":"سالم أحمد","phone":"99001122","dupOk":{"of":["?"],"reason":"أخوان"}}'), 'KT410');
select pg_temp.yes('الهاتف نفسه باسم آخر لا يُرفض', pg_temp.up(:'org','tenants','n3','{"name":"منى","phone":"99001122"}'));
select pg_temp.yes('الاسم وحده لا يُرفض', pg_temp.up(:'org','tenants','n4','{"name":"سالم أحمد","phone":"55009988"}'));
select pg_temp.yes('بقرار مسجل', pg_temp.up(:'org','tenants','n2','{"name":"سالم أحمد","phone":"99001122","nat":"كويتي","notes":"يدفع نقداً","dupOk":{"of":["n1"],"reason":"أنشئ عمداً","by":"غيري","at":"2020-01-01T00:00:00Z"}}'));
select pg_temp.is('ويختمه الخادم باسم صاحبه ووقته', pg_temp.f(:'org','n2','{dupOk,by}') = 'المدير' and pg_temp.f(:'org','n2','{dupOk,at}') > '2026', pg_temp.f(:'org','n2','{dupOk}'));
select pg_temp.is('وفي سجل التدقيق مرة واحدة', (select count(*) from public.audit_log where org_id = :'org' and action = 'dup_ok' and row_key = 'n2' and after ->> 'reason' = 'أنشئ عمداً') = 1);
select pg_temp.yes('تعديل لا يمس المطابقة', pg_temp.up(:'org','tenants','n2','{"name":"سالم أحمد","phone":"99001122","nat":"كويتي","notes":"يدفع نقداً دائماً","dupOk":{"of":["n1"],"reason":"أنشئ عمداً"}}'));
select pg_temp.is('والقرار بقي بختمه ولم يتكرر', pg_temp.f(:'org','n2','{dupOk,by}') = 'المدير' and (select count(*) from public.audit_log where org_id = :'org' and action = 'dup_ok') = 1);
select pg_temp.no('تعديل يجعله مطابقاً لغيره', pg_temp.up(:'org','tenants','n4','{"name":"سالم أحمد","phone":"99001122"}'), 'KT410');
select pg_temp.no('اثنان في دفعة واحدة', format('insert into public.records(org_id,col,id,data,base_rev) values (%L,''tenants'',''q1'',''{"id":"q1","name":"بدر","phone":"66001122"}'',0),(%L,''tenants'',''q2'',''{"id":"q2","name":"بدر","phone":"66001122"}'',0)', :'org', :'org'), 'KT410');
select pg_temp.no('المستورد من Excel يُفحص كغيره (050)', pg_temp.up(:'org','tenants','i1','{"name":"منى","phone":"99001122","imported":1}'), 'KT410');
select pg_temp.no('عقار مستورد مطابق بلا قرار يُرفض (050)', pg_temp.up(:'org','props','ip1','{"name":"مستورد أ","ptype":"inv","area":"حولي","imported":1}') || ';' || pg_temp.up(:'org','props','ip2','{"name":"مستورد أ","ptype":"inv","area":"حولي","imported":1}'), 'KT410');

select pg_temp.yes('عقار', pg_temp.up(:'org','props',:'P1','{"name":"برج الشرق","ptype":"inv","area":"شرق","paci":"12345678"}'));
select pg_temp.no('عقار بالاسم والمنطقة', pg_temp.up(:'org','props',:'P2','{"name":"برج  الشرق","ptype":"inv","area":"شرق"}'), 'KT410 العقار مسجَّل من قبل');
select pg_temp.no('عقار بالرقم الآلي', pg_temp.up(:'org','props',:'P2','{"name":"عمارة","ptype":"inv","paci":"١٢٣٤٥٦٧٨"}'), 'KT410');
select pg_temp.yes('عقار بقرار', pg_temp.up(:'org','props',:'P2',jsonb_build_object('name','برج  الشرق','ptype','inv','area','شرق','block','3','owner','أبو سالم','dupOk',jsonb_build_object('of',jsonb_build_array(:'P1'),'reason','أنشئ عمداً'))));
select pg_temp.is('find_similar', public.find_similar(:'org','tenants','{"name":"سالم احمد","phone":"99001122"}') @> '[{"id":"n1","lvl":3,"why":["name","tel"]},{"id":"n3","lvl":2},{"id":"n4","lvl":1}]', public.find_similar(:'org','tenants','{"name":"سالم احمد","phone":"99001122"}')::text);

\echo === 2) من لا يرى السجل الموجود، والغريب
select set_config('request.jwt.claim.sub', :'A2', false);
select pg_temp.is('يعرف أنه مسجَّل بلا بياناته', public.find_similar(:'org','tenants','{"name":"آخر","civil":"290010112345"}') = '[{"lvl":3,"why":["id"]}]', public.find_similar(:'org','tenants','{"name":"آخر","civil":"290010112345"}')::text);
select pg_temp.no('والرفض لا يكشف اسمه', pg_temp.up(:'org','tenants','h1','{"name":"آخر","civil":"290010112345"}'), 'خارج نطاق عقاراتك');
select pg_temp.yes('وله أن ينشئ بقرار', pg_temp.up(:'org','tenants','h1','{"name":"آخر","civil":"290010112345","dupOk":{"of":["?"],"reason":"طلب المدير"}}'));
select set_config('request.jwt.claim.sub', :'X2', false);
select pg_temp.no('الغريب لا يسأل', format('select public.find_similar(%L,''tenants'',''{"civil":"290010112345"}'')', :'org'), '42501');
select pg_temp.no('ولا يكشف له الرفض شيئاً', pg_temp.up(:'org','tenants','z1','{"name":"س","civil":"290010112345"}'), 'row-level security');
select set_config('request.jwt.claim.sub', :'MG', false);

\echo === 3) بيانات الدمج
select pg_temp.is('السجلات', (select count(*) from (select pg_temp.err(pg_temp.up(:'org', v.c, v.i, v.d)) as e from (values
  ('units','a1',jsonb_build_object('propId',:'P1','no','1','rent',300)), ('units','a2',jsonb_build_object('propId',:'P1','no','2')),
  ('units','b1',jsonb_build_object('propId',:'P2','no','١','area',90,'rent',250)), ('units','b3',jsonb_build_object('propId',:'P2','no','3')),
  ('leases','l1',jsonb_build_object('no','ع 1/2026','unitId','a1','tenantId','n1','start',pg_temp.today(-60),'end',pg_temp.today(-31),'rent',300)),
  ('leases','l2',jsonb_build_object('no','ع 2/2026','unitId','b1','tenantId','n2','start',pg_temp.today(-30),'rent',200,'extras',jsonb_build_array(jsonb_build_object('id','e1','unitId','b1','amount',5,'desc','ماء','date',pg_temp.today())))),
  ('leases','l3',jsonb_build_object('no','ع 3/2026','unitId','b3','tenantId','n2','start',pg_temp.today(-90),'rent',100)),
  ('leases','l0',jsonb_build_object('no','ع 9/2026','unitId','b1','tenantId','n2','start',pg_temp.today(-400),'end',pg_temp.today(-300),'rent',100,'void','{"reason":"ملغى من قبل","by":"م","at":"2026-01-01T00:00:00Z"}'::jsonb)),
  ('txns','t1',jsonb_build_object('no','ق 1/2026','kind','in','propId',:'P1','unitId','a1','leaseId','l1','tenantId','n1','amount',300,'cat','إيجار','date',pg_temp.today())),
  ('txns','t2',jsonb_build_object('no','ق 2/2026','kind','in','propId',:'P2','unitId','b1','leaseId','l2','tenantId','n2','amount',200.5,'cat','إيجار','date',pg_temp.today())),
  ('txns','t3',jsonb_build_object('no','ق 3/2026','kind','in','propId',:'P2','unitId','b3','leaseId','l3','tenantId','n2','amount',100,'cat','إيجار','date',pg_temp.today())),
  ('txns','t4',jsonb_build_object('no','ص 1/2026','kind','out','propId',:'P2','amount',40,'cat','نظافة','date',pg_temp.today())),
  ('maint','m1',jsonb_build_object('no','ط 1/2026','title','تكييف','propId',:'P2','unitId','b1','status','open')),
  ('docs','d1','{"type":"id","title":"البطاقة","tenantId":"n2"}'),
  ('docs','l-l2',jsonb_build_object('src','l','ref','l2','type','contract','tenantId','n2','unitId','b1','propId',:'P2','no','ع 2/2026'))) v(c, i, d)) q where q.e = '') = 15);
-- المستند موقّع بنصه وقت التوقيع
reset role; update public.records set data = data || jsonb_build_object('signed', jsonb_build_object('by','م','at','2026-12-01T00:00:00Z'), 'snap', jsonb_build_object('tenant','سالم القديم','unitId','b1')) where org_id = :'org' and id = 'l-l2'; set role authenticated;
select pg_temp.snap(:'org') as s0 \gset
select data -> 'snap' as snap0 from public.records where org_id = :'org' and id = 'l-l2' \gset
create temp table t0 as select id, prop_id from public.records where org_id = :'org';
create function pg_temp.tot(o text) returns text language sql as $$ select sum((data ->> 'amount')::numeric) filter (where data ->> 'kind' = 'in') || '/' || sum((data ->> 'amount')::numeric) filter (where data ->> 'kind' = 'out') || '/' || (select count(*) from public.records where org_id = o::uuid and col = 'leases' and not data ? 'void') from public.records where org_id = o::uuid and col = 'txns' and not data ? 'void' $$;
select pg_temp.tot(:'org') as tot0 \gset
create function pg_temp.nos(o text) returns text language sql as $$ select string_agg(id || '=' || (data ->> 'no'), ' ' order by id) from public.records where org_id = o::uuid and col in ('leases','txns','maint') $$;
select pg_temp.nos(:'org') as nos0 \gset

\echo === 4) الدمج للمدير وحده
select set_config('request.jwt.claim.sub', :'AC', false);
select pg_temp.no('المحاسب: المعاينة', format('select public.merge_plan(%L,''tenants'',''n1'',''n2'')', :'org'), '42501');
select pg_temp.no('المحاسب: الدمج مباشرة', format('select public.merge_records(%L,''tenants'',''n1'',''n2'',''x'')', :'org'), 'لمدير المنشأة فقط');
select pg_temp.no('المحاسب: التراجع', pg_temp.un(:'org','tenants','n2'), '42501');
select set_config('request.jwt.claim.sub', :'X2', false);
select pg_temp.no('مدير منشأة أخرى', format('select public.merge_records(%L,''tenants'',''n1'',''n2'',''x'')', :'org'), '42501');
select set_config('request.jwt.claim.sub', :'SA', false);
select pg_temp.no('الدعم الفني', format('select public.merge_records(%L,''tenants'',''n1'',''n2'',''x'')', :'org'), '42501');
set role anon; select pg_temp.err(format('select public.merge_records(%L,''tenants'',''n1'',''n2'',''x'')', :'org')) as e \gset
set role authenticated; select pg_temp.is('زائر بلا دخول', :'e' like '42501%', :'e');
select set_config('request.jwt.claim.sub', :'MG', false);
select pg_temp.is('ولم يتغير شيء', pg_temp.snap(:'org') = :'s0');

\echo === 5) دمج المستأجر
select public.merge_plan(:'org','tenants','n1','n2')::text as pl \gset
select pg_temp.is('المعاينة', :'pl'::jsonb -> 'n' @> '{"leases":2,"live":2,"ins":2,"inSum":300.5,"docs":2,"voided":1}' and :'pl'::jsonb ->> 'signed' = '1' and :'pl'::jsonb ->> 'block' is null, :'pl');
select pg_temp.is('ولا تغيّر شيئاً', pg_temp.snap(:'org') = :'s0');
select pg_temp.no('السجل مع نفسه', pg_temp.mg(:'org','tenants','n1','n1'), 'سجلين مختلفين');
select pg_temp.no('معاينة قديمة', format('select public.merge_records(%L,''tenants'',''n1'',''n2'',''قديمة'')', :'org'), 'KT411');
select pg_temp.yes('الدمج', pg_temp.mg(:'org','tenants','n1','n2'));
select pg_temp.is('العقود والسندات والمستندات كلها على الأصل، والملغى معها', pg_temp.of(:'org','leases','n1') = 'l0× l1 l2 l3' and pg_temp.of(:'org','txns','n1') = 't1 t2 t3' and pg_temp.of(:'org','docs','n1') = 'd1 l-l2' and pg_temp.of(:'org','leases','n2') is null, pg_temp.of(:'org','leases','n1'));
select pg_temp.is('بأرقامها', pg_temp.nos(:'org') = :'nos0');
select pg_temp.is('والإجماليات لم تتغير', pg_temp.tot(:'org') = :'tot0', pg_temp.tot(:'org'));
select pg_temp.is('والموقّع بنصه', (select data -> 'snap' from public.records where org_id = :'org' and id = 'l-l2') = :'snap0'::jsonb);
select pg_temp.is('الفارغ اكتمل والملاحظات أضيفت', pg_temp.f(:'org','n1','{nat}') = 'كويتي' and pg_temp.f(:'org','n1','{notes}') = 'يدفع نقداً دائماً');
select pg_temp.is('الزائد مؤرشف بسببه', pg_temp.f(:'org','n2','{void,reason}') = 'دُمج في «سالم أحمد»: اختبار' and pg_temp.f(:'org','n2','{void,into}') = 'n1' and pg_temp.f(:'org','n2','{void,arch}') = '1', pg_temp.f(:'org','n2','{void}'));
select pg_temp.is('سجل التدقيق', exists (select 1 from public.audit_log where org_id = :'org' and action = 'merge' and row_key = 'n2' and user_id = :'MG' and after ->> 'into' = 'سالم أحمد' and after -> 'ids' -> 'leases' = '["l0","l2","l3"]'), (select after::text from public.audit_log where org_id = :'org' and action = 'merge'));
select pg_temp.no('دمجه مرة ثانية', pg_temp.mg(:'org','tenants','n1','n2'), 'مؤرشف من قبل');
select pg_temp.no('استرجاعه وحده فارغاً', pg_temp.back(:'org','tenants','n2'), 'تراجع عن الدمج');
select pg_temp.no('حذف العلامة بحفظ مباشر', format('update public.records set data = data - ''void'', base_rev = rev where org_id = %L and id = ''n2''', :'org'), 'الأرشفة القسرية');
select pg_temp.no('عقد من جهاز لم يصله الخبر', pg_temp.up(:'org','leases','l9',jsonb_build_object('no','ع 19/2026','unitId','a2','tenantId','n2','start',pg_temp.today(),'rent',5)), 'مؤرشف');

\echo === 6) التراجع
select pg_temp.yes('التراجع', pg_temp.un(:'org','tenants','n2'));
select pg_temp.is('كل السجلات كما كانت حرفاً بحرف', pg_temp.snap(:'org') = :'s0');
select pg_temp.is('وفي سجل التدقيق', exists (select 1 from public.audit_log where org_id = :'org' and action = 'unmerge' and row_key = 'n2' and after ->> 'by' = 'المدير'));
select pg_temp.no('تراجع ثانٍ', pg_temp.un(:'org','tenants','n2'), 'لا يوجد دمج');
select pg_temp.yes('دمج من جديد', pg_temp.mg(:'org','tenants','n1','n2'));
select pg_temp.yes('سند جديد على عقد منقول', pg_temp.up(:'org','txns','t8',jsonb_build_object('no','ق 8/2026','kind','in','propId',:'P2','unitId','b1','leaseId','l2','tenantId','n1','amount',7,'cat','إيجار','date',pg_temp.today())));
select pg_temp.yes('وعقد جديد على الأصل', pg_temp.up(:'org','leases','l8',jsonb_build_object('no','ع 8/2026','unitId','a2','tenantId','n1','start',pg_temp.today(),'rent',5)));
select pg_temp.is('المعاينة تعدّهما', public.merge_undo(:'org','tenants','n2') ->> 'later' = '2', public.merge_undo(:'org','tenants','n2')::text);
select pg_temp.yes('ودمج الأصل في غيره', pg_temp.mg(:'org','tenants','n4','n1'));
select pg_temp.no('فلا يُتراجع عن الأول قبل الثاني', pg_temp.un(:'org','tenants','n2'), 'دُمج بعد ذلك');
select pg_temp.is('رقم الهوية انتقل كاملاً', (public.tenant_ids(:'org') ->> 'n4') = '290010112345', public.tenant_ids(:'org')::text);
select pg_temp.yes('التراجع عن الثاني', pg_temp.un(:'org','tenants','n1'));
select pg_temp.is('ورجع الرقم إلى صاحبه وحده', not public.tenant_ids(:'org') ? 'n4' and public.tenant_ids(:'org') ->> 'n1' = '290010112345' and pg_temp.f(:'org','n4','{civil}') is null, public.tenant_ids(:'org')::text);
select pg_temp.yes('ثم الأول', pg_temp.un(:'org','tenants','n2'));
select pg_temp.is('سند العقد العائد رجع معه، وعقد الأصل بقي له', pg_temp.of(:'org','txns','n2') = 't2 t3 t8' and pg_temp.of(:'org','leases','n1') = 'l1 l8', pg_temp.of(:'org','txns','n2'));
select pg_temp.yes('إلغاء التجربة', format('update public.records set data = data || ''{"void":{"reason":"تجربة"}}'', base_rev = rev where org_id = %L and id in (''t8'',''l8'')', :'org'));

\echo === 7) دمج العقار
select pg_temp.snap(:'org') as s1 \gset
select pg_temp.tot(:'org') as tot1 \gset
select public.merge_plan(:'org','props',:'P1',:'P2')::text as pl \gset
select pg_temp.is('المعاينة', :'pl'::jsonb -> 'units' = '{"same":1,"moved":1}' and :'pl'::jsonb -> 'n' @> '{"leases":2,"ins":2,"outs":1,"outSum":40,"maint":1}' and :'pl'::jsonb ->> 'staff' = '1' and :'pl'::jsonb ->> 'block' is null, :'pl');
select pg_temp.yes('الدمج', pg_temp.mg(:'org','props',:'P1',:'P2'));
select pg_temp.is('كل شيء على الأصل', pg_temp.of(:'org','leases',:'P1') = 'l0× l1 l2 l3 l8×' and pg_temp.of(:'org','txns',:'P1') = 't1 t2 t3 t4 t8×' and pg_temp.of(:'org','maint',:'P1') = 'm1' and pg_temp.of(:'org','units',:'P1') = 'a1 a2 b3', coalesce(pg_temp.of(:'org','leases',:'P1'),'') || '|' || pg_temp.of(:'org','txns',:'P1') || '|' || pg_temp.of(:'org','units',:'P1'));
select pg_temp.is('الوحدة 1 مع 1، ومستحقها، وما نقصها اكتمل', pg_temp.f(:'org','l2','{unitId}') = 'a1' and pg_temp.f(:'org','l2','{extras,0,unitId}') = 'a1' and pg_temp.f(:'org','t2','{unitId}') = 'a1' and pg_temp.f(:'org','a1','{area}') = '90' and pg_temp.f(:'org','a1','{rent}') = '300');
select pg_temp.is('والمالك والقطعة', pg_temp.f(:'org',:'P1','{owner}') = 'أبو سالم' and pg_temp.f(:'org',:'P1','{block}') = '3');
select pg_temp.is('الأرقام والإجماليات كما هي', pg_temp.nos(:'org') = :'nos0' || ' t8=ق 8/2026' or pg_temp.tot(:'org') = :'tot1', pg_temp.tot(:'org'));
select pg_temp.is('بأرقامها', (select bool_and(position(x in pg_temp.nos(:'org')) > 0) from unnest(regexp_split_to_array(:'nos0', ' (?=[a-z])')) x));
select pg_temp.is('الموظف المحدد بالزائد صار على الأصل', (select prop_ids::text[] from public.memberships where org_id = :'org' and user_id = :'A2') = array[:'P1']);
select set_config('request.jwt.claim.sub', :'A2', false); select pg_temp.is('ويرى عقوده', (select count(*) from public.records where org_id = :'org' and col = 'leases') = 5, (select count(*)::text from public.records where org_id = :'org' and col = 'leases')); select set_config('request.jwt.claim.sub', :'MG', false);
select pg_temp.yes('التراجع', pg_temp.un(:'org','props',:'P2'));
select pg_temp.is('كما كانت حرفاً بحرف', pg_temp.snap(:'org') = :'s1');
select pg_temp.is('وعقار كل سجل كما كان', not exists (select 1 from t0 join public.records r on r.org_id = :'org' and r.id = t0.id where r.prop_id is distinct from t0.prop_id));
select pg_temp.is('ونطاق الموظف', (select prop_ids::text[] from public.memberships where org_id = :'org' and user_id = :'A2') = array[:'P2']);
select pg_temp.yes('دمج ثم مستحق جديد وسند وطلب على الوحدتين', pg_temp.mg(:'org','props',:'P1',:'P2'));
select pg_temp.yes('مستحق', format('update public.records set data = jsonb_set(data, ''{extras}'', (data -> ''extras'') || ''[{"id":"e2","amount":3,"desc":"x","date":"2026-12-28"}]''), base_rev = rev where org_id = %L and id = ''l2''', :'org'));
select pg_temp.yes('سند', pg_temp.up(:'org','txns','t7',jsonb_build_object('no','ق 7/2026','kind','in','propId',:'P1','unitId','a1','leaseId','l2','tenantId','n2','amount',7,'cat','إيجار','date',pg_temp.today())));
select pg_temp.yes('طلب', pg_temp.up(:'org','maint','m7',jsonb_build_object('no','ط 7/2026','title','باب','propId',:'P1','unitId','b3','status','open')));
select pg_temp.yes('التراجع', pg_temp.un(:'org','props',:'P2'));
select pg_temp.is('رجعت كلها مع عقدها ووحدتها', pg_temp.f(:'org','l2','{extras,0,unitId}') = 'b1' and pg_temp.f(:'org','l2','{extras,1,id}') = 'e2' and pg_temp.f(:'org','t7','{unitId}') = 'b1' and pg_temp.f(:'org','t7','{propId}') = :'P2' and pg_temp.f(:'org','m7','{propId}') = :'P2', pg_temp.f(:'org','t7','{unitId}'));

\echo === 8) الموانع
select pg_temp.yes('عقد متداخل على الوحدة 1', pg_temp.up(:'org','leases','l7',jsonb_build_object('no','ع 7/2026','unitId','a1','tenantId','n1','start',pg_temp.today(-10),'rent',5)));
select pg_temp.no('متداخلان', pg_temp.mg(:'org','props',:'P1',:'P2'), 'متداخلان على الوحدة');
select pg_temp.yes('بعد إلغائه', format('update public.records set data = data || ''{"void":{"reason":"خطأ"}}'', base_rev = rev where org_id = %L and id = ''l7''', :'org'));
select pg_temp.yes('الوحدة 1 في الأصل مقسمة', format('update public.records set data = data || ''{"split":{"at":"2026-01-01","by":"م"}}'', base_rev = rev where org_id = %L and id = ''a1''', :'org'));
select pg_temp.no('تقسيم مختلف', pg_temp.mg(:'org','props',:'P1',:'P2'), 'وحّد تقسيمها');
select pg_temp.yes('بلا تقسيم', format('update public.records set data = data - ''split'', base_rev = rev where org_id = %L and id = ''a1''', :'org'));
select pg_temp.yes('مجمع', pg_temp.up(:'org','props',:'P3','{"name":"مجمع","ptype":"cmp","blds":[{"id":"x","name":"أ"}]}'));
select pg_temp.no('مجمع مع عقار', pg_temp.mg(:'org','props',:'P1',:'P3'), 'مجمع فيه عمارات');
select pg_temp.yes('الأصل يُؤرشف بعد الدمج', pg_temp.mg(:'org','tenants','n1','n2')); select pg_temp.yes('أرشفة الأصل', pg_temp.arch(:'org','tenants','n1','خطأ في الإدخال'));
select pg_temp.no('فلا تراجع حتى يُسترجع', pg_temp.un(:'org','tenants','n2'), 'استرجعه أولاً');
select pg_temp.yes('استرجاع الأصل', pg_temp.back(:'org','tenants','n1')); select pg_temp.yes('ثم التراجع', pg_temp.un(:'org','tenants','n2'));
select pg_temp.yes('نقل العقار', format('update public.records set data = data || jsonb_build_object(''moved'', jsonb_build_object(''date'', %L::text, ''to'', ''غيرنا'')), base_rev = rev where org_id = %L and id = %L', pg_temp.today(5), :'org', :'P2'));
select pg_temp.no('العقار المنقول', pg_temp.mg(:'org','props',:'P1',:'P2'), 'منقول إلى إدارة أخرى');
\echo === 9) وضع التسجيل فقط
reset role; select set_config('request.jwt.claim.sub', '', false); select public.set_dup_guard(false) as x \gset
set role authenticated; select set_config('request.jwt.claim.sub', :'MG', false);
select pg_temp.no('زر الإيقاف لصاحب النظام', 'select public.set_dup_guard(true)', '42501');
select pg_temp.yes('مطابق بلا قرار يُقبل', pg_temp.up(:'org','tenants','n8','{"name":"سالم أحمد","phone":"99001122"}'));
select pg_temp.is('ويُسجَّل', exists (select 1 from public.audit_log where org_id = :'org' and action = 'dup_seen' and row_key = 'n8'));
reset role;
select pg_temp.is('لا خانة غير معروفة', not exists (select 1 from public.record_issues where org_id = :'org' and rule = 'unknown'), (select string_agg(field, ',') from public.record_issues where org_id = :'org'));
select ok, t, case when not ok then got end from want order by n;
select count(*) filter (where ok) || ' من ' || count(*) from want;
