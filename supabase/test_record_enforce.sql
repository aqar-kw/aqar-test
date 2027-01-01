-- اختبار فرض مخطط السجلات (040) على قاعدة تجريبية: psql -f supabase/test_record_enforce.sql
-- كل سطر في النتيجة يجب أن يكون t ، ولا يُشغَّل على القاعدة الفعلية.
\set ON_ERROR_STOP 1
\set M '00000000-0000-0000-0000-0000000040a1'
\set C '00000000-0000-0000-0000-0000000040c1'
\set G '00000000-0000-0000-0000-0000000040e1'
\set S '00000000-0000-0000-0000-0000000040d1'
insert into auth.users(id, email) values (:'M','m40@x'),(:'C','c40@x'),(:'G','g40@x'),(:'S','s40@x');
insert into public.profiles(id, full_name, is_super_admin) values (:'M','المدير الحقيقي',false),(:'C','المحاسب الحقيقي',false),(:'G','الحارس',false),(:'S','صاحب النظام',true)
  on conflict (id) do update set full_name = excluded.full_name, is_super_admin = excluded.is_super_admin;
select set_config('request.jwt.claim.sub', :'M', false);
select public.create_org('مكتب الفرض','office') as org \gset
insert into public.memberships(org_id,user_id,role,prop_ids) values (:'org',:'C','accountant','{}'),(:'org',:'G','guard','{}');
update public.memberships set all_props = role <> 'guard'; -- منذ 043 النطاق صريح
update private.rec_modes set mode = 'log' where true;
create temp table want(n serial, t text, ok boolean, got text);
grant all on want to authenticated; grant all on sequence want_n_seq to authenticated;
-- ينفّذ أمراً ويتوقع رفضه بنص معيّن (أو قبوله إن كان النص فارغاً)، ولا يبقى شيء من المرفوض
create function pg_temp.try(p_t text, p_sql text, p_want text) returns void language plpgsql as $$
begin
  begin execute p_sql; insert into want(t, ok, got) values (p_t, p_want is null, 'قُبل');
  exception when others then insert into want(t, ok, got) values (p_t, p_want is not null and position(p_want in sqlerrm || ' ' || sqlstate) > 0, sqlstate || ' ' || sqlerrm); end;
end $$;
create function pg_temp.put(p_org text, c text, d jsonb) returns text language sql as $$
  select format('insert into public.records(org_id,col,id,data) values (%L,%L,%L,%L) on conflict (org_id,col,id) do update set data = excluded.data', p_org, c, d->>'id', d) $$;
create function pg_temp.upd(p_org text, c text, i text, d jsonb) returns text language sql as $$
  select format('update public.records set data = data || %L where org_id = %L and col = %L and id = %L', d, p_org, c, i) $$;
set role authenticated;

\echo === 1) «تسجيل فقط»: المخالف يُحفظ ويُسجَّل
select pg_temp.try('تسجيل فقط يحفظ المخالف', pg_temp.put(:'org','tenants','{"id":"old","name":"قديم","foo":1}'), null);
insert into want(t, ok) select 'سُجّلت المخالفة', count(*) = 1 from public.record_issues where rec_id = 'old' and rule = 'unknown' and fixed_at is null;

\echo === 2) التبديل لصاحب النظام فقط
select pg_temp.try('المدير لا يبدّل الوضع', $$select public.set_rec_mode('tenants','reject')$$, '42501');
insert into want(t, ok) select 'المدير لا يرى عدد المخالفات', count(*) = 15 and count(open) = 0 from public.rec_modes();
select set_config('request.jwt.claim.sub', :'S', false);
select public.set_rec_mode(m.col, 'reject') from public.rec_modes() m;
insert into want(t, ok) select 'كل الأنواع رفض', bool_and(mode = 'reject') and count(open) = 15 from public.rec_modes();
select public.set_rec_mode('gate', 'log'); -- بوابة أوراق المستأجر (066) يختبرها test_missing_data.sql
select set_config('request.jwt.claim.sub', :'M', false);

\echo === 3) العمل الطبيعي يُقبل
select pg_temp.try('عقار', pg_temp.put(:'org','props','{"id":"p1","name":"عمارة","ptype":"res","blds":[]}'), null);
select pg_temp.try('وحدات', pg_temp.put(:'org','units', jsonb_build_object('id',u,'propId','p1','no',u,'type','شقة','rent',300,'rooms',3)), null) from unnest(array['u1','u2']) u;
select pg_temp.try('مستأجر', pg_temp.put(:'org','tenants','{"id":"n1","name":"سالم","phone":"99999999","civil":""}'), null);
select pg_temp.try('عقد', pg_temp.put(:'org','leases','{"id":"l1","no":"ع-1","unitId":"u1","tenantId":"n1","start":"2026-01-01","end":"2026-12-31","per":"m","rent":300,"deposit":300}'), null);
select pg_temp.try('سند', pg_temp.put(:'org','txns','{"id":"t1","no":"ق 1/2026","kind":"in","cat":"إيجار","amount":300,"date":"2026-01-02","propId":"p1","unitId":"u1","leaseId":"l1","tenantId":"n1"}'), null);
select pg_temp.try('صيانة', pg_temp.put(:'org','maint','{"id":"m1","title":"تكييف","propId":"p1","unitId":"u1","status":"open"}'), null);
select pg_temp.try('تعديل عقد غير موقّع', pg_temp.upd(:'org','leases','l1','{"rent":310}'), null);
select pg_temp.try('العقد ووحدته في طلب واحد', format('insert into public.records(org_id,col,id,data) values (%1$L,''leases'',''lx'',%2$L),(%1$L,''units'',''ux'',%3$L)', :'org',
  '{"id":"lx","unitId":"ux","tenantId":"n1","start":"2026-01-01","rent":5}', '{"id":"ux","propId":"p1","no":"x"}'), null);

\echo === 4) الرفض: حقل مجهول، مبلغ مزوّر، تاريخ، خصم، رابط، حجم
select pg_temp.try('حقل مجهول', pg_temp.put(:'org','tenants','{"id":"n2","name":"أ","hack":1}'), 'خانة غير معروفة');
select pg_temp.try('حقل مجهول بالتعديل', pg_temp.upd(:'org','units','u1','{"hack":1}'), 'خانة غير معروفة');
select pg_temp.try('مبلغ سالب', pg_temp.put(:'org','txns','{"id":"t2","kind":"in","cat":"إيجار","amount":-5,"date":"2026-01-02"}'), 'خارج الحد المسموح');
select pg_temp.try('مبلغ نصي', pg_temp.put(:'org','txns','{"id":"t2","kind":"in","cat":"إيجار","amount":"500","date":"2026-01-02"}'), 'المتوقع رقم');
select pg_temp.try('إيجار سالب', pg_temp.upd(:'org','leases','l1','{"rent":-1}'), 'خارج الحد المسموح');
select pg_temp.try('نهاية قبل بداية', pg_temp.upd(:'org','leases','l1','{"end":"2025-01-01"}'), 'قبل البداية');
select pg_temp.try('خصم أكبر من الإيجار', pg_temp.upd(:'org','leases','l1','{"adj":[{"id":"a","sign":-1,"a":200,"desc":"x","from":"2026-02-01"},{"id":"b","sign":-1,"a":200,"desc":"y","from":"2026-03-01"}]}'), 'أكبر من إيجار العقد');
select pg_temp.try('خصمان لا يتقاطعان', pg_temp.upd(:'org','leases','l1','{"adj":[{"id":"a","sign":-1,"a":200,"desc":"x","from":"2026-02-01","to":"2026-03-01"},{"id":"b","sign":-1,"a":200,"desc":"y","from":"2026-03-01"}]}'), null);
select pg_temp.try('رابط مكسور', pg_temp.put(:'org','txns','{"id":"t2","kind":"in","cat":"إيجار","amount":5,"date":"2026-01-02","leaseId":"none"}'), '23503');
select pg_temp.try('JSON ضخم', pg_temp.put(:'org','tenants', jsonb_build_object('id','n2','name','أ','notes',repeat('x',3000000))), 'حجم السجل كبير');
select pg_temp.try('ليس كائناً', format('insert into public.records(org_id,col,id,data) values (%L,''tenants'',''n2'',''[1]'')', :'org'), 'ليس مجموعة خانات');
select pg_temp.try('مرفوض واحد يُرجع الطلب كله', format('insert into public.records(org_id,col,id,data) values (%1$L,''tenants'',''ok1'',''{"id":"ok1","name":"ب"}''),(%1$L,''tenants'',''bad1'',''{"id":"bad1"}'')', :'org'), 'مطلوبة');
insert into want(t, ok) select 'لم يبقَ شيء من المرفوض', count(*) = 0 from public.records where org_id = :'org' and id in ('n2','t2','ok1','bad1');

\echo === 5) المخالفة القديمة لا توقف الحفظ، والجديدة عليها تُرفض
select pg_temp.try('تعديل سجل فيه مخالفة قديمة', pg_temp.upd(:'org','tenants','old','{"phone":"5"}'), null);
select pg_temp.try('مخالفة جديدة فوق القديمة', pg_temp.upd(:'org','tenants','old','{"bar":"5"}'), 'خانة غير معروفة');

\echo === 6) منشئ مزوّر ووقت مزوّر
select pg_temp.try('إرسال منشئ مزوّر يُقبل ويُتجاهل', pg_temp.put(:'org','txns','{"id":"t3","kind":"in","cat":"إيجار","amount":5,"date":"2020-01-01","by":"مزوّر","byId":"x","at":"2020-01-01T00:00:00Z","created":{"by":"مزوّر","at":"2020-01-01"}}'), null);
insert into want(t, ok, got) select 'السند باسم المستخدم ووقت الخادم', data->>'by' = 'المدير الحقيقي' and data->>'byId' = :'M' and (data->>'at')::timestamptz > now() - interval '1 minute'
  and data->'created'->>'by' = 'المدير الحقيقي' and data->>'date' = '2020-01-01', data::text from public.records where org_id = :'org' and id = 't3';
select data->>'at' as at0 from public.records where org_id = :'org' and id = 't3' \gset
select pg_sleep(0.02);
select set_config('request.jwt.claim.sub', :'C', false);
select pg_temp.try('تعديل ومعه منشئ مزوّر', pg_temp.put(:'org','txns','{"id":"t3","kind":"in","cat":"إيجار","amount":6,"date":"2020-01-01","by":"محاسب","byId":"y","at":"2021-01-01T00:00:00Z"}'), null);
insert into want(t, ok) select 'المنشئ لم يتغير والمبلغ تغيّر', data->>'by' = 'المدير الحقيقي' and data->>'at' = :'at0' and data->'created'->>'by' = 'المدير الحقيقي' and data->>'amount' = '6' from public.records where org_id = :'org' and id = 't3';
insert into want(t, ok) select 'المعدِّل ووقته في عمودي السجل', updated_by = :'C' and updated_at > now() - interval '1 minute' from public.records where org_id = :'org' and id = 't3';
select pg_temp.try('مستحق بمنشئ مزوّر', pg_temp.upd(:'org','leases','l1','{"extras":[{"id":"e1","date":"2026-02-01","amount":10,"desc":"ماء","by":"مزوّر","at":"2020-01-01"}]}'), null);
select pg_temp.try('إعادة إرساله ومعه مستحق ثانٍ', pg_temp.upd(:'org','leases','l1','{"extras":[{"id":"e1","date":"2026-02-01","amount":10,"desc":"ماء","by":"غيره","at":"2019-01-01"},{"id":"e2","date":"2026-03-01","amount":10,"desc":"ماء"}]}'), null);
insert into want(t, ok, got) select 'المستحقان باسم المحاسب', data->'extras'->0->>'by' = 'المحاسب الحقيقي' and data->'extras'->1->>'by' = 'المحاسب الحقيقي' and data->'extras'->0->>'at' > '2026', data->>'extras' from public.records where org_id = :'org' and id = 'l1';

\echo === 7) قواعد الأدوار
select pg_temp.try('المحاسب لا يلغي عقداً', pg_temp.upd(:'org','leases','l1','{"void":{"reason":"x"}}'), 'للمدير أو من منحه');
select pg_temp.try('المحاسب لا يضيف خصماً', pg_temp.upd(:'org','leases','l1','{"adj":[]}'), 'للمدير فقط');
select pg_temp.try('المحاسب لا ينشئ ملحقاً', pg_temp.put(:'org','docs','{"id":"zz","type":"addendum","parent":"l-l1","ref":"l1"}'), 'للمدير فقط');
reset role;
select set_config('request.jwt.claim.sub', '', false);
update public.records set data = data || '{"at":"2026-01-02T10:00:00.000Z"}' where org_id = :'org' and id = 't1';
set role authenticated;
select set_config('request.jwt.claim.sub', :'C', false);
select pg_temp.try('سند قديم: طريقة الدفع', pg_temp.upd(:'org','txns','t1','{"method":"شيك"}'), 'لا يعدّله أو يلغيه إلا المدير');
select pg_temp.try('سند قديم: المبلغ', pg_temp.upd(:'org','txns','t1','{"amount":1}'), 'إلا المدير');
select pg_temp.try('سند قديم: رقم الإيصال اليدوي', pg_temp.upd(:'org','txns','t1','{"manualNo":"77"}'), null);
select set_config('request.jwt.claim.sub', :'M', false);
select pg_temp.try('المدير يعدّل سنداً قديماً', pg_temp.upd(:'org','txns','t1','{"method":"شيك"}'), null);

\echo === 8) توقيع مزوّر
select pg_temp.try('مستند موقّع من البداية', pg_temp.put(:'org','docs','{"id":"l-l1","src":"l","ref":"l1","ver":1,"type":"contract","files":[{"id":"f","path":"x"}],"signed":{"by":"مزوّر"},"log":[]}'), 'من البداية');
select pg_temp.try('مستند جديد', pg_temp.put(:'org','docs','{"id":"l-l1","src":"l","ref":"l1","ver":1,"type":"contract","files":[],"log":[{"t":"إنشاء","n":"","by":"مزوّر","at":"2020-01-01"}]}'), null);
select pg_temp.try('توقيع بلا ملف', pg_temp.upd(:'org','docs','l-l1','{"signed":{"by":"مزوّر"}}'), 'قبل رفع نسخته');
select pg_temp.try('توقيع بملف وهمي', pg_temp.upd(:'org','docs','l-l1', jsonb_build_object('files', jsonb_build_array(jsonb_build_object('id','f','path', :'org' || '/p1/l-l1/none.jpg')), 'signed','{}'::jsonb)), 'قبل رفع نسخته');
reset role;
insert into storage.objects(bucket_id, name) values ('docs', :'org' || '/p1/l-l1/f.jpg');
set role authenticated;
select pg_temp.try('توقيع بملف مرفوع فعلاً', pg_temp.upd(:'org','docs','l-l1', jsonb_build_object('files', jsonb_build_array(jsonb_build_object('id','f','path', :'org' || '/p1/l-l1/f.jpg')), 'signed','{"by":"مزوّر","at":"2020-01-01"}'::jsonb,
  'log','[{"t":"إنشاء","n":"","by":"آخر","at":"2019-01-01"},{"t":"اعتماد"}]'::jsonb)), null);
insert into want(t, ok, got) select 'الاعتماد باسم صاحبه ووقته', data->'signed'->>'by' = 'المدير الحقيقي' and data->'signed'->>'at' > '2026' and data->'log'->0->>'by' = 'المدير الحقيقي' and data->'log'->1->>'by' = 'المدير الحقيقي', data::text from public.records where org_id = :'org' and id = 'l-l1';
select pg_temp.try('نزع التوقيع', format('update public.records set data = data - ''signed'' where org_id = %L and id = ''l-l1''', :'org'), 'مقفل');
select pg_temp.try('تغيير بيانات مستند موقّع', pg_temp.upd(:'org','docs','l-l1','{"note":"x"}'), 'مقفل');
select pg_temp.try('مكان الأصل على مستند موقّع', pg_temp.upd(:'org','docs','l-l1','{"cust":{"where":"office"}}'), null);

\echo === 9) العقد الموقّع والملحق
select pg_temp.try('إيجار عقد موقّع بلا ملحق', pg_temp.upd(:'org','leases','l1','{"rent":999}'), 'إلا بملحق');
select pg_temp.try('مستأجر عقد موقّع بلا ملحق', pg_temp.upd(:'org','leases','l1','{"tenantId":"old"}'), 'إلا بملحق');
select pg_temp.try('خصم على عقد موقّع بلا ملحق', pg_temp.upd(:'org','leases','l1','{"adj":[]}'), 'إلا بملحق');
select pg_temp.try('نهاية عقد موقّع بلا إخلاء', pg_temp.upd(:'org','leases','l1','{"end":"2027-12-31"}'), 'إلا بملحق');
select pg_temp.try('مستحق كهرباء على عقد موقّع', format('update public.records set data = jsonb_set(data,''{extras}'',data->''extras'' || ''[{"id":"e3","date":"2026-04-01","amount":4,"desc":"كهرباء"}]'') where org_id = %L and id = ''l1''', :'org'), null);
select pg_temp.try('ملحق نصي لا يفتح العقد', pg_temp.put(:'org','docs','{"id":"am0","src":"","type":"addendum","parent":"l-l1","title":"موقف","files":[],"log":[]}'), null);
select pg_temp.try('بعد الملحق النصي', pg_temp.upd(:'org','leases','l1','{"rent":320}'), 'إلا بملحق');
select pg_temp.try('ملحق تعديل', pg_temp.put(:'org','docs','{"id":"am1","src":"","type":"addendum","parent":"l-l1","ref":"l1","title":"زيادة","files":[],"log":[]}'), null);
select pg_temp.try('التعديل بالملحق', pg_temp.upd(:'org','leases','l1','{"rent":320}'), null);
select pg_temp.try('الملحق لتعديل واحد', pg_temp.upd(:'org','leases','l1','{"rent":330}'), 'إلا بملحق');
reset role;
insert into want(t, ok, got) select 'سُجّل ما غيّره الملحق', count(*) = 1 and min(doc_id) = 'am1' and min(keys::text) = '{rent}', min(keys::text) from private.lease_amends where org_id = :'org';
set role authenticated;
select pg_temp.try('إخلاء عقد موقّع', pg_temp.upd(:'org','leases','l1','{"end":"2026-06-30","evicted":{"date":"2026-06-30","by":"مزوّر"}}'), null);
insert into want(t, ok) select 'الإخلاء باسم صاحبه', data->'evicted'->>'by' = 'المدير الحقيقي' from public.records where org_id = :'org' and id = 'l1';

\echo === 10) مفتاح الإيقاف: يعود النوع إلى التسجيل فقط، وغيره يبقى رفضاً
select set_config('request.jwt.claim.sub', :'S', false);
select public.set_rec_mode('leases','log');
select set_config('request.jwt.claim.sub', :'M', false);
select pg_temp.try('العقد بعد الإيقاف', pg_temp.upd(:'org','leases','l1','{"rent":999}'), null);
insert into want(t, ok) select 'سُجّلت مخالفة الحالة', count(*) = 1 from public.record_issues where rec_id = 'l1' and rule = 'state' and fixed_at is null;
select pg_temp.try('المستأجر ما زال مرفوضاً', pg_temp.put(:'org','tenants','{"id":"n9","name":"أ","hack":1}'), 'خانة غير معروفة');

\echo === 11) محرر SQL ودوال الخادم لا يشملها الرفض
reset role;
select pg_temp.try('من محرر SQL', pg_temp.upd(:'org','tenants','n1','{"hack":1}'), null);

\echo === النتيجة (كلها t)
select t, ok, left(got, 110) as got from want order by n;
do $$ begin if exists (select 1 from want where ok is not true) then raise exception 'FAILED: %', (select string_agg(t, ' | ') from want where ok is not true); end if; end $$;
\echo نجح الاختبار
