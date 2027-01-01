-- فحص ملف 068 على قاعدة مؤقتة (معاملة تُلغى): psql -v ON_ERROR_STOP=1 -f supabase/test_backups.sql
begin;
create temp table res(n serial, t text, ok boolean);
grant all on res to authenticated, anon, service_role; grant usage on sequence res_n_seq to authenticated, anon, service_role;
create function pg_temp.denied(q text) returns boolean language plpgsql as $$ begin execute q; return false; exception when others then return true; end $$;
insert into auth.users(id, email) values ('00000000-0000-0000-0000-00000000aa01', 'sa@x.test'), ('00000000-0000-0000-0000-00000000aa02', 'mg@x.test');
insert into auth.sessions(id, user_id) values ('00000000-0000-0000-0000-00000000bb01', '00000000-0000-0000-0000-00000000aa01');
insert into public.profiles(id, full_name, is_super_admin) values ('00000000-0000-0000-0000-00000000aa01', 'sa', true), ('00000000-0000-0000-0000-00000000aa02', 'mg', false);
insert into public.account_push(endpoint, user_id, p256dh, auth, session_id) values ('https://fcm.googleapis.com/x', '00000000-0000-0000-0000-00000000aa01', 'k', 'a', '00000000-0000-0000-0000-00000000bb01');

-- غير صاحب النظام
set local role authenticated; set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000aa02';
insert into res(t, ok) values
 ('المدير لا يقرأ حالة النسخ', pg_temp.denied('select public.sa_backup_state()')),
 ('المدير لا يغيّر الإعدادات', pg_temp.denied($q$select public.sa_backup_save(1,1,'','','https://a.supabase.co/functions/v1/backup')$q$)),
 ('المدير لا يضع مفتاحاً', pg_temp.denied($q$select public.sa_backup_key('age1qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq', '0123456789ab')$q$)),
 ('المدير لا يأخذ ملفات نسخة', pg_temp.denied('select public.sa_backup_objects(gen_random_uuid())')),
 ('المدير لا يسجل تجربة', pg_temp.denied($q$select public.sa_backup_restore_log(gen_random_uuid(), true, 1, '{}')$q$)),
 ('لا قراءة مباشرة للإعدادات', pg_temp.denied('select * from public.backup_settings')),
 ('لا قراءة مباشرة للسجل', pg_temp.denied('select * from public.backup_runs')),
 ('لا يستدعي دالة الخادم', pg_temp.denied($q$select public.bk_server('auth')$q$)),
 ('لا يستدعي المواعيد', pg_temp.denied('select private.bk_daily()'));
set local role anon;
insert into res(t, ok) values ('الزائر لا يقرأ حالة النسخ', pg_temp.denied('select public.sa_backup_state()'));

-- صاحب النظام
set local role authenticated; set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000aa01';
insert into res(t, ok) values
 ('صاحب النظام يقرأ الحالة', (public.sa_backup_state()->'settings'->>'keep_daily') = '30'),
 ('السر لا يخرج مع الحالة', public.sa_backup_state()::text not like '%secret%'),
 ('عنوان مخزن غير صالح يُرفض', pg_temp.denied($q$select public.sa_backup_save(30,12,'http://x','b1b','https://a.supabase.co/functions/v1/backup')$q$)),
 ('صفر نسخ يومية يُرفض', pg_temp.denied($q$select public.sa_backup_save(0,12,'https://x.example','b1b','https://a.supabase.co/functions/v1/backup')$q$)),
 ('مفتاح خاص لا يُقبل', pg_temp.denied($q$select public.sa_backup_key('AGE-SECRET-KEY-1QQQ', '0123456789ab')$q$));
reset role;
select private.bk_daily();
insert into res(t, ok) values ('بلا مفتاح ومخزن لا تُنشأ نسخة', not exists (select 1 from public.backup_runs));
set local role authenticated;
select public.sa_backup_save(30, 12, 'https://acc.r2.cloudflarestorage.com/', 'aqar-backups', 'https://abc.supabase.co/functions/v1/backup');
select public.sa_backup_key('age1qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq', '0123456789ab');
reset role;
insert into res(t, ok) values ('إنشاء المفتاح يصل صاحب النظام', exists (select 1 from public.push_queue where ref like 'bk:key:%'));
select private.bk_daily();
insert into res(t, ok) values ('الموعد اليومي ينشئ نسخة منتظرة', (select count(*) from public.backup_runs where status = 'queued' and kind = 'scheduled') = 1),
 ('ويوقظ دالة الخادم', exists (select 1 from net.calls where url like '%/functions/v1/backup' and body->>'action' = 'dispatch'));
-- فشل النسخة ينبّه
update public.backup_runs set status = 'failed', error = 'تجربة';
insert into res(t, ok) values ('فشل النسخة ينبّه', exists (select 1 from public.push_queue where ref like 'bk:fail:%' and title = 'فشلت النسخة الاحتياطية'));
-- مهمة علقت
insert into public.backup_runs(kind, requested_at) values ('manual', now() - interval '3 hours');
select private.bk_watch();
insert into res(t, ok) values ('العالقة تصير فاشلة', not exists (select 1 from public.backup_runs where status = 'queued')),
 ('قبل 26 ساعة لا تنبيه', not exists (select 1 from public.push_queue where ref like 'bk:stale:%'));
update public.backup_settings set key_at = now() - interval '27 hours';
select private.bk_watch(); select private.bk_watch();
insert into res(t, ok) values ('26 ساعة بلا نسخة: تنبيه واحد في اليوم', (select count(*) from public.push_queue where ref like 'bk:stale:%') = 1);
-- نسخة ناجحة قديمة: لا تجربة منذ شهر ولا فحص
insert into public.backup_runs(kind, status, finished_at, key_fp, objects) values ('manual', 'ok', now() - interval '40 days', '0123456789ab', '[{"k":"d/a.age","s":1,"h":"x"}]');
select private.bk_watch();
insert into res(t, ok) values ('شهر بلا تجربة استرجاع: تنبيه', exists (select 1 from public.push_queue where ref like 'bk:norestore:%')),
 ('شهر بلا فحص سلامة: تنبيه', exists (select 1 from public.push_queue where ref like 'bk:noint:%'));
insert into public.backup_checks(kind, ok) values ('integrity', false);
insert into res(t, ok) values ('اختلاف الفحص ينبّه', exists (select 1 from public.push_queue where ref like 'bk:check:%'));
-- دالة الخادم
insert into res(t, ok) values
 ('سر خاطئ يُرفض', not (public.bk_server('auth', 'x')->>'ok')::boolean),
 ('السر الصحيح يُقبل', (public.bk_server('auth', (select secret from public.backup_settings))->>'ok')::boolean),
 ('مدير عادي ليس صاحب النظام', not (public.bk_server('auth', null, '00000000-0000-0000-0000-00000000aa02')->>'sa')::boolean),
 ('بالسر وحده لا «نسخة الآن»', pg_temp.denied($q$select public.bk_server('now', (select secret from public.backup_settings))$q$)),
 ('ملف غير مسجل لا يُعطى', not (public.bk_server('known', null, '00000000-0000-0000-0000-00000000aa01', 'd/zz.age')->>'ok')::boolean),
 ('ملف مسجل يُعطى', (public.bk_server('known', null, '00000000-0000-0000-0000-00000000aa01', 'd/a.age')->>'ok')::boolean),
 ('«نسخة الآن» لصاحب النظام', public.bk_server('now', null, '00000000-0000-0000-0000-00000000aa01') ? 'run'),
 ('لا نسختان معاً', pg_temp.denied($q$select public.bk_server('now', null, '00000000-0000-0000-0000-00000000aa01')$q$));
set local role authenticated;
select public.sa_backup_restore_log((select (r->>'id')::uuid from jsonb_array_elements(public.sa_backup_state()->'runs') r where r->>'status' = 'ok'), true, 5000, '{"tables":1}');
insert into res(t, ok) values ('تجربة الاسترجاع تُسجل', public.sa_backup_state()->>'last_restore' is not null);
reset role;
select n, case when ok then 'ok' else 'FAIL' end r, t from res where ok is not true;
select count(*) filter (where ok) || ' من ' || count(*) from res;
rollback;
