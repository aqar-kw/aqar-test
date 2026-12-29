-- اختبار طبيعة ملكية الشاليه وقرار أملاك الدولة (053) على قاعدة تجريبية: psql -f supabase/test_state_land.sql
-- كل سطر في النتيجة يجب أن يكون t ، ولا يُشغَّل على القاعدة الفعلية.
\set ON_ERROR_STOP 1
\set MG '00000000-0000-0000-0000-0000000053a1'
\set AC '00000000-0000-0000-0000-0000000053b1'
\set X2 '00000000-0000-0000-0000-0000000053c1'
\set P1 '53000000-0000-4000-8000-000000000001'
\pset format unaligned
\pset tuples_only on
insert into auth.users(id, email) select x::uuid, 'u' || right(x, 4) || '@53' from unnest(array[:'MG',:'AC',:'X2']) x;
insert into public.profiles(id, full_name) values (:'MG','المدير'),(:'AC','المحاسب'),(:'X2','غريب') on conflict (id) do update set full_name = excluded.full_name;
select set_config('request.jwt.claim.sub', :'MG', false); select public.create_org('الشاليهات','office') as org \gset
insert into public.memberships(org_id,user_id,role,all_props,prop_ids,perms) values (:'org',:'AC','accountant',true,'{}','{}');
create temp table want(n serial, t text, ok boolean, got text);
grant all on want to authenticated; grant all on sequence want_n_seq to authenticated;
create function pg_temp.is(p_t text, p_ok boolean, p_got text default null) returns void language sql as $$ insert into want(t, ok, got) values (p_t, coalesce(p_ok, false), p_got) $$;
create function pg_temp.err(q text) returns text language plpgsql as $$ begin execute q; return ''; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
create function pg_temp.no(p_t text, q text, p_part text) returns void language plpgsql as $$ declare e text := pg_temp.err(q); begin insert into want(t, ok, got) values (p_t, position(p_part in e) > 0, e); end $$;
create function pg_temp.yes(p_t text, q text) returns void language plpgsql as $$ declare e text := pg_temp.err(q); begin insert into want(t, ok, got) values (p_t, e = '', e); end $$;
create function pg_temp.up(o text, c text, i text, d jsonb) returns text language sql as $$
  select format('insert into public.records(org_id,col,id,data,base_rev,wid) values (%L,%L,%L,%L,0,%L) on conflict (org_id,col,id) do update set data = excluded.data, base_rev = %s, wid = excluded.wid', o, c, i, (d || jsonb_build_object('id', i))::text, md5(d::text),
    coalesce((select r.rev from public.records r where r.org_id = o::uuid and r.col = c and r.id = i), 0)) $$;
create function pg_temp.f(o text, i text, p text[]) returns text language sql as $$ select data #>> p from public.records where org_id = o::uuid and id = i $$;

set role authenticated;
select pg_temp.yes('العقار', pg_temp.up(:'org','props',:'P1','{"name":"شاليهات الخيران","ptype":"chalet"}'));
select pg_temp.yes('شاليه أملاك دولة', pg_temp.up(:'org','units','u1',('{"no":"1","propId":"'||:'P1'||'","type":"شاليه","floor":"C","land":"أملاك دولة"}')::jsonb));
select pg_temp.yes('شاليه ملك خاص', pg_temp.up(:'org','units','u2',('{"no":"2","propId":"'||:'P1'||'","type":"شاليه","floor":"C","land":"ملك خاص"}')::jsonb));
select pg_temp.yes('شاليه قديم بلا تحديد', pg_temp.up(:'org','units','u3',('{"no":"3","propId":"'||:'P1'||'","type":"شاليه","floor":"C"}')::jsonb));
select pg_temp.no('قيمة أخرى تُرفض', pg_temp.up(:'org','units','u4',('{"no":"4","propId":"'||:'P1'||'","type":"شاليه","floor":"C","land":"غيره"}')::jsonb), '23514');
-- 054: تاريخ انتهاء الترخيص
select pg_temp.yes('تاريخ الترخيص يُقبل', pg_temp.up(:'org','units','u7',('{"no":"u7","propId":"'||:'P1'||'","type":"شاليه","floor":"C","land":"أملاك دولة","landTo":"2027-01-15"}')::jsonb));
select pg_temp.no('تاريخ غير صحيح يُرفض', pg_temp.up(:'org','units','u8',('{"no":"u8","propId":"'||:'P1'||'","type":"شاليه","floor":"C","land":"أملاك دولة","landTo":"قريباً"}')::jsonb), '23514');
select pg_temp.yes('الضيف', pg_temp.up(:'org','tenants','n1','{"name":"سالم","phone":"99001122"}'));
select pg_temp.yes('حجز بلا قرار لا يُمنع', pg_temp.up(:'org','leases','l0','{"no":"ح 1/2026","unitId":"u1","tenantId":"n1","start":"2026-11-01","end":"2026-11-02","rent":70,"bk":{"per":"d"}}'));
select pg_temp.is('ولا سطر له', (select count(*) from public.audit_log where org_id = :'org' and action = 'land_ok' and row_key = 'l0') = 0);
select pg_temp.yes('حجز مع القرار', pg_temp.up(:'org','leases','l1','{"no":"ح 2/2026","unitId":"u1","tenantId":"n1","start":"2026-12-29","end":"2026-12-30","rent":70,"bk":{"per":"d"},"landOk":[{"id":"k1","u":"u1","s":"2026-12-29","e":"2026-12-30","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"}]}'));
select pg_temp.is('الخادم ختم الاسم والوقت', pg_temp.f(:'org','l1','{landOk,0,by}') = 'المدير' and pg_temp.f(:'org','l1','{landOk,0,byId}') = :'MG' and pg_temp.f(:'org','l1','{landOk,0,at}') > '2026');
select pg_temp.is('سطر واحد في سجل التدقيق باسم من أكمل', (select count(*) from public.audit_log where org_id = :'org' and action = 'land_ok' and row_key = 'l1' and user_id = :'MG' and after ->> 'by' = 'المدير' and after ->> 'u' = 'u1' and after ->> 'name' <> '') = 1);
select pg_temp.yes('حفظ لاحق بالقرار نفسه', pg_temp.up(:'org','leases','l1','{"no":"ح 2/2026","unitId":"u1","tenantId":"n1","start":"2026-12-29","end":"2026-12-30","rent":75,"bk":{"per":"d"},"landOk":[{"id":"k1","u":"u1","s":"2026-12-29","e":"2026-12-30","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"}]}'));
select pg_temp.is('لا يتكرر', (select count(*) from public.audit_log where org_id = :'org' and action = 'land_ok' and row_key = 'l1') = 1 and pg_temp.f(:'org','l1','{landOk,0,by}') = 'المدير');
select pg_temp.yes('حفظ لاحق بلا الخانة', pg_temp.up(:'org','leases','l1','{"no":"ح 2/2026","unitId":"u1","tenantId":"n1","start":"2026-12-29","end":"2026-12-30","rent":80,"bk":{"per":"d"}}'));
select pg_temp.is('القرار لا يُمحى', pg_temp.f(:'org','l1','{landOk,0,id}') = 'k1' and pg_temp.f(:'org','l1','{rent}') = '80');
select pg_temp.yes('محاولة تغيير القرار', pg_temp.up(:'org','leases','l1','{"no":"ح 2/2026","unitId":"u1","tenantId":"n1","start":"2026-12-29","end":"2026-12-30","rent":80,"bk":{"per":"d"},"landOk":[{"id":"k1","u":"u9","s":"2026-12-29","e":"2026-12-30","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"}]}'));
select pg_temp.is('بقي كما هو', pg_temp.f(:'org','l1','{landOk,0,u}') = 'u1');
select set_config('request.jwt.claim.sub', :'AC', false);
select pg_temp.is('المحاسب لا يقرأ السجل', (select count(*) from public.audit_log where org_id = :'org' and action = 'land_ok' and row_key = 'l1') = 0);
select set_config('request.jwt.claim.sub', :'MG', false);
select pg_temp.yes('تمديد بقرار ثانٍ', pg_temp.up(:'org','leases','l1','{"no":"ح 2/2026","unitId":"u1","tenantId":"n1","start":"2026-12-29","end":"2026-12-31","rent":80,"bk":{"per":"d"},"landOk":[{"id":"k1","u":"u1","s":"2026-12-29","e":"2026-12-30","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"k2","u":"u1","s":"2026-12-29","e":"2026-12-31"}]}'));
select pg_temp.is('قراران وسطران', (select count(*) from public.audit_log where org_id = :'org' and action = 'land_ok' and row_key = 'l1') = 2 and pg_temp.f(:'org','l1','{landOk,1,by}') = 'المدير');
select pg_temp.no('خانة غير معروفة في القرار', pg_temp.up(:'org','leases','l5','{"no":"ح 5/2026","unitId":"u1","tenantId":"n1","start":"2026-10-01","end":"2026-10-02","rent":70,"bk":{"per":"d"},"landOk":[{"id":"z","x":"1"}]}'), '23514');
select pg_temp.yes('بيانات تجريبية', pg_temp.up(:'org','leases','l6','{"no":"ح 6/2026","unitId":"u1","tenantId":"n1","start":"2026-10-05","end":"2026-10-06","rent":70,"bk":{"per":"d"},"landOk":[{"id":"k1","u":"u1","s":"2026-12-29","e":"2026-12-30","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"}],"demo":1}'));
select pg_temp.is('لا تُكتب في السجل', (select count(*) from public.audit_log where org_id = :'org' and action = 'land_ok' and row_key = 'l6') = 0);
select set_config('request.jwt.claim.sub', :'X2', false);
select pg_temp.no('الغريب لا يكتب', pg_temp.up(:'org','leases','l7','{"no":"ح 7/2026","unitId":"u1","tenantId":"n1","start":"2026-09-01","end":"2026-09-02","rent":70,"bk":{"per":"d"},"landOk":[{"id":"k1","u":"u1","s":"2026-12-29","e":"2026-12-30","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"}]}'), '42501');
reset role;
select pg_temp.is('ولا أثر له في السجل', (select count(*) from public.audit_log where org_id = :'org' and action = 'land_ok' and row_key = 'l7') = 0);
select pg_temp.is('لا خانة غير معروفة', not exists (select 1 from public.record_issues where org_id = :'org' and rule = 'unknown'), (select string_agg(field, ',') from public.record_issues where org_id = :'org'));
select ok, t, case when not ok then got end from want order by n;
select count(*) filter (where ok) || ' من ' || count(*) from want;
