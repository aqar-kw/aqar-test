-- 054 (0.82.0، 29-12-2026): تاريخ انتهاء ترخيص شاليه أملاك الدولة (البند 183)
-- خانة اختيارية على الوحدة (landTo) للتذكير بالتجديد. شغّله بعد 053 وقبل رفع الموقع 0.82.0. لا يغيّر أي سجل، وإعادة تشغيله لا تضر.
insert into private.rec_fields(col, path, title, kind) values ('units', 'landTo', 'تاريخ انتهاء ترخيص الشاليه', 'date')
on conflict (col, path) do nothing;

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر وفيه t
select 'تم تطبيق ملف 054 بنجاح' as "النتيجة", exists (select 1 from private.rec_fields where col = 'units' and path = 'landTo' and kind = 'date') as "الخانة";
