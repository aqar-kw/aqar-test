-- اختبار منع الأكواد الضارة في المستندات (041) على قاعدة تجريبية: psql -f supabase/test_doc_files.sql
-- كل سطر في النتيجة يجب أن يكون t ، ولا يُشغَّل على القاعدة الفعلية. نقل العقار بمستند ملوث في test_transfer.sql
\set ON_ERROR_STOP 1
\set M '00000000-0000-0000-0000-0000000041a1'
insert into auth.users(id, email) values (:'M','m41@x');
insert into public.profiles(id, full_name) values (:'M','المدير') on conflict (id) do update set full_name = excluded.full_name;
select set_config('request.jwt.claim.sub', :'M', false);
select public.create_org('مكتب الملفات','office') as org \gset
create temp table want(n serial, t text, ok boolean, got text);
grant all on want to authenticated; grant all on sequence want_n_seq to authenticated;
create function pg_temp.try(p_t text, p_sql text, p_want text) returns void language plpgsql as $$
begin
  begin execute p_sql; insert into want(t, ok, got) values (p_t, p_want is null, 'قُبل');
  exception when others then insert into want(t, ok, got) values (p_t, p_want is not null and position(p_want in sqlerrm || ' ' || sqlstate) > 0, sqlstate || ' ' || sqlerrm); end;
end $$;
create function pg_temp.put(p_org text, i text, fs jsonb) returns text language sql as $$
  select format('insert into public.records(org_id,col,id,data) values (%L,''docs'',%L,%L) on conflict (org_id,col,id) do update set data = excluded.data', p_org, i, jsonb_build_object('id',i,'type','other','ver',1,'files',fs,'log','[]'::jsonb)) $$;
create function pg_temp.upd(p_org text, i text, d jsonb) returns text language sql as $$
  select format('update public.records set data = data || %L where org_id = %L and col = ''docs'' and id = %L', d, p_org, i) $$;
\set html '[{"id":"f","name":"x.html","type":"text/html","data":"data:text/html;base64,PHNjcmlwdD5hbGVydCgxKTwvc2NyaXB0Pg=="}]'
\set svg '[{"id":"f","name":"x.svg","type":"image/svg+xml","data":"data:image/svg+xml;base64,PHN2Zy8+"}]'
\set jpg '[{"id":"f","name":"x.jpg","type":"image/jpeg","data":"data:image/jpeg;base64,/9j/4AAQ"}]'
select format('[{"id":"g","name":"x.jpg","type":"image/jpeg","path":"%s/p1/d1/g.jpg"}]', :'org') as good \gset
-- مستند قديم فيه صورة محفوظة داخل السجل قبل 041 (من محرر SQL)
insert into public.records(org_id,col,id,data) values (:'org','docs','old',jsonb_build_object('id','old','type','other','ver',1,'files',:'jpg'::jsonb,'log','[]'::jsonb));

\echo === الرفض، والمفتاح على الرفض ثم على «تسجيل فقط» (المنع لا يتبعه)
update private.rec_modes set mode = 'reject' where true;
set role authenticated;
select pg_temp.try('مستند سليم بملف في المخزن', pg_temp.put(:'org','d1',:'good'), null);
select pg_temp.try('مستند بلا ملفات', pg_temp.put(:'org','d2','[]'), null);
select pg_temp.try('زرع HTML في مستند جديد', pg_temp.put(:'org','h1',:'html'), 'لا يُحفظ داخل السجل');
reset role; update private.rec_modes set mode = 'log' where true; set role authenticated;
select pg_temp.try('زرع HTML والمفتاح على التسجيل فقط', pg_temp.put(:'org','h1',:'html'), 'لا يُحفظ داخل السجل');
select pg_temp.try('زرع SVG', pg_temp.put(:'org','h1',:'svg'), 'لا يُحفظ داخل السجل');
select pg_temp.try('صورة داخل السجل', pg_temp.put(:'org','h1',:'jpg'), 'لا يُحفظ داخل السجل');
select pg_temp.try('زرع بالحفظ فوق سجل موجود', pg_temp.put(:'org','d2',:'html'), 'لا يُحفظ داخل السجل');
select pg_temp.try('زرع بالتعديل', pg_temp.upd(:'org','d2', jsonb_build_object('files',:'html'::jsonb)), 'لا يُحفظ داخل السجل');
select pg_temp.try('HTML مع مسار سليم', pg_temp.put(:'org','h1', jsonb_build_array((:'good'::jsonb->0) || '{"data":"data:text/html,x"}')), 'لا يُحفظ داخل السجل');
select pg_temp.try('صيغة HTML بمسار في المخزن', pg_temp.put(:'org','h1', jsonb_build_array((:'good'::jsonb->0) || '{"type":"text/html"}')), 'صيغة الملف غير مقبولة');
select pg_temp.try('مسار منشأة أخرى', pg_temp.put(:'org','h1','[{"id":"f","path":"00000000-0000-0000-0000-000000000001/p/d/f.jpg"}]'), 'مكان الملف');
select pg_temp.try('مسار بامتداد html', pg_temp.put(:'org','h1', jsonb_build_array(jsonb_build_object('id','f','path',:'org'||'/p1/d1/x.html'))), 'مكان الملف');
select pg_temp.try('رابط خارجي بدل المسار', pg_temp.put(:'org','h1','[{"id":"f","path":"https://evil.example/x.html"}]'), 'مكان الملف');
select pg_temp.try('ملف بلا مكان', pg_temp.put(:'org','h1','[{"id":"f","name":"x"}]'), 'مكان الملف');
select pg_temp.try('المرفقات ليست قائمة', pg_temp.put(:'org','h1','{"data":"data:text/html,x"}'), 'غير صحيحة');
insert into want(t, ok) select 'لم يبقَ شيء من المرفوض', count(*) = 0 from public.records where org_id = :'org' and (id = 'h1' or (id = 'd2' and data->'files' <> '[]'));

\echo === المستند القديم: يُعدَّل كما هو، ولا يُستبدل محتواه بغيره
select pg_temp.try('تعديل ملاحظة مستند قديم', pg_temp.upd(:'org','old','{"note":"x"}'), null);
select pg_temp.try('إضافة ملف سليم إليه', pg_temp.upd(:'org','old', jsonb_build_object('files', :'jpg'::jsonb || :'good'::jsonb)), null);
select pg_temp.try('استبعاد صورته القديمة', pg_temp.upd(:'org','old', jsonb_build_object('files', jsonb_build_array((:'jpg'::jsonb->0) || '{"off":1}'))), null);
select pg_temp.try('تبديل صورته بصفحة', pg_temp.upd(:'org','old', jsonb_build_object('files', :'html'::jsonb)), 'لا يُحفظ داخل السجل');
select pg_temp.try('تغيير صيغتها إلى HTML', pg_temp.upd(:'org','old', jsonb_build_object('files', jsonb_build_array((:'jpg'::jsonb->0) || '{"type":"text/html"}'))), 'لا يُحفظ داخل السجل');

\echo === استعادة نسخة احتياطية من محرر SQL لا يشملها المنع
reset role;
select pg_temp.try('من محرر SQL', pg_temp.put(:'org','bk',:'jpg'), null);

\echo === النتيجة (كلها t)
select t, ok, left(got, 100) as got from want order by n;
do $$ begin if exists (select 1 from want where ok is not true) then raise exception 'FAILED: %', (select string_agg(t, ' | ') from want where ok is not true); end if; end $$;
\echo نجح الاختبار
