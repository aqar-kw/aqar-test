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
  root.AqarLedger = { PAYC, BACK, DEP, isDep, isPay, isBack, run, deposit, flow, other };
})(typeof window === 'undefined' ? globalThis : window);
