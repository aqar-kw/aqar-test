-- 051 (0.71.0، 28-12-2026): سجل «الحفظ كما هو» للمبلغ الغريب
-- التطبيق يحذّر من المبلغ البعيد عن المعتاد ولا يمنعه (assets/odd.js). فإن اختار المستخدم «الحفظ كما هو» حُفظ القرار في السجل نفسه (oddOk)،
-- وكتبه الخادم في سجل التدقيق: من حفظ، ومتى، والمبلغ، والمعتاد وقتها.
-- الاسم والوقت يختمهما الخادم، والقرار المسجَّل لا يتغير ولا يُكتب مرتين. والبيانات التجريبية لا تُكتب في السجل.
-- شغّله في SQL Editor بعد 049 وقبل رفع الموقع 0.71.0 (لا يشترط 050). لا يغيّر أي سجل، ولا يمنع أي حفظ، وإعادة تشغيله لا تضر.

insert into private.rec_fields(col, path, title, kind, vals, lo, hi, len)
  select c, x.p, x.t, x.k, x.v, x.lo, x.hi, x.l from unnest(array['units','leases','txns','maint']) c, (values
    ('oddOk', 'مبلغ حُفظ رغم التحذير', 'arr', null::text[], null::numeric, null::numeric, null::int),
    ('oddOk.id', 'معرّف القرار', 'text', null, null, null, 64), ('oddOk.k', 'خانة المبلغ', 'text', null, null, null, 40), ('oddOk.t', 'اسم الخانة', 'text', null, null, null, 120),
    ('oddOk.a', 'المبلغ المحفوظ', 'num', null, 0, 1000000000, null), ('oddOk.d', 'أقل أو أعلى', 'text', '{low,high}', null, null, null),
    ('oddOk.u', 'المعتاد وقتها', 'text', null, null, null, 500), ('oddOk.n', 'عدد الوحدات', 'num', null, 1, 100000, null),
    ('oddOk.by', 'حفظه', 'text', null, null, null, 120), ('oddOk.byId', 'معرّف من حفظه', 'id', null, null, null, 64), ('oddOk.at', 'وقت الحفظ', 'stamp', null, null, null, null)) x(p, t, k, v, lo, hi, l)
on conflict (col, path) do nothing;

create or replace function private.rec_odd_log() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare o jsonb := '[]'; e jsonb; s jsonb; res jsonb := '[]'; st jsonb; nm text; n int := 0;
begin
  -- الحفظ (upsert) فوق سجل موجود يُكتب في UPDATE وحده. ومن ليس من المنشأة ترفضه سياسة الكتابة
  if tg_op = 'UPDATE' then
    if new.data -> 'oddOk' is not distinct from old.data -> 'oddOk' then return new; end if;
    if jsonb_typeof(old.data -> 'oddOk') = 'array' then o := old.data -> 'oddOk'; end if;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
  if jsonb_typeof(new.data -> 'oddOk') is distinct from 'array' then
    -- القرار المسجَّل لا يُمحى بحفظ لاحق
    if o <> '[]' then new.data := jsonb_set(new.data, '{oddOk}', o); elsif new.data ? 'oddOk' then new.data := new.data - 'oddOk'; end if;
    return new;
  end if;
  if private.my_role(new.org_id) is null and private.support_level(new.org_id) is null then return new; end if;
  st := jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'byId', coalesce(auth.uid()::text, ''), 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
  nm := case new.col when 'txns' then case when new.data ->> 'kind' = 'out' then 'سند صرف ' else 'سند قبض ' end || coalesce(new.data ->> 'no', '')
    when 'maint' then 'طلب صيانة ' || coalesce(new.data ->> 'no', '') else private.arch_name(new.org_id, new.col, new.data) end;
  res := o;
  for e in select x from jsonb_array_elements(new.data -> 'oddOk') x loop
    continue when jsonb_typeof(e) <> 'object' or jsonb_typeof(e -> 'a') is distinct from 'number';
    -- المسجَّل من قبل يُعرف بمعرّفه، فلا يُكتب مرتين
    if coalesce(e ->> 'id', '') = '' or exists (select 1 from jsonb_array_elements(res) y where y ->> 'id' = e ->> 'id') then continue; end if;
    n := n + 1; exit when n > 10; -- نموذج واحد لا يحمل أكثر من ذلك
    s := (e - '{by,byId,at}'::text[]) || st; res := res || jsonb_build_array(s);
    if not new.data ? 'demo' then
      insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'odd_ok', 'records.' || new.col, new.id,
        jsonb_build_object('name', btrim(nm), 't', left(e ->> 't', 120), 'k', left(e ->> 'k', 40), 'a', e -> 'a', 'd', e -> 'd', 'u', left(e ->> 'u', 500), 'n', e -> 'n', 'by', st -> 'by'));
    end if;
  end loop;
  new.data := jsonb_set(new.data, '{oddOk}', res);
  return new;
end $$;
revoke execute on function private.rec_odd_log() from public, anon, authenticated;
-- بعد zz_doc_no (046) حتى يُكتب رقم السند النهائي
drop trigger if exists zzz_rec_odd on public.records;
create trigger zzz_rec_odd before insert or update on public.records for each row
  when (current_user = 'authenticated' and new.col in ('units','leases','txns','maint')) execute function private.rec_odd_log();

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 051 بنجاح' as "النتيجة", (select count(*) from pg_trigger where tgname = 'zzz_rec_odd') = 1 as "سجل المبالغ",
  (select count(*) from private.rec_fields where path like 'oddOk%') = 44 as "الخانات";
