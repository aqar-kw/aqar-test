// اختبار توزيع المخالصة النهائية: node tools/test-settle.mjs
import '../assets/ledger.js';
import '../assets/settle.js';
const G = globalThis.AqarSettle, L = globalThis.AqarLedger; let n = 0, bad = 0;
const t = (name, got, want) => { n++; if (JSON.stringify(got) !== JSON.stringify(want)) { bad++; console.log('✗', name, '| المتوقع', want, '| الناتج', got); } };
const r3 = v => Math.round(v * 1000) / 1000, sum = a => r3(a.reduce((s, x) => s + x.amount, 0));
const brief = p => [p.applied, p.refund, p.remain];
// مثال الخطة: كسر ديسمبر 193.548 + متأخر 50 + كهرباء 15 + تلفية 40، والتأمين المستلم 350
const ex = G.plan([{ id: 'a', bal: 243.548, held: 350 }], 15, 40);
t('مثال الخطة', brief(ex), [298.548, 51.452, 0]);
t('سنداته', ex.vouchers.map(v => [v.kind, v.cat, v.amount, v.by]), [['out', 'رد تأمين', 298.548, G.BY_DEP], ['out', 'رد تأمين', 51.452, ''], ['in', 'إيجار', 243.548, G.BY_DEP], ['in', 'مستحقات إضافية', 55, G.BY_DEP]]);
t('التأمين لا يكفي', brief(G.plan([{ id: 'a', bal: 500, held: 200 }], 0, 0)), [200, 0, 300]);
t('لا شيء عليه', brief(G.plan([{ id: 'a', bal: 0, held: 300 }])), [0, 300, 0]);
t('دفع مقدماً وخرج مبكراً', brief(G.plan([{ id: 'a', bal: -120, held: 300 }])), [0, 420, 0]);
t('المقدّم يغطي التلفية (على العقد نفسه)', brief(G.plan([{ id: 'a', bal: -120, held: 300 }], 0, 50)), [0, 370, 0]);
t('مقدّم في عقد ومتأخر في سابقه', (p => [p.offset, ...brief(p)])(G.plan([{ id: 'old', bal: 100, held: 300 }, { id: 'new', bal: -40, held: 0 }])), [40, 60, 240, 0]);
t('بلا تأمين ولا مستحق', G.plan([{ id: 'a', bal: 0, held: 0 }]).vouchers, []);
// 1000 حالة عشوائية: السندات تُصفّر التأمين وكل رصيد إلا الباقي على المستأجر
let k = 11; const rnd = m => (k = (k * 48271) % 2147483647) % m; let ok = 0;
for (let i = 0; i < 1000; i++) {
  const rows = Array.from({ length: 1 + rnd(3) }, (_, j) => ({ id: 'l' + j, bal: (rnd(3) ? 1 : -1) * rnd(900000) / 1000, held: rnd(2) ? rnd(700000) / 1000 : 0 }));
  const util = rnd(2) ? rnd(50000) / 1000 : 0, dmg = rnd(2) ? rnd(200000) / 1000 : 0, p = G.plan(rows, util, dmg), v = p.vouchers;
  const after = rows.map((r, j) => r3(r.bal + (j === rows.length - 1 ? util + dmg : 0) - sum(v.filter(x => x.leaseId === r.id && L.isPay(x))) + sum(v.filter(x => x.leaseId === r.id && L.isBack(x)))));
  const offs = v.filter(x => x.by), cash = v.filter(x => !x.by);
  ok += after.every(a => a >= 0) && r3(after.reduce((a, b) => a + b, 0)) === p.remain
    && rows.every(r => sum(v.filter(x => x.leaseId === r.id && x.cat === 'رد تأمين')) === r.held)
    && sum(offs.filter(x => x.kind === 'in')) === sum(offs.filter(x => x.kind === 'out')) && sum(cash) === p.refund && cash.every(x => x.kind === 'out')
    && !(p.remain > 0 && p.refund > 0) && v.every(x => x.amount > 0) ? 1 : 0;
}
t('1000 حالة عشوائية متسوية', ok, 1000);
console.log(bad ? bad + ' من ' + n + ' فشلت' : n + ' من ' + n + ' ناجحة'); process.exit(bad ? 1 : 0);
