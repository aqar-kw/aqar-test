// اختبار تسوية الكشوف: node tools/test-ledger.mjs
import '../assets/ledger.js';
const G = globalThis.AqarLedger; let n = 0, bad = 0;
const t = (name, got, want) => { n++; if (JSON.stringify(got) !== JSON.stringify(want)) { bad++; console.log('✗', name, '| المتوقع', want, '| الناتج', got); } };
const r3 = v => Math.round(v * 1000) / 1000, add = (rs, k) => r3(rs.reduce((s, r) => s + r[k], 0));
const tx = (kind, cat, amount, date) => ({ kind, cat, amount, date }), A = '2026-01-01', Z = '2026-12-31';
const due = (amount, date) => ({ date, plus: amount }), paid = txs => txs.filter(G.isPay).map(x => ({ date: x.date, minus: x.amount }));
// كشف بسيط: مستحق 100 ومدفوع 100
t('الكشف البسيط صفر', G.run([due(100, A), ...paid([tx('in', 'إيجار', 100, A)])], A, Z).bal, 0);
// تأمين 260 على دفعتين مع إيجار 100 دُفع منه 60
const one = [tx('in', 'تأمين', 200, '2026-03-01'), tx('in', 'تأمين', 60, '2026-03-05'), tx('in', 'إيجار', 60, '2026-03-05')];
const s = G.run([due(100, '2026-03-01'), ...paid(one)], A, Z), d = G.deposit(one, A, Z), f = G.flow(one, A, Z);
t('الرصيد 40', [s.plus, s.minus, s.bal], [100, 60, 40]); t('التأمين 260 محتفظ به', [d.plus, d.minus, d.held], [260, 0, 260]);
t('الوارد بلا تأمين', [f.plus, f.net], [60, 60]); t('النقد الفعلي', r3(f.net + d.cash), 320);
// رد مع خصم، ثم فترة تبدأ بعد التحصيل
const two = [...one, tx('out', 'رد تأمين', 200, '2026-08-01')], cut = [{ date: '2026-08-01', amount: 60 }];
t('بعد الرد والخصم لا يبقى شيء', G.deposit(two, A, Z, [], cut).held, 0); t('المخصوم ليس نقداً', G.deposit(two, '2026-08-01', Z, [], cut).cash, -200);
t('رصيد أول المدة', (x => [x.open, x.minus, x.held])(G.deposit(two, '2026-06-01', Z, [], cut)), [260, 260, 0]);
t('ما بعد الفترة لا يُحسب', G.deposit(two, A, '2026-07-31', [], cut).held, 260); t('رد التأمين ليس مصروفاً', G.flow(two, A, Z).minus, 0);
t('المستلم مع العقد بلا سند', (x => [x.held, x.cash])(G.deposit([], A, Z, [{ date: A, amount: 300 }])), [300, 0]);
t('الرسوم خارج الرصيد والتأمين', [G.other([...one, tx('in', 'رسوم خدمات', 15, A)], A, Z).plus, G.flow([...one, tx('in', 'رسوم خدمات', 15, A)], A, Z).plus], [15, 75]);
t('التصنيف بنوعه', [G.isDep(tx('in', 'رد تأمين', 1, A)), G.isDep(tx('out', 'تأمين', 1, A))], [false, false]);
// توزيع السندات على المستحقات (0.89.0): إيجار 150 و150، وصيانة 35 بينهما
const ds = [{ a: 150 }, { a: 35, oth: 1 }, { a: 150 }], sp = (...p) => G.split(ds, p, 'N').rem, neu = (cat, amount) => ({ cat, amount, at: 'Z' }), old = (cat, amount) => ({ cat, amount, at: 'A' });
t('سند الإيجار الجديد يتخطى الصيانة', sp(neu('إيجار', 300)), [0, 35, 0]); t('سند المستحقات يغطي الصيانة أولاً', sp(neu('مستحقات إضافية', 35)), [150, 0, 150]);
t('الفائض ينتقل للآخر', [sp(neu('إيجار', 320)), sp(neu('مستحقات إضافية', 50))], [[0, 15, 0], [135, 0, 150]]);
t('السند القديم بالأقدم', sp(old('إيجار', 185)), [0, 0, 150]);
t('الرصيد المقدم يغطي الأقدم', G.split([{ a: -100 }, ...ds], [], 'N').rem, [0, 50, 35, 150]);
// تسوية: 500 مجموعة عشوائية (بذرة ثابتة) بالفلوس، ولكل سند مكان واحد فقط
let k = 7; const rnd = m => (k = (k * 48271) % 2147483647) % m, IN = [...G.PAYC, 'تأمين', 'رسوم خدمات', 'أخرى'], OUT = ['صيانة', 'رد تأمين', 'رد عربون', 'أخرى'];
let ok = 0;
for (let i = 0; i < 500; i++) {
  const day = () => `2026-${String(1 + rnd(12)).padStart(2, '0')}-${String(1 + rnd(28)).padStart(2, '0')}`, txs = Array.from({ length: 1 + rnd(40) }, () => { const o = rnd(3) === 0; return tx(o ? 'out' : 'in', o ? OUT[rnd(OUT.length)] : IN[rnd(IN.length)], (1 + rnd(900000)) / 1000, day()); });
  const [from, to] = [day(), day()].sort(), D = G.deposit(txs, from, to), F = G.flow(txs, from, to), O = G.other(txs, from, to), P = G.run(paid(txs), from, to), ins = txs.filter(x => x.kind === 'in' && x.date >= from && x.date <= to);
  const cash = r3(txs.filter(x => x.date >= from && x.date <= to).reduce((a, x) => a + (x.kind === 'in' ? 1 : -1) * x.amount, 0));
  ok += [D, F, O, P].every(r => add(r.rows, 'plus') === r.plus && add(r.rows, 'minus') === r.minus && r3(r.open + r.plus - r.minus) === r.bal) && r3(F.net + D.cash) === cash && r3(P.minus + D.plus + O.plus) === add(ins, 'amount') ? 1 : 0;
}
t('تسوية 500 مجموعة', ok, 500);
// تحصيل الفترة (0.92.0): المستحق = المحصّل + المتأخر + لم يحن + شيك، لكل شهر
{ const dues = [{ date: '2026-10-01', a: 100 }, { date: '2026-11-01', a: 100 }, { date: '2026-11-10', a: 30, oth: 1, now: 1 }, { date: '2026-12-01', a: 100 }, { date: '2027-01-01', a: 100 }];
  const g = G.aging({ dues, pays: [tx('in', 'إيجار', 160, '2026-11-05')], cheques: [{ due: '2026-12-28', amount: 100 }], last: d => d.slice(0, 8) + '05', today: '2026-12-30', upto: '2027-01-31' });
  const m = (a, b) => G.period(dues, g.items, a, b), nov = m('2026-11-01', '2026-11-30'), dec = m('2026-12-01', '2026-12-31'), jan = m('2027-01-01', '2027-01-31');
  t('تشرين الثاني: محصّل ومتأخر', [nov.due, nov.got, nov.late, nov.wait, nov.chq, nov.prev], [130, 60, 70, 0, 0, 0]);
  t('كانون الأول: متأخر وسابق', [dec.due, dec.got + dec.late + dec.wait + dec.chq, dec.prev], [100, 100, 70]);
  t('القادم لم يحن', [jan.due, jan.wait, jan.late], [100, 100, 0]);
  t('النسبة', [G.ratio(60, 130), G.ratio(100, 100), G.ratio(0, 0)], [46.1, 100, null]); }
// إيراد العقار: صافيه صافي كشف العقار، والتأمين خارجه، والمردود يُطرح من المحصّل
{ const txs = [tx('in', 'إيجار', 500, A), tx('in', 'تأمين', 200, A), tx('in', 'رسوم خدمات', 20, A), tx('in', 'مستحقات إضافية', 15, A), tx('out', 'صيانة', 40, A), tx('out', 'نظافة', 10, A), tx('out', 'رواتب عمال', 30, A), tx('out', 'رد عربون', 50, A), tx('out', 'رد تأمين', 100, A)];
  const r = G.income(txs, A, Z);
  t('المحصّل بأنواعه', [r.inc, r.back, r.got], [{ rent: 500, extra: 15, other: 20 }, 50, 485]);
  t('المصروفات بتصنيفها', [r.exp, r.spent], [{ 'صيانة': 40, 'خدمات': 10, 'أخرى': 30 }, 80]);
  t('الصافي = كشف العقار', [r.net, G.flow(txs, A, Z).net, r3(r.got - r.spent)], [405, 405, 405]); }
// كشف المالك: العمولة من النسبة أو من سند يدوي، والصافي = المقبوض − المصروفات − العمولة
{ const txs = [tx('in', 'إيجار', 500, A), tx('in', 'تأمين', 200, A), tx('in', 'رسوم خدمات', 20, A), tx('out', 'رد عربون', 50, A), tx('out', 'صيانة', 40, A), tx('out', 'رد تأمين', 100, A)];
  const none = G.owner(txs, A, Z, null), rent = G.owner(txs, A, Z, { pct: 5, base: 'rent' }), all = G.owner(txs, A, Z, { pct: 5, base: 'all' });
  t('بلا نسبة: يُحدد لاحقاً', [none.got, none.exp, none.comm, none.how, none.net], [470, 40, null, 'none', 430]);
  t('النسبة من الإيجار بعد المردود', [rent.base, rent.comm, rent.net], [450, 22.5, 407.5]);
  t('النسبة من كل المقبوض', [all.base, all.comm, all.net], [470, 23.5, 406.5]);
  const man = G.owner([...txs, tx('out', 'عمولة', 30, A)], A, Z, { pct: 5, base: 'rent' });
  t('السند اليدوي يغلب ولا يُحسب مرتين', [man.comm, man.auto, man.how, man.exp, man.net], [30, 22.5, 'manual', 40, 400]);
  t('الصافي = صافي كشف العقار ناقص العمولة المحسوبة', r3(G.flow(txs, A, Z).net - rent.comm), rent.net);
  t('خانتا كسر', G.owner([tx('in', 'إيجار', 333.33, A)], A, Z, { pct: 7.5 }, 2).comm, 25);
  t('بلا حركة صفر', (x => [x.got, x.exp, x.net, x.comm])(G.owner([], A, Z, { pct: 5 })), [0, 0, 0, 0]); }
console.log(bad ? bad + ' فشل من ' + n : 'نجحت ' + n + ' حالة'); process.exit(bad ? 1 : 0);
