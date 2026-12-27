-- 0.60.0 (27-12-2026): مخطط السجلات بوضع «التسجيل فقط». بعد 038، ويمكن تشغيله أكثر من مرة.
-- ما يفعله: يعرّف لكل نوع سجل خاناته المسموحة ونوعها وقيمها وحدودها وروابطها، ويفحص كل سجل عند حفظه،
--           ويكتب المخالفة في جدول record_issues الذي يراه مدير المنشأة وحده.
-- ما لا يفعله: لا يرفض أي حفظ، ولا يعدّل أي سجل ولا يحذفه. أي خطأ داخل الفحص نفسه يُتجاهل ويكمل الحفظ.
-- التراجع الكامل (إيقاف الفحص دون مسّ البيانات):
--   drop trigger if exists rec_check_ins on public.records; drop trigger if exists rec_check_upd on public.records; drop trigger if exists rec_check_del on public.records;

-- ===== 1) المخطط: سطر لكل خانة. خانة جديدة في التطبيق = سطر جديد هنا =====
create table if not exists private.rec_fields (
  col   text not null,                  -- نوع السجل
  path  text not null,                  -- الخانة، وداخل كائن أو قائمة: «الخانة.الداخلية»
  title text not null,                  -- اسمها بالعربية في سجل المخالفات
  kind  text not null check (kind in ('text','id','num','flag','date','stamp','obj','arr')),
  req   boolean not null default false, -- مطلوبة
  vals  text[],                         -- القيم المسموحة
  lo    numeric,                        -- أقل رقم
  hi    numeric,                        -- أكبر رقم
  len   int,                            -- أقصى طول للنص
  link  text,                           -- النوع الذي تشير إليه
  primary key (col, path)
);
alter table private.rec_fields enable row level security;
revoke all on private.rec_fields from public, anon, authenticated;

-- أقصى حجم للسجل بالبايت
create table if not exists private.rec_sizes (col text primary key, title text not null, max_bytes int not null);
alter table private.rec_sizes enable row level security;
revoke all on private.rec_sizes from public, anon, authenticated;
insert into private.rec_sizes values
 ('props','عقار',20480),('units','وحدة',20480),('tenants','مستأجر',10240),('leases','عقد',61440),
 ('txns','سند',10240),('maint','طلب صيانة',10240),('docs','مستند',153600)
on conflict (col) do update set title = excluded.title, max_bytes = excluded.max_bytes;

delete from private.rec_fields where true;

-- خانات مشتركة
insert into private.rec_fields(col, path, title, kind, req, len)
  select c, 'id', 'المعرّف', 'id', true, 64 from unnest(array['props','units','tenants','leases','txns','maint','docs']) c;
insert into private.rec_fields(col, path, title, kind)
  select c, 'demo', 'علامة البيانات التجريبية', 'flag' from unnest(array['props','units','tenants','leases','txns','maint','docs']) c;
insert into private.rec_fields(col, path, title, kind, len)
  select c, f.path, f.title, f.kind, f.len from unnest(array['props','units','tenants','leases','txns','maint','docs']) c,
  (values ('created','الإنشاء','obj',null::int),('created.by','أنشأه','text',120),('created.byId','معرّف المنشئ','id',64),('created.at','وقت الإنشاء','stamp',null),
          ('void','الإلغاء أو الأرشفة','obj',null),('void.reason','سبب الإلغاء','text',500),('void.arch','مؤرشف','flag',null),
          ('void.by','ألغاه','text',120),('void.byId','معرّف من ألغاه','id',64),('void.at','وقت الإلغاء','stamp',null)) f(path, title, kind, len);

insert into private.rec_fields(col, path, title, kind, req, vals, lo, hi, len, link) values
-- العقار
 ('props','name','اسم العقار','text',true,null,null,null,120,null),
 ('props','ptype','نوع العقار','text',true,'{res,inv,com,mix,chalet,farm,ind,craft,cmp}',null,null,null,null),
 ('props','cat','وصف النوع','text',false,null,null,null,80,null),
 ('props','gov','المحافظة','text',false,null,null,null,80,null),
 ('props','area','المنطقة','text',false,null,null,null,80,null),
 ('props','block','القطعة','text',false,null,null,null,40,null),
 ('props','street','الشارع','text',false,null,null,null,120,null),
 ('props','avenue','الجادة','text',false,null,null,null,80,null),
 ('props','plot','القسيمة','text',false,null,null,null,40,null),
 ('props','paci','الرقم الآلي','text',false,null,null,null,40,null),
 ('props','owner','المالك','text',false,null,null,null,120,null),
 ('props','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('props','imported','مستورد من Excel','flag',false,null,null,null,null,null),
 ('props','costs','على من التكاليف','obj',false,null,null,null,null,null),
 ('props','bkc','إعدادات الحجز','obj',false,null,null,null,null,null),
 ('props','bkc.we','أيام نهاية الأسبوع','arr',false,null,null,null,null,null),
 ('props','bkc.inT','وقت الدخول','text',false,null,null,null,5,null),
 ('props','bkc.outT','وقت الخروج','text',false,null,null,null,5,null),
 ('props','blds','العمارات','arr',false,null,null,null,null,null),
 ('props','blds.id','معرّف العمارة','id',false,null,null,null,64,null),
 ('props','blds.name','اسم العمارة','text',false,null,null,null,40,null),
 ('props','sharedParking','المواقف المشتركة','arr',false,null,null,null,null,null),
 ('props','sharedParking.loc','مكان المواقف','text',false,null,null,null,40,null),
 ('props','sharedParking.n','عدد المواقف','num',false,null,0,100000,null,null),
 ('props','sharedParking.bld','عمارة المواقف','id',false,null,null,null,64,null),
 ('props','num','ترقيم الوحدات','obj',false,null,null,null,null,null),
 ('props','got','استلام الإدارة','obj',false,null,null,null,null,null),
 ('props','got.from','الإدارة السابقة','text',false,null,null,null,120,null),
 ('props','got.date','تاريخ الاستلام','date',false,null,null,null,null,null),
 ('props','got.by','استلمه','text',false,null,null,null,120,null),
 ('props','got.at','وقت الاستلام','stamp',false,null,null,null,null,null),
 ('props','hist','تاريخ الإدارة','arr',false,null,null,null,null,null),
 ('props','hist.org','الإدارة','text',false,null,null,null,120,null),
 ('props','hist.from','من تاريخ','date',false,null,null,null,null,null),
 ('props','hist.to','إلى تاريخ','date',false,null,null,null,null,null),
 ('props','moved','نقل الإدارة','obj',false,null,null,null,null,null),
 ('props','moved.date','تاريخ النقل','date',false,null,null,null,null,null),
 ('props','moved.to','نُقل إلى','text',false,null,null,null,120,null),
 ('props','moved.reason','سبب النقل','text',false,null,null,null,500,null),
 ('props','moved.arr','المتأخرات','text',false,'{old,new}',null,null,null,null),
 ('props','moved.dep','التأمينات','text',false,'{keep,new}',null,null,null,null),
 ('props','moved.note','ملاحظة النقل','text',false,null,null,null,2000,null),
 ('props','moved.by','نقله','text',false,null,null,null,120,null),
 ('props','moved.byId','معرّف من نقله','id',false,null,null,null,64,null),
 ('props','moved.at','وقت النقل','stamp',false,null,null,null,null,null),
 ('props','moved.acc','قبول المستلم','obj',false,null,null,null,null,null),
 ('props','movedLog','سجل النقل السابق','arr',false,null,null,null,null,null),
-- الوحدة
 ('units','propId','العقار','id',true,null,null,null,64,'props'),
 ('units','bld','العمارة','id',false,null,null,null,64,null),
 ('units','no','رقم الوحدة','text',true,null,null,null,40,null),
 ('units','floor','الدور','text',false,null,null,null,40,null),
 ('units','type','نوع الوحدة','text',false,'{شقة,غرفة,استديو,دوبلكس,بنتهاوس,مكتب,محل,معرض,دور,شاليه,مزرعة,جاخور,مخزن,ورشة,موقف,ملحق,"غرفة حارس",سرداب}',null,null,null,null),
 ('units','desc','الوصف','text',false,null,null,null,120,null),
 ('units','maint','تحت الصيانة','text',false,'{نعم}',null,null,null,null),
 ('units','rent','الإيجار المطلوب','num',false,null,0,1000000000,null,null),
 ('units','pwd','سعر اليوم','num',false,null,0,1000000000,null,null),
 ('units','pwe','سعر نهاية الأسبوع','num',false,null,0,1000000000,null,null),
 ('units','pwk','سعر الأسبوع','num',false,null,0,1000000000,null,null),
 ('units','pk','نوع الموقف','text',false,'{assigned,rent}',null,null,null,null),
 ('units','link','الوحدة المربوطة','id',false,null,null,null,64,'units'),
 ('units','elec','عداد الكهرباء','text',false,null,null,null,60,null),
 ('units','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('units','svc','وحدة خدمة','flag',false,null,null,null,null,null),
 ('units','parentId','الشقة الأم','id',false,null,null,null,64,'units'),
 ('units','split','التقسيم','obj',false,null,null,null,null,null),
 ('units','split.at','تاريخ التقسيم','stamp',false,null,null,null,null,null),
 ('units','split.by','قسّمها','text',false,null,null,null,120,null),
 ('units','split.imported','تقسيم مستورد','flag',false,null,null,null,null,null),
 ('units','unsplit','تاريخ إلغاء التقسيم','date',false,null,null,null,null,null),
 ('units','retired','تاريخ الإيقاف','date',false,null,null,null,null,null),
 ('units','util','توزيع الكهرباء والماء','obj',false,null,null,null,null,null),
 ('units','util.mode','طريقة التوزيع','text',false,'{equal,pct}',null,null,null,null),
 ('units','util.pct','نسب التوزيع','obj',false,null,null,null,null,null),
 ('units','dispute','النزاع','obj',false,null,null,null,null,null),
 ('units','dispute.stage','مرحلة النزاع','text',false,'{إنذار,"مطالبة ودية","دعوى مرفوعة",حكم,"تنفيذ أو إخلاء"}',null,null,null,null),
 ('units','dispute.since','بداية النزاع','date',false,null,null,null,null,null),
 ('units','dispute.caseNo','رقم القضية','text',false,null,null,null,60,null),
 ('units','dispute.court','المحكمة','text',false,null,null,null,120,null),
 ('units','dispute.lawyer','المحامي','text',false,null,null,null,120,null),
 ('units','dispute.hearing','الجلسة القادمة','date',false,null,null,null,null,null),
 ('units','dispute.notes','ملاحظات النزاع','text',false,null,null,null,2000,null),
 ('units','dispute.log','سجل النزاع','arr',false,null,null,null,null,null),
 ('units','disputes','النزاعات السابقة','arr',false,null,null,null,null,null),
 ('units','area','المساحة','num',false,null,0,10000000,null,null),
 ('units','rooms','الغرف','num',false,null,0,1000,null,null),
 ('units','master','غرف الماستر','num',false,null,0,1000,null,null),
 ('units','halls','الصالات','num',false,null,0,1000,null,null),
 ('units','baths','الحمامات','num',false,null,0,1000,null,null),
 ('units','front','عرض الواجهة','num',false,null,0,10000,null,null),
 ('units','height','الارتفاع','num',false,null,0,1000,null,null),
 ('units','levels','عدد الأدوار','num',false,null,0,300,null,null),
 ('units','kitchen','المطبخ','text',false,'{عادي,"أمريكي (مفتوح)",بدون}',null,null,null,null),
 ('units','kitchenette','مطبخ صغير','text',false,'{نعم,لا}',null,null,null,null),
 ('units','maid','غرفة خادمة','text',false,'{نعم,لا}',null,null,null,null),
 ('units','balcony','بلكونة','text',false,'{نعم,لا}',null,null,null,null),
 ('units','mezzIn','ميزانين داخلي','text',false,'{نعم,لا}',null,null,null,null),
 ('units','loc','الموقع','text',false,'{"على الشارع",داخلي}',null,null,null,null),
 ('units','truck','باب للشاحنات','text',false,'{نعم,لا}',null,null,null,null),
 ('units','power','الكهرباء','text',false,'{عادي,صناعي}',null,null,null,null),
 ('units','wc','حمام','text',false,'{نعم,لا}',null,null,null,null),
 ('units','labor','سكن عمال','text',false,'{نعم,لا}',null,null,null,null),
 ('units','ac','التكييف','text',false,'{مركزي,"وحدات (سبليت)",شباك,بدون}',null,null,null,null),
 ('units','furn','الأثاث','text',false,'{"غير مفروشة",مفروشة,"مفروشة جزئياً"}',null,null,null,null),
-- المستأجر
 ('tenants','name','الاسم','text',true,null,null,null,160,null),
 ('tenants','civil','رقم الهوية','text',false,null,null,null,40,null),
 ('tenants','phone','الهاتف','text',false,null,null,null,40,null),
 ('tenants','nat','الجنسية','text',false,null,null,null,60,null),
 ('tenants','kind','فرد أو شركة','text',false,'{فرد,شركة}',null,null,null,null),
 ('tenants','work','جهة العمل','text',false,null,null,null,160,null),
 ('tenants','email','البريد','text',false,null,null,null,160,null),
 ('tenants','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('tenants','guest','نزيل حجز','flag',false,null,null,null,null,null),
-- العقد والحجز
 ('leases','no','رقم العقد','text',false,null,null,null,60,null),
 ('leases','unitId','الوحدة','id',true,null,null,null,64,'units'),
 ('leases','tenantId','المستأجر','id',true,null,null,null,64,'tenants'),
 ('leases','start','بداية العقد','date',true,null,null,null,null,null),
 ('leases','end','نهاية العقد','date',false,null,null,null,null,null),
 ('leases','per','دورة الدفع','text',false,'{m,q,h,y}',null,null,null,null),
 ('leases','rent','الإيجار','num',true,null,0,1000000000,null,null),
 ('leases','deposit','التأمين','num',false,null,0,1000000000,null,null),
 ('leases','purpose','الغرض','text',false,null,null,null,120,null),
 ('leases','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('leases','costs','على من التكاليف','obj',false,null,null,null,null,null),
 ('leases','tax','الضريبة','obj',false,null,null,null,null,null),
 ('leases','tax.r','نسبة الضريبة','num',false,null,0,100,null,null),
 ('leases','tax.from','بداية الضريبة','date',false,null,null,null,null,null),
 ('leases','adj','الخصم والمبلغ الإضافي','arr',false,null,null,null,null,null),
 ('leases','adj.id','معرّف السطر','id',false,null,null,null,64,null),
 ('leases','adj.sign','خصم أو إضافي','num',false,null,-1,1,null,null),
 ('leases','adj.a','مبلغ السطر','num',false,null,0,1000000000,null,null),
 ('leases','adj.desc','بيان السطر','text',false,null,null,null,500,null),
 ('leases','adj.from','بداية السطر','date',false,null,null,null,null,null),
 ('leases','adj.n','عدد الدفعات','num',false,null,0,1200,null,null),
 ('leases','adj.to','نهاية السطر','date',false,null,null,null,null,null),
 ('leases','adj.end','إنهاء السطر','obj',false,null,null,null,null,null),
 ('leases','adj.void','إلغاء السطر','obj',false,null,null,null,null,null),
 ('leases','adj.by','أضافه','text',false,null,null,null,120,null),
 ('leases','adj.byId','معرّف من أضافه','id',false,null,null,null,64,null),
 ('leases','adj.at','وقت الإضافة','stamp',false,null,null,null,null,null),
 ('leases','extras','المستحقات الإضافية','arr',false,null,null,null,null,null),
 ('leases','extras.id','معرّف المستحق','id',false,null,null,null,64,null),
 ('leases','extras.date','تاريخ المستحق','date',false,null,null,null,null,null),
 ('leases','extras.amount','مبلغ المستحق','num',false,null,0,1000000000,null,null),
 ('leases','extras.desc','بيان المستحق','text',false,null,null,null,500,null),
 ('leases','extras.src','مصدر المستحق','text',false,'{util,maint,common}',null,null,null,null),
 ('leases','extras.ref','مرجع المستحق','id',false,null,null,null,64,null),
 ('leases','extras.maintId','طلب الصيانة','id',false,null,null,null,64,'maint'),
 ('leases','extras.unitId','وحدة المستحق','id',false,null,null,null,64,'units'),
 ('leases','extras.by','أضافه','text',false,null,null,null,120,null),
 ('leases','extras.byId','معرّف من أضافه','id',false,null,null,null,64,null),
 ('leases','extras.at','وقت الإضافة','stamp',false,null,null,null,null,null),
 ('leases','extras.void','إلغاء المستحق','obj',false,null,null,null,null,null),
 ('leases','mgFrom','تاريخ استلام الإدارة','date',false,null,null,null,null,null),
 ('leases','prevDue','متأخرات سابقة','num',false,null,0,1000000000,null,null),
 ('leases','prevPaid','مدفوع سابقاً','num',false,null,0,1000000000,null,null),
 ('leases','depAt','مكان التأمين','text',false,'{owner,prev}',null,null,null,null),
 ('leases','evicted','الإخلاء','obj',false,null,null,null,null,null),
 ('leases','evicted.date','تاريخ الإخلاء','date',false,null,null,null,null,null),
 ('leases','evicted.note','ملاحظة الإخلاء','text',false,null,null,null,2000,null),
 ('leases','evicted.by','أخلاه','text',false,null,null,null,120,null),
 ('leases','evicted.byId','معرّف من أخلاه','id',false,null,null,null,64,null),
 ('leases','evicted.at','وقت الإخلاء','stamp',false,null,null,null,null,null),
 ('leases','moved','نقل العقد','obj',false,null,null,null,null,null),
 ('leases','from','العقد السابق','id',false,null,null,null,64,'leases'),
 ('leases','bk','الحجز','obj',false,null,null,null,null,null),
 ('leases','bk.per','نوع الحجز','text',false,'{d,w}',null,null,null,null),
 ('leases','bk.inT','وقت الدخول','text',false,null,null,null,5,null),
 ('leases','bk.outT','وقت الخروج','text',false,null,null,null,5,null),
 ('leases','bk.cancel','إلغاء الحجز','obj',false,null,null,null,null,null),
 ('leases','bk.secCut','خصم من التأمين','obj',false,null,null,null,null,null),
-- السند
 ('txns','no','رقم السند','text',false,null,null,null,40,null),
 ('txns','kind','قبض أو صرف','text',true,'{in,out}',null,null,null,null),
 ('txns','cat','التصنيف','text',true,'{إيجار,"عربون حجز","باقي الحجز","مستحقات إضافية",تأمين,"رسوم خدمات",أخرى,صيانة,"كهرباء وماء","رواتب عمال",نظافة,عمولة,"رد تأمين","رد عربون","مصروفات إدارية"}',null,null,null,null),
 ('txns','amount','المبلغ','num',true,null,0,1000000000,null,null),
 ('txns','date','التاريخ','date',true,null,null,null,null,null),
 ('txns','method','طريقة الدفع','text',false,null,null,null,40,null),
 ('txns','propId','العقار','id',false,null,null,null,64,'props'),
 ('txns','unitId','الوحدة','id',false,null,null,null,64,'units'),
 ('txns','leaseId','العقد','id',false,null,null,null,64,'leases'),
 ('txns','tenantId','المستأجر','id',false,null,null,null,64,'tenants'),
 ('txns','payee','المستفيد','text',false,null,null,null,160,null),
 ('txns','payer','الدافع','text',false,null,null,null,160,null),
 ('txns','note','البيان','text',false,null,null,null,2000,null),
 ('txns','ref','المرجع أو رقم الشيك','text',false,null,null,null,80,null),
 ('txns','bank','البنك','text',false,null,null,null,80,null),
 ('txns','ck','مفتاح منع التكرار','text',false,null,null,null,200,null),
 ('txns','by','سجّله','text',false,null,null,null,120,null),
 ('txns','byId','معرّف من سجّله','id',false,null,null,null,64,null),
 ('txns','at','وقت التسجيل','stamp',false,null,null,null,null,null),
 ('txns','manualNo','رقم الإيصال اليدوي','text',false,null,null,null,40,null),
 ('txns','photo','صورة الإيصال (قديمة)','text',false,null,null,null,2000000,null),
 ('txns','photoPath','مكان صورة الإيصال','text',false,null,null,null,300,null),
 ('txns','photoAt','وقت الصورة','obj',false,null,null,null,null,null),
 ('txns','printed','الطباعة','obj',false,null,null,null,null,null),
 ('txns','for','عن','text',false,null,null,null,1000,null),
 ('txns','vat','ضريبة السند','obj',false,null,null,null,null,null),
 ('txns','vat.r','نسبة الضريبة','num',false,null,0,100,null,null),
 ('txns','vat.a','مبلغ الضريبة','num',false,null,0,1000000000,null,null),
 ('txns','nodet','بلا تفصيل','flag',false,null,null,null,null,null),
 ('txns','lift','رفع الخصم','obj',false,null,null,null,null,null),
 ('txns','lift.to','الخصم المرفوع إلى','text',false,'{owner,office}',null,null,null,null),
 ('txns','lift.a','مبلغ رفع الخصم','num',false,null,0,1000000000,null,null),
 ('txns','lift.due','استحقاق رفع الخصم','date',false,null,null,null,null,null),
 ('txns','lift.desc','بيان رفع الخصم','text',false,null,null,null,500,null),
-- الصيانة
 ('maint','no','رقم الطلب','text',false,null,null,null,40,null),
 ('maint','title','العنوان','text',true,null,null,null,200,null),
 ('maint','propId','العقار','id',true,null,null,null,64,'props'),
 ('maint','unitId','الوحدة','id',false,null,null,null,64,'units'),
 ('maint','cat','التصنيف','text',false,'{تكييف,كهرباء,سباكة,دهان,نجارة,مصاعد,نظافة,"حريق وسلامة",أخرى}',null,null,null,null),
 ('maint','status','الحالة','text',true,'{open,prog,done}',null,null,null,null),
 ('maint','block','توقف الوحدة','text',false,'{نعم,لا}',null,null,null,null),
 ('maint','date','التاريخ','date',false,null,null,null,null,null),
 ('maint','vendor','الفني أو الشركة','text',false,null,null,null,160,null),
 ('maint','cost','التكلفة','num',false,null,0,1000000000,null,null),
 ('maint','who','على من','text',false,'{owner,tenant}',null,null,null,null),
 ('maint','notes','ملاحظات','text',false,null,null,null,2000,null),
 ('maint','txnId','سند الصرف','id',false,null,null,null,64,'txns'),
 ('maint','charge','اعتماد المبلغ على المستأجر','obj',false,null,null,null,null,null),
 ('maint','charge.ok','اعتُمد','flag',false,null,null,null,null,null),
 ('maint','charge.amount','المبلغ المعتمد','num',false,null,0,1000000000,null,null),
 ('maint','charge.n','عدد العقود','num',false,null,0,100000,null,null),
 ('maint','charge.ref','مرجع الاعتماد','id',false,null,null,null,64,null),
 ('maint','charge.by','اعتمده','text',false,null,null,null,120,null),
 ('maint','charge.byId','معرّف من اعتمده','id',false,null,null,null,64,null),
 ('maint','charge.at','وقت الاعتماد','stamp',false,null,null,null,null,null),
-- المستند
 ('docs','src','المصدر','text',false,'{l,t}',null,null,null,null),
 ('docs','ref','العقد أو السند','id',false,null,null,null,64,null),
 ('docs','ver','النسخة','num',false,null,1,1000,null,null),
 ('docs','type','نوع المستند','text',true,'{contract,booking,receipt,voucher,addendum,handover,evict,cheque,id,poa,license,insurance,mcontract,municipal,other}',null,null,null,null),
 ('docs','form','النموذج','text',false,null,null,null,40,null),
 ('docs','title','العنوان','text',false,null,null,null,200,null),
 ('docs','date','التاريخ','date',false,null,null,null,null,null),
 ('docs','exp','تاريخ الانتهاء','date',false,null,null,null,null,null),
 ('docs','note','ملاحظة','text',false,null,null,null,2000,null),
 ('docs','no','رقم المستند','text',false,null,null,null,80,null),
 ('docs','code','رمز التحقق','text',false,null,null,null,20,null),
 ('docs','propId','العقار','id',false,null,null,null,64,'props'),
 ('docs','unitId','الوحدة','id',false,null,null,null,64,'units'),
 ('docs','tenantId','المستأجر','id',false,null,null,null,64,'tenants'),
 ('docs','files','المرفقات','arr',false,null,null,null,null,null),
 ('docs','files.id','معرّف الملف','id',false,null,null,null,64,null),
 ('docs','files.name','اسم الملف','text',false,null,null,null,255,null),
 ('docs','files.type','صيغة الملف','text',false,null,null,null,100,null),
 ('docs','files.size','حجم الملف','num',false,null,0,1000000000,null,null),
 ('docs','files.path','مكان الملف','text',false,null,null,null,300,null),
 ('docs','files.data','محتوى الملف داخل السجل','text',false,null,null,null,100000,null),
 ('docs','files.by','رفعه','text',false,null,null,null,120,null),
 ('docs','files.byId','معرّف من رفعه','id',false,null,null,null,64,null),
 ('docs','files.at','وقت الرفع','stamp',false,null,null,null,null,null),
 ('docs','files.off','مستبعد','flag',false,null,null,null,null,null),
 ('docs','log','سجل المستند','arr',false,null,null,null,null,null),
 ('docs','printed','الطباعة','obj',false,null,null,null,null,null),
 ('docs','printed.n','عدد مرات الطباعة','num',false,null,0,100000,null,null),
 ('docs','printed.first','أول طباعة','stamp',false,null,null,null,null,null),
 ('docs','printed.last','آخر طباعة','stamp',false,null,null,null,null,null),
 ('docs','signed','الاعتماد','obj',false,null,null,null,null,null),
 ('docs','signed.by','اعتمده','text',false,null,null,null,120,null),
 ('docs','signed.at','وقت الاعتماد','stamp',false,null,null,null,null,null),
 ('docs','snap','لقطة العقد','obj',false,null,null,null,null,null),
 ('docs','clauses','بنود العقد','arr',false,null,null,null,null,null),
 ('docs','loc','الدولة والعملة وقت التوقيع','obj',false,null,null,null,null,null),
 ('docs','tpl','شكل الطباعة','num',false,null,0,100,null,null),
 ('docs','cust','مكان النسخة الأصلية','obj',false,null,null,null,null,null),
 ('docs','cust.where','المكان','text',false,'{office,tenant,digital,lost}',null,null,null,null),
 ('docs','cust.on','تاريخ المكان','date',false,null,null,null,null,null),
 ('docs','cust.note','ملاحظة المكان','text',false,null,null,null,2000,null),
 ('docs','cust.file','رقم الملف','text',false,null,null,null,40,null),
 ('docs','cust.drawer','الدرج','text',false,null,null,null,40,null),
 ('docs','cust.shelf','الرف','text',false,null,null,null,40,null),
 ('docs','cust.to','المستلم','text',false,null,null,null,160,null),
 ('docs','cust.staff','الموظف المسلّم','text',false,null,null,null,120,null),
 ('docs','parent','المستند الأصل','id',false,null,null,null,80,null),
 ('docs','prev','النسخة السابقة','id',false,null,null,null,80,'docs'),
 ('docs','next','النسخة التالية','id',false,null,null,null,80,'docs'),
 ('docs','redo','سبب النسخة','text',false,'{new,replace}',null,null,null,null),
 ('docs','arch','الأرشفة','obj',false,null,null,null,null,null),
 ('docs','paras','نص النموذج','arr',false,null,null,null,null,null),
 ('docs','signs','خانات التوقيع','arr',false,null,null,null,null,null),
 ('docs','mg','بيانات إشعار الإدارة','obj',false,null,null,null,null,null);

-- «على من التكاليف» للعقار والعقد
insert into private.rec_fields(col, path, title, kind, vals)
  select c, 'costs.' || k.k, k.t, 'text', '{incl,tenant,owner}' from unnest(array['props','leases']) c,
  (values ('elec','الكهرباء على'),('water','الماء على'),('ac','التكييف على'),('maint','الصيانة على'),('common','الخدمات المشتركة على')) k(k, t);
-- معرّف المستند قد يكون «l-» ومعه معرّف العقد ورقم النسخة
update private.rec_fields set len = 80 where col = 'docs' and path = 'id';

-- ===== 2) سجل المخالفات: سطر واحد لكل خانة مخالفة في السجل، ويبقى بعد التصحيح ومعه وقت التصحيح =====
create table if not exists public.record_issues (
  org_id   uuid not null references public.organizations(id) on delete cascade,
  col      text not null,
  rec_id   text not null,
  field    text not null,              -- اسم الخانة في السجل
  rule     text not null check (rule in ('unknown','type','empty','value','range','date','order','missing','link','match','len','size')),
  title    text not null default '',   -- اسم الخانة بالعربية
  detail   text not null default '',   -- البيان
  link_to  text,                       -- السجل المفقود الذي تشير إليه الخانة
  demo     boolean not null default false,
  by_id    uuid,                       -- من حفظ السجل
  at       timestamptz not null default now(),
  fixed_at timestamptz,
  primary key (org_id, col, rec_id, field, rule)
);
create index if not exists record_issues_link on public.record_issues(org_id, link_to) where link_to is not null and fixed_at is null;
alter table public.record_issues enable row level security;
revoke all on public.record_issues from public, anon, authenticated;
grant select on public.record_issues to authenticated;

-- المدير يرى مخالفات منشأته، وصاحب النظام فقط بإذن دعم سارٍ من العميل
create or replace function private.issue_orgs() returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(x.org), '{}') from (
    select m.org_id as org from public.memberships m where m.user_id = auth.uid() and private.my_role(m.org_id) = 'manager'
    union
    select g.org_id from public.support_grants g where private.is_super_admin() and private.support_level(g.org_id) is not null
  ) x
$$;
revoke execute on function private.issue_orgs() from public, anon;
grant execute on function private.issue_orgs() to authenticated;
drop policy if exists issues_select on public.record_issues;
create policy issues_select on public.record_issues for select to authenticated using (org_id = any ((select private.issue_orgs())::uuid[]));

-- ===== 3) الفحص: يأخذ سجلات ويرجع مخالفاتها، ولا يكتب شيئاً =====
create or replace function private.rec_find(p_rows public.records[])
returns table(org_id uuid, col text, rec_id text, field text, rule text, title text, detail text, link_to text, demo boolean, by_id uuid)
language plpgsql stable set search_path = '' set jit = off as $$
#variable_conflict use_column
begin
  return query
  with r as materialized (
    select x.org_id, x.col, x.id, x.updated_by, x.data, octet_length(x.data::text) as bytes, z.max_bytes,
      x.data ? 'demo' as demo, jsonb_typeof(x.data) = 'object' as ok
    from unnest(p_rows) x join private.rec_sizes z on z.col = x.col
  ), top as (
    -- السجل الذي يتجاوز نصف ميغابايت يُسجَّل حجمه فقط ولا تُفحص خاناته حتى لا يبطئ الحفظ
    select r.org_id, r.col, r.id, e.key as path, e.value as v
    from r cross join lateral jsonb_each(case when r.ok and r.bytes <= 524288 then r.data else '{}'::jsonb end) e
  ), parents as (
    select distinct f.col, split_part(f.path, '.', 1) as path from private.rec_fields f where f.path like '%.%'
  ), items as (
    select t.org_id, t.col, t.id, t.path, x.v
    from top t join parents p on p.col = t.col and p.path = t.path
    cross join lateral jsonb_array_elements(case jsonb_typeof(t.v) when 'array' then t.v when 'object' then jsonb_build_array(t.v) else '[]'::jsonb end) x(v)
  ), cells as (
    select * from top
    union all
    select i.org_id, i.col, i.id, i.path || '.' || e.key, e.value
    from items i cross join lateral jsonb_each(case when jsonb_typeof(i.v) = 'object' then i.v else '{}'::jsonb end) e
  ), c as materialized (
    select a.org_id, a.col, a.id, a.path, a.v, jsonb_typeof(a.v) as t, a.v #>> '{}' as s, f.title, f.kind, f.req, f.vals, f.lo, f.hi, f.len, f.link, f.path is not null as known
    from cells a left join private.rec_fields f on f.col = a.col and f.path = a.path
  ), found as (
    -- خانة واحدة = مخالفة واحدة: أول قاعدة تنطبق
    select c.org_id, c.col, c.id, c.path, q.rule, c.title, q.detail, null::text as link_to
    from c cross join lateral (select
      case
        when not c.known then 'unknown'
        when c.t = 'null' then null
        when c.s = '' and c.t = 'string' then case when c.req then 'missing' when c.kind = 'num' then 'empty' when c.kind in ('obj','arr','flag') then 'type' end
        when c.t <> all (case c.kind when 'num' then '{number}' when 'flag' then '{number,boolean}' when 'obj' then '{object}' when 'arr' then '{array}' else '{string}' end::text[]) then 'type'
        when c.kind = 'date' and not (c.s ~ '^\d{4}-\d{2}-\d{2}$' and pg_input_is_valid(c.s, 'date')) then 'date'
        when c.kind = 'stamp' and not (c.s ~ '^\d{4}-\d{2}-\d{2}(T|$)' and pg_input_is_valid(c.s, 'timestamptz')) then 'date'
        when c.kind = 'date' and left(c.s, 4)::int not between 1950 and 2150 then 'range'
        when c.kind = 'num' and ((c.v)::text::numeric < c.lo or (c.v)::text::numeric > c.hi) then 'range'
        when c.vals is not null and c.s <> all (c.vals) then 'value'
        when c.len is not null and length(c.s) > c.len then 'len'
      end) k(rule) cross join lateral (select k.rule, case k.rule
        when 'unknown' then 'خانة غير معروفة في المخطط'
        when 'missing' then 'خانة مطلوبة وهي فارغة'
        when 'empty' then 'خانة رقم فارغة محفوظة كنص فارغ'
        when 'type' then 'المتوقع ' || case c.kind when 'num' then 'رقم' when 'flag' then 'علامة' when 'obj' then 'مجموعة خانات' when 'arr' then 'قائمة' else 'نص' end
          || ' والمحفوظ ' || case c.t when 'string' then 'نص' when 'number' then 'رقم' when 'boolean' then 'نعم/لا' when 'array' then 'قائمة' else 'مجموعة خانات' end
          || case when c.kind = 'num' and c.t = 'string' then ': «' || left(c.s, 30) || '»' else '' end
        when 'date' then 'تاريخ غير صحيح: «' || left(c.s, 30) || '»'
        when 'range' then 'خارج الحد المسموح: ' || left(c.s, 30)
        when 'value' then 'قيمة غير معروفة: «' || left(c.s, 30) || '»'
        when 'len' then 'طول النص ' || length(c.s) || ' والمسموح ' || c.len
      end) q(rule, detail)
    where k.rule is not null
    union all
    -- خانة مطلوبة غير موجودة أصلاً
    select r.org_id, r.col, r.id, f.path, 'missing', f.title, 'خانة مطلوبة غير موجودة', null
    from r join private.rec_fields f on f.col = r.col and f.req
    where r.ok and coalesce(jsonb_typeof(r.data -> f.path), 'null') = 'null'
    union all
    select r.org_id, r.col, r.id, '-', 'type', 'السجل كله', 'محتوى السجل ليس مجموعة خانات', null from r where not r.ok
    union all
    select r.org_id, r.col, r.id, '-', 'size', 'السجل كله', 'الحجم ' || ceil(r.bytes / 1024.0) || ' كيلوبايت والمسموح ' || r.max_bytes / 1024, null from r where r.bytes > r.max_bytes
    union all
    select r.org_id, r.col, r.id, 'id', 'match', 'المعرّف', 'المعرّف داخل السجل يختلف عن مفتاحه', null from r where r.ok and r.data ->> 'id' <> r.id
    union all
    -- رابط إلى سجل غير موجود في المنشأة نفسها
    select c.org_id, c.col, c.id, c.path, 'link', c.title, 'السجل المشار إليه غير موجود: ' || z.title, c.link || ':' || left(c.s, 80)
    from c join private.rec_sizes z on z.col = c.link
    where c.link is not null and c.t = 'string' and c.s <> ''
      and not exists (select 1 from public.records y where y.org_id = c.org_id and y.col = c.link and y.id = c.s)
    union all
    select r.org_id, r.col, r.id, 'ref', 'link', 'العقد أو السند', 'السجل المشار إليه غير موجود: ' || case r.data ->> 'src' when 'l' then 'عقد' else 'سند' end,
      case r.data ->> 'src' when 'l' then 'leases' else 'txns' end || ':' || left(r.data ->> 'ref', 80)
    from r where r.col = 'docs' and r.data ->> 'src' in ('l','t') and coalesce(r.data ->> 'ref', '') <> ''
      and not exists (select 1 from public.records y where y.org_id = r.org_id and y.col = case r.data ->> 'src' when 'l' then 'leases' else 'txns' end and y.id = r.data ->> 'ref')
    union all
    -- العقد: النهاية قبل البداية
    select r.org_id, r.col, r.id, 'end', 'order', 'نهاية العقد', 'النهاية ' || left(r.data ->> 'end', 10) || ' قبل البداية ' || left(r.data ->> 'start', 10), null
    from r where r.col = 'leases' and r.data ->> 'end' ~ '^\d{4}-\d{2}-\d{2}$' and r.data ->> 'start' ~ '^\d{4}-\d{2}-\d{2}$' and r.data ->> 'end' < r.data ->> 'start'
    union all
    -- السند: التصنيف لا يناسب القبض أو الصرف
    select r.org_id, r.col, r.id, 'cat', 'match', 'التصنيف', 'تصنيف «' || left(r.data ->> 'cat', 30) || '» لا يناسب سند ' || case r.data ->> 'kind' when 'in' then 'قبض' else 'صرف' end, null
    from r where r.col = 'txns' and ((r.data ->> 'kind' = 'in' and r.data ->> 'cat' in ('صيانة','كهرباء وماء','رواتب عمال','نظافة','عمولة','رد تأمين','رد عربون','مصروفات إدارية'))
      or (r.data ->> 'kind' = 'out' and r.data ->> 'cat' in ('إيجار','عربون حجز','باقي الحجز','مستحقات إضافية','تأمين','رسوم خدمات')))
    union all
    -- السند: وحدته أو مستأجره يختلفان عن عقده
    select r.org_id, r.col, r.id, k.f, 'match', k.t, '«' || k.t || '» في السند ليس كما في العقد', null
    from r join public.records l on l.org_id = r.org_id and l.col = 'leases' and l.id = r.data ->> 'leaseId'
    cross join (values ('unitId','الوحدة'),('tenantId','المستأجر')) k(f, t)
    where r.col = 'txns' and coalesce(r.data ->> k.f, '') <> '' and r.data ->> k.f <> l.data ->> k.f
    union all
    -- السند والصيانة: العقار يختلف عن عقار الوحدة
    select r.org_id, r.col, r.id, 'propId', 'match', 'العقار', 'العقار يختلف عن عقار الوحدة', null
    from r join public.records u on u.org_id = r.org_id and u.col = 'units' and u.id = r.data ->> 'unitId'
    where r.col in ('txns','maint') and coalesce(r.data ->> 'propId', '') <> '' and r.data ->> 'propId' <> u.data ->> 'propId'
    union all
    -- الوحدة: عمارتها ليست من عمارات العقار
    select r.org_id, r.col, r.id, 'bld', 'link', 'العمارة', 'العمارة غير موجودة في العقار', null
    from r join public.records p on p.org_id = r.org_id and p.col = 'props' and p.id = r.data ->> 'propId'
    where r.col = 'units' and coalesce(r.data ->> 'bld', '') <> '' and not coalesce(p.data -> 'blds', '[]'::jsonb) @> jsonb_build_array(jsonb_build_object('id', r.data ->> 'bld'))
  ), one as (
    -- عناصر القائمة تُجمع: أول مثال وعددها، وحد أقصى 40 مخالفة للسجل
    select f.org_id, f.col, f.id, left(f.path, 80) as path, f.rule, min(coalesce(f.title, '')) as title,
      min(f.detail) || case when count(*) > 1 then ' (' || count(*) || ' مرات)' else '' end as detail, min(f.link_to) as link_to,
      row_number() over (partition by f.org_id, f.col, f.id order by left(f.path, 80), f.rule) as n
    from found f group by f.org_id, f.col, f.id, left(f.path, 80), f.rule
  )
  select o.org_id, o.col, o.id, o.path, o.rule, o.title, o.detail, o.link_to, r.demo, r.updated_by
  from one o join r on r.org_id = o.org_id and r.col = o.col and r.id = o.id where o.n <= 40;
end $$;
revoke execute on function private.rec_find(public.records[]) from public, anon, authenticated;

-- ===== 4) التسجيل: يكتب المخالفات الجديدة، ويختم ما صُحّح =====
create or replace function private.rec_log(p_rows public.records[]) returns int
language plpgsql set search_path = '' as $$
declare f jsonb; k int := 0;
begin
  select jsonb_agg(to_jsonb(x)) into f from private.rec_find(p_rows) x;
  if f is not null then
    insert into public.record_issues as i (org_id, col, rec_id, field, rule, title, detail, link_to, demo, by_id)
      select x.org_id, x.col, x.rec_id, x.field, x.rule, x.title, x.detail, x.link_to, x.demo, x.by_id
      from jsonb_to_recordset(f) x(org_id uuid, col text, rec_id text, field text, rule text, title text, detail text, link_to text, demo boolean, by_id uuid)
      order by 1, 2, 3, 4, 5
    on conflict (org_id, col, rec_id, field, rule) do update
      set title = excluded.title, detail = excluded.detail, link_to = excluded.link_to, demo = excluded.demo, by_id = excluded.by_id,
          at = case when i.fixed_at is null then i.at else now() end, fixed_at = null
      where i.fixed_at is not null or i.detail <> excluded.detail or i.link_to is distinct from excluded.link_to or i.demo <> excluded.demo;
    k := jsonb_array_length(f);
  end if;
  -- مخالفة قديمة لم تعد موجودة في السجل = صُحّحت
  update public.record_issues i set fixed_at = now()
    from unnest(p_rows) r
    where i.org_id = r.org_id and i.col = r.col and i.rec_id = r.id and i.fixed_at is null
      and (i.org_id, i.col, i.rec_id, i.field, i.rule) not in (
        select x.org_id, x.col, x.rec_id, x.field, x.rule from jsonb_to_recordset(coalesce(f, '[]'::jsonb)) x(org_id uuid, col text, rec_id text, field text, rule text));
  return k;
end $$;
revoke execute on function private.rec_log(public.records[]) from public, anon, authenticated;

-- يعمل بعد الحفظ مرة واحدة لكل طلب حفظ (لا لكل سجل)، فيرى كل ما وصل في الطلب نفسه
create or replace function private.rec_check() returns trigger
language plpgsql security definer set search_path = '' set lock_timeout = '500ms' as $$
declare a public.records[];
begin
  begin
    if tg_op = 'DELETE' then
      delete from public.record_issues i using o where i.org_id = o.org_id and i.col = o.col and i.rec_id = o.id;
      return null;
    end if;
    select array_agg(row(n.*)::public.records) into a from n;
    if a is null then return null; end if;
    perform private.rec_log(a);
    -- التطبيق يرسل السجلات على دفعات، فقد يصل العقد قبل وحدته: تزول المخالفة حين يصل السجل الناقص
    if tg_op = 'INSERT' then
      delete from public.record_issues i using n
        where i.org_id = n.org_id and i.link_to = n.col || ':' || n.id and i.fixed_at is null and i.rule = 'link';
    end if;
  exception when query_canceled or others then
    -- التسجيل لا يوقف الحفظ أبداً: أي خطأ هنا (حتى انتهاء المهلة) يُكتب في سجل الخادم فقط
    raise log 'rec_check: % %', sqlstate, sqlerrm;
  end;
  return null;
end $$;
revoke execute on function private.rec_check() from public, anon, authenticated;

drop trigger if exists rec_check_ins on public.records;
create trigger rec_check_ins after insert on public.records referencing new table as n for each statement execute function private.rec_check();
drop trigger if exists rec_check_upd on public.records;
create trigger rec_check_upd after update on public.records referencing new table as n for each statement execute function private.rec_check();
drop trigger if exists rec_check_del on public.records;
create trigger rec_check_del after delete on public.records referencing old table as o for each statement execute function private.rec_check();

-- ===== 5) فحص كل السجلات الموجودة (زر «فحص الآن») =====
create or replace function public.check_records(p_org uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare a public.records[]; c text := ''; i text := ''; k int := 0;
begin
  if auth.uid() is not null and not p_org = any (private.issue_orgs()) then raise exception 'not allowed' using errcode = '42501'; end if;
  loop
    select array_agg(x order by x.col, x.id) into a from (
      select r.* from public.records r where r.org_id = p_org and (r.col, r.id) > (c, i) order by r.col, r.id limit 1000) x;
    exit when a is null;
    k := k + private.rec_log(a);
    c := a[array_length(a, 1)].col; i := a[array_length(a, 1)].id;
  end loop;
  return k;
end $$;
revoke execute on function public.check_records(uuid) from public, anon;
grant execute on function public.check_records(uuid) to authenticated;
