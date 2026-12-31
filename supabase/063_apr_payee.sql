-- 063 (0.101.2، 31-12-2026): سند الصرف المعتمد يذهب إلى المستفيد المذكور في الطلب نفسه
-- كان السند يُطابَق مع طلبه بالمبلغ والمورد والتصنيف والعقار، ولا يُقارن اسم المستفيد،
-- فيمكن (بطلب مباشر للقاعدة، لا من الشاشة) اعتماد صرف لشخص ثم تسجيل سنده باسم غيره.
-- شغّله في SQL Editor بعد 062. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

create or replace function private.spend_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare nw jsonb := new.data; od jsonb; lim numeric; a numeric; q jsonb; k text;
begin
  if jsonb_typeof(nw) is distinct from 'object' or nw->>'kind' is distinct from 'out' or coalesce(nw->>'void', '') not in ('', 'false') then return new; end if;
  if tg_op = 'UPDATE' then
    od := old.data;
    -- لا يُفحص إلا ما يغيّر الحساب: المبلغ والنوع والتصنيف والمورد والمستفيد والتاريخ والاعتماد وإرجاع الملغى
    if (select bool_and(nw->>f is not distinct from od->>f) from unnest('{kind,amount,cat,vendorId,payee,date,leaseId,apr,void}'::text[]) f) then return new; end if;
    if od ? 'demo' then return new; end if;
  elsif private.demo_new(new.org_id, nw) or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new;
  end if;
  a := coalesce(private.push_num(nw->>'amount'), 0);
  k := coalesce(nw->>'apr', '');
  if k <> '' then
    select r.data into q from public.records r where r.org_id = new.org_id and r.col = 'apr' and r.id = k;
    if q is null or q->>'status' <> 'approved' or private.push_num(q->>'amount') <> a or coalesce(q->>'vendorId', '') <> coalesce(nw->>'vendorId', '')
       or q->>'cat' is distinct from nw->>'cat' or q->>'propId' is distinct from nw->>'propId'
       or btrim(coalesce(q->>'payee', '')) <> btrim(coalesce(nw->>'payee', '')) then
      raise exception 'سند الصرف لا يطابق طلباً معتمداً' using errcode = '23514', detail = 'state'; end if;
    return new;
  end if;
  if tg_op = 'UPDATE' and coalesce(od->>'apr', '') <> '' then raise exception 'سند معتمد لا يُفصل عن طلبه' using errcode = '23514', detail = 'state'; end if;
  select o.apr_limit into lim from public.organizations o where o.id = new.org_id;
  if lim is null then return new; end if;
  -- رد المبالغ للمستأجر على عقده ليس مصروفاً
  if nw->>'cat' in ('رد تأمين','رد عربون','رد مدفوع مقدماً') and exists (select 1 from public.records l where l.org_id = new.org_id and l.col = 'leases' and l.id = nw->>'leaseId') then return new; end if;
  if coalesce(nw->>'vendorId', '') = '' and nw->>'cat' is distinct from 'عمولة' then
    raise exception 'مع تشغيل حد الاعتماد يُختار المورد من السجل. حدّث الصفحة' using errcode = '23514', detail = 'state'; end if;
  perform pg_advisory_xact_lock(hashtextextended('spend:' || new.org_id::text || ':' || coalesce(nullif(nw->>'vendorId', ''), nw->>'payee', ''), 0));
  if a + private.apr_day(new.org_id, nw->>'vendorId', nw->>'payee', nw->>'date', new.id) > lim then
    raise exception 'المبلغ (مع ما سُجل لهذا المورد اليوم) فوق حد الاعتماد: يلزم طلب اعتماد' using errcode = '23514', detail = 'state'; end if;
  return new;
end $$;
revoke execute on function private.spend_guard() from public, anon, authenticated;

select 'تم تطبيق ملف 063 بنجاح' as "النتيجة",
  position('q->>''payee''' in pg_get_functiondef('private.spend_guard()'::regprocedure)) > 0 as "مطابقة المستفيد";
