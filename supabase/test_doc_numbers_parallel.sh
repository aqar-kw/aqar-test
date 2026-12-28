#!/usr/bin/env bash
# اختبار التزامن للترقيم (046) على قاعدة تجريبية فارغة طُبِّق عليها setup.sql. لا يُشغَّل على القاعدة الفعلية.
# الاستعمال: bash supabase/test_doc_numbers_parallel.sh "psql -h /tmp -p 5499 -U postgres -d DB"
# 1) عقدان باتصالين: الأول يحجز رقمه ولا ينهي معاملته، والثاني يطلب رقمه في اللحظة نفسها. ومثلهما سندا قبض.
# 2) 20 اتصالاً معاً، كل منها يحفظ عقداً وسند قبض.
set -euo pipefail
Q="$1 -v ON_ERROR_STOP=1 -qtA"; MG=00000000-0000-0000-0000-0000000046f1; P=46000000-0000-4000-8000-0000000000f1; Y=$(date +%Y); bad=0
ORG=$($Q <<S | tail -1
insert into auth.users(id,email) values ('$MG','par@46'); insert into public.profiles(id,full_name) values ('$MG','م') on conflict do nothing;
select set_config('request.jwt.claim.sub','$MG',false); select public.create_org('التزامن','office');
S
)
as="set role authenticated; set request.jwt.claim.sub = '$MG';"
$Q <<S
$as insert into public.records(org_id,col,id,data) values ('$ORG','props','$P','{"id":"$P","name":"ع","ptype":"inv"}'),('$ORG','tenants','n1','{"id":"n1","name":"م"}');
insert into public.records(org_id,col,id,data) select '$ORG','units','u'||i,jsonb_build_object('id','u'||i,'propId','$P','no',i::text) from generate_series(1,40) i;
S
lease() { echo "insert into public.records(org_id,col,id,data) values ('$ORG','leases','l$1','{\"id\":\"l$1\",\"no\":\"عقد ?/$Y\",\"unitId\":\"u$1\",\"tenantId\":\"n1\",\"start\":\"2026-01-01\",\"rent\":100}');"; }
rcpt() { echo "insert into public.records(org_id,col,id,data) values ('$ORG','txns','t$1','{\"id\":\"t$1\",\"no\":\"ق ?/$Y\",\"kind\":\"in\",\"cat\":\"أخرى\",\"propId\":\"$P\",\"amount\":1,\"date\":\"$(TZ=Asia/Kuwait date +%F)\"}');"; }
ok() { if [ "$2" = "$3" ]; then echo "t $1 ($2)"; else echo "f $1: ظهر «$2» والمتوقع «$3»"; bad=1; fi; }
no() { $Q -c "select data->>'no' from public.records where org_id='$ORG' and col='$1' and id='$2'"; }

pair() { # الأول يبقي معاملته مفتوحة ثانية ونصفاً
  $Q -c "$as begin; $($1 1) select pg_sleep(1.5); commit;" >/dev/null & a=$!; sleep .5; s=$(date +%s%N)
  $Q -c "$as $($1 2)"; w=$(( ($(date +%s%N) - s) / 1000000 )); wait $a
  [ $w -gt 500 ] && echo "t الثاني انتظر الأول ($w ملّي ثانية)" || { echo "f الثاني لم ينتظر ($w)"; bad=1; }; }
pair lease; ok "العقد الأول" "$(no leases l1)" "عقد 1/$Y"; ok "العقد الثاني" "$(no leases l2)" "عقد 2/$Y"
pair rcpt;  ok "سند القبض الأول" "$(no txns t1)" "ق 1/$Y"; ok "سند القبض الثاني" "$(no txns t2)" "ق 2/$Y"

pids=(); for i in $(seq 3 22); do $Q -c "$as $(lease $i)" -c "$(rcpt $i)" & pids+=($!); done; for p in "${pids[@]}"; do wait $p || { echo "f حفظ فشل"; bad=1; }; done
for c in leases txns; do ok "$c: 22 رقماً مختلفاً من 1 إلى 22 بلا فجوة" "$($Q -c "select count(*)||' '||count(distinct data->>'no')||' '||max(substring(data->>'no' from ' ([0-9]+)/')::int) from public.records where org_id='$ORG' and col='$c'")" "22 22 22"; done
[ $bad = 0 ] && echo "نجح الاختبار" || { echo "فشل الاختبار"; exit 1; }
