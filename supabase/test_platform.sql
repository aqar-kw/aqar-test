-- اختبار ملف 077 على قاعدة تجريبية مؤقتة فقط: psql -f supabase/test_platform.sql
-- كل فحص يطبع ok أو FAIL. المطلوب: لا سطر FAIL
\set ON_ERROR_STOP 1
\pset tuples_only on
update private.rec_modes set mode = 'log' where true;
\set O '00000000-0000-0000-0000-000000077001'
\set M '00000000-0000-0000-0000-000000077002'
\set R '00000000-0000-0000-0000-000000077003'
\set E '00000000-0000-0000-0000-000000077004'
\set V '00000000-0000-0000-0000-000000077005'
\set O2 '00000000-0000-0000-0000-000000077006'
\set C '00000000-0000-0000-0000-000000077007'
insert into auth.users(id, email) select u::uuid, u || '@x' from unnest(array[:'O', :'M', :'R', :'E', :'V', :'O2', :'C']) u;
insert into public.profiles(id, full_name, phone, is_super_admin) values
  (:'O', 'المالك', '96550000001', true), (:'M', 'مدير', '96550000002', false), (:'R', 'مراجع', '96550000003', false),
  (:'E', 'محرر', '96550000004', false), (:'V', 'مشاهد', '96550000005', false), (:'O2', 'مالك ثان', '96550000006', false), (:'C', 'عميل', '96550000007', false);
insert into auth.sessions(id, user_id) select gen_random_uuid(), u::uuid from unnest(array[:'M', :'R', :'E', :'V']) u;

-- ينفّذ الأمر باسم مستخدم مسجّل، ويقارن: ok أو رسالة الرفض
create or replace function public.t77(p_name text, p_user uuid, p_sql text, p_allow boolean) returns text language plpgsql as $$
declare err text;
begin
  perform set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true);
  execute 'set local role ' || case when p_user is null then 'anon' else 'authenticated' end;
  begin execute p_sql; exception when others then err := sqlerrm; end;
  execute 'reset role';
  return case when (err is null) = p_allow then 'ok   ' else 'FAIL ' end || p_name || coalesce('  [' || err || ']', '');
end $$;

-- إضافة الفريق بدالة الخادم
set role service_role;
select public.team_add(:'O', :'M', 'manager'), public.team_add(:'O', :'R', 'reviewer'), public.team_add(:'O', :'E', 'editor'), public.team_add(:'O', :'V', 'viewer'), public.team_add(:'O', :'O2', 'owner');
reset role;
select t77('قبل تغيير كلمة السر المؤقتة لا صلاحية', :'E', 'select public.sa_app_sub(''x'')', false);
select t77('مالك جديد لم يغيّر كلمة سره ليس مالكاً', :'O2', 'select public.platform_team_list()', false);
set role service_role;
select public.team_password_done(u::uuid) from unnest(array[:'M', :'R', :'E', :'V']) u;
reset role;

select case when (select public.team_flags(:'R') ->> 'role') = 'reviewer' then 'ok   دور المراجع' else 'FAIL دور المراجع' end;
select t77('المتصفح لا يضيف عضواً', :'O', format('select public.team_add(%L, %L, %L)', :'O', :'C', 'manager'), false);
select t77('المتصفح لا يفعّل كلمة السر', :'O2', format('select public.team_password_done(%L)', :'O2'), false);
select t77('الزائر لا يقرأ حالة الفريق', null, 'select public.platform_me()', false);

-- المصفوفة
select t77('المالك: الفريق', :'O', 'select public.platform_team_list()', true);
select t77('مدير المنصة: لا فريق', :'M', 'select public.platform_team_list()', false);
select t77('مراجع: لا يغيّر دوراً', :'R', format('select public.platform_team_update(%L, %L, true)', :'E', 'manager'), false);
select t77('مراجع: لا يعدّل نص الصفحة', :'R', 'select public.sa_app_sub(''نص'')', false);
select t77('محرر: يعدّل نص الصفحة', :'E', 'select public.sa_app_sub(''وصف المحرر'')', true);
select t77('مدير المنصة: يعدّل نص الصفحة', :'M', 'select public.sa_app_sub(''وصف المدير'')', true);
select t77('مشاهد: لا يعدّل نص الصفحة', :'V', 'select public.sa_app_sub(''x'')', false);
select t77('مشاهد: المؤشرات', :'V', 'select public.platform_metrics()', true);
select t77('محرر: لا مؤشرات', :'E', 'select public.platform_metrics()', false);
select t77('مراجع: لا مؤشرات', :'R', 'select public.platform_metrics()', false);
select t77('مدير المنصة: سجل التدقيق', :'M', 'select * from public.platform_audit_list()', true);
select t77('محرر: لا سجل تدقيق', :'E', 'select * from public.platform_audit_list()', false);
select t77('مدير المنصة: لا باقات', :'M', 'select public.sa_plan_save(null, ''{"name":"x"}'')', false);
select t77('مدير المنصة: لا وضع أمان للمخطط', :'M', 'select public.set_rec_mode(''props'', ''log'')', false);
select t77('مدير المنصة: لا إشعارات الدخول', :'M', 'select public.sa_login_alert()', false);
select t77('مدير المنصة: لا نسخ احتياطي', :'M', 'select public.sa_backup_state()', false);
select t77('مدير المنصة: لا ينشئ حساب إدارة', :'M', 'select public.create_org(''x'', ''office'')', false);
select t77('مدير المنصة: جدول الفريق مغلق', :'M', 'select * from private.platform_team', false);
select t77('سجل المنصة مغلق على المتصفح', :'O', 'delete from private.platform_audit', false);
select set_config('request.jwt.claim.sub', :'M', false);
set role authenticated;
select case when count(*) = 0 then 'ok   مدير المنصة: لا يرى حسابات العملاء' else 'FAIL مدير المنصة يرى حسابات العملاء' end from public.organizations;
select case when count(*) = 0 then 'ok   مدير المنصة: لا يرى سجلات العملاء' else 'FAIL مدير المنصة يرى سجلات العملاء' end from public.records;
reset role;

-- رقم الفريق لا يدخل حساب إدارة
insert into public.organizations(id, name, kind, status) values ('00000000-0000-0000-0000-0000000770aa', 'عميل 077', 'office', 'trial');
do $$ begin
  insert into public.memberships(org_id, user_id, role) values ('00000000-0000-0000-0000-0000000770aa', '00000000-0000-0000-0000-000000077003', 'viewer');
  raise notice 'FAIL أُضيف عضو الفريق لحساب إدارة';
exception when others then raise notice 'ok   عضو الفريق لا يُضاف لحساب إدارة'; end $$;

-- المالك: لا يقفل نفسه، ولا يبقى النظام بلا مالك
select t77('المالك لا يعطّل نفسه', :'O', format('select public.platform_team_update(%L, %L, false)', :'O', 'owner'), false);
select t77('المالك لا يغيّر دوره بنفسه', :'O', format('select public.platform_team_update(%L, %L, true)', :'O', 'manager'), false);
do $$ begin
  update public.profiles set is_super_admin = false where is_super_admin;
  raise notice 'FAIL صار النظام بلا مالك';
exception when others then raise notice 'ok   آخر مالك لا يُعطَّل حتى من القاعدة'; end $$;

-- التعطيل يخرج الجلسات ويسقط الصلاحية
select t77('المالك يعطّل المحرر', :'O', format('select public.platform_team_update(%L, %L, false)', :'E', 'editor'), true);
select case when not exists (select 1 from auth.sessions where user_id = :'E') then 'ok   جلسات المعطَّل أُنهيت' else 'FAIL بقيت جلسة' end;
select t77('المعطَّل لا يعدّل', :'E', 'select public.sa_app_sub(''x'')', false);
select case when (public.team_flags(:'E') ->> 'blocked')::boolean then 'ok   المعطَّل ممنوع من الدخول' else 'FAIL' end;
select t77('المالك يفعّل المحرر', :'O', format('select public.platform_team_update(%L, %L, true)', :'E', 'editor'), true);
select t77('بعد التفعيل يعدّل', :'E', 'select public.sa_app_sub(''وصف'')', true);

-- إعادة تعيين كلمة السر توقف الصلاحية حتى تُغيَّر
set role service_role;
select public.team_password_reset(:'O', :'R');
reset role;
select case when private.platform_role(:'R') is null then 'ok   بعد إعادة التعيين لا صلاحية' else 'FAIL' end;
select case when not exists (select 1 from auth.sessions where user_id = :'R') then 'ok   أُخرج من أجهزته' else 'FAIL' end;
set role service_role;
select public.team_password_done(:'R');
reset role;
select case when private.platform_role(:'R') = 'reviewer' then 'ok   عادت الصلاحية بعد التغيير' else 'FAIL' end;

-- المالك الثاني ونقل الملكية
set role service_role;
select public.team_password_done(:'O2');
reset role;
select case when private.platform_role(:'O2') = 'owner' then 'ok   صار مالكاً بعد تغيير كلمة سره' else 'FAIL' end;
select t77('مالك يخفض مالكاً آخر', :'O', format('select public.platform_team_update(%L, %L, true)', :'O2', 'viewer'), true);
select t77('نقل الملكية للمدير', :'O', format('select public.platform_transfer_owner(%L)', :'M'), true);
select case when private.platform_role(:'M') = 'owner' and private.platform_role(:'O') = 'manager' then 'ok   انتقلت الملكية' else 'FAIL النقل' end;
select t77('المالك السابق لا يدير الفريق', :'O', 'select public.platform_team_list()', false);

-- دخول فاشل متكرر
insert into public.login_attempts(ident, ok, user_id) select '96550000004', false, :'E' from generate_series(1, 6);
select case when count(*) = 1 then 'ok   سطر واحد للدخول الفاشل المتكرر' else 'FAIL دخول فاشل ' || count(*) end from private.platform_audit where action = 'login_fails';

-- السجل لا يُعدَّل ولا يُحذف
do $$ begin delete from private.platform_audit; raise notice 'FAIL حُذف السجل'; exception when others then raise notice 'ok   السجل لا يُحذف'; end $$;
do $$ begin update private.platform_audit set action = 'x'; raise notice 'FAIL عُدّل السجل'; exception when others then raise notice 'ok   السجل لا يُعدَّل'; end $$;
select case when count(*) filter (where action in ('team_add', 'team_disable', 'team_enable', 'team_password_reset', 'owner_transfer', 'set_app_sub', 'team_role')) >= 7
  and count(*) filter (where by_name is null) = 0 then 'ok   السجل فيه الإجراءات بأسماء أصحابها' else 'FAIL السجل' end from private.platform_audit;
select string_agg(distinct action, ' ') from private.platform_audit;
drop function public.t77(text, uuid, text, boolean);
