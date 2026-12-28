-- 045 (0.65.1): الخصم والمبلغ الإضافي في العقد الجديد للمدير وحده في القاعدة أيضاً
-- كانت القاعدة تمنعه عند تعديل عقد قائم فقط، والشاشة وحدها تخفيه في العقد الجديد.
-- شغّله في SQL Editor بعد 044. لا يمس أي بيانات، وإعادة تشغيله لا تضر.
create or replace function private.rec_state(p_op text, n records, od jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
#variable_conflict use_variable
declare d jsonb := n.data; mgr boolean; dv boolean; rl text; ks text[]; ad text; nil constant jsonb := 'null';
begin
  if jsonb_typeof(d) is distinct from 'object' then return null; end if;
  rl := coalesce(private.my_role(n.org_id), '');
  mgr := rl = 'manager' or coalesce(private.support_level(n.org_id) in ('edit','full'), false);
  dv := mgr or private.can_op(n.org_id, 'docs.void');
  if od is not null then
    select coalesce(array_agg(k order by k), '{}') into ks from (select jsonb_object_keys(d) union select jsonb_object_keys(od)) x(k)
      where coalesce(nullif(d -> k, '""'), nil) is distinct from coalesce(nullif(od -> k, '""'), nil);  -- الخانة الفارغة كأنها غير موجودة
  end if;

  if n.col = 'docs' then
    if p_op = 'INSERT' then
      if coalesce(d -> 'signed', nil) <> nil then return 'لا يُسجَّل مستند «موقّع» من البداية: ارفع النسخة الموقّعة ثم اعتمدها'; end if;
      if not dv and (coalesce(d -> 'void', nil) <> nil or coalesce(d -> 'arch', nil) <> nil or coalesce(d -> 'next', nil) <> nil or coalesce(d ->> 'prev', '') <> '') then
        return 'إلغاء المستند وأرشفته واستبداله للمدير أو من منحه صلاحيته'; end if;
      if not mgr and d ->> 'type' = 'addendum' then return 'إنشاء ملحق العقد للمدير فقط'; end if;
      return null;
    end if;
    if 'signed' = any(ks) and coalesce(od -> 'signed', nil) = nil then
      if jsonb_typeof(d -> 'signed') <> 'object' then return 'بيانات الاعتماد غير صحيحة'; end if;
      if rl = 'guard' and not mgr and d ->> 'src' is distinct from 't' then return 'الحارس يعتمد سندات عقاراته فقط'; end if;
      if coalesce(d -> 'void', nil) <> nil or coalesce(d -> 'next', nil) <> nil then return 'لا يُعتمد مستند ملغي أو مستبدَل'; end if;
      if not d ? 'demo' and not private.doc_has_file(n.org_id, d) then return 'لا يُعتمد المستند «موقّعاً» قبل رفع نسخته الموقّعة'; end if;
    end if;
    if coalesce(od -> 'signed', nil) <> nil and not ks <@ (array['cust','printed','log','next','arch','void','exp','created'] || case when coalesce(od -> 'snap', nil) = nil then array['snap'] else '{}' end) then
      return 'المستند موقّع ومقفل، ولا تتغير بياناته'; end if;
    return null;
  end if;

  if od is null then
    -- العقد الجديد: الخصم والمبلغ الإضافي للمدير وحده، كما في التعديل. ويُقبل ما وافق عليه المدير من قبل
    -- حين ينتقل كما هو إلى عقد المستأجر نفسه الجديد (إلغاء تقسيم الشقة)
    if n.col = 'leases' and not mgr and coalesce(d -> 'adj', nil) not in (nil, '[]', '""')
       and not exists (select 1 from public.records r where r.org_id = n.org_id and r.col = 'leases' and r.id = d ->> 'from'
         and r.data ->> 'tenantId' = d ->> 'tenantId' and jsonb_typeof(r.data -> 'adj') = 'array' and jsonb_typeof(d -> 'adj') = 'array'
         -- بلا اسم المسجّل ووقته، فالخادم يختمهما من جديد في العقد الجديد
         and (select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to']) || jsonb_build_object('v', e ? 'void') order by i) from jsonb_array_elements(r.data -> 'adj') with ordinality x(e, i))
           = (select jsonb_agg(private.xfer_pick(e, array['id','sign','a','desc','from','n','to']) || jsonb_build_object('v', e ? 'void') order by i) from jsonb_array_elements(d -> 'adj') with ordinality x(e, i))) then
      return 'الخصم والمبلغ الإضافي للمدير فقط';
    end if;
    return null;
  end if;

  if n.col = 'leases' then
    if 'void' = any(ks) and not mgr and not private.can_op(n.org_id, 'people.void') then return 'إلغاء العقد للمدير أو من منحه صلاحيته'; end if;
    if 'adj' = any(ks) and not mgr then return 'الخصم والمبلغ الإضافي للمدير فقط'; end if;
    -- بنود العقد: كل خانة إلا ما يُسجَّل عليه أثناء سريانه (المستحقات والإخلاء والنقل والإلغاء)
    ks := array(select k from unnest(ks) k where k <> all ('{extras,evicted,moved,void,created,demo,bk,end}')
      union select 'bk' where coalesce(d -> 'bk', '{}') - '{cancel,secCut}'::text[] is distinct from coalesce(od -> 'bk', '{}') - '{cancel,secCut}'::text[]
      union select 'end' where 'end' = any(ks) and not 'moved' = any(ks)
        and not ('evicted' = any(ks) and d ->> 'end' is not distinct from d -> 'evicted' ->> 'date'));
    if ks <> '{}' then
      -- النسخة الموقّعة السارية تقفل العقد. والنسخة المحدّثة التي ينشئها المدير تفتحه حتى توقَّع
      select r.id into ad from public.records r where r.org_id = n.org_id and r.col = 'docs' and r.data ->> 'ref' = n.id and r.data ->> 'src' = 'l'
        and coalesce(r.data -> 'signed', nil) <> nil and coalesce(r.data -> 'next', nil) = nil limit 1;
      if ad is not null then
        select r.id into ad from public.records r where r.org_id = n.org_id and r.col = 'docs' and r.data ->> 'ref' = n.id and r.data ->> 'type' = 'addendum' and r.data ->> 'parent' = ad
          and coalesce(r.data -> 'void', nil) = nil and coalesce(r.data -> 'arch', nil) = nil and coalesce(r.data ->> 'prev', '') = ''
          and not exists (select 1 from private.lease_amends a where a.org_id = r.org_id and a.doc_id = r.id)
          order by r.data -> 'created' ->> 'at' limit 1;
        if ad is null then return 'العقد موقّع ومقفل: لا تتغير بنوده إلا بملحق أو نسخة محدّثة من صفحة المستند'; end if;
        insert into private.lease_amends(org_id, doc_id, lease_id, keys, by_id) values (n.org_id, ad, n.id, ks, auth.uid()) on conflict do nothing;
      end if;
    end if;
  elsif n.col = 'txns' and not mgr and not private.txn_today(od) then
    -- بعد يوم السند: الصورة ورقم الإيصال اليدوي والطباعة فقط، والباقي للمدير
    ks := array(select k from unnest(ks) k where k <> all ('{photo,photoPath,photoAt,manualNo,printed,nodet,created}') and not (k in ('for','vat') and coalesce(od -> k, nil) = nil));
    if ks <> '{}' then return 'السند بعد يوم تسجيله لا يعدّله أو يلغيه إلا المدير'; end if;
  elsif n.col = 'maint' and rl = 'maint' and ks && '{who,charge}' then
    return 'تحديد من يتحمل التكلفة واعتمادها للمدير أو المحاسب';
  end if;
  return null;
end $function$;

-- نتيجة التشغيل: يجب أن يظهر هذا السطر أسفل المحرر. إن لم يظهر فالملف لم يعمل
select 'تم تطبيق ملف 045 بنجاح' as "النتيجة", position('إلغاء تقسيم الشقة' in pg_get_functiondef('private.rec_state(text,public.records,jsonb)'::regprocedure)) > 0 as "القاعدة محدّثة";
