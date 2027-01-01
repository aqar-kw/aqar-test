-- 070: لون العقار وشعاره. خانتان جديدتان للعقار، والشعار صورة مضمّنة صغيرة فقط. يمكن تشغيله أكثر من مرة
insert into private.rec_fields(col, path, title, kind, req, vals, len) values
  ('props', 'color', 'لون العقار', 'text', false, '{navy,brown,olive,pink,indigo,coal}', 10),
  ('props', 'logo', 'شعار العقار', 'text', false, null, 12000)
on conflict (col, path) do update set title = excluded.title, kind = excluded.kind, vals = excluded.vals, len = excluded.len;
update private.rec_sizes set max_bytes = 32768 where col = 'props';

alter table public.records drop constraint if exists records_prop_logo_check;
alter table public.records add constraint records_prop_logo_check check (
  col <> 'props' or coalesce(data ->> 'logo', '') = '' or data ->> 'logo' ~ '^data:image/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$'
);
