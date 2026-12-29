-- 059 (0.89.0، 29-12-2026): اعتماد المخالصة من وقت تسجيل الإخلاء، ولو كان تاريخه قادماً (بطلب المستخدم)
-- يزيل شرط «تاريخ لا يتجاوز اليوم» من settle_lease. الصلاحية (للمدير) والإلغاء بسبب وسجل التدقيق كما هي.
-- شغّله في SQL Editor بعد 058 وقبل رفع الموقع 0.89.0. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
do $$
declare f constant regprocedure := 'public.settle_lease(uuid, text, jsonb)'; d text;
  o constant text := 'private.push_day(d->''evicted''->>''date'') is null or private.push_day(d->''evicted''->>''date'') > today then raise exception ''سجّل الإخلاء (بتاريخ لا يتجاوز اليوم) قبل المخالصة''';
  n constant text := 'private.push_day(d->''evicted''->>''date'') is null then raise exception ''سجّل الإخلاء قبل المخالصة''';
begin
  d := pg_get_functiondef(f);
  if position(n in d) > 0 then return; end if;
  if position(o in d) = 0 then raise exception '059: لم يُعثر على شرط تاريخ الإخلاء. لم يتغير شيء'; end if;
  execute replace(d, o, n);
end $$;

select 'تم تطبيق ملف 059 بنجاح' as "النتيجة", position('لا يتجاوز اليوم' in pg_get_functiondef('public.settle_lease(uuid, text, jsonb)'::regprocedure)) = 0 as "الاعتماد المبكر";
