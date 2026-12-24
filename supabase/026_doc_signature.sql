-- 0.34.0 (24-12-2026): توقيع من سجّل السند أو الحجز، ليُطبع في خانته
-- يحتاج 025_account.sql الذي ينشئ public.account_private (التوقيع لصاحبه وحده). بدونه تعيد الدالة null ولا يتعطل شيء.
-- من سجّل السند يُؤخذ من سجل العمليات (يكتبه الخادم)، لا مما أرسله المتصفح، ويجب أن يتفقا.
-- إن عدّل شخص آخر مبلغ السند أو تاريخه أو صاحبه بعد تسجيله فلا يُعاد التوقيع: لا يوقّع أحد على ما لم يكتبه.
-- لا يغيّر الملف أي بيانات، ويمكن تشغيله أكثر من مرة.

create index if not exists audit_rec_row on public.audit_log (org_id, table_name, row_key) where row_key is not null;

-- ما يعنيه التوقيع في السند والحجز. تغيّر غيره (ملاحظة، صورة، عدد مرات الطباعة) لا يسقط التوقيع
create or replace function private.sign_core(d jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_array(d->'kind', d->'amount', d->'date', d->'cat', d->'payee', d->'payer', d->'tenantId', d->'leaseId', d->'unitId', d->'propId', d->'no',
    d->'rent', d->'deposit', d->'start', d->'end', d->'bk'->'cancel')
$$;

create or replace function public.doc_signature(p_org uuid, p_col text, p_id text) returns text
language plpgsql stable security definer set search_path = '' as $$
declare r record; who uuid; s text;
begin
  if auth.uid() is null or p_col not in ('txns', 'leases') or to_regclass('public.account_private') is null then return null; end if;
  -- أعضاء المنشأة الذين يقرؤون السجل نفسه. إذن الدعم الفني لا يكفي
  if (private.my_membership(p_org)).id is null then return null; end if;
  select x.data, x.prop_id into r from public.records x where x.org_id = p_org and x.col = p_col and x.id = p_id;
  if not found or not private.rec_read(p_org, p_col, r.prop_id) then return null; end if;
  -- العقد يوقّعه المؤجر بيده. الحجز وحده من جدول العقود
  if p_col = 'leases' and jsonb_typeof(r.data->'bk') is distinct from 'object' then return null; end if;
  select a.user_id into who from public.audit_log a
    where a.org_id = p_org and a.table_name = 'records.' || p_col and a.row_key = p_id and a.action = 'insert' order by a.id desc limit 1;
  if who is null or who::text is distinct from coalesce(r.data->>'byId', r.data->'created'->>'byId') then return null; end if;
  if not exists (select 1 from public.memberships m where m.org_id = p_org and m.user_id = who) then return null; end if;
  if exists (select 1 from public.audit_log a where a.org_id = p_org and a.table_name = 'records.' || p_col and a.row_key = p_id and a.action = 'update'
    and a.user_id is distinct from who and private.sign_core(a.before) is distinct from private.sign_core(a.after)) then return null; end if;
  execute 'select signature from public.account_private where user_id = $1' into s using who;
  return s;
end $$;
revoke execute on function public.doc_signature(uuid, text, text) from public, anon;
grant execute on function public.doc_signature(uuid, text, text) to authenticated;
