/* قاعدة «المبلغ الغريب» (0.71.0): متى يُعد المبلغ بعيداً عن المعتاد فيُسأل عنه قبل الحفظ. المكان الوحيد لها، وهي حساب فقط:
 * app.js يجمع الأرقام من سجلات المنشأة ويكتب الرسالة. تحذير لا منع. الاختبار: tools/test-odd.mjs
 *
 * الإيجار (شهرياً): أقل من نصف المعتاد أو أكثر من ضعفه. المعتاد: المسجل للوحدة نفسها، ثم الأوسط لنوعها في العقار (3 فأكثر)، ثم في المنشأة (5 فأكثر).
 * التأمين: أقل من ربع شهر أو أكثر من 3 أشهر. الخصم والإضافي: أكثر من نصف الدفعة أو أقل من 1% منها.
 * قبض الإيجار: أكثر من المستحق بثلاث دفعات أو أقل من 10% من الدفعة. وباقي السندات: أكثر من ضعف أعلى سند من تصنيفه أو أقل من نصف أدناها (5 فأكثر).
 * وبلا بيانات كافية: الحد الثابت بعملة المنشأة (CXF في countries.js).
 * كل دالة ترجع null إن كان المبلغ معتاداً، وإلا { d: 'low' أو 'high'، src: مصدر المقارنة، والأرقام التي قورن بها } */
(function (root) {
  'use strict';
  const T = 1e-6; // فرق الحساب العشري، لا علاقة له بخانات العملة
  const median = a => { const s = [...a].sort((x, y) => x - y), m = s.length >> 1; return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2; };
  const band = (v, lo, hi, x) => v < lo - T ? { d: 'low', lo, hi, ...x } : v > hi + T ? { d: 'high', lo, hi, ...x } : null;
  // الحدود الثابتة بمعامل العملة f (كم منها يقارب ديناراً كويتياً). hi يوسّع الحد الأعلى وحده
  const limits = (f = 1, hi = 1) => ({ rent: [20 * f, 5000 * f * hi], small: [5 * f, 5000 * f * hi], txn: [f / 4, 5000 * f * hi], night: [f, 1000 * f * hi] });
  // المعتاد لإيجار وحدة: own ما سُجّل للوحدة نفسها، وprop وorg إيجارات النوع نفسه في العقار وفي المنشأة، وlim حدها الثابت.
  // ما سُجّل للوحدة خارج الحد الثابت (مثل 0.002) لا يُقاس عليه
  function usual({ own = [], prop = [], org = [], lim }) {
    const ok = own.filter(x => x >= lim[0] && x <= lim[1]);
    return ok.length ? { src: 'own', own: ok, a: ok[0] } : prop.length >= 3 ? { src: 'prop', a: median(prop) } : org.length >= 5 ? { src: 'org', a: median(org) } : { src: 'fix', lim };
  }
  const rent = (v, u) => u.src === 'fix' ? band(v, u.lim[0], u.lim[1], { src: 'fix' }) : u.src === 'own' && u.own.some(a => !band(v, a / 2, a * 2)) ? null : band(v, u.a / 2, u.a * 2, { src: u.src, a: u.a });
  const deposit = (v, month) => band(v, month / 4, month * 3, { src: 'month', a: month });
  const part = (v, inst) => band(v, inst / 100, inst / 2, { src: 'inst', a: inst });
  // قبض عن مستحق: ما ساوى المستحق كاملاً معتاد مهما صغر. n دفعات مقدمة مسموحة
  const pay = (v, due, inst, n = 3) => Math.abs(v - due) <= T ? null : band(v, inst / 10, due + n * inst, { src: 'due', due, a: inst });
  const hist = (v, list, lim) => list.length < 5 ? band(v, lim[0], lim[1], { src: 'fix' }) : band(v, Math.min(...list) / 2, Math.max(...list) * 2, { src: 'hist', min: Math.min(...list), max: Math.max(...list) });
  root.AqarOdd = { median, limits, usual, rent, deposit, part, pay, hist, band };
})(typeof window === 'undefined' ? globalThis : window);
