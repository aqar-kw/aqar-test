-- 050 منع تكرار المستورد من Excel (0.70.0، النقطة 13)
-- كان السجل المستورد (imported) خارج منع التكرار في 049. ومنذ 0.70.0 يسأل التطبيق عن كل عقار موجود قبل استيراده ويربط المستأجر المطابق،
-- فصار الخادم يفحص المستورد كغيره: تطابق مؤكد بلا قرار مسجَّل (dupOk) يُرفض بالرمز KT410.
-- يُشغَّل بعد 049 وبعد رفع 0.70.0 على الموقع. لا يعدّل أي سجل، ويتغير فيه شرط واحد من دالة 049. قاعدة التشابه نفسها ومفتاح الإيقاف كما هما.
-- إعادة تشغيله آمنة. والرجوع عنه: تشغيل دالة private.rec_dup_guard من ملف 049.

create or replace function private.rec_dup_guard() returns trigger
language plpgsql volatile security definer set search_path = '' as $$
declare o jsonb; d jsonb := new.data; x record; ok boolean := jsonb_typeof(new.data -> 'dupOk') = 'object' and length(btrim(coalesce(new.data -> 'dupOk' ->> 'reason', ''))) >= 3; k text; st jsonb;
begin
  -- الحفظ (upsert) فوق سجل موجود يُفحص في UPDATE. والملغى والتجريبي خارج الفحص، والمستورد يُفحص منذ 050، ومن ليس من المنشأة ترفضه سياسة الكتابة
  if jsonb_typeof(d) is distinct from 'object' then return new; end if;
  if tg_op = 'UPDATE' then o := old.data;
  elsif exists (select 1 from public.records r where r.org_id = new.org_id and r.col = new.col and r.id = new.id) then return new; end if;
  if private.my_role(new.org_id) is null and private.support_level(new.org_id) is null then return new; end if;
  -- القرار يختمه الخادم باسم صاحبه ووقته، ولا يتغير إلا بقرار جديد
  if d ? 'dupOk' then
    if not ok then new.data := d - 'dupOk'; d := new.data;
    elsif o is null or (o -> 'dupOk') is distinct from (d -> 'dupOk') then
      st := jsonb_build_object('by', coalesce((select left(btrim(p.full_name), 120) from public.profiles p where p.id = auth.uid()), ''), 'byId', coalesce(auth.uid()::text, ''), 'at', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
      if o is null or (o -> 'dupOk' -> 'of', o -> 'dupOk' -> 'reason') is distinct from (d -> 'dupOk' -> 'of', d -> 'dupOk' -> 'reason') then
        if not d ? 'demo' then
          new.data := jsonb_set(d, '{dupOk}', (d -> 'dupOk') || st); d := new.data;
          insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'dup_ok', 'records.' || new.col, new.id,
            jsonb_build_object('name', private.arch_name(new.org_id, new.col, d), 'reason', d -> 'dupOk' -> 'reason', 'of', d -> 'dupOk' -> 'of', 'by', st -> 'by'));
        end if;
      else new.data := jsonb_set(d, '{dupOk}', o -> 'dupOk'); d := new.data; end if;
    end if;
  end if;
  if private.is_void(d) or d ? 'demo' or (new.col = 'props' and coalesce(d -> 'moved', 'null') <> 'null') then return new; end if;
  -- تعديل لا يمس ما تُبنى عليه المطابقة لا يُفحص
  if o is not null and not private.is_void(o) and (case new.col when 'tenants' then (d ->> 'name', d ->> 'phone', d ->> 'civil') is not distinct from (o ->> 'name', o ->> 'phone', o ->> 'civil')
      else (d ->> 'name', d ->> 'area', d ->> 'paci') is not distinct from (o ->> 'name', o ->> 'area', o ->> 'paci') end) then return new; end if;
  if o is not null and private.is_void(o) then return new; end if; -- استرجاع من المؤرشفات
  -- جهازان يسجّلان الشخص نفسه في اللحظة نفسها: الثاني ينتظر الأول ثم يراه
  perform pg_advisory_xact_lock(hashtextextended('dup/' || new.org_id::text, 0));
  if new.col = 'tenants' then d := private.ten_full(new.org_id, new.id, d); end if;
  for x in select s.id, s.why, s.data, private.sim_seen(new.org_id, new.col, s.id, s.data) as seen from private.sim_find(new.org_id, new.col, new.id, d) s where s.lvl = 3 loop
    continue when ok and jsonb_typeof(d -> 'dupOk' -> 'of') = 'array' and (d -> 'dupOk' -> 'of' ? x.id or (not x.seen and d -> 'dupOk' -> 'of' ? '?'));
    if not (select g.on_ from private.dup_guard g) then
      insert into public.audit_log(org_id, user_id, action, table_name, row_key, after) values (new.org_id, auth.uid(), 'dup_seen', 'records.' || new.col, new.id, jsonb_build_object('of', x.id, 'why', to_jsonb(x.why)));
      return new;
    end if;
    raise exception '%', case when new.col = 'props' then 'العقار مسجَّل من قبل' else 'المستأجر مسجَّل من قبل' end || case when x.seen then ' باسم «' || coalesce(x.data ->> 'name', '') || '»' else ' خارج نطاق عقاراتك' end || '. استخدم الموجود، أو أنشئه بقرار وسبب مكتوب'
      using errcode = 'KT410', detail = jsonb_build_object('id', case when x.seen then x.id end, 'why', to_jsonb(x.why))::text;
  end loop;
  return new;
end $$;
revoke execute on function private.rec_dup_guard() from public, anon, authenticated;

select case when position('''imported''' in pg_get_functiondef('private.rec_dup_guard()'::regprocedure)) = 0
         and exists (select 1 from pg_trigger where tgrelid = 'public.records'::regclass and tgname = 'a6_rec_dup' and tgenabled <> 'D')
       then 'نجح: 050 مطبّق، والمستورد يُفحص كغيره' else 'لم يكتمل: شغّل 049 أولاً ثم أعد هذا الملف' end as "النتيجة",
  case when (select g.on_ from private.dup_guard g) then 'مفعَّل' else 'تسجيل فقط' end as "منع المكرر";
