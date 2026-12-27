-- فحص ملفات المستندات المحفوظة (0.62.0): قراءة فقط، لا يغيّر شيئاً. يُشغَّل من محرر SQL قبل 041 أو بعده.
-- سطر لكل ملف محتواه داخل السجل، أو مكانه أو صيغته غير مقبولين، ثم سطر الإجمالي. «خطر» = محتوى ليس صورة ولا PDF.
with f as (
  select o.name as org, r.org_id, r.id, r.data ->> 'type' as doc, r.data ->> 'no' as no, r.data ? 'demo' as demo, r.data ? 'signed' as signed, e.v as f,
    case when e.v ->> 'data' ~ '^data:[^,]*;base64,[A-Za-z0-9+/]{16}' then decode(left(split_part(e.v ->> 'data', ',', 2), 16), 'base64') end as head
  from public.records r join public.organizations o on o.id = r.org_id
  cross join lateral jsonb_array_elements(case jsonb_typeof(r.data -> 'files') when 'array' then r.data -> 'files' when 'object' then jsonb_build_array(r.data -> 'files') else '[]' end) e(v)
  where r.col = 'docs'
), k as (
  select f.*, case when substring(head from 1 for 3) = '\xffd8ff'::bytea then 'JPEG' when substring(head from 1 for 4) = '\x89504e47'::bytea then 'PNG'
      when substring(head from 1 for 4) = '\x52494646'::bytea and substring(head from 9 for 4) = '\x57454250'::bytea then 'WebP' when substring(head from 1 for 4) = '\x25504446'::bytea then 'PDF' end as real,
    (select lower(s.metadata ->> 'mimetype') from storage.objects s where s.bucket_id = 'docs' and s.name = f.f ->> 'path') as stored
  from f
), c as (
  select k.*, case when coalesce(f ->> 'data', '') <> '' then case when real is null then 'خطر' else 'سليم داخل السجل' end
    when stored in ('image/jpeg','image/png','image/webp','application/pdf') and starts_with(f ->> 'path', org_id::text || '/') then 'سليم في المخزن' else 'بلا ملف صالح' end as state
  from k
)
select org as "المنشأة", doc as "نوع المستند", no as "الرقم", f ->> 'name' as "الملف", state as "الحالة", coalesce(real, stored, '-') as "المحتوى الحقيقي",
  coalesce(substring(f ->> 'data' from '^data:([^;,]*)'), f ->> 'type', '-') as "الصيغة المكتوبة", case when demo then 'نعم' else 'لا' end as "تجريبي", case when signed then 'نعم' else 'لا' end as "موقّع", id as "معرّف المستند"
from c
union all
select 'الإجمالي', null, null, count(*) || ' ملف', 'خطر ' || count(*) filter (where state = 'خطر') || ' · داخل السجل ' || count(*) filter (where state = 'سليم داخل السجل') || ' · في المخزن ' || count(*) filter (where state = 'سليم في المخزن')
  || ' · بلا ملف ' || count(*) filter (where state = 'بلا ملف صالح'), null, null, null, null, null from c;
