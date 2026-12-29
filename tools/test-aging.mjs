// اختبار المتأخر وأعماره (assets/ledger.js): node tools/test-aging.mjs
import assert from 'node:assert';
await import('../assets/ledger.js'); await import('../assets/due.js');
const L = globalThis.AqarLedger, D = globalThis.AqarDue;
let n = 0; const eq = (a, b, m) => { assert.deepStrictEqual(a, b, m); n++; };
const last = d => D.last(d, { d: 0, g: 5 }), today = '2026-12-29', at = '2026-12-30';
const rent = (date, a = 200) => ({ date, a }), pay = (amount, cat = 'إيجار') => ({ amount, cat, at });
const five = ['2026-08-01', '2026-09-01', '2026-10-01', '2026-11-01', '2026-12-01'].map(d => rent(d));
let r = L.aging({ dues: five, pays: [pay(250)], last, today });
eq(r.by, [0, 200, 200, 200, 150], 'الدفعة الجزئية تنقص الأقدم');
eq(r.late, 750); eq(r.age, 114);
// في المهلة: لم يستحق بعد
r = L.aging({ dues: [rent('2026-12-27')], pays: [], last, today }); eq([r.by[0], r.late], [200, 0]);
// الحدود
eq([1, 30, 31, 60, 61, 90, 91].map(L.bucket), [1, 1, 2, 2, 3, 3, 4]);
// مستحق إضافي قديم مع إيجار دُفع: يظهر متأخراً وإن كان صافي الرصيد يغطيه
r = L.aging({ dues: [{ date: '2026-11-10', a: 100, oth: 1 }, rent('2026-12-28')], pays: [pay(200)], last, today }); eq([r.late, r.wait], [100, 0]);
// شيك لم يحل: ليس متأخراً ولا مدفوعاً
const jan = [rent('2026-12-01'), rent('2027-01-01')];
r = L.aging({ dues: jan, pays: [pay(200)], cheques: [{ due: '2027-01-01', amount: 200 }], last, today: '2027-01-03', upto: '2027-01-03' }); eq([r.late, r.wait, r.chq, r.rem], [0, 0, 200, 200]);
// حلّ موعده وما زال في المهلة، ثم مضت
const q = { dues: [rent('2026-12-01')], pays: [], cheques: [{ due: '2026-12-20', amount: 200 }], last };
eq(L.aging({ ...q, today: '2026-12-25' }).late, 0); eq(L.aging({ ...q, today: '2026-12-26' }).late, 200); eq(L.aging({ ...q, today: '2026-12-26' }).chq, 0);
// شيك يناير ارتجع: شيك فبراير لا يغطي يناير
r = L.aging({ dues: [rent('2027-01-01'), rent('2027-02-01')], pays: [], cheques: [{ due: '2027-02-01', amount: 200 }], last, today: '2027-01-10', upto: '2027-01-10' }); eq([r.late, r.chq], [200, 0]);
// شيك شهر قادم لا يخفي متأخراً قديماً
r = L.aging({ dues: [rent('2026-10-01'), rent('2027-03-01')], pays: [], cheques: [{ due: '2027-03-01', amount: 200 }], last, today }); eq(r.late, 200);
// المردود من المدفوع يعود مستحقاً
r = L.aging({ dues: [rent('2026-11-01')], pays: [pay(200)], back: 50, last, today }); eq(r.late, 50);
// رد المدفوع مقدماً (زيادة على المستحقات) لا يصير متأخراً، وما زاد على الزيادة يعود
r = L.aging({ dues: [rent('2026-11-01')], pays: [pay(300)], back: 65, last, today }); eq(r.late, 0);
r = L.aging({ dues: [rent('2026-11-01')], pays: [pay(300)], back: 130, last, today }); eq(r.late, 30);
console.log('نجح', n, 'فحصاً');
