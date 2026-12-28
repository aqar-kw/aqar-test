-- اختبار سجل «الحفظ كما هو» للمبلغ الغريب (051) على قاعدة تجريبية: psql -f supabase/test_odd.sql
-- كل سطر في النتيجة يجب أن يكون t ، ولا يُشغَّل على القاعدة الفعلية.
\set ON_ERROR_STOP 1
\set MG '00000000-0000-0000-0000-0000000051a1'
\set AC '00000000-0000-0000-0000-0000000051b1'
\set X2 '00000000-0000-0000-0000-0000000051c1'
\set P1 '51000000-0000-4000-8000-000000000001'
\pset format unaligned
\pset tuples_only on
insert into auth.users(id, email) select x::uuid, 'u' || right(x, 4) || '@51' from unnest(array[:'MG',:'AC',:'X2']) x;
insert into public.profiles(id, full_name) values (:'MG','المدير'),(:'AC','المحاسب'),(:'X2','غريب') on conflict (id) do update set full_name = excluded.full_name;
select set_config('request.jwt.claim.sub', :'MG', false); select public.create_org('المبالغ','office') as org \gset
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
select pg_temp.yes('العقار', pg_temp.up(:'org','props',:'P1','{"name":"عمارة السالمية","ptype":"res"}'));
select pg_temp.yes('وحدة بلا قرار', pg_temp.up(:'org','units','u1',('{"no":"5","propId":"'||:'P1'||'","type":"شقة","floor":"1","rent":650}')::jsonb));
select pg_temp.is('لا سطر في السجل', (select count(*) from public.audit_log where org_id = :'org' and action = 'odd_ok' and row_key = 'u1') = 0);
select pg_temp.yes('الحفظ كما هو', pg_temp.up(:'org','units','u1',('{"no":"5","propId":"'||:'P1'||'","type":"شقة","floor":"1","rent":2,"oddOk":[{"id":"k1","k":"rent","t":"الإيجار","a":2,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"}]}')::jsonb));
select pg_temp.is('الخادم ختم الاسم والوقت', pg_temp.f(:'org','u1','{oddOk,0,by}') = 'المدير' and pg_temp.f(:'org','u1','{oddOk,0,byId}') = :'MG' and pg_temp.f(:'org','u1','{oddOk,0,at}') > '2026', pg_temp.f(:'org','u1','{oddOk}'));
select pg_temp.is('سطر واحد فيه المبلغ والمعتاد ومن حفظه', (select count(*) from public.audit_log where org_id = :'org' and action = 'odd_ok' and row_key = 'u1' and user_id = :'MG' and table_name = 'records.units' and after ->> 'a' = '2' and after ->> 'u' like '%650%' and after ->> 'by' = 'المدير' and after ->> 'name' = 'الوحدة 5 في عمارة السالمية') = 1, (select string_agg(after::text, ',') from public.audit_log where action = 'odd_ok' and org_id = :'org'));
select pg_temp.yes('حفظ لاحق بالقرار نفسه', pg_temp.up(:'org','units','u1',('{"no":"5","propId":"'||:'P1'||'","type":"شقة","floor":"1","rent":2,"oddOk":[{"id":"k1","k":"rent","t":"الإيجار","a":2,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"}],"notes":"س"}')::jsonb));
select pg_temp.is('لا يتكرر ولا يتغير ختمه', (select count(*) from public.audit_log where org_id = :'org' and action = 'odd_ok' and row_key = 'u1') = 1 and pg_temp.f(:'org','u1','{oddOk,0,by}') = 'المدير');
select pg_temp.yes('حفظ لاحق بلا الخانة', pg_temp.up(:'org','units','u1',('{"no":"5","propId":"'||:'P1'||'","type":"شقة","floor":"1","rent":2}')::jsonb));
select pg_temp.is('القرار لا يُمحى', pg_temp.f(:'org','u1','{oddOk,0,id}') = 'k1' and (select count(*) from public.audit_log where org_id = :'org' and action = 'odd_ok' and row_key = 'u1') = 1);
select pg_temp.yes('محاولة تغيير مبلغ القرار', pg_temp.up(:'org','units','u1',('{"no":"5","propId":"'||:'P1'||'","type":"شقة","floor":"1","rent":2,"oddOk":[{"id":"k1","k":"rent","t":"الإيجار","a":600,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"}]}')::jsonb));
select pg_temp.is('المبلغ المسجَّل ثابت', pg_temp.f(:'org','u1','{oddOk,0,a}') = '2');
select set_config('request.jwt.claim.sub', :'AC', false);
select pg_temp.yes('سند قبض من المحاسب', pg_temp.up(:'org','txns','t1',jsonb_build_object('kind','in','no','ق 1/2026','amount',9000,'date','2026-12-28','cat','إيجار','method','نقدي','propId',:'P1','unitId','u1','oddOk','[{"id":"k3","k":"amount","t":"الإيجار","a":9000,"d":"high","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"}]'::jsonb)));
select pg_temp.is('والمحاسب لا يقرأ سجل التدقيق', (select count(*) from public.audit_log where org_id = :'org' and action = 'odd_ok') = 0);
select set_config('request.jwt.claim.sub', :'MG', false);
select pg_temp.is('باسم المحاسب وبرقم السند', (select after ->> 'by' = 'المحاسب' and after ->> 'name' like 'سند قبض%1%' from public.audit_log where org_id = :'org' and action = 'odd_ok' and row_key = 't1'), (select after::text from public.audit_log where action = 'odd_ok' and row_key = 't1'));
select pg_temp.yes('قرار ثانٍ على الوحدة وعدد', pg_temp.up(:'org','units','u1',('{"no":"5","propId":"'||:'P1'||'","type":"شقة","floor":"1","rent":1,"oddOk":[{"id":"k1","k":"rent","t":"الإيجار","a":2,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"k4","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z","n":3}]}')::jsonb));
select pg_temp.is('سطران والثاني بعدده', (select count(*) from public.audit_log where org_id = :'org' and action = 'odd_ok' and row_key = 'u1') = 2 and pg_temp.f(:'org','u1','{oddOk,1,n}') = '3');
select pg_temp.yes('طلب صيانة', pg_temp.up(:'org','maint','m1',jsonb_build_object('title','مكيف','status','open','no','ص 1/2026','date','2026-12-28','propId',:'P1','cost',9000,'oddOk','[{"id":"k5","k":"rent","t":"الإيجار","a":9000,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"}]'::jsonb)));
select pg_temp.is('سُجِّل', (select count(*) from public.audit_log where org_id = :'org' and action = 'odd_ok' and row_key = 'm1') = 1);
select pg_temp.yes('مستأجر', pg_temp.up(:'org','tenants','n1','{"name":"سالم","phone":"99001122"}'));
select pg_temp.yes('عقد بإيجار رمزي', pg_temp.up(:'org','leases','l1',jsonb_build_object('no','ع 1/2026','unitId','u1','tenantId','n1','start','2026-12-01','rent',5,'oddOk','[{"id":"k6","k":"rent","t":"الإيجار","a":5,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"}]'::jsonb)));
select pg_temp.is('سُجِّل باسم العقد', (select after ->> 'name' like 'العقد %' from public.audit_log where org_id = :'org' and action = 'odd_ok' and row_key = 'l1'));
select pg_temp.yes('بيانات تجريبية', pg_temp.up(:'org','units','u2',('{"no":"6","propId":"'||:'P1'||'","type":"شقة","floor":"1","rent":1,"oddOk":[{"id":"k7","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"}],"demo":1}')::jsonb));
select pg_temp.is('لا تُكتب في السجل', (select count(*) from public.audit_log where org_id = :'org' and action = 'odd_ok' and row_key = 'u2') = 0);
select pg_temp.yes('وحدة بقرارات كثيرة', pg_temp.up(:'org','units','u3',('{"no":"7","propId":"'||:'P1'||'","type":"شقة","floor":"1","rent":1,"oddOk":[{"id":"z0","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"z1","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"z2","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"z3","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"z4","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"z5","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"z6","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"z7","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"z8","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"z9","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"z10","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"z11","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"z12","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"},{"id":"z13","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"}]}')::jsonb));
select pg_temp.is('عشرة على الأكثر في الحفظ الواحد', (select count(*) from public.audit_log where org_id = :'org' and action = 'odd_ok' and row_key = 'u3') = 10, (select count(*) from public.audit_log where org_id = :'org' and action = 'odd_ok' and row_key = 'u3')::text);
select pg_temp.no('حرف في المبلغ يُرفض من المخطط', pg_temp.up(:'org','units','u4',('{"no":"8","propId":"'||:'P1'||'","type":"شقة","floor":"1","rent":1,"oddOk":[{"id":"b","k":"rent","a":1,"d":"وسط"}]}')::jsonb), '23514');
select pg_temp.no('السجل لا يُعدَّل', format('update public.audit_log set after = null where org_id = %L and action = ''odd_ok''', :'org'), '');
select pg_temp.is('وبقيت بياناته', (select count(*) from public.audit_log where org_id = :'org' and action = 'odd_ok' and after is null) = 0);
select set_config('request.jwt.claim.sub', :'X2', false);
select pg_temp.no('الغريب لا يكتب', pg_temp.up(:'org','units','u5',('{"no":"9","propId":"'||:'P1'||'","type":"شقة","floor":"1","rent":1,"oddOk":[{"id":"k9","k":"rent","t":"الإيجار","a":1,"d":"low","u":"المسجل لهذه الوحدة 650 د.ك","by":"مزوَّر","byId":"x","at":"2020-01-01T00:00:00.000Z"}]}')::jsonb), '42501');
select pg_temp.is('ولا يقرأ', (select count(*) from public.audit_log where org_id = :'org' and action = 'odd_ok') = 0);
reset role;
select pg_temp.is('ولا أثر له في السجل', (select count(*) from public.audit_log where org_id = :'org' and action = 'odd_ok' and row_key = 'u5') = 0);
select pg_temp.is('لا خانة غير معروفة', not exists (select 1 from public.record_issues where org_id = :'org' and rule = 'unknown'), (select string_agg(field, ',') from public.record_issues where org_id = :'org'));
select ok, t, case when not ok then got end from want order by n;
select count(*) filter (where ok) || ' من ' || count(*) from want;
