-- 0.9.0: الشقة الأم المقسمة و«على من التكاليف»
-- يُطبَّق عند نقل البيانات من المتصفح إلى القاعدة (لم يُطبَّق بعد)، مثل 002.
-- الشقة الأم: split (تاريخ التقسيم ومن قام به) وutil (طريقة توزيع الكهرباء والماء: بالتساوي أو بنسبة لكل وحدة).
-- الوحدة الفرعية: parent_id للأم، وretired إن أُلغي التقسيم وعليها تاريخ (تبقى للكشوف فقط).
alter table public.units add column if not exists parent_id uuid references public.units(id) on delete restrict;
alter table public.units add column if not exists split jsonb;
alter table public.units add column if not exists util jsonb;
alter table public.units add column if not exists retired date;
create index if not exists units_parent on public.units (parent_id) where parent_id is not null;
-- على من التكاليف: افتراضي العقار، ثم اختيار العقد (elec, water, ac, maint, common = incl|tenant|owner)
alter table public.properties add column if not exists costs jsonb;
alter table public.leases add column if not exists costs jsonb;
-- المستحقات الإضافية على العقد: كهرباء وماء موزعة، صيانة أو مشتركات على المستأجر بعد اعتمادها
alter table public.leases add column if not exists extras jsonb not null default '[]'::jsonb;
-- طلب الصيانة: على من (فارغ = تلقائي من العقد) والتحميل المعتمد على المستأجر
alter table public.maint add column if not exists who text check (who is null or who in ('owner','tenant'));
alter table public.maint add column if not exists charge jsonb;
