-- 0.14.5 (23-12-2026): بنود المراجعة الشاملة S1 وS2 وD3
-- S1) فتح منشأة جديدة لصاحب النظام فقط (دالة الخادم accounts). كانت create_org متاحة لأي حساب مسجّل.
-- S2) السند المالي: بعد يوم تسجيله لا يتغير مبلغه ولا تاريخه ولا رقمه ولا أطرافه ولا إلغاؤه إلا من المدير
--     (أو صاحب النظام بإذن دعم للتعديل). كانت القاعدة في المتصفح وحده.
-- D3) لا عقدان ولا حجزان متداخلان على الوحدة نفسها، ولا على الشقة الأم مع وحداتها، ولو من جهازين معاً.

revoke execute on function public.create_org(text, text) from public, anon, authenticated;

-- هل سُجّل السند اليوم (بتوقيت الكويت)؟ التاريخ غير المفهوم يُعد قديماً
create or replace function private.txn_today(d jsonb) returns boolean
language plpgsql stable set search_path = '' as $$
declare v text := coalesce(nullif(d->>'at', ''), d->>'date'); t date := (now() at time zone 'Asia/Kuwait')::date;
begin
  if v is null then return false; end if;
  if length(v) <= 10 then return v = t::text; end if;
  return (v::timestamptz at time zone 'Asia/Kuwait')::date = t;
exception when others then return false;
end $$;

create or replace function private.rec_guard_update() returns trigger
language plpgsql security definer set search_path = '' as $$
declare k text;
begin
  -- لا يُوسم سجل حقيقي «تجريبياً» ليُحذف
  if new.data ? 'demo' and not old.data ? 'demo' then
    raise exception 'cannot mark a real record as demo' using errcode = '42501';
  end if;
  if new.col = 'txns' and auth.uid() is not null and new.data is distinct from old.data
     and not private.txn_today(old.data)
     and coalesce(private.my_role(new.org_id) = 'manager', false) is not true
     and coalesce(private.support_level(new.org_id) in ('edit','full'), false) is not true then
    foreach k in array array['amount','date','no','kind','cat','propId','unitId','leaseId','tenantId','payee','ck','by','byId','at','void'] loop
      if (new.data->k) is distinct from (old.data->k) then
        raise exception 'receipt is locked: manager only' using errcode = '42501';
      end if;
    end loop;
  end if;
  if new.col = 'txns' and auth.uid() is not null and not old.data ? 'demo' and (new.data->'at') is distinct from (old.data->'at') then
    raise exception 'receipt time cannot change' using errcode = '42501';
  end if;
  if new.col <> 'docs' then return new; end if;
  if old.data ? 'signed' and ((new.data->'signed') is distinct from (old.data->'signed')
      or (new.data->'files') is distinct from (old.data->'files') or (new.data->'snap') is distinct from coalesce(old.data->'snap', new.data->'snap')) then
    raise exception 'signed document is locked' using errcode = '42501';
  end if;
  if not coalesce(new.data->'log', '[]'::jsonb) @> coalesce(old.data->'log', '[]'::jsonb) then
    raise exception 'audit log cannot be reduced' using errcode = '42501';
  end if;
  if ((new.data->'void') is distinct from (old.data->'void') or (new.data->'arch') is distinct from (old.data->'arch') or (new.data->'next') is distinct from (old.data->'next'))
     and coalesce(private.my_role(new.org_id) = 'manager', false) is not true
     and coalesce(private.support_level(new.org_id) in ('edit','full'), false) is not true then
    raise exception 'manager only' using errcode = '42501';
  end if;
  return new;
end $$;

create index if not exists records_lease_unit on public.records (org_id, (data->>'unitId')) where col = 'leases';

-- العقد القائم: غير ملغى ولا مؤرشف، وحجزه غير ملغى
create or replace function private.lease_live(d jsonb) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(d->'void', 'null'::jsonb) = 'null'::jsonb and coalesce(d->'bk'->'cancel', 'null'::jsonb) = 'null'::jsonb
$$;

create or replace function private.lease_no_overlap() returns trigger
language plpgsql security definer set search_path = '' as $$
declare u text := new.data->>'unitId'; s text := coalesce(new.data->>'start', ''); e text := coalesce(nullif(new.data->>'end', ''), '9999');
  ud jsonb; root text; us text[];
begin
  if coalesce(u, '') = '' or not private.lease_live(new.data) then return new; end if;
  if tg_op = 'INSERT' then
    -- البيانات التجريبية تُحمَّل دفعة واحدة جاهزة. والسجل الموجود (upsert) يُفحص في UPDATE
    if new.data ? 'demo' or exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id = new.id) then return new; end if;
  -- تعديل لا يغيّر الوحدة ولا يوسّع المدة (مثل الإخلاء) لا يحتاج فحصاً
  elsif private.lease_live(old.data) and old.data->>'unitId' = u and s >= coalesce(old.data->>'start', '')
        and e <= coalesce(nullif(old.data->>'end', ''), '9999') then return new;
  end if;
  select r.data into ud from public.records r where r.org_id = new.org_id and r.col = 'units' and r.id = u;
  root := coalesce(nullif(ud->>'parentId', ''), u);
  -- قفل على الشقة كلها حتى ينتهي الحفظ: الجهاز الثاني ينتظر ثم يرى عقد الأول
  perform pg_advisory_xact_lock(hashtextextended(new.org_id::text || '/' || root, 0));
  us := array[u];
  if root <> u then us := us || root; end if;
  if coalesce((ud->>'split')::boolean, false) then
    select us || coalesce(array_agg(r.id), '{}') into us from public.records r
    where r.org_id = new.org_id and r.col = 'units' and r.data->>'parentId' = u and coalesce(r.data->>'retired', '') in ('', 'false', '0');
  end if;
  if exists (select 1 from public.records r where r.org_id = new.org_id and r.col = 'leases' and r.id <> new.id
      and r.data->>'unitId' = any(us) and private.lease_live(r.data)
      and coalesce(r.data->>'start', '') <= e and coalesce(nullif(r.data->>'end', ''), '9999') >= s) then
    raise exception 'lease overlap on unit' using errcode = '23P01';
  end if;
  return new;
end $$;
drop trigger if exists lease_no_overlap on public.records;
create trigger lease_no_overlap before insert or update on public.records
  for each row when (new.col = 'leases') execute function private.lease_no_overlap();
