-- 068: النسخ الاحتياطي بموعد ثابت (النقطة 30، بند الخطة 128): القاعدة والمرفقات إلى مخزن خارج الخادم، مشفرة بمفتاح صاحب النظام وحده.
-- هنا الإعدادات والسجل والمواعيد والتنبيهات. النسخ نفسه تنفذه مهمة خارج الخادم، والمفتاح الخاص لا يُحفظ هنا بأي صورة.
-- يحتاج 031 و033 (طابور الإشعارات) ودالة الخادم backup. إضافة فقط، ويمكن إعادة تشغيله بلا ضرر.
-- لإيقاف المواعيد وحدها: select cron.unschedule('aqar-backup'); select cron.unschedule('aqar-backup-watch');

create table if not exists public.backup_settings (
  id int primary key default 1 check (id = 1),
  keep_daily int not null default 30 check (keep_daily between 1 and 365),
  keep_monthly int not null default 12 check (keep_monthly between 0 and 120),
  endpoint text, bucket text,              -- مكان الحفظ: أي مخزن متوافق مع S3
  public_key text, key_fp text, key_at timestamptz,  -- القفل العام فقط (age1...)
  fn_url text,                             -- عنوان دالة الخادم backup
  secret text not null default encode(extensions.gen_random_bytes(32), 'hex'),
  updated_at timestamptz not null default now());
insert into public.backup_settings(id) values (1) on conflict do nothing;

create table if not exists public.backup_runs (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('scheduled', 'manual')),
  status text not null default 'queued' check (status in ('queued', 'running', 'ok', 'failed')),
  requested_at timestamptz not null default now(), started_at timestamptz, finished_at timestamptz,
  key_fp text, size bigint, files_count int, files_bytes bigint, rows_count bigint,
  objects jsonb not null default '[]'::jsonb,  -- [{k: اسم الملف في المخزن، s: حجمه، h: بصمة المشفر}]
  app_version text, error text, deleted_at timestamptz);
create index if not exists backup_runs_at on public.backup_runs(requested_at desc);

create table if not exists public.backup_checks (
  id bigserial primary key,
  kind text not null check (kind in ('integrity', 'restore')),
  at timestamptz not null default now(), ok boolean not null,
  run_id uuid references public.backup_runs(id), ms int, detail jsonb not null default '{}'::jsonb);
create index if not exists backup_checks_at on public.backup_checks(kind, at desc);

alter table public.backup_settings enable row level security;
alter table public.backup_runs enable row level security;
alter table public.backup_checks enable row level security;
revoke all on public.backup_settings, public.backup_runs, public.backup_checks from public, anon, authenticated, service_role;
revoke all on sequence public.backup_checks_id_seq from public, anon, authenticated, service_role;

create or replace function private.bk_sa() returns uuid language plpgsql stable security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if not exists (select 1 from public.profiles p where p.id = me and p.is_super_admin) then raise exception 'هذا لصاحب النظام فقط' using errcode = '42501'; end if;
  return me;
end $$;
create or replace function private.bk_audit(p_action text, p_after jsonb) returns void language sql security definer set search_path = '' as $$
  insert into public.audit_log(org_id, user_id, action, table_name, after) values (null, auth.uid(), p_action, 'backup', p_after) $$;

-- ===== التنبيهات: إلى أجهزة صاحب النظام المفعّلة =====
create or replace function private.bk_alert(p_ref text, p_title text, p_body text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.push_queue(user_id, kind, title, body, ref) select u.user_id, 'bk', p_title, p_body, 'bk:' || p_ref from private.push_sec_to() u
    on conflict do nothing;
  perform private.push_wake();
exception when others then raise warning 'bk_alert: %', sqlerrm;
end $$;

-- كما في 037، ومعه «bk» يصل صاحب النظام كإشعارات الأمان
create or replace function public.push_take(p_secret text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  if not exists (select 1 from public.push_config c where c.k = 'secret' and c.v = p_secret) then raise exception 'denied' using errcode = '42501'; end if;
  with d as (select q.id from public.push_queue q where q.sent_at is null and not private.push_quiet(q.user_id) order by q.id limit 200 for update skip locked),
  u as (update public.push_queue q set sent_at = now() from d where q.id = d.id returning q.*)
  select jsonb_agg(jsonb_build_object('endpoint', a.endpoint, 'p256dh', a.p256dh, 'auth', a.auth, 'title', u.title, 'body', u.body, 'tag', u.kind)) into r
  from u join public.account_push a on a.user_id = u.user_id and (u.kind in ('sec', 'bk') or u.kind = any(a.events)) join auth.sessions s on s.id = a.session_id;
  return coalesce(r, '[]'::jsonb);
end $$;
revoke all on function public.push_take(text) from public, anon, authenticated;
grant execute on function public.push_take(text) to service_role;

create or replace function private.bk_run_failed() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'failed' and old.status is distinct from 'failed' then
    perform private.bk_alert('fail:' || new.id, 'فشلت النسخة الاحتياطية', case when new.kind = 'manual' then 'نسخة يدوية' else 'النسخة المجدولة' end || ' · افتح سجل النسخ لمعرفة السبب');
  end if;
  return new;
end $$;
drop trigger if exists bk_run_failed_t on public.backup_runs;
create trigger bk_run_failed_t after update on public.backup_runs for each row execute function private.bk_run_failed();

create or replace function private.bk_check_failed() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not new.ok then
    perform private.bk_alert('check:' || new.id, case new.kind when 'integrity' then 'فحص سلامة النسخ: يوجد اختلاف' else 'فشلت تجربة الاسترجاع' end, 'افتح سجل النسخ');
  end if;
  return new;
end $$;
drop trigger if exists bk_check_failed_t on public.backup_checks;
create trigger bk_check_failed_t after insert on public.backup_checks for each row execute function private.bk_check_failed();

-- ===== المواعيد =====
-- يوقظ دالة الخادم لتشغّل المهمة الخارجية
create or replace function private.bk_dispatch(p_mode text, p_run uuid) returns void language plpgsql security definer set search_path = '' as $$
declare s public.backup_settings;
begin
  select * into s from public.backup_settings where id = 1;
  if s.fn_url is null then return; end if;
  execute 'select net.http_post(url := $1, headers := $2, body := $3)' using s.fn_url,
    jsonb_build_object('Content-Type', 'application/json', 'x-backup-secret', s.secret), jsonb_build_object('action', 'dispatch', 'mode', p_mode, 'run', p_run);
end $$;

-- 3 فجراً بتوقيت الكويت (00:00 بالتوقيت العالمي). لا يبدأ قبل إنشاء المفتاح وتحديد المخزن
create or replace function private.bk_daily() returns void language plpgsql security definer set search_path = '' as $$
declare r uuid;
begin
  if not exists (select 1 from public.backup_settings where public_key is not null and coalesce(endpoint, '') <> '' and coalesce(bucket, '') <> '') then return; end if;
  insert into public.backup_runs(kind) values ('scheduled') returning id into r;
  perform private.bk_dispatch('backup', r);
end $$;

-- كل ساعة: مهمة علقت، و26 ساعة بلا نسخة ناجحة، والفحص الشهري، ومرور شهر بلا تجربة استرجاع
create or replace function private.bk_watch() returns void language plpgsql security definer set search_path = '' as $$
declare s public.backup_settings; last_ok timestamptz; first_ok timestamptz; last_int timestamptz; last_rs timestamptz;
  today date := (now() at time zone 'Asia/Kuwait')::date;
begin
  select * into s from public.backup_settings where id = 1;
  update public.backup_runs set status = 'failed', finished_at = now(), error = case status when 'queued' then 'لم تبدأ مهمة النسخ' else 'توقفت مهمة النسخ قبل أن تنتهي' end
    where status in ('queued', 'running') and coalesce(started_at, requested_at) < now() - interval '2 hours';
  if s.public_key is null then return; end if;
  select max(finished_at), min(finished_at) into last_ok, first_ok from public.backup_runs where status = 'ok';
  if coalesce(last_ok, s.key_at) < now() - interval '26 hours' then
    perform private.bk_alert('stale:' || today, 'لا توجد نسخة احتياطية ناجحة منذ أكثر من 26 ساعة', 'افتح سجل النسخ');
  end if;
  if first_ok is null then return; end if;
  select max(at) into last_int from public.backup_checks where kind = 'integrity';
  if coalesce(last_int, first_ok) < now() - interval '30 days' and coalesce(extract(hour from now() at time zone 'Asia/Kuwait'), 0) = 5 then
    perform private.bk_dispatch('check', null);
  end if;
  -- إن تعذّر الفحص الشهري نفسه يُنبَّه أيضاً
  if coalesce(last_int, first_ok) < now() - interval '33 days' then
    perform private.bk_alert('noint:' || to_char(today, 'IYYY-IW'), 'فحص سلامة النسخ لم يُنفَّذ منذ أكثر من شهر', 'افتح سجل النسخ');
  end if;
  select max(at) into last_rs from public.backup_checks where kind = 'restore' and ok;
  if coalesce(last_rs, first_ok) < now() - interval '1 month' then
    perform private.bk_alert('norestore:' || to_char(today, 'IYYY-IW'), 'مرّ شهر دون تجربة استرجاع', 'افتح النسخ الاحتياطي ثم «تجربة استرجاع»');
  end if;
end $$;

-- ===== ما تستدعيه لوحة صاحب النظام =====
create or replace function public.sa_backup_state() returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.bk_sa();
  return jsonb_build_object(
    'settings', (select jsonb_build_object('keep_daily', keep_daily, 'keep_monthly', keep_monthly, 'endpoint', endpoint, 'bucket', bucket,
        'public_key', public_key, 'key_fp', key_fp, 'key_at', key_at, 'fn_url', fn_url) from public.backup_settings where id = 1),
    'runs', coalesce((select jsonb_agg(to_jsonb(r) - 'objects' order by r.requested_at desc) from (select * from public.backup_runs order by requested_at desc limit 500) r), '[]'::jsonb),
    'checks', coalesce((select jsonb_agg(to_jsonb(c) order by c.at desc) from (select * from public.backup_checks order by at desc limit 100) c), '[]'::jsonb),
    'last_ok', (select max(finished_at) from public.backup_runs where status = 'ok'),
    'last_restore', (select max(at) from public.backup_checks where kind = 'restore' and ok),
    'devices', (select count(*) from public.account_push d join auth.sessions a on a.id = d.session_id where d.user_id = auth.uid()));
end $$;

-- ملفات نسخة واحدة (لتنزيلها وتجربة استرجاعها)
create or replace function public.sa_backup_objects(p_run uuid) returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  perform private.bk_sa();
  select objects into r from public.backup_runs where id = p_run and status = 'ok' and deleted_at is null;
  if r is null then raise exception 'النسخة غير متاحة'; end if;
  perform private.bk_audit('backup_open', jsonb_build_object('run', p_run));
  return r;
end $$;

create or replace function public.sa_backup_save(p_keep_daily int, p_keep_monthly int, p_endpoint text, p_bucket text, p_fn_url text) returns void
language plpgsql security definer set search_path = '' as $$
declare e text := rtrim(btrim(coalesce(p_endpoint, '')), '/'); b text := btrim(coalesce(p_bucket, ''));
begin
  perform private.bk_sa();
  if p_keep_daily is null or p_keep_daily not between 1 and 365 then raise exception 'عدد النسخ اليومية من 1 إلى 365'; end if;
  if p_keep_monthly is null or p_keep_monthly not between 0 and 120 then raise exception 'عدد النسخ الشهرية من 0 إلى 120'; end if;
  if e <> '' and e !~ '^https://[A-Za-z0-9.-]+$' then raise exception 'عنوان المخزن يبدأ بـ https ولا يحتوي مساراً'; end if;
  if b <> '' and b !~ '^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$' then raise exception 'اسم المخزن: أحرف إنجليزية صغيرة وأرقام وشرطة'; end if;
  if coalesce(p_fn_url, '') !~ '^https://[a-z0-9]+\.supabase\.co/functions/v1/backup$' then raise exception 'عنوان دالة النسخ غير صالح'; end if;
  update public.backup_settings set keep_daily = p_keep_daily, keep_monthly = p_keep_monthly, endpoint = nullif(e, ''), bucket = nullif(b, ''), fn_url = p_fn_url, updated_at = now() where id = 1;
  perform private.bk_audit('backup_settings', jsonb_build_object('keep_daily', p_keep_daily, 'keep_monthly', p_keep_monthly, 'endpoint', e, 'bucket', b));
end $$;

-- القفل العام فقط. تغييره يصل صاحب النظام بإشعار، فلا يُبدَّل خلسة
create or replace function public.sa_backup_key(p_public text, p_fp text) returns void language plpgsql security definer set search_path = '' as $$
declare old text;
begin
  perform private.bk_sa();
  if coalesce(p_public, '') !~ '^age1[02-9ac-hj-np-z]{58}$' then raise exception 'مفتاح غير صالح'; end if;
  if coalesce(p_fp, '') !~ '^[0-9a-f]{12}$' then raise exception 'بصمة غير صالحة'; end if;
  select public_key into old from public.backup_settings where id = 1;
  update public.backup_settings set public_key = p_public, key_fp = p_fp, key_at = now(), updated_at = now() where id = 1;
  perform private.bk_audit('backup_key', jsonb_build_object('fp', p_fp, 'replaced', old is not null));
  perform private.bk_alert('key:' || p_fp, case when old is null then 'أُنشئ مفتاح النسخ الاحتياطي' else 'تغيّر مفتاح النسخ الاحتياطي' end, 'البصمة ' || p_fp || ' · إن لم تكن أنت من فعل ذلك فافتح النظام');
end $$;

-- نتيجة تجربة الاسترجاع التي أُجريت في متصفح صاحب النظام
create or replace function public.sa_backup_restore_log(p_run uuid, p_ok boolean, p_ms int, p_detail jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.bk_sa();
  if not exists (select 1 from public.backup_runs where id = p_run and status = 'ok') then raise exception 'النسخة غير متاحة'; end if;
  if pg_column_size(coalesce(p_detail, '{}'::jsonb)) > 20000 then raise exception 'تفاصيل كبيرة'; end if;
  insert into public.backup_checks(kind, ok, run_id, ms, detail) values ('restore', p_ok, p_run, p_ms, coalesce(p_detail, '{}'::jsonb));
end $$;

-- ===== ما تستدعيه دالة الخادم (مفتاح الخدمة) =====
create or replace function public.bk_server(p_op text, p_secret text default null, p_user uuid default null, p_key text default null, p_run uuid default null, p_error text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare s public.backup_settings; r uuid; sa boolean;
begin
  select * into s from public.backup_settings where id = 1;
  sa := exists (select 1 from public.profiles p where p.id = p_user and p.is_super_admin);
  if p_op = 'auth' then return jsonb_build_object('ok', sa or coalesce(p_secret = s.secret, false), 'sa', sa); end if;
  if not (sa or coalesce(p_secret = s.secret, false)) then raise exception 'denied' using errcode = '42501'; end if;
  if p_op = 'store' then return jsonb_build_object('endpoint', s.endpoint, 'bucket', s.bucket); end if;
  if p_op = 'known' then return jsonb_build_object('ok', exists (select 1 from public.backup_runs x, jsonb_array_elements(x.objects) o where x.deleted_at is null and o->>'k' = p_key)); end if;
  if p_op = 'now' then
    if not sa then raise exception 'denied' using errcode = '42501'; end if;
    if s.public_key is null then raise exception 'أنشئ مفتاح التشفير أولاً'; end if;
    if s.endpoint is null or s.bucket is null then raise exception 'حدّد المخزن أولاً'; end if;
    if exists (select 1 from public.backup_runs where status in ('queued', 'running') and requested_at > now() - interval '15 minutes') then raise exception 'توجد نسخة قيد التنفيذ، انتظر انتهاءها'; end if;
    insert into public.backup_runs(kind) values ('manual') returning id into r;
    insert into public.audit_log(org_id, user_id, action, table_name, after) values (null, p_user, 'backup_now', 'backup', jsonb_build_object('run', r));
    return jsonb_build_object('run', r);
  end if;
  if p_op = 'failed' then
    update public.backup_runs set status = 'failed', finished_at = now(), error = left(p_error, 300) where id = p_run and status = 'queued';
    return '{}'::jsonb;
  end if;
  raise exception 'op';
end $$;

do $$ declare f regprocedure; begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where (n.nspname = 'private' and p.proname like 'bk\_%') or (n.nspname = 'public' and (p.proname like 'sa\_backup\_%' or p.proname = 'bk_server')) loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
end $$;
grant execute on function public.sa_backup_state(), public.sa_backup_objects(uuid), public.sa_backup_save(int, int, text, text, text), public.sa_backup_key(text, text), public.sa_backup_restore_log(uuid, boolean, int, jsonb) to authenticated;
grant execute on function public.bk_server(text, text, uuid, text, uuid, text) to service_role;

do $$ begin
  perform 1 from pg_extension where extname = 'pg_cron';
  if found then
    execute $c$select cron.schedule('aqar-backup', '0 0 * * *', 'select private.bk_daily()')$c$;
    execute $c$select cron.schedule('aqar-backup-watch', '17 * * * *', 'select private.bk_watch()')$c$;
  end if;
end $$;
notify pgrst, 'reload schema';
