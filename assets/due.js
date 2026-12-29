/* قاعدة «يوم الاستحقاق ومهلة السماح» (0.83.0): متى تستحق الدفعة، وما آخر موعد لها، وما المتأخر منها. المكان الوحيد لها، وهي حساب فقط.
 * نظيرها في القاعدة: private.due_day وdue_last وlease_pay في ملف 055، فأي تعديل هنا يُعدَّل هناك. الاختبار: tools/test-due.mjs
 *
 * p = { d, g }: d يوم الاستحقاق من الشهر (0 = يوم بداية العقد)، وg المهلة بالأيام.
 * الاستحقاق: أول يوم رقمه d في بداية الفترة أو بعدها، والشهر الأقصر آخر يوم فيه (31 في فبراير = 28 أو 29).
 * آخر موعد = الاستحقاق + المهلة، والتأخير من اليوم التالي له. تاريخ الدفعة ومبلغها ورصيد المستأجر لا تتغير بهذا كله */
(function (root) {
  'use strict';
  const MAXG = 90, p2 = n => String(n).padStart(2, '0');
  const iso = (y, m, d) => { const t = new Date(Date.UTC(y, m, d)); return t.getUTCFullYear() + '-' + p2(t.getUTCMonth() + 1) + '-' + p2(t.getUTCDate()); };
  const cut = s => String(s).split('-').map(Number);
  const int = (v, hi) => /^\d{1,3}$/.test(String(v ?? '')) && +v <= hi ? +v : null;
  const inMonth = (y, m, n) => iso(y, m, Math.min(n, new Date(Date.UTC(y, m + 1, 0)).getUTCDate()));
  // ما على العقد يغلب إعداد المكتب، والافتراضي يوم بداية العقد بلا مهلة
  const pay = (l, cfg) => ({ d: int((l || {}).d, 31) ?? int((cfg || {}).d, 31) ?? 0, g: int((l || {}).g, MAXG) ?? int((cfg || {}).g, MAXG) ?? 0 });
  function day(date, d) { if (!d) return date; const [y, m] = cut(date), a = inMonth(y, m - 1, d); return a >= date ? a : inMonth(y, m, d); }
  function last(date, p) { const [y, m, x] = cut(day(date, p.d)); return iso(y, m - 1, x + p.g); }
  // المتأخر من رصيد bal: ما بقي بعد طرح الدفعات التي لم يمضِ آخر موعد لها. charges = [{ date, amount }]
  const late = (bal, charges, p, today) => Math.max(0, bal - charges.reduce((a, c) => a + (last(c.date, p) >= today ? c.amount : 0), 0));
  root.AqarDue = { MAXG, int, pay, day, last, late };
})(typeof window === 'undefined' ? globalThis : window);
