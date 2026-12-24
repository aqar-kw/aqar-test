-- 029: بريد الدخول الداخلي عشوائي بدل «رقم الجوال@phone.aqar.app».
-- السبب: من يعرف جوال مستخدم كان يعرف بريد دخوله، فيجرّب كلمات السر على خدمة الدخول مباشرة ويتجاوز قفل المحاولات.
-- الدخول لا يتغيّر على أحد: الجوال وكلمة السر كما هما، ولا يخرج أي جهاز. البريد الحقيقي المؤكد لا يُمس.
-- انشر دالة accounts (0.49.1) قبل هذا الملف. ويمكن إعادة تشغيله بلا ضرر.

do $$
declare u record; e text;
begin
  for u in select id from auth.users where email ~ '^[0-9]+@phone\.' for update loop
    e := 'u' || replace(gen_random_uuid()::text, '-', '') || '@phone.aqar.app';
    update auth.users set email = e where id = u.id;
    update auth.identities set identity_data = identity_data || jsonb_build_object('email', e)
      where user_id = u.id and provider = 'email';
  end loop;
end $$;

-- البريد الداخلي لا يبقى في الملفات الشخصية: مدير أي منشأة للمستخدم يقرؤها
update public.profiles set email = null where email ~* '@phone\.';

create or replace function public.sync_my_email()
returns text language plpgsql security definer set search_path = public as $$
declare e text;
begin
  select email into e from auth.users where id = auth.uid();
  if e is null then raise exception 'no user'; end if;
  if e ~* '@phone\.' then return null; end if;
  update profiles set email = e where id = auth.uid();
  return e;
end $$;
revoke all on function public.sync_my_email() from public, anon;
grant execute on function public.sync_my_email() to authenticated;
