/* قاعدة «حالات الإيجار الخاصة» (0.84.0): فترات الدفع، وكسر الشهر، والأشهر المجانية، والإيجار المتدرج، وأقساط التأمين. المكان الوحيد لها، وهي حساب فقط.
 * نظيرها في القاعدة: private.push_charges في ملف 056، فأي تعديل هنا يُعدَّل هناك. الاختبار: tools/test-rent.mjs
 *
 * كلها خانات اختيارية على العقد، وعقد بلا أي منها يُحسب كما كان قبلها:
 *   cal: الدفعات من أول كل شهر. عقد يبدأ منتصف الشهر له أولاً جزء من شهر، ثم فترات تبدأ أول الشهر
 *   pro: كسر الشهر عند نهاية العقد بالأيام. (الشهر الذي يبدأ بعد النهاية والمستأجر باقٍ يُحسب كاملاً)
 *   free: [{ from, n }] أشهر مجانية: n شهراً من الشهر الذي فيه from. يسقط الإيجار والخصم، ويبقى المبلغ الإضافي
 *   steps: [{ from, rent }] إيجار الفترة من أول دفعة تبدأ في from أو بعده
 *   depPlan: [{ d, a }] أقساط التأمين. منفصلة تماماً عن الإيجار
 * كسر الشهر = إيجار الشهر × الأيام ÷ أيام ذلك الشهر (شهر العقد نفسه، وللجزء الأول أيام الشهر التقويمي) */
(function (root) {
  'use strict';
  const PERN = { m: 1, q: 3, h: 6, y: 12 }, p2 = n => String(n).padStart(2, '0');
  const iso = t => t.getUTCFullYear() + '-' + p2(t.getUTCMonth() + 1) + '-' + p2(t.getUTCDate());
  const utc = s => { const [y, m, d] = String(s).split('-').map(Number); return Date.UTC(y, m - 1, d); };
  const addD = (s, k) => iso(new Date(utc(s) + k * 864e5));
  const addM = (s, k) => { const [y, m, d] = String(s).split('-').map(Number), r = new Date(Date.UTC(y, m - 1 + k, 1)), last = new Date(Date.UTC(r.getUTCFullYear(), r.getUTCMonth() + 1, 0)).getUTCDate(); r.setUTCDate(Math.min(d, last)); return iso(r); };
  const days = (a, b) => Math.round((utc(b) - utc(a)) / 864e5) + 1; // شامل الطرفين
  const nOf = l => PERN[l.per] || 1;
  // بداية الفترات المنتظمة، وهل قبلها جزء من شهر
  const anchor = l => l.cal && +String(l.start).slice(8) !== 1 ? addM(String(l.start).slice(0, 8) + '01', 1) : l.start;
  const stubs = l => anchor(l) === l.start ? 0 : 1;
  // بداية الدفعة رقم k ونهاية فترتها
  const start = (l, k) => k < stubs(l) ? l.start : addM(anchor(l), (k - stubs(l)) * nOf(l));
  const end = (l, k) => addD(start(l, k + 1), -1);
  const indexOf = (l, d) => { let k = 0; while (k < 1200 && start(l, k + 1) <= d) k++; return k; };
  const firstFrom = (l, d) => { let k = 0; while (k < 1200 && start(l, k) < d) k++; return k; };
  // شهور العقد: الجزء الأول رقمه -1، ثم 0 من بداية الفترات
  const slot = (l, d) => { const a = anchor(l); if (d < a) return -1; let i = 0; while (i < 1200 && addM(a, i + 1) <= d) i++; return i; };
  const live = a => Array.isArray(a) ? a.filter(x => x && !x.void) : [];
  const freeSet = l => { const s = new Set(); for (const f of live(l.free)) { if (!f.from) continue; const i = slot(l, f.from), n = Math.min(120, Math.floor(+f.n) || 1); for (let j = 0; j < n; j++) s.add(i + j); } return s; };
  // إيجار الفترة الساري في d
  const rentOn = (l, d) => { let r = +l.rent || 0, at = ''; for (const s of live(l.steps)) if (s.from && s.from <= d && s.from >= at) { at = s.from; r = +s.rent || 0; } return r; };
  // مكوّنات الدفعة k. cut: آخر يوم يُكسر عنده الشهر، والفارغ لا كسر
  // تُرجع { rf, tf, free, days, of, till }: rf نسبة الإيجار المستحق من إيجار الفترة، tf نسبة المدة (للإضافي) = [بسط، مقام]
  function part(l, k, cut) {
    const n = nOf(l), st = stubs(l), fr = freeSet(l), out = { free: 0, days: 0, of: 0, till: '' };
    let full = 0, ffull = 0, num = 0, den = 1, fnum = 0;
    const slots = [];
    if (k < st) { const s = l.start, e = addD(anchor(l), -1), len = days(String(s).slice(0, 8) + '01', e); slots.push({ i: -1, s, e, len }); }
    else for (let j = 0; j < n; j++) { const i = (k - st) * n + j, a = anchor(l), s = addM(a, i), e = addD(addM(a, i + 1), -1); slots.push({ i, s, e, len: days(s, e) }); }
    for (const q of slots) {
      const to = cut && cut < q.e ? cut : q.e, used = Math.max(0, days(q.s, to)), isFree = fr.has(q.i);
      if (isFree && used > 0) out.free++;
      if (used === q.len) { full++; if (!isFree) ffull++; }
      else if (used > 0) { num = used; den = q.len; if (!isFree) fnum = used; out.days = used; out.of = q.len; out.till = to; }
      else if (!out.till) out.till = cut;
    }
    out.tf = [full * den + num, den * n]; out.rf = [ffull * den + fnum, den * n];
    return out;
  }
  // نصيب مبلغ من نسبة [بسط، مقام]. النسبة الكاملة تُرجع المبلغ نفسه
  const share = (v, f, round) => f[0] === f[1] ? v : f[0] === 0 ? 0 : round(v * f[0] / f[1]);
  /* أقساط التأمين: got ما حُصّل منه، وlastDay آخر موعد للقسط. الحالة: paid | part | late | due | next | off (بعد الإخلاء) */
  function deposit(plan, got, today, lastDay, ended) {
    let left = Math.round((+got || 0) * 1000);
    return live(plan).slice().sort((a, b) => String(a.d).localeCompare(String(b.d))).map((p, i) => {
      const a = Math.round((+p.a || 0) * 1000), paid = Math.min(a, Math.max(0, left)); left -= paid;
      const k = paid >= a ? 'paid' : ended ? 'off' : lastDay(p.d) < today ? 'late' : paid > 0 ? 'part' : p.d <= today ? 'due' : 'next';
      return { n: i + 1, d: p.d, a: a / 1000, paid: paid / 1000, rem: (a - paid) / 1000, k };
    });
  }
  root.AqarRent = { addM, addD, days, anchor, stubs, start, end, indexOf, firstFrom, slot, freeSet, rentOn, part, share, deposit, live };
})(typeof window === 'undefined' ? globalThis : window);
