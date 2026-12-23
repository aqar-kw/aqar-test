-- 0.25.0 (23-12-2026): رقم الهوية قد يكون جواز سفر فيه حروف
-- عند نقل عقار بالرمز يُربط المستأجر بسجله الموجود عند المستلمة إن تطابق رقم هويته. كانت المقارنة بالأرقام وحدها،
-- فجوازان مثل A1234567 وB1234567 يُعدّان شخصاً واحداً. الآن تُقارن الحروف أيضاً. لا يغيّر الملف أي بيانات، ويمكن تشغيله أكثر من مرة.
create or replace function private.xfer_civil(d jsonb) returns text
language sql immutable set search_path = '' as $$
  select nullif(regexp_replace(upper(translate(coalesce(d->>'civil', ''), '٠١٢٣٤٥٦٧٨٩', '0123456789')), '[^0-9A-Z]', '', 'g'), '')
$$;
