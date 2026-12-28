#!/bin/bash
# اتصالان يسجّلان المستأجر نفسه في اللحظة نفسها (049): يُقبل واحد فقط. على قاعدة تجريبية: bash supabase/test_merge_parallel.sh "psql ... -d DB"
Q="$1 -qtA"; M=00000000-0000-0000-0000-0000000049f1
O=$($Q -c "insert into auth.users(id,email) values ('$M','p@49') on conflict do nothing" -c "insert into public.profiles(id,full_name) values ('$M','م') on conflict do nothing" -c "select set_config('request.jwt.claim.sub','$M',false)" -c "select public.create_org('التوازي','office')" | tail -1)
$Q -c "update private.dup_guard set on_ = true"
one() { $Q 2>&1 <<S
set role authenticated; select set_config('request.jwt.claim.sub','$M',false);
begin; insert into public.records(org_id,col,id,data,base_rev) values ('$O','tenants','p$1','{"id":"p$1","name":"سالم","phone":"99887766"}',0); select pg_sleep(1); commit;
S
}
one 1 > /tmp/mp1 & one 2 > /tmp/mp2 & wait
N=$($Q -c "select count(*) from public.records where org_id = '$O'"); E=$(cat /tmp/mp1 /tmp/mp2 | grep -c "مسجَّل من قبل")
[ "$N" = 1 ] && [ "$E" = 1 ] && echo "نجح: سُجّل واحد ورُفض الثاني" || echo "فشل: $N / $E"
