-- 032: مفتاح كلمات السر. دالة accounts تحوّل به كلمة السر قبل حفظها في خدمة الدخول،
-- فمن يعرف البريد الحقيقي لمستخدم لا يستطيع تجربة كلمات السر على خدمة الدخول مباشرة ويتجاوز قفل المحاولات.
-- المستخدم يدخل بكلمة سره نفسها، ويتحوّل حسابه وحده في أول دخول بعد هذا الملف (وتخرج أجهزته الأخرى مرة واحدة).
-- انشر دالة accounts (0.51.2) قبله. ويمكن إعادة تشغيله بلا ضرر: المفتاح الموجود لا يتغير.
-- تحذير: لا تغيّر pw_key ولا تحذفه، فبدونه لا يدخل أحد. النسخة الاحتياطية للقاعدة تشمله.
insert into public.app_config(k, v) values ('pw_key', to_jsonb(encode(extensions.gen_random_bytes(32), 'hex'))) on conflict (k) do nothing;

-- لا يُحذف المفتاح ولا يتغير بالخطأ
create or replace function private.pw_key_guard() returns trigger language plpgsql set search_path = '' as $$
begin
  if old.k = 'pw_key' and (tg_op = 'DELETE' or new.k is distinct from old.k or new.v is distinct from old.v) then
    raise exception 'pw_key لا يُغيَّر ولا يُحذف: بدونه لا يدخل أحد';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
drop trigger if exists pw_key_guard on public.app_config;
create trigger pw_key_guard before update or delete on public.app_config for each row execute function private.pw_key_guard();
