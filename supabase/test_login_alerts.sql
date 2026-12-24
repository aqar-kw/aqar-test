-- فحص 033 و035 و037 على قاعدة محلية (ليس على قاعدة الموقع). كل سطر يجب أن يبدأ بـ ok
begin;
create or replace function pg_temp.chk(n text, v boolean) returns void language plpgsql as $$ begin raise notice '% %', case when v then 'ok  ' else 'FAIL' end, n; end $$;
create or replace function pg_temp.as_user(n int) returns void language plpgsql as $$ begin
  perform set_config('request.jwt.claim.sub', 'f0000000-0000-0000-0000-00000000000' || n, true);
  perform set_config('request.jwt.claims', json_build_object('session_id', 'e0000000-0000-0000-0000-00000000000' || n)::text, true); end $$;
create or replace function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlerrm; end $$;
create or replace function pg_temp.bad(p_ident text, p_n int, p_dev text default 'd1', p_ip text default '1.1.1.1', p_user uuid default null) returns void language plpgsql as $$ begin
  for i in 1..p_n loop insert into public.login_attempts(ident, ip, ok, device, user_id) values (p_ident, p_ip, false, p_dev, p_user); end loop; end $$;
insert into auth.users(id, email) select ('f0000000-0000-0000-0000-00000000000' || n)::uuid, 'p' || n || '@x.t' from generate_series(1, 2) n;
insert into public.profiles(id, full_name, phone, is_super_admin) select id, 'اسم سري', case when email like 'p1%' then '96511110001' else '96511112222' end, email like 'p1%' from auth.users where id::text like 'f000%';
insert into auth.sessions(id, user_id) select ('e0000000-0000-0000-0000-00000000000' || n)::uuid, ('f0000000-0000-0000-0000-00000000000' || n)::uuid from generate_series(1, 2) n;
create temp view q as select user_id, title, body, ref from public.push_queue where kind = 'sec' order by id;
select pg_temp.bad('96500000009', 12);
select pg_temp.chk('بلا جهاز مفعّل: لا شيء', (select count(*) from q) = 0);
delete from public.login_attempts;
set local role authenticated;
select pg_temp.as_user(1); select public.acc_push_subscribe('https://fcm.googleapis.com/1', 'k', 'a', 'ua');
select pg_temp.chk('الافتراضي عند القفل، وجهاز واحد', public.sa_login_alert() = '{"mode":"lock","fails":0,"idents":0,"devices":1}');
select pg_temp.as_user(2); select public.acc_push_subscribe('https://fcm.googleapis.com/2', 'k', 'a', 'ua');
select pg_temp.chk('غير صاحب النظام مرفوض', pg_temp.err('select public.sa_login_alert()') <> '' and pg_temp.err($$select public.sa_login_alert('all')$$) <> '' and pg_temp.err('select public.sa_login_alert_test()') <> '' and pg_temp.err('select private.push_sec_daily()') <> '' and pg_temp.err($$select public.push_take('x')$$) <> '');
reset role;
insert into public.push_config values ('url', 'https://a.b/push') on conflict do nothing;

select pg_temp.bad('96511112222', 9, 'd1', '1.1.1.1', 'f0000000-0000-0000-0000-000000000002');
select pg_temp.chk('9 محاولات: لا إشعار', (select count(*) from q) = 0);
insert into public.login_attempts(ident, ip, ok, device) values ('96511112222', '1.1.1.1', true, 'd1');
select pg_temp.chk('الدخول الناجح لا يرسل', (select count(*) from q) = 0);
select pg_temp.bad('96511112222', 1, 'd1', '1.1.1.1', 'f0000000-0000-0000-0000-000000000002');
select pg_temp.chk('العاشرة: قفل، لصاحب النظام وحده', (select string_agg(user_id || title || '|' || body, '#') from q) = 'f0000000-0000-0000-0000-000000000001' || 'قُفل الدخول بعد 10 محاولات خاطئة|رقم ' || chr(8206) || '+96511112222' || chr(8206) || ' · القفل 5 دقائق');
select pg_temp.bad('96511112222', 3);
select pg_temp.chk('القفل نفسه لا يتكرر خلال ساعة', (select count(*) from q) = 1);
select pg_temp.chk('أُيقظت دالة الإرسال', to_regclass('net.calls') is null or (select count(*) from net.calls) > 0);
select pg_temp.bad('96533334444', 9, 'd2', '2.2.2.2'); select pg_temp.bad('96533334444', 1, 'd3', '2.2.2.2');
select pg_temp.chk('عشر من جهازين: لا قفل كما في الدالة', (select count(*) from q) = 1);
insert into public.login_attempts(ident, ip, ok, device) select '9655555' || lpad(n::text, 4, '0'), '3.3.3.3', false, 'd4' from generate_series(1, 60) n;
select pg_temp.chk('60 من مكان واحد بأرقام مختلفة: قفل اتصال', (select title || '|' || body from q offset 1) = 'قُفل اتصال بعد 60 محاولة خاطئة|من مكان واحد وبأرقام مختلفة · القفل 5 دقائق');
update public.app_config set v = '"prod"' where k = 'security_mode'; select pg_temp.bad('someone@x.com', 5, 'd5', '5.5.5.5');
select pg_temp.chk('التشغيل المشدد: بعد 5، والبريد لا يُكتب', (select title || '|' || body from q offset 2) = 'قُفل الدخول بعد 5 محاولات خاطئة|بريد غير مسجّل · القفل 15 دقيقة');
update public.app_config set v = '"dev"' where k = 'security_mode';

set local role authenticated; select pg_temp.as_user(1);
select pg_temp.chk('اختيار «كل محاولة» يُحفظ', public.sa_login_alert('all')->>'mode' = 'all' and pg_temp.err($$select public.sa_login_alert('x')$$) <> '');
reset role; delete from public.push_queue; delete from public.login_attempts;
select pg_temp.bad('96566667777', 2, 'd6', '6.6.6.6');
select pg_temp.chk('كل محاولة: إشعار لكل واحدة وعددها', (select string_agg(title || '|' || body, '#') from q) = replace('دخول خاطئ: المحاولة 1|رقم غير مسجّل <n>#دخول خاطئ: المحاولة 2|رقم غير مسجّل <n>', '<n>', chr(8206) || '+96566667777' || chr(8206)));
select pg_temp.bad('96566667777', 8, 'd6', '6.6.6.6');
select pg_temp.chk('والعاشرة: إشعار القفل', (select count(*) from q) = 10 and (select title from q offset 9) = 'قُفل الدخول بعد 10 محاولات خاطئة');
-- 037: إشعار واحد لكل رقم
create or replace function pg_temp.take() returns text language sql as $$ select string_agg((x->>'tag') || '=' || (x->>'title'), '#' order by x->>'title') from jsonb_array_elements(public.push_take((select v from public.push_config where k = 'secret'))) x $$;
select pg_temp.chk('ما تجمّع لرقم واحد يصل آخره فقط، والقفل بوسم الرقم نفسه', pg_temp.take() = 'sec:' || md5('96566667777') || '=قُفل الدخول بعد 10 محاولات خاطئة');
delete from public.push_queue; delete from public.login_attempts;
select pg_temp.bad('96566667777', 1, 'd6', '6.6.6.6'); select pg_temp.chk('المحاولة 1', pg_temp.take() = 'sec:' || md5('96566667777') || '=دخول خاطئ: المحاولة 1');
select pg_temp.bad('96566667777', 1, 'd7', '6.6.6.7'); select pg_temp.chk('المحاولة 2 من جهاز آخر، بالوسم نفسه', pg_temp.take() = 'sec:' || md5('96566667777') || '=دخول خاطئ: المحاولة 2');
select pg_temp.bad('96566667777', 1, 'd6', '6.6.6.6'); select pg_temp.bad('96566668888', 1, 'd6', '6.6.6.6');
select pg_temp.chk('رقم مختلف: إشعار مستقل يبدأ من 1', pg_temp.take() = 'sec:' || md5('96566668888') || '=دخول خاطئ: المحاولة 1#sec:' || md5('96566667777') || '=دخول خاطئ: المحاولة 3');
update public.login_attempts set at = at - interval '20 minutes'; select pg_temp.bad('96566667777', 1, 'd6', '6.6.6.6');
select pg_temp.chk('العدّ يستمر بعد نافذة القفل', pg_temp.take() like '%=دخول خاطئ: المحاولة 4');
update public.login_attempts set at = at - interval '25 hours'; select pg_temp.bad('96566667777', 1, 'd6', '6.6.6.6');
select pg_temp.chk('بعد 24 ساعة يبدأ من 1', pg_temp.take() like '%=دخول خاطئ: المحاولة 1');
insert into public.login_attempts(ident, ip, ok, device) values ('96566667777', '6.6.6.6', true, 'd6'); select pg_temp.bad('96566667777', 1, 'd6', '6.6.6.6');
select pg_temp.chk('بعد دخول ناجح يبدأ من 1', pg_temp.take() like '%=دخول خاطئ: المحاولة 1');
delete from public.push_queue; delete from public.login_attempts;
insert into public.login_attempts(ident, ip, ok, device) select '9657777' || lpad(n::text, 4, '0'), '7.7.7.' || n, false, 'd' || n from generate_series(1, 50) n;
select pg_temp.chk('حد 30 في الساعة', (select count(*) from q where ref like 'sec:try:%') = 30 and (select count(*) from q where body like '%يتوقف إشعار كل محاولة ساعة%') = 1);
select pg_temp.chk('الرقم كامل، بلا اسم ولا بريد', not exists (select 1 from q where title || body ~ '@|سري' or body !~ '\+\d{11}'));

select pg_temp.as_user(1); select public.sa_login_alert('day'); delete from public.push_queue; delete from public.login_attempts;
select private.push_sec_daily(); select pg_temp.chk('يوم بلا محاولات: لا ملخص', (select count(*) from q) = 0);
select pg_temp.bad('96566667777', 12); select pg_temp.bad('96511112222', 3, 'd9', '9.9.9.9', 'f0000000-0000-0000-0000-000000000002');
select pg_temp.chk('الملخص: لا إشعار وقت المحاولة', (select count(*) from q) = 0);
select private.push_sec_daily(); select pg_temp.chk('محاولات اليوم تنتظر الغد', (select count(*) from q) = 0);
update public.login_attempts set at = at - interval '1 day'; select private.push_sec_daily(); select private.push_sec_daily();
select pg_temp.chk('الملخص: أمس مرة واحدة', (select string_agg(title || '|' || body, '#') from q) = 'الدخول أمس: 15 محاولة خاطئة|على حسابين · أكثرها رقم غير مسجّل ' || chr(8206) || '+96566667777' || chr(8206) || ' (12)');
select pg_temp.chk('يصل جهاز صاحب النظام وحده بلا اختيار نوع', (select string_agg(x->>'endpoint' || (x->>'tag'), ',') from jsonb_array_elements(public.push_take((select v from public.push_config where k = 'secret'))) x) = 'https://fcm.googleapis.com/1sec:day');

select public.sa_login_alert('off'); delete from public.push_queue; select pg_temp.bad('96599990000', 12, 'da', '8.8.8.8');
select pg_temp.chk('إيقاف: لا شيء', (select count(*) from q) = 0);
select pg_temp.chk('التجريبي مرة في الدقيقة', public.sa_login_alert_test() and pg_temp.err('select public.sa_login_alert_test()') like '%انتظر دقيقة%');
select pg_temp.chk('تغيير الاختيار في سجل التدقيق', (select count(*) from public.audit_log where action = 'set_login_alert') = 3);
-- عطل في الإشعارات لا يمنع تسجيل المحاولة، فيبقى القفل يعمل
select public.sa_login_alert('all'); alter table public.push_queue rename to push_queue_x; delete from public.login_attempts;
select pg_temp.bad('96599990000', 1); select pg_temp.chk('عطل الإشعارات لا يوقف القفل', (select count(*) from public.login_attempts) = 1);
rollback;
