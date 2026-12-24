-- 037: إشعار الدخول الخاطئ: إشعار واحد لكل رقم يتجدد عدده (المحاولة 2، 3، 4)، والرقم المختلف إشعار مستقل لا يحل محل غيره. يُشغَّل بعد 035.
-- يغيّر نص إشعار «كل محاولة» ووسم الإشعار (tag) فقط. لا يغيّر الدخول ولا القفل ولا حدوده ولا السجل ولا الجرس، ولا تُنشر أي دالة.
-- يمكن إعادة تشغيله بلا ضرر. ولا يُعاد تشغيل 031 أو 033 بعده.

-- كما في 033، ومعه العدّاد، وبصمة الرقم في ref ليعرف push_take إشعارات الرقم نفسه
create or replace function private.push_login_fail() returns trigger language plpgsql security definer set search_path = '' as $$
declare m text := private.push_sec_mode(); prod boolean; fid int; fip int; win int; since timestamptz; n1 int; n2 int; n3 int := 0; n4 int;
  k text; t text; b text; who text; c int := 0;
begin
  begin
    if m not in ('all', 'lock') or not exists (select 1 from private.push_sec_to()) then return null; end if;
    prod := coalesce((select x.v #>> '{}' from public.app_config x where x.k = 'security_mode'), '') = 'prod';
    fid := case when prod then 5 else 10 end; fip := case when prod then 25 else 60 end; win := case when prod then 15 else 5 end;
    since := now() - make_interval(mins => win); who := private.push_sec_who(new.ident, new.user_id is not null);
    select count(*) filter (where case when new.device is not null then a.device = new.device when new.ip is not null then a.ip = new.ip else true end), count(*)
      into n1, n2 from public.login_attempts a where a.ident = new.ident and not a.ok and a.at >= since;
    if new.ip is not null then select count(*) into n3 from public.login_attempts a where a.ip = new.ip and not a.ok and a.at >= since; end if;
    if n1 >= fid or n2 >= fid * 5 then
      k := 'sec:lock:' || md5(new.ident); t := 'قُفل الدخول بعد ' || private.push_sec_n(case when n1 >= fid then n1 else n2 end); b := who || ' · القفل ' || win || ' دقيقة';
    elsif n3 >= fip then
      k := 'sec:lock:' || md5('ip:' || new.ip); t := 'قُفل اتصال بعد ' || private.push_sec_n(n3); b := 'من مكان واحد وبأرقام مختلفة · القفل ' || win || ' دقيقة';
    end if;
    b := replace(b, 'القفل 5 دقيقة', 'القفل 5 دقائق');
    -- قفل الرقم نفسه يُذكر مرة في الساعة
    if k is not null and exists (select 1 from public.push_queue q where q.ref like k || ':%' and q.created_at > now() - interval '1 hour') then k := null; end if;
    if k is null and m = 'all' and n1 < fid and n2 < fid * 5 and n3 < fip then
      -- حد 30 في الساعة حتى لا يُغرق أحد الهاتف بالمحاولات
      select count(*) into c from public.push_queue q where q.ref like 'sec:try:%' and q.created_at > now() - interval '1 hour';
      if c < 30 then
        -- العدّاد: محاولات هذا الرقم من كل الأجهزة خلال 24 ساعة، ويبدأ من جديد بعد دخول ناجح
        select count(*) into n4 from public.login_attempts a where a.ident = new.ident and not a.ok and a.at > now() - interval '24 hours'
          and a.id > coalesce((select max(g.id) from public.login_attempts g where g.ident = new.ident and g.ok), 0);
        k := 'sec:try:' || md5(new.ident); t := 'دخول خاطئ: المحاولة ' || greatest(n4, 1);
        b := who || case when c = 29 then ' · المحاولات كثيرة، فيتوقف إشعار كل محاولة ساعة ويبقى إشعار القفل' else '' end; end if;
    end if;
    if k is null then return null; end if;
    insert into public.push_queue(user_id, kind, title, body, ref) select u.user_id, 'sec', t, b, k || ':' || new.id from private.push_sec_to() u on conflict do nothing;
  exception when others then raise warning 'push_login_fail: %', sqlerrm; return null; end;
  -- إن تعذّر الإيقاظ يرسله المجدول خلال 5 دقائق
  begin perform private.push_wake(); exception when others then raise warning 'push_wake: %', sqlerrm; end;
  return null;
end $$;

-- كما في 033، والوسم لكل رقم وحده، فإشعار القفل يحل محل محاولات الرقم نفسه. وما تجمّع لرقم واحد (بعد وقت الهدوء مثلاً) يُرسل آخره فقط
create or replace function public.push_take(p_secret text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  if not exists (select 1 from public.push_config c where c.k = 'secret' and c.v = p_secret) then raise exception 'denied' using errcode = '42501'; end if;
  with d as (select q.id from public.push_queue q where q.sent_at is null and not private.push_quiet(q.user_id) order by q.id limit 200 for update skip locked),
  u as (update public.push_queue q set sent_at = now() from d where q.id = d.id returning q.*),
  w as (select u.*, case when u.kind = 'sec' then coalesce('sec:' || substring(u.ref from '^sec:(?:try|lock):([0-9a-f]{32}):'), substring(u.ref from '^sec:[a-z]+'), 'sec') else u.kind end tag from u),
  t as (select w.* from w where w.kind <> 'sec' or not exists (select 1 from w x where x.user_id = w.user_id and x.tag = w.tag and x.id > w.id))
  select jsonb_agg(jsonb_build_object('endpoint', a.endpoint, 'p256dh', a.p256dh, 'auth', a.auth, 'title', u.title, 'body', u.body, 'tag', u.tag)) into r
  from t u join public.account_push a on a.user_id = u.user_id and (u.kind = 'sec' or u.kind = any(a.events)) join auth.sessions s on s.id = a.session_id;
  return coalesce(r, '[]'::jsonb);
end $$;
