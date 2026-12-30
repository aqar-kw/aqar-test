/* قواعد الكشوف (0.76.0): تعريف التأمين والرصيد والصافي. المكان الوحيد لها، وعليه يُبنى كل كشف (وكشف المالك لاحقاً)
 * app.js يجمع السجلات ويرسم. الاختبار: tools/test-ledger.mjs
 *
 * رصيد المستأجر = رصيد أول المدة + المستحق − المدفوع. الموجب عليه، والسالب له
 *   المدفوع: سندات تصنيفها في PAYC. التأمين وباقي التصنيفات خارج الرصيد
 * التأمين المحتفظ به = المحصّل بسند «تأمين» + المستلم مع عقد قائم بلا سند − المردود بسند «رد تأمين» − المخصوم منه
 *   أمانة لا دخل: لا يدخل في مستحق ولا مدفوع ولا وارد ولا منصرف ولا صافي
 * صافي الفترة = الوارد − المنصرف، وكلاهما بلا تأمين
 * النقد الفعلي = صافي الفترة + المحصّل من التأمين بسند − المردود بسند. المستلم مع العقد والمخصوم ليسا حركة نقد في الفترة
 *
 * المتأخر وأعماره (0.91.0): من توزيع السندات نفسه (split)، لا من صافي الرصيد. البند المتبقي متأخر إذا مضى آخر موعد له، وعمره من آخر موعد (والإضافي من تاريخه).
 *   الشيك المؤجل لا يُعد مدفوعاً ولا متأخراً حتى تمضي مهلة السماح بعد تاريخه، ثم يعود متأخراً حتى يُحصَّل أو يُعلَّم مرتجعاً
 *
 * تحصيل الشهر ونسبته (0.92.0): period وratio. إيراد العقار ومصروفه وصافيه: income. كلاهما للتقارير ولوحة التحكم وكشف المالك
 *
 * كل دالة: ما قبل from رصيد أول المدة، وما بعد to لا يُحسب، وكل إجمالي مجموع الصفوف نفسها */
(function (root) {
  'use strict';
  const num = v => Math.round((+v || 0) * 1000) / 1000;
  const total = (a, k) => num(a.reduce((s, r) => s + num(r[k]), 0));
  const PAYC = ['إيجار', 'عربون حجز', 'باقي الحجز', 'مستحقات إضافية'], BACK = ['رد عربون', 'رد مدفوع مقدماً'], DEP = { in: 'تأمين', out: 'رد تأمين' };
  const isDep = x => x.cat === DEP[x.kind], isPay = x => x.kind === 'in' && PAYC.includes(x.cat);
  // ما رُدّ من المدفوع (0.87.0: ومعه ما دُفع مقدماً ورُدّ في المخالصة): سند صرف يُطرح من «المدفوع»
  const isBack = x => x.kind === 'out' && BACK.includes(x.cat);
  // rows: [{ date, plus, minus }] ⇒ صفوف الفترة برصيد متراكم، وإجماليها
  function run(rows, from, to) {
    const rs = rows.filter(r => r.date <= to).sort((a, b) => a.date.localeCompare(b.date) || num(b.plus) - num(a.plus));
    const pre = rs.filter(r => r.date < from), open = num(total(pre, 'plus') - total(pre, 'minus')); let bal = open;
    const out = rs.filter(r => r.date >= from).map(r => ({ ...r, plus: num(r.plus), minus: num(r.minus), bal: bal = num(bal + num(r.plus) - num(r.minus)) }));
    return { open, rows: out, plus: total(out, 'plus'), minus: total(out, 'minus'), bal };
  }
  // carry: تأمين استُلم مع عقد قائم بلا سند. cuts: ما خُصم من التأمين لأضرار. كلاهما [{ date, amount, desc }]
  function deposit(txs, from, to, carry = [], cuts = []) {
    const r = run([...carry.map(x => ({ date: x.date, plus: x.amount, x, how: 'carry' })), ...cuts.map(x => ({ date: x.date, minus: x.amount, x, how: 'cut' })),
      ...txs.filter(isDep).map(x => ({ date: x.date, [x.kind === 'in' ? 'plus' : 'minus']: x.amount, x, how: 'tx' }))], from, to);
    const cash = r.rows.filter(q => q.how === 'tx');
    return { ...r, held: r.bal, cash: num(total(cash, 'plus') - total(cash, 'minus')), cut: total(r.rows.filter(q => q.how === 'cut'), 'minus') };
  }
  // كشف الوحدة والعقار: plus وارد وminus منصرف
  function flow(txs, from, to) {
    const r = run(txs.filter(x => !isDep(x)).map(x => ({ date: x.date, [x.kind === 'in' ? 'plus' : 'minus']: x.amount, x })), from, to);
    return { ...r, net: num(r.plus - r.minus) };
  }
  // ما قبضناه من المستأجر وليس من رصيده ولا تأميناً (رسوم خدمات، أخرى)
  const other = (txs, from, to) => run(txs.filter(x => x.kind === 'in' && !isPay(x) && !isDep(x)).map(x => ({ date: x.date, plus: x.amount, x })), from, to);
  /* توزيع سندات العقد على مستحقاته (0.89.0). dues مرتبة بالتاريخ [{ a, oth }]: oth مستحق إضافي (صيانة، خدمات، غرامة)، وغيره إيجار، والسالب رصيد له.
   * السند المسجّل من since وبعده: «إيجار» يغطي الإيجار أولاً، و«مستحقات إضافية» تغطي الإضافي أولاً، والفائض ينتقل للآخر.
   * ما قبله بالأقدم كما كان، فلا يتغير «وذلك عن» في سند قديم. المجموع والرصيد لا يتأثران */
  const SPLIT = '2026-12-29T19:30';
  function split(dues, pays, since = SPLIT) {
    const rem = dues.map(d => Math.max(0, num(d.a))), all = dues.map((d, i) => i), rent = all.filter(i => !dues[i].oth), oth = all.filter(i => dues[i].oth);
    const fill = (amt, order) => { const got = []; for (const i of order) { if (amt <= 0) break; const g = num(Math.min(rem[i], amt)); if (g <= 0) continue; rem[i] = num(rem[i] - g); amt = num(amt - g); got.push({ i, got: g }); } return { got, left: amt }; };
    fill(num(dues.reduce((s, d) => s + Math.max(0, -d.a), 0)), all);
    const by = pays.map(x => fill(num(x.amount), String(x.at || '') < since ? all : x.cat === 'مستحقات إضافية' ? [...oth, ...rent] : [...rent, ...oth]));
    return { rem, by };
  }
  const utc = s => { const [y, m, d] = String(s).split('-').map(Number); return Date.UTC(y, m - 1, d); };
  const days = (a, b) => Math.round((utc(b) - utc(a)) / 864e5);
  const BK = [30, 60, 90], bucket = age => { const i = BK.findIndex(x => age <= x); return (i < 0 ? BK.length : i) + 1; };
  /* dues مرتبة بالتاريخ [{ date, a, oth }] وفيها القادمة، وpays سندات القبض بترتيبها، وback المردود من المدفوع.
   * cheques: الشيكات التي لم تُحصَّل ولم تُرتجع ولم تُستبدل [{ due, amount }]. last(date): آخر موعد لدفعة إيجار. upto: ما بعده لم يحل
   * كل شيك لم تمضِ مهلته يغطي من الإيجار أحدث ما استحق حتى تاريخه ثم الأقدم منه، فشيك الشهر القادم لا يغطي شيكاً سبقه وارتجع
   * تُرجع items (ما حلّ ولم يُسدَّد): { date, rem, chq, open, last, age, b }، وb: 0 في المهلة، 1..4 شرائح الأعمار */
  function aging({ dues, pays, back = 0, cheques = [], last, today, upto = today }) {
    const rem = split(dues, pays).rem;
    // ما دُفع زيادة على كل المستحقات يُردّ منه أولاً، فلا يصير رد المدفوع مقدماً متأخراً
    const over = num(pays.reduce((s, x) => s + num(x.amount), 0) + dues.reduce((s, d) => s + Math.max(0, -d.a) - Math.max(0, d.a), 0) + rem.reduce((s, v) => s + v, 0));
    back = num(Math.max(0, back - Math.max(0, over)));
    for (let i = dues.length - 1; i >= 0 && back > 0; i--) { const g = num(Math.min(back, Math.max(0, dues[i].a) - rem[i])); if (g > 0) { rem[i] = num(rem[i] + g); back = num(back - g); } }
    const cov = dues.map(() => 0), idx = dues.map((d, i) => i).reverse();
    for (const c of [...cheques].filter(c => last(c.due) >= today).sort((a, b) => a.due.localeCompare(b.due))) {
      let amt = num(c.amount);
      for (const i of [...idx.filter(i => !dues[i].oth), ...idx.filter(i => dues[i].oth)]) { if (amt <= 0) break; if (dues[i].date > c.due) continue; const g = num(Math.min(rem[i] - cov[i], amt)); if (g > 0) { cov[i] = num(cov[i] + g); amt = num(amt - g); } }
    }
    const items = [];
    dues.forEach((d, i) => {
      if (d.date > upto || rem[i] <= 0) return;
      // now: ما ليس دفعة إيجار (إضافي ومتأخرات منقولة) لا مهلة له
      const now = d.oth || d.now, lim = now ? d.date : last(d.date), open = num(rem[i] - cov[i]), over = now ? d.date <= today : lim < today, age = over ? Math.max(1, days(lim, today)) : 0;
      items.push({ date: d.date, oth: d.oth ? 1 : 0, rem: rem[i], chq: cov[i], open, last: lim, age, b: over ? bucket(age) : 0 });
    });
    const sum = f => num(items.reduce((s, x) => s + f(x), 0)), by = [0, 1, 2, 3, 4].map(b => sum(x => x.b === b ? x.open : 0));
    return { items, by, late: num(by[1] + by[2] + by[3] + by[4]), wait: by[0], chq: sum(x => x.chq), rem: sum(x => x.rem), age: items.reduce((m, x) => x.open > 0 && x.age > m ? x.age : m, 0) };
  }
  /* تحصيل فترة من مستحقاتها هي (0.92.0): المستحق = المحصّل + المتأخر + لم يحن موعده + المغطى بشيك مؤجل.
   * dues وitems من aging نفسه. prev: ما تأخر من قبل الفترة. المتأخر كله بتاريخ اليوم */
  function period(dues, items, from, to) {
    const inP = d => d >= from && d <= to, sum = (a, f) => num(a.reduce((s, x) => s + f(x), 0)), its = items.filter(x => inP(x.date));
    const due = sum(dues.filter(d => inP(d.date) && d.a > 0), d => d.a), late = sum(its.filter(x => x.b > 0), x => x.open), wait = sum(its.filter(x => !x.b), x => x.open), chq = sum(its, x => x.chq);
    return { due, late, wait, chq, got: num(due - late - wait - chq), prev: sum(items.filter(x => x.date < from && x.b > 0), x => x.open) };
  }
  const ratio = (got, due) => due > 0 ? Math.floor(got / due * 1000) / 10 : null;
  // إيراد الفترة ومصروفها: من flow نفسه فالصافي = صافي كشف العقار. المردود للمستأجر من مدفوعه يُطرح من المحصّل لا يُعد مصروفاً
  const EXPC = { 'صيانة': 'صيانة', 'كهرباء وماء': 'خدمات', 'نظافة': 'خدمات' }, expClass = c => EXPC[c] || 'أخرى';
  const inClass = c => c === 'مستحقات إضافية' ? 'extra' : PAYC.includes(c) ? 'rent' : 'other';
  function income(txs, from, to) {
    const f = flow(txs, from, to), rows = f.rows.map(r => ({ x: r.x, back: isBack(r.x), got: r.x.kind === 'in' ? num(r.x.amount) : isBack(r.x) ? -num(r.x.amount) : 0, exp: r.x.kind === 'out' && !isBack(r.x) ? num(r.x.amount) : 0 }));
    const inc = { rent: 0, extra: 0, other: 0 }, exp = { 'صيانة': 0, 'خدمات': 0, 'أخرى': 0 }; let back = 0;
    for (const r of rows) if (r.back) back = num(back + num(r.x.amount)); else if (r.x.kind === 'in') { const k = inClass(r.x.cat); inc[k] = num(inc[k] + r.got); } else { const k = expClass(r.x.cat); exp[k] = num(exp[k] + r.exp); }
    return { rows, inc, exp, back, got: total(rows, 'got'), spent: total(rows, 'exp'), net: f.net };
  }
  /* كشف المالك (0.93.0، النقطة 25) لعقار واحد: المقبوض والمصروف من income نفسه، وسندات «عمولة» تُعرض وحدها.
   * العمولة: سند «عمولة» المسجّل في الشهر يغلب (إدخال يدوي موثق)، وإلا نسبة المكتب rate = { pct, base: rent|all } إن ضُبطت، وإلا null = «يُحدد لاحقاً».
   * أساس rent: الإيجار المقبوض ناقص المردود. وall: كل المقبوض (بلا تأمين). dec: خانات كسر العملة */
  const COMM = 'عمولة';
  function owner(txs, from, to, rate, dec = 3) {
    const r = income(txs, from, to), isC = q => q.x.kind === 'out' && q.x.cat === COMM;
    const receipts = r.rows.filter(q => q.x.kind === 'in' || q.back), expenses = r.rows.filter(q => q.x.kind === 'out' && !q.back && !isC(q)), manual = r.rows.filter(isC);
    const got = total(receipts, 'got'), exp = total(expenses, 'exp'), pct = rate && +rate.pct > 0 ? +rate.pct : 0;
    const base = pct ? Math.max(0, rate.base === 'all' ? got : num(r.inc.rent - r.back)) : 0, p = 10 ** dec;
    const auto = pct ? Math.round(base * pct / 100 * p + 1e-7) / p : null, comm = manual.length ? total(manual, 'exp') : auto, how = manual.length ? 'manual' : pct ? 'rate' : 'none';
    return { receipts, expenses, manual, got, exp, base, auto, comm, how, net: num(got - exp - (comm || 0)) };
  }
  root.AqarLedger = { COMM, owner, period, ratio, income, expClass, inClass, aging, bucket, split, SPLIT, PAYC, BACK, DEP, isDep, isPay, isBack, run, deposit, flow, other };
})(typeof window === 'undefined' ? globalThis : window);
