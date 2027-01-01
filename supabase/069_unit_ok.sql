-- 069 (0.116.0، 1-1-2027): تأكيد الحفظ على وحدة تحت الصيانة أو إيجار على وحدة بلا مستأجرها الحالي
-- التطبيق ينبّه ولا يمنع. فإن أكّد المستخدم حُفظ تأكيده على العقد أو السند (unitOk)،
-- وختمه الخادم (الاسم والوقت) وكتبه في سجل التدقيق. التأكيد المسجَّل لا يتغير ولا يُمحى ولا يُكتب مرتين.
-- شغّله في SQL Editor قبل رفع الموقع 0.116.0. لا يغيّر أي سجل، ولا يمنع أي حفظ، وإعادة تشغيله لا تضر.

insert into private.rec_fields(col, path, title, kind, vals, len)
select c, p, t, k, null, n from (values ('leases'), ('txns')) x(c),
  (values ('unitOk','أكمل رغم تنبيه حالة الوحدة','arr',null::int), ('unitOk.id','معرّف التأكيد','text',64), ('unitOk.u','الوحدة وقت التأكيد','id',64),
    ('unitOk.w','سبب التنبيه','text',300), ('unitOk.by','من أكّد','text',120), ('unitOk.byId','معرّف من أكّد','id',64), ('unitOk.at','وقت التأكيد','stamp',null)) f(p,t,k,n)
on conflict (col, path) do nothing;

create or replace function private.rec_unit_log() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare o jsonb := '[]'; e jsonb; res jsonb; st jsonb; n int := 0;
begin
  -- الحفظ (upsert) فوق سجل موجود يُكتب في UPDATE وحده
  if tg_op = 'UPDATE' then
    if new.data -> 'unitOk' is not distinct from old.data -> 'unitOk' then return new; end if;
    if jsonb_typeof(old.data -> 'unitOk') = 'array' then o := old.data -> 'unitOk'; end if;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
  if jsonb_typeof(new.data -> 'unitOk') is distinct from 'array' then
    if o <> '[]' then new.data := jsonb_set(new.data, '{unitOk}', o); else new.data := new.data - 'unitOk'; end if;
    return new;
  end if;
  if private.my_role(new.org_id) is null and private.support_level(new.org_id) is null then return new; end if;
  st := jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'byId', coalesce(auth.uid()::text, ''), 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  res := o;
  for e in select x from jsonb_array_elements(new.data -> 'unitOk') x loop
    continue when jsonb_typeof(e) <> 'object' or coalesce(e ->> 'id', '') = '' or exists (select 1 from jsonb_array_elements(res) y where y ->> 'id' = e ->> 'id');
    n := n + 1; exit when n > 5;
    res := res || jsonb_build_array((e - '{by,byId,at}'::text[]) || st);
    if not new.data ? 'demo' then
      insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'unit_ok', 'records.' || new.col, new.id,
        jsonb_build_object('u', left(e ->> 'u', 64), 'w', left(e ->> 'w', 300), 'no', new.data ->> 'no', 'by', st -> 'by'));
    end if;
  end loop;
  new.data := case when res = '[]' then new.data - 'unitOk' else jsonb_set(new.data, '{unitOk}', res) end;
  return new;
end $$;
revoke execute on function private.rec_unit_log() from public, anon, authenticated;
-- بعد zz_doc_no (046) حتى يُكتب الرقم النهائي
drop trigger if exists zzz_rec_unit on public.records;
create trigger zzz_rec_unit before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col in ('leases', 'txns')) execute function private.rec_unit_log();

select 'تم تطبيق ملف 069 بنجاح' as "النتيجة", (select count(*) from pg_trigger where tgname = 'zzz_rec_unit') = 1 as "سجل التأكيد",
  (select count(*) from private.rec_fields where path like 'unitOk%') = 14 as "الخانات";
