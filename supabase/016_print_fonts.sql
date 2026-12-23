-- 0.15.0 (23-12-2026): مخزن المستندات (bucket docs) يقبل ملفات الخطوط أيضاً، حتى يصل الخط المرفوع من
-- «الإعدادات ← الطباعة» إلى كل أجهزة المنشأة. الصلاحيات والحجم الأقصى (5 ميجا) كما هي.
-- بدون هذا الملف تعمل الطباعة كاملة، ويبقى الخط المرفوع على الجهاز الذي رُفع منه.
update storage.buckets
set allowed_mime_types = array['image/jpeg','image/png','image/webp','application/pdf','font/ttf','font/otf','font/woff','font/woff2']
where id = 'docs';
