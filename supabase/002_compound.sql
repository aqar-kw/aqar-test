-- 0.8.5: المجمع (عقار فيه عدة عمارات)
-- العمارات تُحفظ في العقار كقائمة [{ id, name }]، وكل وحدة تحمل معرف عمارتها.
-- يُطبَّق عند نقل البيانات من المتصفح إلى القاعدة (لم يُطبَّق بعد).
alter table public.properties add column if not exists blds jsonb;
alter table public.properties add column if not exists num jsonb;
alter table public.units add column if not exists bld text;
-- رقم الوحدة فريد داخل العمارة (أو داخل العقار إن لم يكن مجمعاً)
create unique index if not exists units_no_per_bld on public.units (prop_id, coalesce(bld, ''), no);
