-- 028 (0.44.0): مقاس التوقيع والختم بالمليمتر، وطباعة الختم الشخصي وختم الحالة على السندات.
-- يُشغَّل بعد 027. إضافة فقط: عمود واحد، ودالة doc_sign، ولا يغيّر أي بيانات. يمكن تشغيله أكثر من مرة.
-- بدونه يعمل التطبيق كما كان: التوقيع يُطبع بمقاسه القديم، والختم الشخصي لا يُطبع.

alter table public.account_private add column if not exists sign_opts jsonb not null default '{}';

-- المقاس بالمليمتر [العرض، الارتفاع]، ومكان ظهور ختم الحالة: in القبض، out الصرف، all كلاهما
create or replace function acc_hooks.sign_opts_ok(p jsonb) returns boolean language plpgsql immutable set search_path = '' as $$
declare k text; v jsonb;
begin
  if jsonb_typeof(p) is distinct from 'object' then return false; end if;
  for k, v in select * from jsonb_each(p) loop
    if k = 'stamp2On' then
      if jsonb_typeof(v) <> 'string' or (v #>> '{}') not in ('in', 'out', 'all') then return false; end if;
    elsif k in ('signature', 'stamp', 'stamp2') then
      if jsonb_typeof(v) <> 'array' then return false; end if;
      if jsonb_array_length(v) <> 2 or jsonb_typeof(v -> 0) <> 'number' or jsonb_typeof(v -> 1) <> 'number' then return false; end if;
      if (v ->> 0)::numeric not between 8 and 80 or (v ->> 1)::numeric not between 8 and 60 then return false; end if;
    else return false; end if;
  end loop;
  return true;
end $$;
revoke all on function acc_hooks.sign_opts_ok(jsonb) from public;

create or replace function public.acc_sign_get() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := auth.uid(); r public.account_private;
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  select * into r from public.account_private where user_id = me;
  return jsonb_build_object('signature', r.signature, 'stamp', r.stamp, 'stamp2', r.stamp2, 'mode', coalesce(r.sign_mode, 'fixed'), 'opts', coalesce(r.sign_opts, '{}'::jsonb));
end $$;

create or replace function public.acc_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); cap int; m int; k text; qf int; qt int; ch text[] := '{}';
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'طلب غير صالح'; end if;
  for k in select jsonb_object_keys(p) loop
    if k not in ('name','nameEn','photo','fields','custom','idleMin','quiet','signature','stamp','stamp2','signMode','signOpts') then raise exception 'حقل غير معروف: %', left(k, 40); end if;
  end loop;

  if p ? 'name' and (length(btrim(coalesce(p ->> 'name', ''))) < 2 or length(p ->> 'name') > 120) then raise exception 'اكتب الاسم'; end if;
  if p ? 'nameEn' and nullif(btrim(p ->> 'nameEn'), '') is not null and btrim(p ->> 'nameEn') !~ '^[A-Za-z][A-Za-z .''-]{1,119}$' then raise exception 'اكتب الاسم بحروف إنجليزية'; end if;
  if not acc_hooks.img_ok(p ->> 'photo', 200000) then raise exception 'الصورة الشخصية غير صالحة أو كبيرة'; end if;
  if not (acc_hooks.img_ok(p ->> 'signature', 400000) and acc_hooks.img_ok(p ->> 'stamp', 400000) and acc_hooks.img_ok(p ->> 'stamp2', 400000)) then raise exception 'صورة التوقيع أو الختم غير صالحة أو كبيرة'; end if;

  if p ? 'signOpts' and not acc_hooks.sign_opts_ok(p -> 'signOpts') then raise exception 'مقاس التوقيع أو الختم غير صالح'; end if;

  if p ?| array['photo','idleMin','nameEn','quiet'] then
    if p ? 'idleMin' then
      m := (p ->> 'idleMin')::int; cap := acc_hooks.idle_cap(me);
      if m is not null and (m < 5 or m > cap) then raise exception 'مدة الخمول من 5 إلى % دقيقة', cap; end if;
    end if;
    if jsonb_typeof(p -> 'quiet') = 'array' then
      qf := (p -> 'quiet' ->> 0)::int; qt := (p -> 'quiet' ->> 1)::int;
      if qf is null or qt is null or qf not between 0 and 1439 or qt not between 0 and 1439 or qf = qt then raise exception 'وقت الهدوء غير صالح'; end if;
    end if;
    insert into public.account_profile as a (user_id, photo, idle_min, name_en, quiet_from, quiet_to) values (me, p ->> 'photo', m, nullif(btrim(p ->> 'nameEn'), ''), qf, qt)
    on conflict (user_id) do update set
      photo = case when p ? 'photo' then excluded.photo else a.photo end,
      idle_min = case when p ? 'idleMin' then excluded.idle_min else a.idle_min end,
      name_en = case when p ? 'nameEn' then excluded.name_en else a.name_en end,
      quiet_from = case when p ? 'quiet' then excluded.quiet_from else a.quiet_from end,
      quiet_to = case when p ? 'quiet' then excluded.quiet_to else a.quiet_to end,
      updated_at = now();
  end if;

  if p ?| array['signature','stamp','stamp2','signMode','signOpts'] then
    insert into public.account_private as a (user_id, signature, stamp, stamp2, sign_mode, sign_opts)
    values (me, p ->> 'signature', p ->> 'stamp', p ->> 'stamp2', coalesce(p ->> 'signMode', 'fixed'), coalesce(p -> 'signOpts', '{}'::jsonb))
    on conflict (user_id) do update set
      signature = case when p ? 'signature' then excluded.signature else a.signature end,
      stamp = case when p ? 'stamp' then excluded.stamp else a.stamp end,
      stamp2 = case when p ? 'stamp2' then excluded.stamp2 else a.stamp2 end,
      sign_mode = case when p ? 'signMode' then excluded.sign_mode else a.sign_mode end,
      sign_opts = a.sign_opts || excluded.sign_opts,
      updated_at = now();
  end if;

  perform acc_hooks.on_save(me, p);
  if p ?| array['name','nameEn'] then ch := ch || 'name'::text; end if;
  if p ? 'photo' then ch := ch || 'photo'::text; end if;
  if p ?| array['signature','signMode'] then ch := ch || 'sign'::text; end if;
  if p ?| array['stamp','stamp2'] then ch := ch || 'stamp'::text; end if;
  if p ? 'idleMin' then ch := ch || 'idle'::text; end if;
  foreach k in array ch loop perform acc_hooks.log(me, k); end loop;
  return public.acc_me();
end $$;
revoke all on function public.acc_sign_get(), public.acc_save(jsonb) from public, anon;
grant execute on function public.acc_sign_get(), public.acc_save(jsonb) to authenticated;

-- ===== من سجّل السند: نفس فحوص 026، في دالة واحدة للتوقيع والختم =====
create or replace function private.doc_signer(p_org uuid, p_col text, p_id text) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare r record; who uuid;
begin
  if auth.uid() is null or p_col not in ('txns', 'leases') then return null; end if;
  -- أعضاء المنشأة الذين يقرؤون السجل نفسه. إذن الدعم الفني لا يكفي
  if (private.my_membership(p_org)).id is null then return null; end if;
  select x.data, x.prop_id into r from public.records x where x.org_id = p_org and x.col = p_col and x.id = p_id;
  if not found or not private.rec_read(p_org, p_col, r.prop_id) then return null; end if;
  -- العقد يوقّعه المؤجر بيده. الحجز وحده من جدول العقود
  if p_col = 'leases' and jsonb_typeof(r.data->'bk') is distinct from 'object' then return null; end if;
  select a.user_id into who from public.audit_log a
    where a.org_id = p_org and a.table_name = 'records.' || p_col and a.row_key = p_id and a.action = 'insert' order by a.id desc limit 1;
  if who is null or who::text is distinct from coalesce(r.data->>'byId', r.data->'created'->>'byId') then return null; end if;
  if not exists (select 1 from public.memberships m where m.org_id = p_org and m.user_id = who) then return null; end if;
  if exists (select 1 from public.audit_log a where a.org_id = p_org and a.table_name = 'records.' || p_col and a.row_key = p_id and a.action = 'update'
    and a.user_id is distinct from who and private.sign_core(a.before) is distinct from private.sign_core(a.after)) then return null; end if;
  return who;
end $$;
revoke execute on function private.doc_signer(uuid, text, text) from public, anon, authenticated;

-- التوقيع والختم الشخصي بمقاسهما. وختم الحالة لسند قبض أو صرف غير ملغي، حسب اختيار صاحبه
create or replace function public.doc_sign(p_org uuid, p_col text, p_id text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare who uuid := private.doc_signer(p_org, p_col, p_id); s public.account_private; d jsonb; onk text; two boolean := false;
begin
  if who is null then return null; end if;
  select * into s from public.account_private where user_id = who;
  if not found then return null; end if;
  if p_col = 'txns' and s.stamp2 is not null then
    select x.data into d from public.records x where x.org_id = p_org and x.col = p_col and x.id = p_id;
    onk := coalesce(s.sign_opts ->> 'stamp2On', 'out');
    two := coalesce(jsonb_typeof(d -> 'void'), 'null') = 'null' and (onk = 'all' or onk = case when d ->> 'kind' = 'out' then 'out' else 'in' end);
  end if;
  return jsonb_build_object('signature', s.signature, 'stamp', s.stamp, 'stamp2', case when two then s.stamp2 end, 'opts', s.sign_opts);
end $$;
revoke execute on function public.doc_sign(uuid, text, text) from public, anon;
grant execute on function public.doc_sign(uuid, text, text) to authenticated;
notify pgrst, 'reload schema';
