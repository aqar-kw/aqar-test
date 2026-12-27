-- سجل عضويات المنشآت (0.63.0): قراءة فقط، لا يغيّر شيئاً. يُشغَّل من محرر SQL.
-- آخر 50 تغييراً: من غيّر، ومن المعنيّ، ومن أي دور وحالة إلى أي دور وحالة. «من محرر SQL أو الخادم» = بلا مستخدم داخل من الموقع.
select to_char(a.at at time zone 'Asia/Kuwait', 'DD-MM-YYYY HH24:MI') as "الوقت (الكويت)", o.name as "المنشأة",
  coalesce(b.full_name, 'من محرر SQL أو الخادم') as "من غيّر", coalesce(w.full_name, x.r ->> 'user_id') as "من المعنيّ",
  case a.action when 'insert' then 'إضافة' when 'delete' then 'إزالة' else
    case when a.before ->> 'active' = 'true' and a.after ->> 'active' = 'false' then 'إيقاف'
         when a.before ->> 'active' = 'false' and a.after ->> 'active' = 'true' then 'تفعيل'
         when a.before ->> 'role' is distinct from a.after ->> 'role' then 'تغيير الدور' else 'تغيير العقارات' end end as "العملية",
  coalesce(r0.t, '-') as "من دور", coalesce(r1.t, '-') as "إلى دور"
from public.audit_log a
cross join lateral (select coalesce(a.after, a.before) as r) x
left join public.organizations o on o.id = a.org_id
left join public.profiles b on b.id = a.user_id
left join public.profiles w on w.id::text = x.r ->> 'user_id'
left join (values ('manager','مدير'),('accountant','محاسب'),('maint','صيانة'),('guard','حارس أو مندوب'),('viewer','مشاهد')) r0(k, t) on r0.k = a.before ->> 'role'
left join (values ('manager','مدير'),('accountant','محاسب'),('maint','صيانة'),('guard','حارس أو مندوب'),('viewer','مشاهد')) r1(k, t) on r1.k = a.after ->> 'role'
where a.table_name = 'memberships' and a.action in ('insert','update','delete')
order by a.id desc limit 50;
