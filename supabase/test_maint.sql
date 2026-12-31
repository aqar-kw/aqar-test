-- فحص 064 على قاعدة محلية فقط (ليس على قاعدة الموقع). كل سطر يجب أن يبدأ بـ ok
begin;
create or replace function pg_temp.chk(n text, v boolean) returns void language plpgsql as $$ begin raise notice '% %', case when v then 'ok  ' else 'FAIL' end, n; end $$;
create or replace function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlerrm; end $$;
create or replace function pg_temp.uid(n int) returns text language sql as $$ select 'f6200000-0000-0000-0000-00000000000' || n $$;
create or replace function pg_temp.me(n int) returns void language sql as $$ select set_config('request.jwt.claim.sub', pg_temp.uid(n), true), set_config('request.jwt.claims', '{"sub":"' || pg_temp.uid(n) || '","role":"authenticated"}', true) $$;
create or replace function pg_temp.ins(c text, i text, d jsonb) returns text language sql as $$ select pg_temp.err(format('insert into public.records(org_id,col,id,data) values (%L,%L,%L,%L)', 'fa000000-0000-0000-0000-000000000064', c, i, d || jsonb_build_object('id', i))) $$;
create or replace function pg_temp.upd(c text, i text, d jsonb) returns text language plpgsql as $$ declare k int; begin update public.records set data = data || d where org_id = 'fa000000-0000-0000-0000-000000000064' and col = c and id = i; get diagnostics k = row_count; return case when k = 0 then 'لا صف' else '' end; exception when others then return sqlerrm; end $$;
create or replace function pg_temp.today() returns text language sql as $$ select to_char(now() at time zone 'Asia/Kuwait', 'YYYY-MM-DD') $$;
create or replace function pg_temp.tx(i text, a numeric, v text, more jsonb default '{}') returns text language sql as $$ select pg_temp.ins('txns', i, jsonb_build_object('kind','out','cat','صيانة','amount',a,'date',pg_temp.today(),'propId','aaaaaaaa-0000-0000-0000-000000000001','vendorId',v,'payee','x','no','') || more) $$;
create or replace function pg_temp.ap(i text, a numeric, v text, s text default 'pending') returns text language sql as $$ select pg_temp.ins('apr', i, jsonb_build_object('status',s,'cat','صيانة','amount',a,'date',pg_temp.today(),'propId','aaaaaaaa-0000-0000-0000-000000000001','vendorId',v,'payee','x')) $$;
create or replace function pg_temp.d(i text) returns jsonb language sql as $$ select data from public.records where org_id = 'fa000000-0000-0000-0000-000000000064' and id = i $$;
create or replace function pg_temp.ph(i text, m text, s text, more jsonb default '{}') returns jsonb language sql as $$ select jsonb_build_object('id', i, 'stage', s, 'type', 'image/jpeg', 'path', 'fa000000-0000-0000-0000-000000000064/aaaaaaaa-0000-0000-0000-000000000001/' || m || '/mnt-' || i || '.jpg') || more $$;
create or replace function pg_temp.mt(i text, more jsonb default '{}', pid text default 'aaaaaaaa-0000-0000-0000-000000000001') returns text language sql as $$ select pg_temp.ins('maint', i, jsonb_build_object('title','تسريب','propId',pid,'status','open','date',pg_temp.today()) || more) $$;
create or replace function pg_temp.obj(p text) returns text language sql as $$ select pg_temp.err(format('insert into storage.objects(bucket_id,name,owner_id) values (''docs'',%L,%L)', 'fa000000-0000-0000-0000-000000000064/' || p, auth.uid())) $$;
\set o '''fa000000-0000-0000-0000-000000000064'''
insert into public.organizations(id, name, status) values (:o, 'منشأة', 'active');
insert into auth.users(id, email) select ('f6200000-0000-0000-0000-00000000000' || n)::uuid, 'p64-' || n || '@x.t' from generate_series(1, 6) n;
insert into public.profiles(id, full_name) select ('f6200000-0000-0000-0000-00000000000' || n)::uuid, (array['المالك','المدير','المحاسب','الصيانة','المشاهد','الحارس'])[n] from generate_series(1, 6) n on conflict (id) do update set full_name = excluded.full_name;
insert into public.memberships(org_id, user_id, role, all_props) select :o, ('f6200000-0000-0000-0000-00000000000' || n)::uuid, (array['manager','manager','accountant','maint','viewer','guard'])[n], n <> 4 from generate_series(1, 6) n;
select pg_temp.me(2); set local role authenticated;
select pg_temp.chk('عقاران', pg_temp.ins('props','aaaaaaaa-0000-0000-0000-000000000001','{"name":"أ","ptype":"inv"}') = '' and pg_temp.ins('props','aaaaaaaa-0000-0000-0000-000000000002','{"name":"ب","ptype":"inv"}') = '');
reset role; update public.memberships set prop_ids = array['aaaaaaaa-0000-0000-0000-000000000001'::uuid] where org_id = :o and role = 'maint'; set local role authenticated;

select pg_temp.me(4);
select pg_temp.chk('الصيانة ترفع صورة طلب في عقارها', pg_temp.obj('aaaaaaaa-0000-0000-0000-000000000001/m1/mnt-a.jpg') = '');
select pg_temp.chk('ولا ترفع ملف مستند', pg_temp.obj('aaaaaaaa-0000-0000-0000-000000000001/d1/x.jpg') <> '');
select pg_temp.chk('ولا في عقار غيرها', pg_temp.obj('aaaaaaaa-0000-0000-0000-000000000002/m9/mnt-a.jpg') <> '');
select pg_temp.chk('تقرأ صورة الطلب', (select count(*) from storage.objects where name like '%mnt-a.jpg') = 1);
select pg_temp.chk('طلب بأولوية وموعد وصورة', pg_temp.mt('m1', jsonb_build_object('pri','urgent','due',pg_temp.today(),'asg',pg_temp.uid(3),'asgName','المحاسب','photos',jsonb_build_array(pg_temp.ph('a','m1','before')))) = '');
select pg_temp.chk('أولوية غير معروفة تُرفض', pg_temp.mt('m2', '{"pri":"x"}') <> '');
select pg_temp.chk('مسؤول ليس موظفاً يعمل', pg_temp.mt('m2', jsonb_build_object('asg',pg_temp.uid(5))) like '%المسؤول%');
select pg_temp.chk('صورة داخل السجل', pg_temp.upd('maint','m1', jsonb_build_object('photos', jsonb_build_array(pg_temp.ph('a','m1','before'), pg_temp.ph('b','m1','after','{"data":"data:text/html,x"}')))) like '%داخل السجل%');
select pg_temp.chk('مسار طلب آخر', pg_temp.upd('maint','m1', jsonb_build_object('photos', jsonb_build_array(pg_temp.ph('a','m1','before'), pg_temp.ph('b','m9','after')))) like '%مجلد%');
select pg_temp.chk('PDF يُرفض', pg_temp.upd('maint','m1', jsonb_build_object('photos', jsonb_build_array(pg_temp.ph('a','m1','before'), pg_temp.ph('b','m1','after','{"type":"application/pdf"}')))) like '%صور فقط%');
select pg_temp.chk('ست صور قبل تُرفض', pg_temp.upd('maint','m1', jsonb_build_object('photos', (select jsonb_agg(pg_temp.ph(case n when 1 then 'a' else 'k' || n end,'m1','before')) from generate_series(1,6) n))) like '%أقصى عدد%');
select pg_temp.chk('مسح صورة يُرفض', pg_temp.upd('maint','m1', '{"photos":[]}') like '%لا تُمسح%');
select pg_temp.chk('إخفاؤها مقبول', pg_temp.upd('maint','m1', jsonb_build_object('photos', jsonb_build_array(pg_temp.ph('a','m1','before','{"off":1}')))) = '');
select pg_temp.chk('إغلاق بلا صورة بعد', pg_temp.upd('maint','m1', '{"status":"done","chkAfter":1}') = '');
select pg_temp.chk('أسماء المسؤولين', (select count(*) from public.maint_staff(:o)) = 4 and (select count(*) from public.maint_staff(:o) where name = 'المحاسب') = 1);
select pg_temp.chk('لا يرى عقارات غيره عند زملائه', not exists (select 1 from public.maint_staff(:o) s where 'aaaaaaaa-0000-0000-0000-000000000002' = any(s.prop_ids)));
select pg_temp.me(6);
select pg_temp.chk('الحارس لا يقرأ الأسماء ولا الصور', pg_temp.err(format('select * from public.maint_staff(%L)', :o)) <> '' and (select count(*) from storage.objects where name like '%mnt-%') = 0);
select pg_temp.me(3);
select pg_temp.chk('المحاسب يقرأ صور الطلب', (select count(*) from storage.objects where name like '%mnt-a.jpg') = 1);
select pg_temp.chk('مسؤول لا يرى العقار', pg_temp.mt('m3', jsonb_build_object('asg',pg_temp.uid(4)), 'aaaaaaaa-0000-0000-0000-000000000002') like '%المسؤول%');

-- إلغاء الطلب يلغي اعتماده المنتظر
reset role; select set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '', true); select public.set_org_owner(:o, pg_temp.uid(1)::uuid); select pg_temp.me(1); set local role authenticated; select public.set_apr_limit(:o, 100);
select pg_temp.me(3);
select pg_temp.chk('مورد وطلب وطلب اعتماد', pg_temp.ins('vendors','v1','{"name":"مؤسسة"}') = '' and pg_temp.mt('m4') = '' and pg_temp.ins('apr','a1', jsonb_build_object('status','pending','cat','صيانة','amount',300,'date',pg_temp.today(),'propId','aaaaaaaa-0000-0000-0000-000000000001','vendorId','v1','payee','x','maintId','m4')) = '');
select pg_temp.me(2);
select pg_temp.chk('إلغاء الطلب', pg_temp.upd('maint','m4', '{"void":{"reason":"خطأ"}}') = '');
select pg_temp.chk('طلب الاعتماد أُلغي معه', pg_temp.d('a1')->>'status' = 'cancelled');
reset role;
rollback;
