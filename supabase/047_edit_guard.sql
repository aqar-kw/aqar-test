-- 047 (0.67.0، 28-12-2026): حماية التعديل المتزامن (النقطة 10)
-- كان السجل يُحفظ كاملاً، فلو عدّله موظفان معاً مسح الثاني تعديل الأول بصمت.
-- 1) لكل سجل رقم إصدار (rev) يزيده الخادم مع كل تعديل.
-- 2) التطبيق يرسل مع كل تعديل رقم الإصدار الذي فُتح عليه (base_rev). إن تغيّر السجل بعده يُرفض الحفظ بالرمز KT409،
--    ومعه من عدّل ومتى. والفحص داخل معاملة الحفظ نفسها بعد قفل السجل، فالثاني ينتظر الأول ثم يُرفض.
-- 3) wid بصمة ما أُرسل: إعادة إرسال الحفظ نفسه بعد انقطاع الاتصال ليست تعارضاً.
-- السجلات: العقارات والوحدات والمستأجرون والعقود والسندات وطلبات الصيانة، ومنها الأرشفة والإلغاء. المستندات خارجها.
-- شغّله في SQL Editor بعد 046 وقبل رفع الموقع 0.67.0. لا يغيّر أي سجل، وإعادة تشغيله لا تضر.
-- إيقاف الفحص وتشغيله (أو من لوحة صاحب النظام): select public.set_edit_guard(false);   select public.set_edit_guard(true);

alter table public.records add column if not exists rev int not null default 1;
alter table public.records add column if not exists base_rev int;   -- يصل مع الطلب ولا يُحفظ
alter table public.records add column if not exists wid text;

-- seen: وصل حفظ من إصدار يرسل base_rev. قبلها يُقبل حفظ الصفحات القديمة حتى لا يتوقف العمل بين تشغيل الملف ورفع الموقع،
-- وبعدها يُرفض حفظ أي صفحة قديمة ما زالت مفتوحة، لأنها لا تقول على أي إصدار عدّلت
create table if not exists private.edit_guard (
  one   boolean primary key default true check (one),
  on_   boolean not null default true,
  seen  boolean not null default false,
  at    timestamptz not null default now(),
  by_id uuid
);
alter table private.edit_guard enable row level security;
revoke all on private.edit_guard from public, anon, authenticated;
insert into private.edit_guard default values on conflict do nothing;

create or replace function public.edit_guard() returns boolean
language sql stable security definer set search_path = '' as $$ select g.on_ from private.edit_guard g $$;
revoke execute on function public.edit_guard() from public, anon;
grant execute on function public.edit_guard() to authenticated;

create or replace function public.set_edit_guard(p_on boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and private.is_super_admin() is not true then raise exception 'not allowed' using errcode = '42501'; end if;
  update private.edit_guard set on_ = coalesce(p_on, true), at = now(), by_id = auth.uid() where one;
  return coalesce(p_on, true);
end $$;
revoke execute on function public.set_edit_guard(boolean) from public, anon;
grant execute on function public.set_edit_guard(boolean) to authenticated;

-- اسم من عدّل: عضو في المنشأة، أو الدعم الفني، أو النظام (نقل عقار مثلاً). لا يُسأل عنه إلا في منشأة السائل
create or replace function private.editor_name(p_org uuid, p_uid uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when (select m.id from private.my_membership(p_org) m) is null and private.support_level(p_org) is null then null else coalesce(
    (select coalesce(nullif(btrim(p.full_name), ''), 'موظف آخر') from public.memberships m left join public.profiles p on p.id = m.user_id where m.org_id = p_org and m.user_id = p_uid limit 1),
    (select 'الدعم الفني' from public.profiles p where p.id = p_uid and p.is_super_admin),
    'النظام') end
$$;
revoke execute on function private.editor_name(uuid, uuid) from public, anon;
grant execute on function private.editor_name(uuid, uuid) to authenticated;

create or replace function private.rec_rev() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare api boolean := tg_argv[0] = 'api'; g private.edit_guard; me uuid := auth.uid();
begin
  if tg_op = 'INSERT' then
    -- الإرسال (upsert) يمر من هنا أولاً حتى للسجل الموجود، فتبقى قيمه كما هي لفحص التعديل
    if new.base_rev is not null and exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
    if api and new.base_rev is distinct from 0 and new.base_rev is not null and new.col <> 'docs' and (select x.on_ from private.edit_guard x) then
      raise exception 'حُذف هذا السجل بعد أن فتحته' using errcode = 'KT409', detail = '{"gone":true}';
    end if;
    new.rev := 1; new.base_rev := null; new.wid := case when api then left(new.wid, 64) end;
    return new;
  end if;

  if new is not distinct from old then return new; end if;
  -- من ليس عضواً ولا دعماً ترفضه سياسة الكتابة، فلا يُكشف له شيء عن السجل
  if api and new.col <> 'docs' and ((select m.id from private.my_membership(new.org_id) m) is not null or private.support_level(new.org_id) is not null) then
    select * into g from private.edit_guard;
    if new.base_rev is null then
      if g.on_ and g.seen then
        raise exception 'هذه الصفحة من إصدار قديم. حدّث الصفحة ثم أعد التعديل' using errcode = 'P0001';
      end if;
    else
      if not g.seen then update private.edit_guard set seen = true where one and not seen; end if;
      -- الحفظ نفسه وصل من قبل وضاع رده: يبقى السجل كما هو
      if new.base_rev = old.rev - 1 and new.wid = old.wid and old.updated_by = me then return old; end if;
      if g.on_ and new.base_rev <> old.rev then
        raise exception 'عُدّل هذا السجل بعد أن فتحته، فلم يُحفظ تعديلك' using errcode = 'KT409',
          detail = jsonb_build_object('rev', old.rev, 'wid', old.wid, 'me', coalesce(old.updated_by = me, false))::text;
      end if;
    end if;
  end if;
  new.rev := old.rev + 1;
  new.wid := case when api and new.base_rev is not null then left(new.wid, 64) end;
  new.base_rev := null;
  return new;
end $$;
revoke execute on function private.rec_rev() from public, anon, authenticated;
-- أول زناد قبل الحفظ (الأسماء بالترتيب الأبجدي)، فالتعارض يُعرف قبل أي فحص آخر
drop trigger if exists a0_rec_rev_api on public.records;
create trigger a0_rec_rev_api before insert or update on public.records for each row when (current_user = 'authenticated') execute function private.rec_rev('api');
drop trigger if exists a0_rec_rev on public.records;
create trigger a0_rec_rev before insert or update on public.records for each row when (current_user <> 'authenticated') execute function private.rec_rev('');

-- أسماء خانات النوع بالعربي، لجدول المقارنة في رسالة التعارض
create or replace function private.rec_titles(c text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_object_agg(f.path, f.title), '{}'::jsonb) from private.rec_fields f where f.col = c
$$;
revoke execute on function private.rec_titles(text) from public, anon;
grant execute on function private.rec_titles(text) to authenticated;

-- من عدّل ومتى، لما يراه السائل فقط (تعمل بصلاحيته، فسياسة القراءة تسري)
create or replace function public.rec_conflict_info(p_org uuid, p_col text, p_ids text[]) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object('titles', private.rec_titles(p_col), 'rows', coalesce((
    select jsonb_object_agg(r.id, jsonb_build_object('at', r.updated_at, 'me', coalesce(r.updated_by = auth.uid(), false), 'by', private.editor_name(r.org_id, r.updated_by)))
    from public.records r where r.org_id = p_org and r.col = p_col and r.id = any(p_ids[1:200])), '{}'::jsonb))
$$;
revoke execute on function public.rec_conflict_info(uuid, text, text[]) from public, anon;
grant execute on function public.rec_conflict_info(uuid, text, text[]) to authenticated;

notify pgrst, 'reload schema';

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 047 بنجاح' as "النتيجة", (select count(*) from pg_trigger where tgname in ('a0_rec_rev', 'a0_rec_rev_api')) = 2 as "حماية التعديل المتزامن", (select g.on_ from private.edit_guard g) as "الفحص يعمل";
