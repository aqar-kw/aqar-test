#!/usr/bin/env bash
# اختبار التعديل المتزامن (047) باتصالين فعليين على قاعدة تجريبية فارغة طُبِّق عليها setup.sql. لا يُشغَّل على القاعدة الفعلية.
# الاستعمال: bash supabase/test_edit_guard_parallel.sh "psql -h /tmp -p 5499 -U postgres -d DB"
# 1) الأول يعدّل العقد ولا ينهي معاملته، والثاني يعدّله في اللحظة نفسها: ينتظر ثم يُرفض، ويبقى تعديل الأول.
# 2) 20 اتصالاً معاً على العقد نفسه وبالإصدار نفسه: ينجح واحد فقط.
set -euo pipefail
Q="$1 -v ON_ERROR_STOP=1 -qtA"; MG=00000000-0000-0000-0000-0000000047f1; P=47000000-0000-4000-8000-0000000000f1; bad=0
ORG=$($Q <<S | tail -1
insert into auth.users(id,email) values ('$MG','par@47'); insert into public.profiles(id,full_name) values ('$MG','م') on conflict do nothing;
select set_config('request.jwt.claim.sub','$MG',false); select public.create_org('التعديل المتزامن','office');
S
)
as="set role authenticated; set request.jwt.claim.sub = '$MG';"
$Q <<S
$as insert into public.records(org_id,col,id,data) values ('$ORG','props','$P','{"id":"$P","name":"ع","ptype":"inv"}'),('$ORG','tenants','n1','{"id":"n1","name":"م"}'),
  ('$ORG','units','u1','{"id":"u1","propId":"$P","no":"1"}'),('$ORG','leases','l1','{"id":"l1","no":"ع 1/2026","unitId":"u1","tenantId":"n1","start":"2026-01-01","rent":300}');
S
up() { echo "insert into public.records(org_id,col,id,data,base_rev,wid) values ('$ORG','leases','l1','{\"id\":\"l1\",\"no\":\"ع 1/2026\",\"unitId\":\"u1\",\"tenantId\":\"n1\",\"start\":\"2026-01-01\",\"rent\":$2}',$1,'w$2') on conflict (org_id,col,id) do update set data=excluded.data, base_rev=excluded.base_rev, wid=excluded.wid;"; }
now() { $Q -c "select rev||' '||(data->>'rent') from public.records where org_id='$ORG' and id='l1'"; }
ok() { if [ "$2" = "$3" ]; then echo "t $1 ($2)"; else echo "f $1: ظهر «$2» والمتوقع «$3»"; bad=1; fi; }

$Q -c "$as begin; $(up 1 350) select pg_sleep(1.5); commit;" >/dev/null & a=$!; sleep .5; s=$(date +%s%N)
if e=$($Q -v VERBOSITY=verbose -c "$as $(up 1 280)" 2>&1); then echo "f الثاني قُبل"; bad=1; else ok "الثاني رُفض بالرمز" "$(grep -o KT409 <<<"$e" | head -1)" KT409; fi
w=$(( ($(date +%s%N) - s) / 1000000 )); wait $a; [ $w -gt 500 ] && echo "t وانتظر الأول ($w ملّي ثانية)" || { echo "f لم ينتظر ($w)"; bad=1; }
ok "وبقي تعديل الأول" "$(now)" "2 350"
$Q -c "$as $(up 2 280)"; ok "ثم قُبل بعد التحميل" "$(now)" "3 280"

t=$(mktemp -d); for i in $(seq 1 20); do ( $Q -c "$as $(up 3 $((400+i)))" >/dev/null 2>&1 && touch "$t/$i" || true ) & done; wait
ok "من 20 معاً نجح" "$(ls "$t" | wc -l)" 1; ok "والمحفوظ هو الناجح" "$(now)" "4 $((400+$(ls "$t")))"; rm -r "$t"
[ $bad = 0 ] && echo "نجح الاختبار" || { echo "فشل الاختبار"; exit 1; }
