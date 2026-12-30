-- 061 (0.93.0، 30-12-2026): كشف المالك الشهري (النقطة 25)
-- 1) جدول owner_statements: نسخة مؤرشفة من كشف كل مالك لكل شهر. تُضاف فقط: لا تعديل ولا حذف، وإعادة الإصدار نسخة جديدة بسبب.
-- 2) دالة owner_statement_issue: الإصدار للمدير وحده، ويُكتب في سجل التدقيق.
-- 3) نسبة عمولة المكتب print_cfg.own لا يغيّرها غير المدير.
-- شغّله في SQL Editor بعد 060. لا يغيّر أي سجل ولا أي مبلغ، وإعادة تشغيله لا تضر.
-- الصقه كله وشغّله مرة واحدة: إن فشل سطر لا يتغير شيء.

create table if not exists public.owner_statements (
  org_id uuid not null references public.organizations(id) on delete cascade,
  id text not null check (id ~ '^[A-Za-z0-9-]{4,64}$'),
  owner_key text not null check (length(owner_key) <= 200),
  owner_name text not null check (length(owner_name) between 1 and 200),
  month text not null check (month ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'),
  ver int not null check (ver between 1 and 1000),
  reason text not null default '' check (length(reason) <= 500),
  data jsonb not null check (jsonb_typeof(data) = 'object' and length(data::text) <= 1000000),
  by_id uuid,
  by_name text not null default '',
  at timestamptz not null default now(),
  primary key (org_id, id),
  unique (org_id, owner_key, month, ver)
);
alter table public.owner_statements enable row level security;
revoke all on public.owner_statements from public, anon, authenticated;
grant select on public.owner_statements to authenticated;

-- يقرأها من يرى كل العقارات: المدير، والمحاسب والمشاهد غير المحدَّدين بعقارات
drop policy if exists ownst_select on public.owner_statements;
create policy ownst_select on public.owner_statements for select to authenticated using (
  org_id = any ((select private.read_all_orgs())::uuid[])
  or org_id = any ((select private.wide_orgs('{accountant,viewer}'))::uuid[])
);

create or replace function public.owner_statement_issue(p_org uuid, p_id text, p_key text, p_owner text, p_month text, p_ver int, p_data jsonb, p_reason text) returns int
language plpgsql security definer set search_path = '' as $$
declare v int; r text := btrim(coalesce(p_reason, ''));
begin
  if not (private.org_writable(p_org) and (coalesce(private.my_role(p_org), '') = 'manager' or coalesce(private.support_level(p_org) in ('edit','full'), false))) then
    raise exception 'كشف المالك يصدره المدير فقط' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('ownst:' || p_org::text || ':' || coalesce(p_key, '') || ':' || coalesce(p_month, ''), 0));
  -- الإرسال المعاد بعد ضياع رد الخادم
  select s.ver into v from public.owner_statements s where s.org_id = p_org and s.id = p_id;
  if v is not null then return v; end if;
  select coalesce(max(s.ver), 0) + 1 into v from public.owner_statements s where s.org_id = p_org and s.owner_key = p_key and s.month = p_month;
  if p_ver is distinct from v then raise exception 'صدرت نسخة أخرى من جهاز آخر. حدّث الصفحة ثم أعد المحاولة' using errcode = '40001'; end if;
  if v > 1 and r = '' then raise exception 'اكتب سبب إعادة الإصدار' using errcode = '22023'; end if;
  insert into public.owner_statements(org_id, id, owner_key, owner_name, month, ver, reason, data, by_id, by_name)
    values (p_org, p_id, p_key, p_owner, p_month, v, r, p_data, auth.uid(), coalesce((select full_name from public.profiles where id = auth.uid()), ''));
  insert into public.audit_log(org_id, user_id, action, table_name) values (p_org, auth.uid(), case when v > 1 then 'owner_statement_reissue' else 'owner_statement_issue' end, 'owner_statements');
  return v;
end $$;
revoke execute on function public.owner_statement_issue(uuid, text, text, text, text, int, jsonb, text) from public, anon;
grant execute on function public.owner_statement_issue(uuid, text, text, text, text, int, jsonb, text) to authenticated;

-- نسبة العمولة (print_cfg.own) ورسوم الارتجاع (chqFee) لا يغيّرهما غير المدير، وغرامة التأخير من دالتها. وباقي الإعدادات كما كانت
create or replace function public.set_org_print(p_org uuid, p_cfg jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare boss boolean := coalesce(private.my_role(p_org), '') = 'manager' or coalesce(private.support_level(p_org) in ('edit','full'), false);
begin
  if not private.can_op(p_org, 'settings.edit') and not private.is_super_admin() then raise exception 'not allowed'; end if;
  if p_cfg is not null and (jsonb_typeof(p_cfg) <> 'object' or length(p_cfg::text) > 20000) then raise exception 'invalid print settings'; end if;
  update public.organizations set print_cfg = nullif(
      (coalesce(p_cfg, '{}') - 'fee' - case when boss then '' else 'chqFee' end - case when boss then '' else 'own' end)
      || case when print_cfg ? 'fee' then jsonb_build_object('fee', print_cfg -> 'fee') else '{}' end
      || case when not boss and print_cfg ? 'chqFee' then jsonb_build_object('chqFee', print_cfg -> 'chqFee') else '{}' end
      || case when not boss and print_cfg ? 'own' then jsonb_build_object('own', print_cfg -> 'own') else '{}' end, '{}')
    where id = p_org;
  insert into public.audit_log(org_id, user_id, action, table_name, row_id) values (p_org, auth.uid(), 'set_print', 'organizations', p_org);
end $$;

select 'تم تطبيق ملف 061 بنجاح' as "النتيجة",
  (select relrowsecurity from pg_class where oid = 'public.owner_statements'::regclass) as "rls_ok",
  not has_table_privilege('authenticated', 'public.owner_statements', 'insert') and not has_table_privilege('authenticated', 'public.owner_statements', 'update') and not has_table_privilege('authenticated', 'public.owner_statements', 'delete') as "append_only_ok";
