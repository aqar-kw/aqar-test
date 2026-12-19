-- ============================================================================
-- 0.11.0: رأس الصفحة وتذييلها ومقاس الورق لكل مستند
-- letterhead_a5: صورة ترويسة ثانية لمستندات A5 (الإيصالات والسندات). إن كانت فارغة تُستعمل ترويسة A4.
-- print_cfg: إعدادات الطباعة (الطريقة: صورة/رأس وتذييل مكتوبان/بدون، نصوص الرأس والتذييل، مكان الشعار،
--            رقم الصفحة، ومقاس الورق لكل نوع مستند: A4 / A4 عرضي / A5 عرضي / A5 / حراري 80 و58 مم).
-- يُشغَّل مرة واحدة على قاعدة موجودة، ويدخل تلقائياً في setup.sql.
-- ============================================================================
alter table public.organizations add column if not exists letterhead_a5 text;
alter table public.organizations add column if not exists print_cfg jsonb;

create or replace function public.set_org_letterhead_a5(p_org uuid, p_img text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if private.my_role(p_org) is distinct from 'manager' and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_img is not null and (length(p_img) > 700000 or p_img !~ '^data:image/(png|jpeg|webp);base64,') then raise exception 'invalid image'; end if;
  update public.organizations set letterhead_a5 = p_img where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_letterhead_a5', 'organizations', p_org);
end $$;
revoke execute on function public.set_org_letterhead_a5(uuid, text) from public, anon;
grant execute on function public.set_org_letterhead_a5(uuid, text) to authenticated;

create or replace function public.set_org_print(p_org uuid, p_cfg jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if private.my_role(p_org) is distinct from 'manager' and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_cfg is not null and (jsonb_typeof(p_cfg) <> 'object' or length(p_cfg::text) > 20000) then raise exception 'invalid print settings'; end if;
  update public.organizations set print_cfg = p_cfg where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_print', 'organizations', p_org);
end $$;
revoke execute on function public.set_org_print(uuid, jsonb) from public, anon;
grant execute on function public.set_org_print(uuid, jsonb) to authenticated;
