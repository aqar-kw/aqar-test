-- 042: إدارة عضويات المنشأة بمسار خادمي واحد (الإصدار 0.63.0، النقطة 7). يُشغَّل بعد 041. آمن للتشغيل أكثر من مرة.
-- لا يغيّر أي عضوية أو دور موجود، ولا علاقة له بتسجيل الدخول. الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.
--
-- قبله: مدير المنشأة يعدّل الدور ويوقف ويزيل من المتصفح في جدول memberships مباشرة، بلا فحص للعقارات ولا حماية لآخر مدير.
-- بعده: كل إضافة أو تعديل أو إيقاف أو إزالة تمر بالدالة private.member_apply، والجدول للقراءة فقط من المتصفح.
-- السجل: الزناد audit_memberships (من 001) يكتب في audit_log من غيّر ومتى والصف قبل وبعد، ويشمل الآن اسم من أضاف.
--
-- للرجوع عنه (يعيد الكتابة المباشرة للمدير):
--   grant insert, update, delete on public.memberships to authenticated;
--   create policy memb_manage on public.memberships for all to authenticated
--     using (private.can_write(org_id, array['manager'])) with check (private.can_write(org_id, array['manager']));

-- القلب الواحد لكل العمليات. op: add أو update أو remove. من يطلب هو auth.uid() دائماً ولا يُؤخذ من الطلب
create or replace function private.member_apply(op text, p_org uuid, p_user uuid, p_role text, p_active boolean, p_props uuid[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); cur public.memberships; props uuid[] := '{}'; stay boolean; out_id uuid;
begin
  if me is null then raise exception 'سجّل الدخول أولاً'; end if;
  -- تغييرات المنشأة الواحدة تنتظر بعضها، فلا يزيل مديران أحدهما الآخر في اللحظة نفسها. والفحوص كلها بعد القفل
  perform 1 from public.organizations o where o.id = p_org for no key update;
  -- الإضافة وحدها متاحة أيضاً للدعم الفني، بإذن «تحكم كامل» ساري من المنشأة
  if private.my_role(p_org) is distinct from 'manager'
     and not (op = 'add' and coalesce(private.support_level(p_org) = 'full', false)) then
    raise exception 'هذا لمدير المنشأة فقط' using errcode = '42501';
  end if;
  if not private.org_writable(p_org) then raise exception 'الحساب للقراءة فقط، لا يمكن تغيير المستخدمين' using errcode = '42501'; end if;
  if exists (select 1 from public.profiles p where p.id = p_user and p.is_super_admin) then
    raise exception 'هذا حساب صاحب النظام، ولا يُضاف إلى منشأة ولا يُدار من داخلها' using errcode = '42501';
  end if;

  select * into cur from public.memberships m where m.org_id = p_org and m.user_id = p_user for update;
  if op = 'add' then
    if cur.id is not null then raise exception 'هذا المستخدم موجود في المنشأة' using errcode = '23505'; end if;
  elsif cur.id is null or cur.role = 'tenant' then
    raise exception 'المستخدم ليس في منشأتك';
  end if;

  if op <> 'remove' then
    if p_role is null or p_role not in ('manager','accountant','maint','guard','viewer') then raise exception 'اختر الدور'; end if;
    if p_active is null then raise exception 'اختر الحالة'; end if;
    -- العقارات للحارس والمندوب فقط، وكلها من عقارات المنشأة نفسها
    if p_role = 'guard' then
      select coalesce(array_agg(distinct x), '{}') into props from unnest(p_props) x where x is not null;
      if cardinality(props) = 0 then raise exception 'اختر عقاراً واحداً على الأقل للحارس أو المندوب'; end if;
      if exists (select 1 from unnest(props) x where not exists (
          select 1 from public.records r where r.org_id = p_org and r.col = 'props' and r.id = x::text)) then
        raise exception 'أحد العقارات المختارة ليس من عقارات منشأتك';
      end if;
    end if;
  end if;

  if op <> 'add' and cur.role = 'manager' then
    stay := op = 'update' and p_role = 'manager' and p_active;
    if not stay then
      if cur.active and not exists (select 1 from public.memberships m
          where m.org_id = p_org and m.role = 'manager' and m.active and m.id <> cur.id) then
        raise exception 'هذا آخر مدير في المنشأة، فلا يمكن إزالته أو إيقافه أو تغيير دوره. عيّن مديراً آخر أولاً';
      end if;
      if p_user = me then raise exception 'لا يمكنك إزالة نفسك أو إيقافها أو تغيير دورك. يفعلها مدير آخر'; end if;
    end if;
  end if;

  if op = 'add' then
    insert into public.memberships(org_id, user_id, role, active, prop_ids) values (p_org, p_user, p_role, p_active, props) returning id into out_id;
  elsif op = 'remove' then
    delete from public.memberships where id = cur.id returning id into out_id;
  -- الحفظ بلا تغيير لا يكتب سطراً في السجل
  elsif (cur.role, cur.active) is distinct from (p_role, p_active) or not (cur.prop_ids @> props and cur.prop_ids <@ props) then
    update public.memberships set role = p_role, active = p_active, prop_ids = props where id = cur.id returning id into out_id;
  end if;
  return out_id;
end $$;
revoke execute on function private.member_apply(text, uuid, uuid, text, boolean, uuid[]) from public, anon, authenticated;

-- تعديل الدور أو العقارات المخصصة، والإيقاف والتفعيل: يستدعيها المتصفح. تعيد «صح» إن تغيّر شيء
create or replace function public.member_update(p_org uuid, p_user uuid, p_role text, p_active boolean, p_props uuid[] default '{}') returns boolean
language sql security definer set search_path = '' as $$
  select private.member_apply('update', p_org, p_user, p_role, p_active, p_props) is not null $$;

-- الإزالة من المنشأة: يستدعيها المتصفح
create or replace function public.member_remove(p_org uuid, p_user uuid) returns boolean
language sql security definer set search_path = '' as $$
  select private.member_apply('remove', p_org, p_user, null, null, null) is not null $$;

-- الإضافة: تستدعيها دالة الخادم accounts وحدها بعد إنشاء حساب الدخول، وتمرّر من طلبها بعد التحقق من جلسته
create or replace function public.member_add(p_by uuid, p_org uuid, p_user uuid, p_role text, p_props uuid[] default '{}') returns uuid
language plpgsql security definer set search_path = '' as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(p_by::text, ''), true);
  return private.member_apply('add', p_org, p_user, p_role, true, p_props);
end $$;

revoke execute on function public.member_update(uuid, uuid, text, boolean, uuid[]), public.member_remove(uuid, uuid) from public, anon;
grant execute on function public.member_update(uuid, uuid, text, boolean, uuid[]), public.member_remove(uuid, uuid) to authenticated;
revoke execute on function public.member_add(uuid, uuid, uuid, text, uuid[]) from public, anon, authenticated;
grant execute on function public.member_add(uuid, uuid, uuid, text, uuid[]) to service_role;

-- إغلاق الكتابة المباشرة من المتصفح، حتى للمدير. القراءة (memb_read) كما هي
drop policy if exists memb_manage on public.memberships;
revoke insert, update, delete on public.memberships from anon, authenticated;

notify pgrst, 'reload schema';
