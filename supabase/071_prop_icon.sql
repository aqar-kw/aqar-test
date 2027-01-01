-- 071: رمز العقار من قائمة ثابتة (يظهر مكان رسمة المبنى حين لا شعار). يمكن تشغيله أكثر من مرة
insert into private.rec_fields(col, path, title, kind, req, vals, len) values
  ('props', 'icon', 'رمز العقار', 'text', false, '{house,villa,flats,tower,cmp,shop,mall,store,ind,craft,farm,chalet,palm,park}', 10)
on conflict (col, path) do update set title = excluded.title, kind = excluded.kind, vals = excluded.vals, len = excluded.len;
