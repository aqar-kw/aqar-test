/* قاعدة «المخالصة النهائية» (0.87.0، النقطة 22): توزيع المستحق والتأمين على السندات. المكان الوحيد لها، وهي حساب فقط.
 * المستحق نفسه لا يُحسب هنا: bal رصيد كل عقد من النظام (rent.js وdue.js وledger.js)، وheld تأمينه المحتفظ به.
 * نظيرها في القاعدة ليس حساباً ثانياً: public.settle_lease (ملف 057) يفحص أن السندات تسوّي الأرصدة والتأمين تماماً. الاختبار: tools/test-settle.mjs
 *
 * rows: [{ id, bal, held }] عقود المستأجر في الوحدة، الأقدم أولاً، وآخرها العقد المُخلى
 * util: فاتورة الخدمات، damage: مجموع التلفيات (كلاهما يُضاف على العقد المُخلى)
 * الترتيب: الرصيد المقدّم يغطي المطلوب، ثم التأمين، والباقي من التأمين والمقدّم يُعاد، وما لم يغطه التأمين يبقى على المستأجر */
(function (root) {
  'use strict';
  const BY_DEP = 'مقاصة من التأمين', BY_CREDIT = 'مقاصة رصيد';
  const f = v => Math.round((+v || 0) * 1000), n = v => v / 1000;
  function plan(rows, util = 0, damage = 0) {
    const add = f(util) + f(damage);
    const rs = rows.map((r, i) => ({ id: r.id, bal: f(r.bal) + (i === rows.length - 1 ? add : 0), held: Math.max(0, f(r.held)), extra: i === rows.length - 1 ? add : 0 }));
    const debt = rs.reduce((a, r) => a + Math.max(0, r.bal), 0), credit = rs.reduce((a, r) => a + Math.max(0, -r.bal), 0), held = rs.reduce((a, r) => a + r.held, 0);
    const off = Math.min(debt, credit), applied = Math.min(debt - off, held), remain = debt - off - applied, v = [];
    const out = (r, cat, a, by) => a > 0 && v.push({ kind: 'out', cat, leaseId: r.id, amount: n(a), by });
    // الرصيد المقدّم: جزؤه المغطي مقاصة، وباقيه نقد
    let pool = off;
    for (const r of rs) if (r.bal < 0) { const a = Math.min(-r.bal, pool); pool -= a; out(r, 'رد مدفوع مقدماً', a, BY_CREDIT); out(r, 'رد مدفوع مقدماً', -r.bal - a, ''); }
    // التأمين: المخصوم مقاصة، والباقي نقد
    let dep = applied;
    for (const r of rs) { const a = Math.min(r.held, dep); dep -= a; out(r, 'رد تأمين', a, BY_DEP); out(r, 'رد تأمين', r.held - a, ''); }
    // قبض ما غُطّي: الإيجار أولاً ثم المستحقات الإضافية (الخدمات والتلفيات)
    let c = off, d = applied;
    for (const r of rs) {
      if (r.bal <= 0) continue;
      const extra = Math.min(r.extra, r.bal), parts = [['إيجار', r.bal - extra], ['مستحقات إضافية', extra]];
      for (const [cat, need] of parts) {
        const a = Math.min(need, c); c -= a; if (a > 0) v.push({ kind: 'in', cat, leaseId: r.id, amount: n(a), by: BY_CREDIT });
        const b = Math.min(need - a, d); d -= b; if (b > 0) v.push({ kind: 'in', cat, leaseId: r.id, amount: n(b), by: BY_DEP });
      }
    }
    return { debt: n(debt), credit: n(credit), offset: n(off), held: n(held), applied: n(applied), refund: n(held - applied + credit - off), remain: n(remain), vouchers: v };
  }
  /* شهر عدم الإبلاغ (0.88.0): على المستأجر أن يبلغ بالإخلاء في موعد أقصاه يوم day من الشهر الذي يخلي فيه، وإلا استحق إيجار الشهر التالي.
   * exit تاريخ الإخلاء، told تاريخ إبلاغه، oe نهاية العقد الأصلية (فارغة = مفتوح). null = لا شرط، أو العقد لا يمتد إلى الشهر التالي */
  function notice(day, exit, told, oe) {
    if (!(+day > 0) || !exit) return null;
    const [y, m] = exit.split('-').map(Number), iso = t => t.toISOString().slice(0, 10);
    const from = iso(new Date(Date.UTC(y, m, 1))), last = iso(new Date(Date.UTC(y, m - 1, Math.min(+day, new Date(Date.UTC(y, m, 0)).getUTCDate()))));
    return oe && oe < from ? null : { from, last, told: told || exit, late: (told || exit) > last };
  }
  root.AqarSettle = { BY_DEP, BY_CREDIT, plan, notice };
})(typeof window === 'undefined' ? globalThis : window);
