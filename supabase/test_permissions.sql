-- اختبار جدول الصلاحيات (044) على قاعدة تجريبية: psql -f supabase/test_permissions.sql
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
 (:'org',:'AC','accountant',true,'{}'),(:'org',:'MT','maint',false,array[:'P1']::uuid[]),(:'org',:'GU','guard',false,array[:'P1']::uuid[]),
 (:'org',:'VW','viewer',true,'{}'),(:'org',:'AW','accountant',true,'{}');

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

create function pg_temp.del(o text, c text, i text) returns text language sql as $$ select format('delete from public.records where org_id = %L and col = %L and id = %L', o, c, i) $$;
create function pg_temp.pt(o text, c text, i text, d text) returns text language sql as $$ select format('update public.records set data = data || %L where org_id = %L and col = %L and id = %L', d, o, c, i) $$;
-- المدير يضبط صلاحيات مستخدم ثم نرجع إلى المستخدم نفسه في الجلسة نفسها (بلا خروج)
create function pg_temp.setp(o text, mg text, u text, r text, al boolean, p text, perms text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', mg, false);
  perform public.member_update(o::uuid, u::uuid, r, true, case when p = '' then '{}'::uuid[] else array[p]::uuid[] end, al, perms::jsonb);
  perform set_config('request.jwt.claim.sub', u, false);
end $$;
\set V '{"void":{"reason":"تجربة","by":"x","at":"2026-01-01"}}'

\echo === البيانات (المدير)
set role authenticated;
select pg_temp.as_(:'MG');
insert into public.records(org_id,col,id,prop_id,data) values
 (:'org','props',:'P1',null,jsonb_build_object('id',:'P1','name','عقار 1','ptype','inv')),
 (:'org','props',:'P2',null,jsonb_build_object('id',:'P2','name','عقار 2','ptype','inv')),
 (:'org','units','u1',null,jsonb_build_object('id','u1','propId',:'P1','no','1')),
 (:'org','units','u2',null,jsonb_build_object('id','u2','propId',:'P2','no','2')),
 (:'org','units','u3',null,jsonb_build_object('id','u3','propId',:'P1','no','3')),
 (:'org','tenants','n1',null,'{"id":"n1","name":"مستأجر 1"}'),
 (:'org','tenants','n2',null,'{"id":"n2","name":"مستأجر 2"}');
insert into public.records(org_id,col,id,prop_id,data) values
 (:'org','leases','l1',null,'{"id":"l1","unitId":"u1","tenantId":"n1","start":"2026-01-01","rent":100}'),
 (:'org','leases','l2',null,'{"id":"l2","unitId":"u2","tenantId":"n2","start":"2026-01-01","rent":100}');
insert into public.records(org_id,col,id,prop_id,data) values
 (:'org','txns','t1',null,jsonb_build_object('id','t1','kind','in','cat','إيجار','amount',100,'date',:'today','leaseId','l1','photoPath',:'org'||'/'||:'P1'||'/t1/a.jpg')),
 (:'org','maint','m1',null,jsonb_build_object('id','m1','title','تكييف','propId',:'P1','unitId','u1','status','open')),
 (:'org','docs','l-l1',null,'{"id":"l-l1","src":"l","ref":"l1","type":"contract"}'),
 (:'org','docs','lic',null,jsonb_build_object('id','lic','type','license','propId',:'P1'));

\echo === الأصل لكل دور
select pg_temp.as_(:'AC');
select pg_temp.is('المحاسب: الأصل', (public.my_access(:'org')->'ops') @> '{"people.create":true,"people.edit":true,"people.void":false,"txns.void":true,"txns.export":true,"maint.void":false,"docs.void":false,"props.create":false,"props.edit":false,"settings.edit":false}');
select pg_temp.try('المحاسب يضيف مستأجراً', pg_temp.up(:'org','tenants','a1',null,'{"name":"x"}'), null);
select pg_temp.try('ويعدّله', pg_temp.up(:'org','tenants','a1',null,'{"name":"y"}'), null);
select pg_temp.try('ولا يؤرشفه', pg_temp.pt(:'org','tenants','a1',:'V'), 'صلاحية الإلغاء والأرشفة في المستأجرين');
select pg_temp.try('المحاسب: سند', pg_temp.up(:'org','txns','a2',null,jsonb_build_object('kind','in','cat','إيجار','amount',10,'date',:'today','leaseId','l1')::text), null);
select pg_temp.try('ويلغي سند يومه', pg_temp.pt(:'org','txns','a2',:'V'), null);
select pg_temp.try('ولا يلغي عقداً', pg_temp.pt(:'org','leases','l1',:'V'), 'للمدير أو من منحه');
select pg_temp.try('ولا طلب صيانة', pg_temp.pt(:'org','maint','m1',:'V'), 'الإلغاء والأرشفة في الصيانة');
select pg_temp.try('ولا مستنداً', pg_temp.pt(:'org','docs','lic','{"arch":{"reason":"x"}}'), '42501');
select pg_temp.try('ولا يعدّل وحدة', pg_temp.pt(:'org','units','u1','{"rent":5}'), '0');
select pg_temp.try('ولا يضيف وحدة', pg_temp.up(:'org','units','a3',null,jsonb_build_object('propId',:'P1','no','9')::text), 'الإنشاء في العقارات');
select pg_temp.try('ولا يغيّر إعدادات المنشأة', format('select public.set_org_print(%L,''{}'')', :'org'), 'not allowed');
select pg_temp.try('ويصدّر', format('select public.export_start(%L,''{txns}'',''كشف'')', :'org'), null);
select pg_temp.as_(:'VW');
select pg_temp.try('المشاهد لا يضيف مستأجراً', pg_temp.up(:'org','tenants','v1',null,'{"name":"x"}'), '42501');
select pg_temp.try('ولا يعدّل سنداً', pg_temp.pt(:'org','txns','t1','{"note":"x"}'), '0');
select pg_temp.try('ويصدّر', format('select public.export_start(%L,''{props,people,txns,maint,docs}'',''نسخة'')', :'org'), null);
select pg_temp.as_(:'MT');
select pg_temp.try('الصيانة تضيف طلباً', pg_temp.up(:'org','maint','mm',null,jsonb_build_object('title','سباكة','propId',:'P1','unitId','u1','status','open')::text), null);
select pg_temp.try('وتنهيه', pg_temp.pt(:'org','maint','mm','{"status":"done","cost":5}'), null);
select pg_temp.try('وسند تكلفته', pg_temp.up(:'org','txns','mt',null,jsonb_build_object('kind','out','cat','صيانة','amount',5,'date',:'today','propId',:'P1')::text), null);
select pg_temp.try('ولا تلغي طلباً', pg_temp.pt(:'org','maint','mm',:'V'), 'الإلغاء والأرشفة في الصيانة');
select pg_temp.try('ولا تصدّر', format('select public.export_start(%L,''{maint}'',''x'')', :'org'), 'صلاحية التصدير من الصيانة');
select pg_temp.as_(:'GU');
select pg_temp.try('الحارس يقبض', pg_temp.up(:'org','txns','g1',null,jsonb_build_object('kind','in','cat','إيجار','amount',10,'date',:'today','leaseId','l1')::text), null);
select pg_temp.try('ومستند سنده', pg_temp.up(:'org','docs','t-g1',null,'{"src":"t","ref":"g1","type":"receipt"}'), null);
select pg_temp.try('ويلغي سند يومه', pg_temp.pt(:'org','txns','g1',:'V'), null);
select pg_temp.try('ولا يصدّر', format('select public.export_start(%L,''{txns}'',''x'')', :'org'), 'صلاحية التصدير');
select pg_temp.try('ولا طلب صيانة', pg_temp.up(:'org','maint','gm',null,jsonb_build_object('title','x','propId',:'P1')::text), '42501');

\echo === منع عملية عن محاسب يسري في الجلسة نفسها
select pg_temp.setp(:'org',:'MG',:'AC','accountant',true,'','{"ops":{"txns.void":false,"txns.export":false,"people.edit":false,"txns.create":false}}');
select pg_temp.try('لا يلغي سنداً', pg_temp.pt(:'org','txns','t1',:'V'), 'الإلغاء والأرشفة في السندات');
select pg_temp.try('ولا يصدّر السندات', format('select public.export_start(%L,''{txns}'',''x'')', :'org'), 'صلاحية التصدير من السندات');
select pg_temp.try('ولا نسخة تشمل السندات', format('select public.export_start(%L,''{people,txns}'',''x'')', :'org'), 'التصدير من السندات');
select pg_temp.try('ويصدّر غيرها', format('select public.export_start(%L,''{people}'',''x'')', :'org'), null);
select pg_temp.try('ولا يعدّل مستأجراً', pg_temp.pt(:'org','tenants','n1','{"phone":"1"}'), 'التعديل في المستأجرين');
select pg_temp.try('والحفظ upsert تعديل لا إنشاء', pg_temp.up(:'org','tenants','n1',null,'{"name":"غيره"}'), 'التعديل في المستأجرين');
select pg_temp.try('ويضيف مستأجراً', pg_temp.up(:'org','tenants','a4',null,'{"name":"x"}'), null);
select pg_temp.try('ولا يسجّل سنداً', pg_temp.up(:'org','txns','a5',null,jsonb_build_object('kind','in','cat','إيجار','amount',10,'date',:'today','leaseId','l1')::text), 'الإنشاء في السندات');
select pg_temp.try('ويعدّل سند يومه', pg_temp.pt(:'org','txns','t1','{"note":"x"}'), null);
select pg_temp.try('ولا يعدّل ويلغي معاً', pg_temp.pt(:'org','txns','t1','{"note":"z","void":{"reason":"x"}}'), 'الإلغاء والأرشفة');
select pg_temp.try('السجل بلا تغيير يمر', pg_temp.pt(:'org','tenants','n1','{}'), null);
select pg_temp.setp(:'org',:'MG',:'AC','accountant',true,'','{"ops":{"people.create":false,"people.edit":false}}');
select pg_temp.try('قسم بلا أي كتابة مقفل', pg_temp.up(:'org','tenants','a6',null,'{"name":"x"}'), '42501');
select pg_temp.try('والصيانة لا تتأثر', pg_temp.pt(:'org','maint','m1','{"notes":"x"}'), null);

\echo === المنح
select pg_temp.setp(:'org',:'MG',:'AC','accountant',true,'','{"ops":{"props.create":true,"props.edit":true,"people.void":true,"maint.void":true,"docs.void":true,"settings.edit":true}}');
select pg_temp.try('عقار جديد', pg_temp.up(:'org','props','43000000-0000-4000-8000-000000000009',null,'{"name":"جديد","ptype":"inv"}'), null);
select pg_temp.try('وحدة جديدة', pg_temp.up(:'org','units','a3',null,jsonb_build_object('propId',:'P1','no','9')::text), null);
select pg_temp.try('تعديل وحدة', pg_temp.pt(:'org','units','a3','{"rent":5}'), null);
select pg_temp.try('أرشفة وحدة لم تُمنح', pg_temp.pt(:'org','units','a3',:'V'), 'الإلغاء والأرشفة في العقارات');
select pg_temp.try('تسليم العقار للمدير وحده', pg_temp.pt(:'org','props',:'P2','{"moved":{"date":"2026-01-01","to":"x"}}'), 'للمدير فقط');
select pg_temp.try('أرشفة مستأجر', pg_temp.pt(:'org','tenants','a1',:'V'), null);
select pg_temp.try('إلغاء طلب صيانة', pg_temp.pt(:'org','maint','mm',:'V'), null);
select pg_temp.try('أرشفة مستند', pg_temp.pt(:'org','docs','lic','{"arch":{"reason":"x"},"log":[{"t":"أرشفة"}]}'), null);
select pg_temp.try('واسترجاعه', pg_temp.pt(:'org','docs','lic','{"arch":null}'), null);
select pg_temp.try('إلغاء عقد', pg_temp.pt(:'org','leases','l2',:'V'), null);
select pg_temp.try('الخصم يبقى للمدير', pg_temp.pt(:'org','leases','l1','{"adj":[{"id":"x"}]}'), 'للمدير فقط');
-- 045: والعقد الجديد كذلك
select pg_temp.try('عقد جديد بخصم', pg_temp.up(:'org','leases','d1',null,'{"unitId":"u3","tenantId":"n1","start":"2026-02-01","end":"2026-03-01","rent":100,"adj":[{"id":"a1","sign":-1,"a":10,"desc":"x","from":"2026-01-01"}]}'), 'الخصم والمبلغ الإضافي للمدير فقط');
select pg_temp.try('ونسبته إلى عقد بلا هذا الخصم لا تكفي', pg_temp.up(:'org','leases','d1',null,'{"unitId":"u3","tenantId":"n1","start":"2026-02-01","end":"2026-03-01","rent":100,"from":"l1","adj":[{"id":"a1","sign":-1,"a":10,"desc":"x","from":"2026-01-01"}]}'), 'الخصم والمبلغ الإضافي للمدير فقط');
select pg_temp.try('عقد جديد بلا خصم', pg_temp.up(:'org','leases','d2',null,'{"unitId":"u3","tenantId":"n1","start":"2026-02-01","end":"2026-03-01","rent":100,"adj":[]}'), null);
select pg_temp.as_(:'MG');
select pg_temp.try('المدير: عقد جديد بخصم', pg_temp.up(:'org','leases','d3',null,'{"unitId":"u3","tenantId":"n1","start":"2026-04-01","end":"2026-04-30","rent":100,"adj":[{"id":"a1","sign":-1,"a":10,"desc":"x","from":"2026-01-01"}]}'), null);
select pg_temp.as_(:'AC');
select pg_temp.try('إعادة حفظ عقد خصمه من المدير', pg_temp.up(:'org','leases','d3',null,'{"unitId":"u3","tenantId":"n1","start":"2026-04-01","end":"2026-04-30","rent":100,"notes":"y","adj":[{"id":"a1","sign":-1,"a":10,"desc":"x","from":"2026-01-01"}]}'), null);
select pg_temp.try('الخصم ينتقل كما هو مع المستأجر نفسه', pg_temp.up(:'org','leases','d4',null,'{"unitId":"u3","tenantId":"n1","start":"2026-06-01","end":"2026-06-30","rent":100,"from":"d3","adj":[{"id":"a1","sign":-1,"a":10,"desc":"x","from":"2026-01-01"}]}'), null);
select pg_temp.try('ولا يتغير مبلغه عند النقل', pg_temp.up(:'org','leases','d5',null,'{"unitId":"u3","tenantId":"n1","start":"2026-08-01","end":"2026-08-30","rent":100,"from":"d3","adj":[{"id":"a1","sign":-1,"a":20,"desc":"x","from":"2026-01-01"}]}'), 'الخصم والمبلغ الإضافي للمدير فقط');
select pg_temp.try('ولا ينتقل إلى مستأجر آخر', pg_temp.up(:'org','leases','d5',null,'{"unitId":"u3","tenantId":"n2","start":"2026-08-01","end":"2026-08-30","rent":100,"from":"d3","adj":[{"id":"a1","sign":-1,"a":10,"desc":"x","from":"2026-01-01"}]}'), 'الخصم والمبلغ الإضافي للمدير فقط');
select pg_temp.try('إعدادات الطباعة', format('select public.set_org_print(%L,''{}'')', :'org'), null);
select pg_temp.try('الشعار', format('select public.set_org_logo(%L,null)', :'org'), null);
select pg_temp.try('المستخدمون للمدير وحده', format('select public.member_update(%L,%L,''viewer'',true)', :'org', :'VW'), 'لمدير المنشأة فقط');
select pg_temp.try('ولا يمنح نفسه', format('select public.member_update(%L,%L,''accountant'',true,''{}'',true,''{"ops":{"props.void":true}}'')', :'org', :'AC'), 'لمدير المنشأة فقط');
select pg_temp.try('ولا يعدّل جدول العضويات مباشرة', format('update public.memberships set perms = ''{"ops":{"props.void":true}}'' where user_id = %L', :'AC'), '42501');
select pg_temp.setp(:'org',:'MG',:'AC','accountant',false,:'P1','{"ops":{"props.create":true,"props.edit":true}}');
select pg_temp.try('المحدود لا ينشئ عقاراً', pg_temp.up(:'org','props','43000000-0000-4000-8000-000000000008',null,'{"name":"x","ptype":"inv"}'), 'غير مسند إليك');
select pg_temp.try('ويعدّل وحدة عقاره', pg_temp.pt(:'org','units','u1','{"rent":7}'), null);
select pg_temp.try('ولا يعدّل وحدة غيره', pg_temp.pt(:'org','units','u2','{"rent":7}'), '0');
select pg_temp.try('ولا ينقل وحدة إلى عقار غيره', pg_temp.pt(:'org','units','u3',jsonb_build_object('propId',:'P2')::text), '42501');
select pg_temp.setp(:'org',:'MG',:'VW','viewer',true,'','{"ops":{"people.create":true,"maint.edit":true}}');
select pg_temp.try('مشاهد مُنح إضافة مستأجر', pg_temp.up(:'org','tenants','v2',null,'{"name":"x"}'), null);
select pg_temp.try('ولا يعدّله', pg_temp.pt(:'org','tenants','v2','{"name":"y"}'), '42501');
select pg_temp.try('ويعدّل الصيانة', pg_temp.pt(:'org','maint','m1','{"notes":"v"}'), null);
select pg_temp.try('ولا يضيف طلباً', pg_temp.up(:'org','maint','v3',null,jsonb_build_object('title','x','propId',:'P1')::text), 'الإنشاء في الصيانة');

\echo === إخفاء قسم
select pg_temp.setp(:'org',:'MG',:'VW','viewer',true,'','{"docs":true,"ops":{"docs.view":false,"maint.view":false}}');
select pg_temp.is('لا مستندات ولا صيانة', pg_temp.seen(:'org','docs') || pg_temp.seen(:'org','maint') = '');
select pg_temp.is('والعقود والسندات تظهر', pg_temp.seen(:'org','leases') <> '' and pg_temp.seen(:'org','txns') <> '');
select pg_temp.try('ولا يصدّر المستندات', format('select public.export_start(%L,''{docs}'',''x'')', :'org'), 'التصدير من المستندات');
reset role;
select pg_temp.is('ولا يفتح ملف مستند', not private.doc_file_read(:'org'||'/'||:'P1'||'/lic/a.jpg'));
select pg_temp.is('ويفتح صورة إيصال السند', private.doc_file_read(:'org'||'/'||:'P1'||'/t1/a.jpg'));
select pg_temp.is('لا يرفع ملفاً', not private.file_add(:'org'||'/'||:'P1'||'/t1/a.jpg'));
select pg_temp.as_(:'GU');
select pg_temp.is('الحارس يرفع صورة في عقاره', private.file_add(:'org'||'/'||:'P1'||'/g1/a.jpg') and not private.file_add(:'org'||'/'||:'P2'||'/g1/a.jpg'));
select pg_temp.as_(:'MT');
select pg_temp.is('الصيانة لا ترفع إلى المستندات', not private.file_add(:'org'||'/'||:'P1'||'/x/a.jpg'));
set role authenticated;

\echo === ما يُحفظ من الصلاحيات
select pg_temp.setp(:'org',:'MG',:'GU','guard',false,:'P1','{"ops":{"txns.void":false,"txns.edit":true,"props.create":true,"people.void":true,"x.y":true,"txns.create":"no"}}');
select pg_temp.is('ما يخالف الأصل وفي حدود الدور فقط', (select perms from public.memberships where user_id = :'GU') = '{"ops":{"txns.void":false}}', (select perms::text from public.memberships where user_id = :'GU'));
select pg_temp.try('الحارس الممنوع لا يلغي', pg_temp.pt(:'org','txns','t1',:'V'), 'الإلغاء والأرشفة');
select pg_temp.as_(:'MG');
select public.member_update(:'org',:'GU','guard',true,array[:'P1']::uuid[],false,'{"ids":true}');
select pg_temp.is('نسخة قديمة من التطبيق لا تمحو الصلاحيات', (select perms from public.memberships where user_id = :'GU') = '{"ids":true,"ops":{"txns.void":false}}', (select perms::text from public.memberships where user_id = :'GU'));
select public.member_update(:'org',:'GU','viewer',true,'{}',true,null);
select pg_temp.is('تغيير الدور يسقط ما ليس له', (select perms from public.memberships where user_id = :'GU') = '{"ids":true}', (select perms::text from public.memberships where user_id = :'GU'));
select pg_temp.try('المدير لا تُنقص صلاحياته', format('select public.member_update(%L,%L,''manager'',true,''{}'',true,''{"ops":{"people.edit":false,"settings.edit":false}}'')', :'org', :'MG'), null);
select pg_temp.is('ويبقى كاملاً', (select bool_and(v = 'true') from jsonb_each(public.my_access(:'org')->'ops') e(k, v)));
select pg_temp.try('آخر مدير لا يُزال', format('select public.member_update(%L,%L,''viewer'',true)', :'org', :'MG'), 'آخر مدير');
select pg_temp.is('تغيير الصلاحيات في سجل التدقيق', count(*) > 5 and bool_or(after -> 'perms' -> 'ops' ? 'txns.void')) from public.audit_log where org_id = :'org' and table_name = 'memberships' and action = 'update';
select pg_temp.is('والتصدير', count(*) = 3 and bool_and(user_id is not null)) from public.audit_log where org_id = :'org' and action = 'export';
select pg_temp.try('تصدير بلا قسم', format('select public.export_start(%L,''{}'',''x'')', :'org'), 'invalid export');
select pg_temp.as_('00000000-0000-0000-0000-0000000099ff');
select pg_temp.is('الغريب لا صلاحيات له', public.my_access(:'org') is null);
select pg_temp.try('ولا يصدّر', format('select public.export_start(%L,''{txns}'',''x'')', :'org'), '42501');
reset role;
select n || ' | ' || case when ok then 't' else 'FAIL' end || ' | ' || t || case when ok then '' else ' | ' || coalesce(got, '') end from want order by n;
select 'النتيجة: ' || count(*) filter (where ok) || ' من ' || count(*) from want;
