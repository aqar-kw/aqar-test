-- 0.8.9 (18-12-2026): تشديد الصلاحيات الافتراضية
-- وُجد عند مقارنة القاعدة الفعلية بملف الإنشاء: Supabase يمنح تلقائياً كل جدول جديد صلاحيات
-- TRUNCATE وTRIGGER وREFERENCES للزائر (anon) والمستخدم المسجَّل (authenticated). TRUNCATE يتجاوز RLS.
-- لا تُستعمل من الموقع (واجهة البيانات لا تنفذها)، لكن لا داعي لوجودها، فتُسحب الآن ومن أي جدول يُنشأ لاحقاً.
revoke truncate, trigger, references on all tables in schema public from anon, authenticated;
-- جدولا الإعداد وسجل محاولات الدخول للخادم وحده (دالة الحسابات بمفتاح الخدمة)
revoke all on public.app_config, public.login_attempts from anon, authenticated;
-- الزائر لا يقرأ ولا يكتب أي جدول (الدخول عبر دالة الحسابات على الخادم)
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;
-- الجداول التي تُنشأ لاحقاً: لا شيء للزائر، ولا TRUNCATE/TRIGGER/REFERENCES للمستخدم
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke truncate, trigger, references on tables from authenticated;
