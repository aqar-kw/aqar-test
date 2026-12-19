-- 0.10.4 (19-12-2026، المراجعة الدورية): سجل العمليات لا يكشف بيانات العملاء لصاحب النظام بلا إذن دعم
-- منذ 0.10.0 يحفظ سجل العمليات (audit_log) نسخة «قبل» و«بعد» من كل سجل في records (أسماء المستأجرين، المبالغ، العقود).
-- وكانت سياسة القراءة تسمح لصاحب النظام بقراءة السجل كله لكل المنشآت، فيرى بياناتهم من السجل دون إذن دعم ساري،
-- وهذا يتجاوز قاعدة 0.10.0 (لا اطلاع على بيانات العميل إلا بإذن، ويُسجَّل الفتح).
-- الآن: مدير المنشأة يقرأ سجل منشأته كما كان. وصاحب النظام يقرأ أحداث الإدارة (الشعار، الترويسة، فتح العميل...)
-- لكل المنشآت، أما أحداث بيانات العقارات (records.*) فلا يقرؤها إلا ما دام لديه إذن دعم ساري لتلك المنشأة.
drop policy if exists audit_read on public.audit_log;
create policy audit_read on public.audit_log for select to authenticated
  using (
    private.my_role(org_id) = 'manager'
    or ((select private.is_super_admin())
        and (table_name is null or table_name not like 'records.%' or private.support_level(org_id) is not null))
  );
