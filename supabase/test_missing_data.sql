-- فحص 066 على قاعدة محلية فقط (ليس على قاعدة الموقع). كل سطر يجب أن يبدأ بـ ok
begin;
create or replace function pg_temp.chk(n text, v boolean) returns void language plpgsql as $$ begin raise notice '% %', case when v then 'ok  ' else 'FAIL' end, n; end $$;
create or replace function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlerrm; end $$;
create or replace function pg_temp.uid(n int) returns text language sql as $$ select 'f6500000-0000-0000-0000-00000000000' || n $$;
create or replace function pg_temp.me(n int) returns void language sql as $$ select set_config('request.jwt.claim.sub', pg_temp.uid(n), true), set_config('request.jwt.claims', '{"sub":"' || pg_temp.uid(n) || '","role":"authenticated"}', true) $$;
create or replace function pg_temp.ins(c text, i text, d jsonb) returns text language sql as $$ select pg_temp.err(format('insert into public.records(org_id,col,id,data) values (%L,%L,%L,%L)', 'fa000000-0000-0000-0000-000000000066', c, i, d || jsonb_build_object('id', i))) $$;
create or replace function pg_temp.upd(c text, i text, d jsonb) returns text language plpgsql as $$ declare k int; begin update public.records set data = data || d where org_id = 'fa000000-0000-0000-0000-000000000066' and col = c and id = i; get diagnostics k = row_count; return case when k = 0 then 'لا صف' else '' end; exception when others then return sqlerrm; end $$;
create or replace function pg_temp.today() returns text language sql as $$ select to_char(now() at time zone 'Asia/Kuwait', 'YYYY-MM-DD') $$;
create or replace function pg_temp.d(i text) returns jsonb language sql as $$ select data from public.records where org_id = 'fa000000-0000-0000-0000-000000000066' and id = i $$;
\set o '''fa000000-0000-0000-0000-000000000066'''
\set P1 '''aaaaaaaa-0000-0000-0000-000000000001'''
insert into public.organizations(id, name, status) values (:o, 'منشأة', 'active');
insert into auth.users(id, email) select ('f6500000-0000-0000-0000-00000000000' || n)::uuid, 'p65-' || n || '@x.t' from generate_series(1, 6) n;
insert into public.profiles(id, full_name) select ('f6500000-0000-0000-0000-00000000000' || n)::uuid, (array['المالك','المدير','المحاسب','الصيانة','المشاهد','الحارس'])[n] from generate_series(1, 6) n on conflict (id) do update set full_name = excluded.full_name;
insert into public.memberships(org_id, user_id, role, all_props) select :o, ('f6500000-0000-0000-0000-00000000000' || n)::uuid, (array['manager','manager','accountant','maint','viewer','guard'])[n], true from generate_series(1, 6) n;

create or replace function pg_temp.st(q text) returns jsonb language sql as $$ select coalesce((select data from public.records where org_id = 'fa000000-0000-0000-0000-000000000066' and id = q), '{}') $$;
create or replace function pg_temp.lease(i text, t text, u text, more jsonb default '{}') returns text language sql as $$ select pg_temp.ins('leases', i, jsonb_build_object('unitId',u,'tenantId',t,'start','2027-01-01','end','2027-12-31','rent',200) || more) $$;
create or replace function pg_temp.paper(i text, t text, k text, more jsonb default '{}') returns text language sql as $$ select pg_temp.ins('docs', i, jsonb_build_object('type','id','title',k,'tenantId',t,'paper',k,'files',jsonb_build_array(jsonb_build_object('name','a.jpg','path','fa000000-0000-0000-0000-000000000066/_/' || i || '/a.jpg','size',1))) || more) $$;
create or replace function pg_temp.gate() returns int language sql as $$ select count(*)::int from public.record_issues where org_id = 'fa000000-0000-0000-0000-000000000066' and col = 'gate' $$;

select pg_temp.me(2); set local role authenticated;
select pg_temp.chk('عقار ووحدات ومستأجرون', pg_temp.ins('props',:P1,'{"name":"أ","ptype":"inv"}') = ''
  and pg_temp.ins('units','u1',jsonb_build_object('propId',:P1,'no','1')) = '' and pg_temp.ins('units','u2',jsonb_build_object('propId',:P1,'no','2')) = ''
  and pg_temp.ins('units','u3',jsonb_build_object('propId',:P1,'no','3')) = '' and pg_temp.ins('units','u4',jsonb_build_object('propId',:P1,'no','4')) = ''
  and pg_temp.ins('tenants','t1','{"name":"فرد","kind":"فرد"}') = '' and pg_temp.ins('tenants','t2','{"name":"شركة","kind":"شركة"}') = '');
select pg_temp.chk('مالك شركة', pg_temp.ins('owners','o1','{"name":"م","kind":"company","cr":"123","signer":"س"}') = '');
select pg_temp.chk('مالك وكيل', pg_temp.ins('owners','o2','{"name":"ن","kind":"agent","agent":"و","poaNo":"7","poaTo":"2027-02-01"}') = '');
select pg_temp.chk('نوع مالك غير معروف يُرفض', pg_temp.ins('owners','o3','{"name":"م","kind":"x"}') <> '');
select pg_temp.chk('وضع البوابة تسجيل: العقد يمر', pg_temp.lease('L1','t1','u1') = '');
reset role;
select pg_temp.chk('وسُجّلت مخالفة', pg_temp.gate() = 1);
update private.rec_modes set mode = 'reject' where col = 'gate';
select pg_temp.me(2); set local role authenticated;
select pg_temp.chk('المنع: أوراق ناقصة تُرفض', pg_temp.lease('L2','t1','u2') like '%أوراق المستأجر ناقصة%');
select pg_temp.chk('تعديل العقد القديم لا يتأثر', pg_temp.upd('leases','L1','{"rent":210}') = '');
select pg_temp.chk('التجديد (from) لا يتأثر', pg_temp.lease('L3','t1','u1','{"from":"L1","start":"2028-01-01","end":"2028-12-31"}') = '');
select pg_temp.chk('عقد جديد لنفس المستأجر والوحدة لا يتأثر', pg_temp.lease('L4','t1','u1','{"start":"2029-01-01","end":"2029-12-31"}') = '');
select pg_temp.chk('ورقة واحدة لا تكفي', pg_temp.paper('d1','t1','id') = '' and pg_temp.lease('L2','t1','u2') like '%شهادة الراتب%');
select pg_temp.chk('المرفوعة قيد المراجعة تكفي', pg_temp.paper('d2','t1','pay','{"rv":{"st":"review"}}') = '' and pg_temp.lease('L2','t1','u2') = '');
select pg_temp.chk('رفض بلا سبب يُرفض', pg_temp.upd('docs','d2','{"rv":{"st":"rej"}}') like '%سبب رفض%');
select pg_temp.chk('المدير يرفض بسبب ويختم الخادم', pg_temp.upd('docs','d2','{"rv":{"st":"rej","why":"غير واضحة"}}') = '' and pg_temp.st('d2') -> 'rv' ->> 'byId' = pg_temp.uid(2));
select pg_temp.chk('المرفوضة لا تكفي', pg_temp.lease('L5','t1','u3') like '%شهادة الراتب%');
select pg_temp.chk('المنتهية لا تكفي', pg_temp.upd('docs','d2','{"rv":{"st":"ok"},"exp":"2026-01-01"}') = '' and pg_temp.lease('L5','t1','u3') <> '');
select pg_temp.chk('تجاوز المدير بلا سبب يُرفض', pg_temp.lease('L5','t1','u3','{"ovr":{"reason":" "}}') like '%سبباً%');
select pg_temp.chk('تجاوز المدير بسبب يمر', pg_temp.lease('L5','t1','u3','{"ovr":{"reason":"وعد بإحضارها","miss":["شهادة الراتب"]}}') = '');
select pg_temp.chk('التجاوز لا يُحذف ولا يتغير', pg_temp.upd('leases','L5','{"ovr":null}') = '' and pg_temp.st('L5') -> 'ovr' ->> 'reason' = 'وعد بإحضارها');
select pg_temp.chk('ختم المراجعة يبقى عند إعادة الإرسال', pg_temp.upd('docs','d1','{"rv":{"st":"ok"}}') = '' and pg_temp.upd('docs','d1','{"rv":{"st":"ok","at":"2020-01-01T00:00:00.000Z"}}') = '' and pg_temp.st('d1') -> 'rv' ->> 'at' > '2026');
select pg_temp.chk('شركة: تلزم أوراقها', pg_temp.lease('L6','t2','u4') like '%السجل التجاري%');
select pg_temp.chk('ضامن', pg_temp.ins('grnt','g1',jsonb_build_object('leaseId','L5','propId',:P1,'name','ض','rel','أخ')) = '');
select pg_temp.chk('ضامن ثانٍ للعقد نفسه يُرفض', pg_temp.ins('grnt','g2',jsonb_build_object('leaseId','L5','propId',:P1,'name','ض2')) <> '');
reset role;
select pg_temp.chk('التجاوز في سجل التدقيق', exists (select 1 from public.audit_log where action = 'lease_override' and row_key = 'L5' and after ->> 'reason' = 'وعد بإحضارها'));

select pg_temp.me(3); set local role authenticated;
select pg_temp.chk('المحاسب: لا تجاوز', pg_temp.lease('L6','t2','u4','{"ovr":{"reason":"x"}}') like '%للمدير%');
select pg_temp.chk('المحاسب: لا يدّعي الاستيراد', pg_temp.lease('L6','t2','u4','{"imp":1}') like '%للمدير%');
select pg_temp.chk('المحاسب: يراجع ورقة', pg_temp.upd('docs','d1','{"rv":{"st":"ok"}}') = '');
select pg_temp.chk('المحاسب: يقرأ المالك ولا يعدله', (select count(*) from public.records where col = 'owners') = 2 and (pg_temp.ins('owners','o9','{"name":"x","kind":"person"}') <> ''));
select pg_temp.chk('المحاسب: يقرأ الضامن', (select count(*) from public.records where col = 'grnt') = 1);
reset role;
select pg_temp.me(4); set local role authenticated;
select pg_temp.chk('الصيانة لا ترى المالك ولا الضامن', (select count(*) from public.records where col in ('owners','grnt')) = 0);
reset role;
select pg_temp.me(5); set local role authenticated;
select pg_temp.chk('المشاهد لا يراجع', pg_temp.upd('docs','d1','{"rv":{"st":"rej","why":"x"}}') <> '' or pg_temp.st('d1') -> 'rv' ->> 'st' = 'ok');
reset role;
select pg_temp.me(6); set local role authenticated;
select pg_temp.chk('الحارس لا يرى المالك ولا الضامن', (select count(*) from public.records where col in ('owners','grnt')) = 0);
reset role;
rollback;
