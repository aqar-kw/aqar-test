-- فحص ملف 029 (بريد الدخول الداخلي): يعمل داخل عملية تُلغى في آخرها. يحتاج صلاحية postgres وقاعدة طُبِّق عليها setup.sql.
-- الاستعمال من مجلد supabase: psql -f test_inner_email.sql
\set ON_ERROR_STOP on
begin;
insert into auth.users(id, email) values ('a0000000-0000-4000-8000-000000000001', '96550000001@phone.aqar.app'), ('a0000000-0000-4000-8000-000000000002', 'real@example.com');
insert into auth.identities(id, provider_id, user_id, provider, identity_data) select gen_random_uuid(), id::text, id, 'email', jsonb_build_object('sub', id, 'email', email) from auth.users;
insert into public.profiles(id, phone, email) select id, '9655000000' || right(id::text, 1), email from auth.users;
\ir 029_inner_email.sql
do $$ declare e text; e2 text; begin
  select u.email, i.identity_data->>'email' into e, e2 from auth.users u join auth.identities i on i.user_id = u.id where u.id = 'a0000000-0000-4000-8000-000000000001';
  if e !~ '^u[0-9a-f]{32}@phone\.aqar\.app$' or e2 is distinct from e then raise exception 'البريد لم يصبح عشوائياً: % %', e, e2; end if;
  if (select email from public.profiles where id = 'a0000000-0000-4000-8000-000000000001') is not null then raise exception 'بقي البريد الداخلي في الملف الشخصي'; end if;
  if (select u.email || p.email from auth.users u join public.profiles p using (id) where id = 'a0000000-0000-4000-8000-000000000002') <> 'real@example.comreal@example.com' then raise exception 'تغيّر بريد حقيقي'; end if;
  perform set_config('request.jwt.claim.sub', 'a0000000-0000-4000-8000-000000000001', true), set_config('request.jwt.claims', '{"sub":"a0000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
  if public.sync_my_email() is not null or (select email from public.profiles where id = 'a0000000-0000-4000-8000-000000000001') is not null then raise exception 'المزامنة نسخت بريداً داخلياً'; end if;
  raise notice 'نجح فحص 029';
end $$;
rollback;
