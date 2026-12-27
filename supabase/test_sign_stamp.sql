-- فحص ملف 028 (مقاس التوقيع والختم وطباعتهما): داخل عملية تُلغى في آخرها. يحتاج قاعدة فارغة طُبِّق عليها setup.sql.
\set ON_ERROR_STOP on
update private.rec_modes set mode = 'log' where true; -- بيانات هذا الاختبار ناقصة عمداً، وفرض المخطط له اختباره test_record_enforce.sql
begin;
insert into auth.users(id, email) select ('a0000000-0000-4000-8000-00000000000' || i)::uuid, i || '@t' from generate_series(1, 3) i;
insert into public.profiles(id, full_name) select ('a0000000-0000-4000-8000-00000000000' || i)::uuid, 'مستخدم ' || i from generate_series(1, 3) i on conflict (id) do nothing;
insert into public.organizations(id, name) values ('b0000000-0000-4000-8000-000000000001', 'م1'), ('b0000000-0000-4000-8000-000000000002', 'م2');
insert into public.memberships(org_id, user_id, role) values ('b0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000001', 'manager'),
  ('b0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000002', 'accountant'), ('b0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000003', 'manager');
update public.memberships set all_props = role <> 'guard'; -- منذ 043 النطاق صريح
create temp table t_out(name text, ok boolean); grant all on t_out to authenticated;
create function pg_temp.denied(q text) returns boolean language plpgsql as $$ begin execute q; return false; exception when others then return true; end $$;
create function pg_temp.be(i int) returns void language sql as $$ select set_config('request.jwt.claim.sub', 'a0000000-0000-4000-8000-00000000000' || i, true), set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000' || i, 'role', 'authenticated')::text, true) $$;
create function pg_temp.d(i text) returns jsonb language sql as $$ select public.doc_sign('b0000000-0000-4000-8000-000000000001', 'txns', i) $$;
set local role authenticated;
select pg_temp.be(2);
select public.acc_save('{"signature":"data:image/png;base64,AAAA","stamp":"data:image/png;base64,BBBB","stamp2":"data:image/png;base64,CCCC","signOpts":{"signature":[40,12],"stamp":[30,30],"stamp2":[40,15]}}');
select public.acc_save('{"signOpts":{"stamp":[50,20]}}');
insert into t_out select 'المقاس يُدمج ولا يمسح غيره', public.acc_sign_get() -> 'opts' = '{"signature":[40,12],"stamp":[50,20],"stamp2":[40,15]}'::jsonb;
select public.acc_save('{"name":"محاسب"}');
insert into t_out select 'حفظ الاسم لا يمس المقاس', public.acc_sign_get() -> 'opts' -> 'stamp' = '[50,20]'::jsonb;
insert into t_out select 'مقاس غير صالح مرفوض: ' || x, pg_temp.denied(format('select public.acc_save(%L)', '{"signOpts":' || x || '}'))
  from unnest(array['{"stamp":[500,20]}', '{"stamp":[1,1]}', '{"stamp":["a",20]}', '{"stamp":[20]}', '{"x":1}', '[]', 'null', '{"stamp2On":"z"}']) x;
insert into public.records(org_id, col, id, prop_id, data) select 'b0000000-0000-4000-8000-000000000001', 'txns', i, null, jsonb_build_object('id', i, 'kind', k, 'amount', 10, 'date', '2026-12-24', 'byId', 'a0000000-0000-4000-8000-000000000002')
  from (values ('t1', 'out'), ('t2', 'in'), ('t3', 'out')) v(i, k);
insert into t_out select 'سند صرف: توقيع وختم وختم حالة', pg_temp.d('t1') ->> 'signature' like '%AAAA' and pg_temp.d('t1') ->> 'stamp' like '%BBBB' and pg_temp.d('t1') ->> 'stamp2' like '%CCCC';
insert into t_out select 'سند قبض: بلا ختم حالة افتراضياً', pg_temp.d('t2') ->> 'stamp' like '%BBBB' and pg_temp.d('t2') ->> 'stamp2' is null;
select public.acc_save('{"signOpts":{"stamp2On":"in"}}');
insert into t_out select 'اختيار القبض وحده', pg_temp.d('t2') ->> 'stamp2' like '%CCCC' and pg_temp.d('t1') ->> 'stamp2' is null;
select public.acc_save('{"signOpts":{"stamp2On":"all"}}');
insert into t_out select 'اختيار الاثنين', pg_temp.d('t2') ->> 'stamp2' like '%CCCC' and pg_temp.d('t1') ->> 'stamp2' like '%CCCC';
select pg_temp.be(1);
insert into t_out select 'المدير يطبع سند المحاسب بتوقيعه', pg_temp.d('t1') ->> 'stamp' like '%BBBB';
update public.records set data = data || '{"void":{"at":"2026-12-24"}}' where id = 't3';
insert into t_out select 'الملغي بلا ختم حالة', pg_temp.d('t3') ->> 'stamp2' is null;
update public.records set data = data || '{"amount":99}' where id = 't1';
insert into t_out select 'تعديل غيره للمبلغ يسقط التوقيع والختم', pg_temp.d('t1') is null and public.doc_signature('b0000000-0000-4000-8000-000000000001', 'txns', 't1') is null;
select pg_temp.be(3);
insert into t_out select 'منشأة أخرى لا تصل', pg_temp.d('t2') is null;
insert into t_out select 'الجدول والدالة الداخلية مغلقان', pg_temp.denied('select * from public.account_private') and pg_temp.denied($$select private.doc_signer('b0000000-0000-4000-8000-000000000001', 'txns', 't2')$$);
reset role;
insert into t_out select 'الزائر ممنوع', not has_function_privilege('anon', 'public.doc_sign(uuid,text,text)', 'execute') and not has_function_privilege('anon', 'public.acc_save(jsonb)', 'execute');
\pset format unaligned
select case when ok then 'ok   ' else 'FAIL ' end || name from t_out;
rollback;
