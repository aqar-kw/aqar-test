-- فحص فرض المخطط على القاعدة الفعلية من محرر SQL. لا يحفظ شيئاً: كل محاولة تُلغى فور معرفة نتيجتها.
-- يكتب بدور المتصفح نفسه (authenticated) وبحساب أحد مديري المنشأة، كما لو أُرسل الطلب من API مباشرة.
create temp table if not exists enf_check (n int, "المحاولة" text, "المتوقع" text, "النتيجة" text, "التفصيل" text);
truncate enf_check;
do $$
declare
  o uuid; u uuid; ls jsonb; tx jsonb; t record; msg text; got jsonb;
begin
  select m.org_id, m.user_id into o, u from public.memberships m
    where m.role = 'manager' and m.active and exists (select 1 from public.records r where r.org_id = m.org_id and r.col = 'leases') limit 1;
  select data - 'demo' into ls from public.records l where org_id = o and col = 'leases' and exists (select 1 from public.records d
    where d.org_id = o and d.col = 'docs' and d.data ->> 'ref' = l.id and d.data ->> 'src' = 'l' and jsonb_typeof(d.data -> 'signed') = 'object' and not d.data ? 'next') limit 1;
  select jsonb_build_object('kind', 'out', 'cat', 'صيانة', 'date', to_char(now(), 'YYYY-MM-DD'), 'method', 'نقداً', 'propId', id) into tx from public.records where org_id = o and col = 'props' limit 1;
  for t in select * from (values
    (1, 'مستأجر بخانة غير معروفة', 'رفض', 'tenants', 'zz-1', '{"name":"فحص","hack":1}'::jsonb),
    (2, 'سند بمبلغ سالب', 'رفض', 'txns', 'zz-2', tx || '{"amount":-5}'),
    (3, 'خصم أكبر من إيجار العقد', 'رفض', 'leases', 'zz-3', ls || '{"id":"zz-3","no":"zz-3","start":"2090-01-01","end":"2090-12-31","adj":[{"id":"a","sign":-1,"a":999999,"desc":"فحص","from":"2090-01-01"}]}'),
    (4, 'مستند «موقّع» من البداية', 'رفض', 'docs', 'zz-4', '{"type":"other","no":"zz","signed":{"by":"مزوّر","at":"2020-01-01T00:00:00Z"}}'),
    (5, 'تغيير إيجار عقد موقّع بلا ملحق', 'رفض', 'leases', ls ->> 'id', ls || '{"rent":1}'),
    (6, 'سجل ضخم', 'رفض', 'tenants', 'zz-6', jsonb_build_object('name', 'فحص', 'notes', repeat('س', 1000000))),
    (7, 'مستأجر سليم بمنشئ ووقت مزوّرين', 'قبول بالاسم الحقيقي', 'tenants', 'zz-7', '{"name":"فحص","created":{"by":"مزوّر","byId":"x","at":"2020-01-01T00:00:00Z"}}'),
    (8, 'سند سليم', 'قبول', 'txns', 'zz-8', tx || '{"amount":5}')) v(n, what, want, col, id, d) order by 1
  loop
    got := null;
    begin
      perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
      set local role authenticated;
      if t.n = 5 then update public.records set data = data || '{"rent":1}' where org_id = o and col = 'leases' and id = t.id returning data -> 'created' into got;
      else insert into public.records(org_id, col, id, prop_id, data) values (o, t.col, t.id, t.d ->> 'propId', t.d || jsonb_build_object('id', t.id)) returning data -> 'created' into got; end if;
      raise exception 'enf-ok';
    exception when others then msg := sqlerrm;
    end;
    insert into enf_check values (t.n, t.what, t.want, case when msg = 'enf-ok' then 'قُبل' else 'رُفض' end,
      case when msg <> 'enf-ok' then msg else 'المنشئ المحفوظ: ' || coalesce(got ->> 'by', '-') || ' · ' || coalesce(to_char((got ->> 'at')::timestamptz at time zone 'Asia/Kuwait', 'DD-MM-YYYY HH24:MI'), '-') end);
  end loop;
end $$;
select * from enf_check order by n;
