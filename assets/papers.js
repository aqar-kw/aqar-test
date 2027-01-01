/* «البيانات الناقصة» (0.112.0، النقطة 29): أوراق المستأجر وحالتها، وتقييم التزام الدفع، وصلاحية وكالة المالك. حساب فقط.
 * نظير «المطلوب» و«الناقص» في القاعدة: private.papers_req وpapers_missing في ملف 066، فأي تعديل هنا يُعدَّل هناك. الاختبار: tools/test-papers.mjs */
(function (root) {
  'use strict';
  const DEF = {
    p: [{ k: 'id', t: 'البطاقة المدنية أو الإقامة' }, { k: 'pay', t: 'شهادة الراتب أو عقد العمل' }],
    c: [{ k: 'cr', t: 'السجل التجاري' }, { k: 'sig', t: 'اعتماد التوقيع' }]
  };
  const SOON = 30;
  const utc = s => { const [y, m, d] = String(s).split('-').map(Number); return Date.UTC(y, m - 1, d); };
  const days = (a, b) => Math.round((utc(b) - utc(a)) / 864e5);
  // المطلوب: ما ضبطه المكتب (ولو قائمة فارغة)، وإلا الافتراضي
  const required = (cfg, company) => { const a = (cfg || {})[company ? 'c' : 'p']; return Array.isArray(a) ? a : DEF[company ? 'c' : 'p']; };
  const live = d => !d.void && !d.arch && !d.next && d.status !== 'cancelled' && (d.files || []).length > 0;
  // حالة مستند واحد: up مرفوعة، review قيد المراجعة، ok معتمدة، rej مرفوضة، exp منتهية
  const docState = (d, today) => d.rv && d.rv.st === 'rej' ? 'rej' : d.exp && d.exp < today ? 'exp' : d.rv && d.rv.st === 'ok' ? 'ok' : d.rv && d.rv.st === 'review' ? 'review' : 'up';
  const RANK = { ok: 5, review: 4, up: 3, exp: 2, rej: 1 };
  // المستندات لورقة واحدة: أحسنها يغلب، وعند التساوي الأحدث
  function pick(docs, today) {
    let best = null, st = 'none';
    for (const d of docs) {
      if (!live(d)) continue;
      const s = docState(d, today), at = x => String((x.created || {}).at || '');
      if (!best || RANK[s] > RANK[st] || (RANK[s] === RANK[st] && at(d) > at(best))) { best = d; st = s; }
    }
    return { st, doc: best };
  }
  // سطر لكل ورقة مطلوبة: { k, t, st, doc, soon } و soon: صالحة وتنتهي خلال 30 يوماً
  const items = (req, docs, today) => req.map(r => {
    const x = pick(docs.filter(d => d.paper === r.k), today), e = x.doc && x.doc.exp;
    return { k: r.k, t: r.t, ...x, soon: !!e && e >= today && days(today, e) <= SOON };
  });
  // ما يمنع تفعيل عقد جديد: ناقصة أو مرفوضة أو منتهية. المرفوعة وقيد المراجعة تكفي
  const blocking = list => list.filter(x => x.st === 'none' || x.st === 'rej' || x.st === 'exp');
  // ما يبقى في «بيانات ناقصة»: المانع، وقيد المراجعة حتى تُعتمد أو تُرفض، وما يقترب انتهاؤه
  const open = list => list.filter(x => ['none', 'rej', 'exp', 'review'].includes(x.st) || x.soon);

  /* التزام الدفع: rows = دفعات الإيجار التي مضى آخر موعدها [{ last, paid }]، وpaid تاريخ سدادها كاملة أو فارغ.
   * أقل من 3: لا كلمة. وإلا النسبة ومتوسط أيام التأخير، والكلمة لا تُعرض إلا معهما */
  const MIN = 3;
  function score(rows, today) {
    const n = rows.length; if (n < MIN) return { n };
    const late = rows.map(r => r.paid ? Math.max(0, days(r.last, r.paid)) : Math.max(0, days(r.last, today)));
    const pct = Math.floor(late.filter(x => x === 0).length * 100 / n), avg = Math.round(late.reduce((a, x) => a + x, 0) * 10 / n) / 10;
    return { n, pct, avg, word: pct >= 90 && avg <= 3 ? 'ملتزم' : pct >= 70 ? 'متوسط' : 'متعثر' };
  }
  /* تاريخ سداد كل دفعة كاملة من توزيع AqarLedger.split: dues = [{ a }]، pays = [{ amount, date }]، sp = نتيجته.
   * ما غطاه رصيد دائن (بلا سند) يُعد مسدداً في موعده. وغير المسدد فارغ */
  function paidDates(dues, pays, sp) {
    const out = dues.map(() => '');
    sp.by.forEach((b, j) => b.got.forEach(g => { const d = String(pays[j].date || ''); if (d > out[g.i]) out[g.i] = d; }));
    return dues.map((d, i) => sp.rem[i] > 0 ? '' : out[i] || d.date);
  }
  // وكالة المالك: exp انتهت، soon تنتهي خلال 30 يوماً
  const poa = (o, today) => !o || o.kind !== 'agent' || !o.poaTo ? '' : o.poaTo < today ? 'exp' : days(today, o.poaTo) <= SOON ? 'soon' : '';
  root.AqarPapers = { DEF, MIN, SOON, days, required, docState, pick, items, blocking, open, score, paidDates, poa };
})(typeof window === 'undefined' ? globalThis : window);
