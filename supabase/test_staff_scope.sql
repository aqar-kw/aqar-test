-- اختبار نطاق الموظفين (043) على قاعدة تجريبية: psql -f supabase/test_staff_scope.sql
-- كل سطر في النتيجة يجب أن يكون t ، ولا يُشغَّل على القاعدة الفعلية.
\set ON_ERROR_STOP 1
\set MG '00000000-0000-0000-0000-0000000043a1'
\set AC '00000000-0000-0000-0000-0000000043b1'
\set MT '00000000-0000-0000-0000-0000000043c1'
\set GU '00000000-0000-0000-0000-0000000043d1'
\set VW '00000000-0000-0000-0000-0000000043e1'
\set AW '00000000-0000-0000-0000-0000000043f1'
\set P1 '43000000-0000-4000-8000-000000000001'
\set P2 '43000000-0000-4000-8000-000000000002'
\pset format unaligned
\pset tuples_only on
insert into auth.users(id, email) select x::uuid, 'u' || right(x, 4) || '@43' from unnest(array[:'MG',:'AC',:'MT',:'GU',:'VW',:'AW']) x;
insert into public.profiles(id, full_name) select id, email from auth.users where email like '%@43' on conflict (id) do nothing;
select set_config('request.jwt.claim.sub', :'MG', false);
select public.create_org('مكتب النطاق','office') as org \gset
insert into public.memberships(org_id,user_id,role,all_props,prop_ids) values
 (:'org',:'AC','accountant',false,array[:'P1']::uuid[]),(:'org',:'MT','maint',false,array[:'P1']::uuid[]),(:'org',:'GU','guard',false,array[:'P1']::uuid[]),
 (:'org',:'VW','viewer',false,array[:'P1']::uuid[]),(:'org',:'AW','accountant',true,'{}');

create temp table want(n serial, t text, ok boolean, got text);
grant all on want to authenticated; grant all on sequence want_n_seq to authenticated;
-- p_want: فارغ = يُقبل ويمس سجلاً على الأقل، وغيره = جزء من رسالة الرفض أو رمزها. و«0» = يُنفَّذ بلا أي أثر
create function pg_temp.try(p_t text, p_sql text, p_want text) returns void language plpgsql as $$
declare k bigint;
begin
  begin execute p_sql; get diagnostics k = row_count; insert into want(t, ok, got) values (p_t, (p_want is null and k > 0) or (p_want = '0' and k = 0), 'قُبل ' || k);
  exception when others then insert into want(t, ok, got) values (p_t, p_want is not null and position(p_want in sqlerrm || ' ' || sqlstate) > 0, sqlstate || ' ' || sqlerrm); end;
end $$;
create function pg_temp.is(p_t text, p_ok boolean, p_got text default null) returns void language sql as $$ insert into want(t, ok, got) values (p_t, coalesce(p_ok, false), p_got) $$;
create function pg_temp.up(o text, c text, i text, p text, d text) returns text language sql as $$
  select format('insert into public.records(org_id,col,id,prop_id,data) values (%L,%L,%L,%L,%L) on conflict (org_id,col,id) do update set prop_id = excluded.prop_id, data = excluded.data', o, c, i, p, (d::jsonb || jsonb_build_object('id', i))::text) $$;
create function pg_temp.as_(u text) returns void language sql as $$ select set_config('request.jwt.claim.sub', u, false) $$;
create function pg_temp.seen(o text, c text) returns text language sql as $$ select coalesce(string_agg(id, ',' order by id), '') from public.records where org_id = o::uuid and col = c $$;
\set D 'to_char((now() at time zone ''Asia/Kuwait''),''YYYY-MM-DD'')'
select :D as today \gset

\echo === المدير يعبّئ منشأة من عقارين في حفظ واحد
set role authenticated;
insert into public.records(org_id,col,id,prop_id,data) values
 (:'org','props',:'P1',null,jsonb_build_object('id',:'P1','name','عقار 1','ptype','inv')),
 (:'org','props',:'P2',null,jsonb_build_object('id',:'P2','name','عقار 2','ptype','inv')),
 (:'org','units','u1',null,jsonb_build_object('id','u1','propId',:'P1','no','1')),
 (:'org','units','u2',null,jsonb_build_object('id','u2','propId',:'P2','no','2')),
 (:'org','units','u3',null,jsonb_build_object('id','u3','propId',:'P1','no','3')),
 (:'org','tenants','n1',null,'{"id":"n1","name":"مستأجر 1","civil":"290010112345","phone":"50000001"}'),
 (:'org','tenants','n2',null,'{"id":"n2","name":"مستأجر 2","civil":"A1234567","phone":"50000002"}'),
 (:'org','tenants','n3',null,'{"id":"n3","name":"بلا عقد","civil":"285050554321"}');
insert into public.records(org_id,col,id,prop_id,data) values
 -- عقار خاطئ عمداً: الخادم يحسبه من الوحدة
 (:'org','leases','l1',:'P2','{"id":"l1","unitId":"u1","tenantId":"n1","start":"2026-01-01","rent":100}'),
 (:'org','leases','l2',null,'{"id":"l2","unitId":"u2","tenantId":"n2","start":"2026-01-01","rent":100}');
insert into public.records(org_id,col,id,prop_id,data) values
 (:'org','txns','t1',null,jsonb_build_object('id','t1','kind','in','cat','إيجار','amount',100,'date',:'today','leaseId','l1','photoPath',:'org'||'/'||:'P1'||'/t1/a.jpg')),
 (:'org','txns','t2',null,jsonb_build_object('id','t2','kind','in','cat','إيجار','amount',100,'date',:'today','leaseId','l2')),
 (:'org','txns','o1',null,jsonb_build_object('id','o1','kind','out','cat','نظافة','amount',5,'date',:'today','propId',:'P1')),
 (:'org','txns','o2',null,jsonb_build_object('id','o2','kind','out','cat','صيانة','amount',5,'date',:'today','propId',:'P1')),
 (:'org','txns','o3',null,jsonb_build_object('id','o3','kind','out','cat','صيانة','amount',5,'date',:'today','propId',:'P2')),
 (:'org','txns','o4',null,jsonb_build_object('id','o4','kind','out','cat','رد تأمين','amount',5,'date',:'today','leaseId','l1')),
 (:'org','txns','g1',null,jsonb_build_object('id','g1','kind','out','cat','مصروفات إدارية','amount',5,'date',:'today')),
 (:'org','maint','m1',null,jsonb_build_object('id','m1','title','تكييف','propId',:'P1','unitId','u1','status','done')),
 (:'org','maint','m2',null,jsonb_build_object('id','m2','title','كهرباء','propId',:'P2','unitId','u2','status','open')),
 (:'org','docs','l-l1',null,'{"id":"l-l1","src":"l","ref":"l1","type":"contract"}'),
 (:'org','docs','l-l2',null,'{"id":"l-l2","src":"l","ref":"l2","type":"contract"}'),
 (:'org','docs','t-t1',null,'{"id":"t-t1","src":"t","ref":"t1","type":"receipt"}'),
 (:'org','docs','lic',null,jsonb_build_object('id','lic','type','license','propId',:'P1')),
 (:'org','docs','idc',null,jsonb_build_object('id','idc','type','id','propId',:'P1')),
 (:'org','docs','frm',null,jsonb_build_object('id','frm','type','evict','propId',:'P1','paras','[{"text":"290010112345"}]'::jsonb));
select pg_temp.is('العقار محسوب من الوحدة والعقد لا من المرسل', bool_and(prop_id = case when id in ('l1','t1','l-l1','t-t1','o4') then :'P1' else :'P2' end))
  from public.records where org_id = :'org' and id in ('l1','l2','t1','t2','l-l1','l-l2','t-t1','o4');

\echo === رقم الهوية
select pg_temp.is('في السجل آخر 4 أرقام', data->>'civil' = '••••2345', data->>'civil') from public.records where org_id = :'org' and id = 'n1';
select pg_temp.is('الجواز يبقى حرفه', data->>'civil' = 'A••••4567', data->>'civil') from public.records where org_id = :'org' and id = 'n2';
select pg_temp.is('المدير يقرأ الكامل', public.tenant_ids(:'org') = '{"n1":"290010112345","n2":"A1234567","n3":"285050554321"}');
select pg_temp.try('الجدول المحمي مغلق حتى للمدير', 'select * from private.tenant_ids', '42501');
select pg_temp.try('المدير يعدّل الاسم والرقم المخفي يرجع كما هو', pg_temp.up(:'org','tenants','n1',null,'{"name":"مستأجر أول","civil":"••••2345","phone":"50000001"}'), null);
select pg_temp.is('الرقم الكامل لم يتغير', public.tenant_ids(:'org','{n1}') = '{"n1":"290010112345"}');
select pg_temp.try('رقم مخفي ملفق لا يغيّر الرقم', pg_temp.up(:'org','tenants','n1',null,'{"name":"مستأجر أول","civil":"••••9999","phone":"50000001"}'), null);
select pg_temp.is('بقي المحفوظ', data->>'civil' = '••••2345') from public.records where org_id = :'org' and id = 'n1';

\echo === الحارس
select pg_temp.as_(:'GU');
select pg_temp.is('عقاره فقط', pg_temp.seen(:'org','props') = :'P1');
select pg_temp.is('مستأجرو عقوده فقط', pg_temp.seen(:'org','tenants') = 'n1', pg_temp.seen(:'org','tenants'));
select pg_temp.is('سندات القبض ورد التأمين، لا المصروفات', pg_temp.seen(:'org','txns') = 'o4,t1', pg_temp.seen(:'org','txns'));
select pg_temp.is('مستندات السندات فقط', pg_temp.seen(:'org','docs') = 't-t1', pg_temp.seen(:'org','docs'));
select pg_temp.is('لا هويات كاملة', public.tenant_ids(:'org') = '{}');
select pg_temp.try('سند قبض في عقاره', pg_temp.up(:'org','txns','gt1',:'P1',jsonb_build_object('kind','in','cat','إيجار','amount',10,'date',:'today','leaseId','l1','unitId','u1','tenantId','n1','propId',:'P1')::text), null);
select pg_temp.try('سند صرف مرفوض', pg_temp.up(:'org','txns','gt2',:'P1',jsonb_build_object('kind','out','cat','نظافة','amount',10,'date',:'today','propId',:'P1')::text), 'سندات القبض فقط');
select pg_temp.try('تحويل سنده إلى صرف', pg_temp.up(:'org','txns','gt1',:'P1',jsonb_build_object('kind','out','cat','إيجار','amount',10,'date',:'today','leaseId','l1')::text), 'سندات القبض فقط');
select pg_temp.try('عقد خارج عقاره مع عقاره مكتوباً', pg_temp.up(:'org','txns','gt3',:'P1',jsonb_build_object('kind','in','cat','إيجار','amount',10,'date',:'today','leaseId','l2','propId',:'P1')::text), 'ليس عقار');
select pg_temp.try('عقد خارج عقاره بلا عقار مكتوب', pg_temp.up(:'org','txns','gt4',:'P1',jsonb_build_object('kind','in','cat','إيجار','amount',10,'date',:'today','leaseId','l2')::text), 'غير مسند');
select pg_temp.try('وحدة عقار آخر مع عقد عقاره', pg_temp.up(:'org','txns','gt5',:'P1',jsonb_build_object('kind','in','cat','إيجار','amount',10,'date',:'today','leaseId','l1','unitId','u2')::text), 'عقار آخر');
select pg_temp.try('مستأجر غيره مع عقد عقاره', pg_temp.up(:'org','txns','gt6',:'P1',jsonb_build_object('kind','in','cat','إيجار','amount',10,'date',:'today','leaseId','l1','tenantId','n2')::text), 'ليس في عقاراتك');
select pg_temp.try('عقد غير موجود', pg_temp.up(:'org','txns','gt7',:'P1',jsonb_build_object('kind','in','cat','إيجار','amount',10,'date',:'today','leaseId','zz')::text), '23503');
select pg_temp.try('لا يعدّل بيانات مستأجر (044)', pg_temp.up(:'org','tenants','n1',null,'{"name":"مستأجر أول","civil":"••••2345","phone":"50000009"}'), '42501');
select pg_temp.try('مستأجر عقار آخر', pg_temp.up(:'org','tenants','n2',null,'{"name":"x"}'), 'ليس في عقاراتك');
select pg_temp.try('مستأجر جديد', pg_temp.up(:'org','tenants','n9',null,'{"name":"x"}'), '42501');
select pg_temp.try('تعديل مباشر لسند عقار آخر بلا أثر', format('update public.records set data = data where org_id = %L and id = ''t2''', :'org'), '0');
select pg_temp.try('مستند عقد', pg_temp.up(:'org','docs','gd1',:'P1','{"src":"l","ref":"l1","type":"contract"}'), 'مستندات سندات القبض');
select pg_temp.try('مستند سنده', pg_temp.up(:'org','docs','t-gt1',:'P1','{"src":"t","ref":"gt1","type":"receipt"}'), null);

\echo === الصيانة
select pg_temp.as_(:'MT');
select pg_temp.is('عقارها ووحداته', pg_temp.seen(:'org','props') = :'P1' and pg_temp.seen(:'org','units') = 'u1,u3');
select pg_temp.is('طلبات عقارها', pg_temp.seen(:'org','maint') = 'm1');
select pg_temp.is('سندات صيانة عقارها', pg_temp.seen(:'org','txns') = 'o2', pg_temp.seen(:'org','txns'));
select pg_temp.is('لا مستأجرين ولا عقود ولا مستندات', pg_temp.seen(:'org','tenants') || pg_temp.seen(:'org','leases') || pg_temp.seen(:'org','docs') = '');
select pg_temp.is('لا هاتف قبل طلب مفتوح', count(*) = 0) from public.maint_contacts(:'org');
select pg_temp.try('طلب في عقارها', pg_temp.up(:'org','maint','mm1',:'P1',jsonb_build_object('title','سباكة','propId',:'P1','unitId','u1','status','open')::text), null);
select pg_temp.is('هاتف مستأجر وحدة الطلب', count(*) = 1 and min(phone) = '50000001', min(phone)) from public.maint_contacts(:'org');
select pg_temp.try('طلب في عقار آخر', pg_temp.up(:'org','maint','mm2',:'P1',jsonb_build_object('title','x','propId',:'P2','status','open')::text), 'غير مسند');
select pg_temp.try('وحدة عقار آخر', pg_temp.up(:'org','maint','mm3',:'P1',jsonb_build_object('title','x','propId',:'P1','unitId','u2','status','open')::text), '42501');
select pg_temp.try('سند صيانة في عقارها', pg_temp.up(:'org','txns','mt1',:'P1',jsonb_build_object('kind','out','cat','صيانة','amount',3,'date',:'today','propId',:'P1','unitId','u1')::text), null);
select pg_temp.try('سند صيانة في عقار آخر', pg_temp.up(:'org','txns','mt2',:'P1',jsonb_build_object('kind','out','cat','صيانة','amount',3,'date',:'today','propId',:'P2')::text), 'غير مسند');

\echo === المحاسب المحدود
select pg_temp.as_(:'AC');
select pg_temp.is('عقاره وعقوده', pg_temp.seen(:'org','props') = :'P1' and pg_temp.seen(:'org','leases') = 'l1');
select pg_temp.is('مستأجرو عقاره', pg_temp.seen(:'org','tenants') = 'n1', pg_temp.seen(:'org','tenants'));
select pg_temp.is('سندات عقاره كلها، والعام بلا عقار لا', pg_temp.seen(:'org','txns') = 'gt1,mt1,o1,o2,o4,t1', pg_temp.seen(:'org','txns'));
select pg_temp.is('النموذج الذي فيه رقم الهوية لا يظهر', pg_temp.seen(:'org','docs') = 'idc,l-l1,lic,t-gt1,t-t1', pg_temp.seen(:'org','docs'));
select pg_temp.is('لا هويات كاملة', public.tenant_ids(:'org') = '{}');
select pg_temp.try('مستأجر جديد وعقده في حفظ واحد', format('insert into public.records(org_id,col,id,prop_id,data) values (%1$L,''tenants'',''na'',null,''{"id":"na","name":"جديد","civil":"299999999999"}''),(%1$L,''leases'',''la'',null,''{"id":"la","unitId":"u3","tenantId":"na","start":"2026-01-01","rent":50}'') on conflict (org_id,col,id) do update set data = excluded.data', :'org'), null);
select pg_temp.try('مستأجر جديد بلا عقد', pg_temp.up(:'org','tenants','nb',null,'{"name":"زائر"}'), null);
select pg_temp.is('يراهما', pg_temp.seen(:'org','tenants') = 'n1,na,nb', pg_temp.seen(:'org','tenants'));
select pg_temp.try('عقد في عقار آخر', pg_temp.up(:'org','leases','lb',:'P1','{"unitId":"u2","tenantId":"n1","start":"2020-01-01","end":"2020-02-01","rent":50}'), 'غير مسند');
select pg_temp.try('عقد لمستأجر عقار آخر', pg_temp.up(:'org','leases','lc',:'P1','{"unitId":"u1","tenantId":"n2","start":"2020-01-01","end":"2020-02-01","rent":50}'), 'ليس في عقاراتك');
select pg_temp.try('نقل عقده إلى وحدة عقار آخر', pg_temp.up(:'org','leases','la',:'P1','{"unitId":"u2","tenantId":"na","start":"2020-01-01","end":"2020-02-01","rent":50}'), 'غير مسند');
select pg_temp.try('سند صرف في عقاره', pg_temp.up(:'org','txns','at1',:'P1',jsonb_build_object('kind','out','cat','نظافة','amount',3,'date',:'today','propId',:'P1')::text), null);
select pg_temp.try('سند عام بلا عقار', pg_temp.up(:'org','txns','at2',null,jsonb_build_object('kind','out','cat','مصروفات إدارية','amount',3,'date',:'today')::text), 'غير مسند');
select pg_temp.try('تعديل العقار نفسه', format('update public.records set data = data || ''{"name":"x"}'' where org_id = %L and col = ''props''', :'org'), '0');

\echo === المشاهد، والمحاسب على كل العقارات
select pg_temp.as_(:'VW');
select pg_temp.is('عقاره ومستأجروه', pg_temp.seen(:'org','props') = :'P1' and pg_temp.seen(:'org','tenants') = 'n1,na', pg_temp.seen(:'org','tenants'));
select pg_temp.is('لا هويات كاملة', public.tenant_ids(:'org') = '{}');
select pg_temp.try('لا يكتب', pg_temp.up(:'org','tenants','n1',null,'{"name":"x"}'), '42501');
select pg_temp.as_(:'AW');
select pg_temp.is('يرى كل العقارات والمستأجرين', count(*) filter (where col = 'props') = 2 and count(*) filter (where col = 'tenants') = 5) from public.records where org_id = :'org';
select pg_temp.is('والسند العام', count(*) = 1) from public.records where org_id = :'org' and id = 'g1';
select pg_temp.is('ولا هويات كاملة إلا بمنح', public.tenant_ids(:'org') = '{}');
select pg_temp.try('سند عام بلا عقار', pg_temp.up(:'org','txns','wt1',null,jsonb_build_object('kind','out','cat','مصروفات إدارية','amount',3,'date',:'today')::text), null);

\echo === الملفات
reset role;
update public.records set data = data || '{"signed":{"by":"x","at":"2026-12-01"}}' where org_id = :'org' and id = 't-gt1';
insert into storage.objects(bucket_id, name) select 'docs', :'org' || '/' || x || '/f.jpg' from unnest(array[:'P1'||'/l-l1',:'P1'||'/t-t1',:'P1'||'/t-gt1',:'P1'||'/lic',:'P1'||'/idc',:'P1'||'/t1',:'P2'||'/t2',:'P1'||'/o1','_/print']) x;
create function pg_temp.fs(o text) returns text language sql as $$ select coalesce(string_agg(split_part(name, '/', 3), ',' order by split_part(name, '/', 3)), '') from storage.objects where bucket_id = 'docs' and name like o || '/%' $$;
set role authenticated;
select pg_temp.as_(:'AC'); select pg_temp.is('محاسب محدود: لا عقد ولا هوية ولا موقّع', pg_temp.fs(:'org') = 'lic,o1,print,t-t1,t1', pg_temp.fs(:'org'));
select pg_temp.as_(:'VW'); select pg_temp.is('المشاهد كذلك', pg_temp.fs(:'org') = 'lic,o1,print,t-t1,t1', pg_temp.fs(:'org'));
select pg_temp.as_(:'GU'); select pg_temp.is('الحارس: سندات القبض غير الموقّعة', pg_temp.fs(:'org') = 'print,t-t1,t1', pg_temp.fs(:'org'));
select pg_temp.as_(:'MT'); select pg_temp.is('الصيانة: لا ملفات', pg_temp.fs(:'org') = 'print', pg_temp.fs(:'org'));
select pg_temp.as_(:'MG'); select pg_temp.is('المدير: كلها', (select count(*) from storage.objects where name like :'org' || '/%') = 9);

-- من رفع نسخة عقد يراجعها قبل اعتمادها، وبعد الاعتماد لا يفتحها
select pg_temp.as_(:'AC');
insert into storage.objects(bucket_id, name) values ('docs', :'org' || '/' || :'P1' || '/l-l1/mine.jpg');
reset role; insert into storage.objects(bucket_id, name) select 'docs', :'org' || '/_/demo/' || x || '.jpg' from unnest('{contract,id,license}'::text[]) x; set role authenticated;
select pg_temp.is('صور التجربة: الرخصة فقط بلا منح', string_agg(name, ',') like '%/license.jpg' and count(*) = 1) from storage.objects where name like '%/_/demo/%';
reset role; delete from storage.objects where name like '%/_/demo/%'; set role authenticated;
select pg_temp.is('ما رفعه بنفسه قبل الاعتماد', count(*) = 1) from storage.objects where name like '%/mine.jpg';
select pg_temp.as_(:'VW'); select pg_temp.is('ولا يراه غيره', count(*) = 0) from storage.objects where name like '%/mine.jpg';
reset role; update public.records set data = data || '{"signed":{"by":"x","at":"2026-12-01"}}' where org_id = :'org' and id = 'l-l1'; set role authenticated;
select pg_temp.as_(:'AC'); select pg_temp.is('ولا هو بعد الاعتماد', count(*) = 0) from storage.objects where name like '%/mine.jpg';
reset role; delete from storage.objects where name like '%/mine.jpg'; set role authenticated;
select pg_temp.as_(:'MG');

\echo === المدير يغيّر النطاق والمنح فيسريان فوراً
select pg_temp.try('منح المحاسب الهويات والمستندات', format('select 1 where public.member_update(%L,%L,''accountant'',true,%L,false,''{"ids":true,"docs":true,"x":true}'')', :'org', :'AC', '{'||:'P1'||'}'), null);
select pg_temp.as_(:'AC');
select pg_temp.is('الهويات في نطاقه فقط', public.tenant_ids(:'org') = '{"n1":"290010112345","na":"299999999999"}', public.tenant_ids(:'org')::text);
select pg_temp.is('يفتح الملفات كلها في عقاره', pg_temp.fs(:'org') = 'idc,l-l1,lic,o1,print,t-gt1,t-t1,t1', pg_temp.fs(:'org'));
select pg_temp.is('ويظهر له النموذج', pg_temp.seen(:'org','docs') like '%frm%');
select pg_temp.is('my_access', public.my_access(:'org') - 'ops' = jsonb_build_object('role','accountant','all',false,'props',jsonb_build_array(:'P1'),'ids',true,'docs',true), public.my_access(:'org')::text);
select pg_temp.as_(:'MG');
select pg_temp.try('نقله إلى العقار الثاني بلا منح', format('select 1 where public.member_update(%L,%L,''accountant'',true,%L,false,''{}'')', :'org', :'AC', '{'||:'P2'||'}'), null);
select pg_temp.try('بلا عقار ولا «كل العقارات»', format('select public.member_update(%L,%L,''viewer'',true,''{}'',false)', :'org', :'VW'), 'كل العقارات');
select pg_temp.try('نسخة قديمة من التطبيق لا توسّع النطاق', format('select 1 where not public.member_update(%L,%L,''viewer'',true,''{}'')', :'org', :'VW'), null);
select pg_temp.try('الحارس لا يأخذ كل العقارات', format('select public.member_update(%L,%L,''guard'',true,''{}'',true)', :'org', :'GU'), 'للحارس');
select pg_temp.try('المشاهد إلى كل العقارات', format('select 1 where public.member_update(%L,%L,''viewer'',true,''{}'',true)', :'org', :'VW'), null);
select pg_temp.try('موظف يعدّل نطاق نفسه', format('update public.memberships set all_props = true where user_id = %L', :'AC'), '42501');
select pg_temp.as_(:'AC');
select pg_temp.is('صار يرى العقار الثاني وحده', pg_temp.seen(:'org','props') = :'P2' and pg_temp.seen(:'org','tenants') = 'n2,nb', pg_temp.seen(:'org','tenants'));
select pg_temp.try('ولا يمنح نفسه', format('select public.member_update(%L,%L,''accountant'',true,''{}'',true)', :'org', :'AC'), '42501');
select pg_temp.as_(:'VW');
select pg_temp.is('والمشاهد كل العقارات', count(*) = 2) from public.records where org_id = :'org' and col = 'props';
reset role;
select pg_temp.is('التغيير في سجل العمليات بالقبل والبعد', count(*) >= 3) from public.audit_log where org_id = :'org' and user_id = :'MG' and action = 'update' and after ? 'all_props' and after ->> 'user_id' in (:'AC',:'VW');

\echo === الإشعارات
insert into auth.sessions(id,user_id) values ('43000000-0000-4000-8000-0000000000f1',:'MT'),('43000000-0000-4000-8000-0000000000f2',:'AC'),('43000000-0000-4000-8000-0000000000f3',:'VW');
insert into public.account_push(session_id, user_id, endpoint, p256dh, auth, events) select s.id, s.user_id, 'https://fcm.googleapis.com/' || s.id, repeat('B', 87), repeat('a', 22), '{late,end,mnt}' from auth.sessions s where s.id::text like '43000000-%';
delete from public.push_queue;
select pg_temp.as_(:'MG');
insert into public.records(org_id,col,id,data) values (:'org','maint','pm1',jsonb_build_object('id','pm1','title','مصعد','propId',:'P1','status','open')),(:'org','maint','pm2',jsonb_build_object('id','pm2','title','دهان','propId',:'P2','status','open'));
select pg_temp.is('إشعار الصيانة لكل موظف بعقاراته', string_agg(right(user_id::text, 2) || ':' || body, ' / ' order by user_id) = 'b1:دهان · عقار 2 / c1:مصعد · عقار 1 / e1:', string_agg(right(user_id::text, 2) || ':' || body, ' / ' order by user_id)) from public.push_queue where kind = 'mnt';
update public.records set data = data || jsonb_build_object('end', to_char(now() at time zone 'Asia/Kuwait' + interval '5 days','YYYY-MM-DD')) where org_id = :'org' and id in ('l1','l2');
select private.push_daily();
select pg_temp.is('إشعار نهاية العقد كذلك', string_agg(right(user_id::text, 2) || ':' || body, ' / ' order by user_id) = 'b1:عقار 2 وحدة 2 / e1:عقار 1 وحدة 1، عقار 2 وحدة 2', string_agg(right(user_id::text, 2) || ':' || body, ' / ' order by user_id)) from public.push_queue where kind = 'end' and sent_at is null;

\echo
select n || ' | ' || case when ok then 't' else 'FAIL' end || ' | ' || t || case when ok then '' else ' | ' || coalesce(got, '') end from want order by n;
select 'النتيجة: ' || count(*) filter (where ok) || ' من ' || count(*) from want;
