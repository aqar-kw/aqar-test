-- 053 (0.81.0، 29-12-2026): طبيعة ملكية الشاليه، وقرار «أكمل رغم التنبيه» لشاليه أملاك الدولة (البند 183)
-- التطبيق ينبّه قبل الحجز أو التأجير ولا يمنعه. فإن أكمل المستخدم حُفظ قراره على العقد أو الحجز (landOk)،
-- وختمه الخادم (الاسم والوقت) وكتبه في سجل التدقيق. القرار المسجَّل لا يتغير ولا يُمحى ولا يُكتب مرتين.
-- شغّله في SQL Editor قبل رفع الموقع 0.81.0 (لا يشترط 052). لا يغيّر أي سجل، ولا يمنع أي حفظ، وإعادة تشغيله لا تضر.

insert into private.rec_fields(col, path, title, kind, vals, len) values
  ('units','land','طبيعة الملكية','text','{"ملك خاص","أملاك دولة"}',null),
  ('leases','landOk','أكمل رغم تنبيه أملاك الدولة','arr',null,null), ('leases','landOk.id','معرّف القرار','text',null,64),
  ('leases','landOk.u','الوحدة وقت القرار','id',null,64), ('leases','landOk.s','من تاريخ','date',null,null), ('leases','landOk.e','إلى تاريخ','date',null,null),
  ('leases','landOk.by','من أكمل','text',null,120), ('leases','landOk.byId','معرّف من أكمل','id',null,64), ('leases','landOk.at','وقت القرار','stamp',null,null)
on conflict (col, path) do nothing;

create or replace function private.rec_land_log() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare o jsonb := '[]'; e jsonb; s jsonb; res jsonb; st jsonb; n int := 0;
begin
  -- الحفظ (upsert) فوق سجل موجود يُكتب في UPDATE وحده
  if tg_op = 'UPDATE' then
    if new.data -> 'landOk' is not distinct from old.data -> 'landOk' then return new; end if;
    if jsonb_typeof(old.data -> 'landOk') = 'array' then o := old.data -> 'landOk'; end if;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
  if jsonb_typeof(new.data -> 'landOk') is distinct from 'array' then
    if o <> '[]' then new.data := jsonb_set(new.data, '{landOk}', o); else new.data := new.data - 'landOk'; end if;
    return new;
  end if;
  if private.my_role(new.org_id) is null and private.support_level(new.org_id) is null then return new; end if;
  st := jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'byId', coalesce(auth.uid()::text, ''), 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  res := o;
  for e in select x from jsonb_array_elements(new.data -> 'landOk') x loop
    continue when jsonb_typeof(e) <> 'object' or coalesce(e ->> 'id', '') = '' or exists (select 1 from jsonb_array_elements(res) y where y ->> 'id' = e ->> 'id');
    n := n + 1; exit when n > 5;
    s := (e - '{by,byId,at}'::text[]) || st; res := res || jsonb_build_array(s);
    if not new.data ? 'demo' then
      insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'land_ok', 'records.leases', new.id,
        jsonb_build_object('name', btrim(private.arch_name(new.org_id, new.col, new.data)), 'u', left(e ->> 'u', 64), 's', left(e ->> 's', 10), 'e', left(e ->> 'e', 10), 'by', st -> 'by'));
    end if;
  end loop;
  new.data := case when res = '[]' then new.data - 'landOk' else jsonb_set(new.data, '{landOk}', res) end;
  return new;
end $$;
revoke execute on function private.rec_land_log() from public, anon, authenticated;
-- بعد zz_doc_no (046) حتى يُكتب رقم العقد النهائي
drop trigger if exists zzz_rec_land on public.records;
create trigger zzz_rec_land before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col = 'leases') execute function private.rec_land_log();

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر وفيه t مرتين. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 053 بنجاح' as "النتيجة", (select count(*) from pg_trigger where tgname = 'zzz_rec_land') = 1 as "سجل القرارات",
  (select count(*) from private.rec_fields where path = 'land' or path like 'landOk%') = 9 as "الخانات";
