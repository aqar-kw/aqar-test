/* قاعدة التشابه (0.69.0، النقطة 12): ما الذي يجعل مستأجرين أو عقارين «متشابهين». المكان الوحيد لها في التطبيق،
 * وتستعملها النماذج، ثم الاستيراد من Excel. ومثلها في القاعدة: private.sim_tenant وprivate.sim_prop (ملف 049).
 * أي تغيير هنا يُكتب هناك، وtools/test-match.mjs يقارن الاثنين على الحالات نفسها.
 *
 * الدرجات: 3 تطابق مؤكد، 2 تشابه محتمل، 1 الاسم وحده (تنبيه لا يوقف الحفظ)، 0 لا تشابه.
 * المستأجر: 3 = رقم الهوية نفسه، أو الاسم والهاتف معاً. 2 = الهاتف نفسه باسم آخر، أو الاسم والهاتف مع هويتين مختلفتين. 1 = الاسم وحده.
 * العقار:   3 = الرقم الآلي نفسه، أو الاسم والمنطقة معاً. 2 = المنطقة والقطعة والقسيمة نفسها، أو الاسم نفسه في منطقة أخرى أو بلا منطقة. */
(function (root) {
  'use strict';
  const dig = s => String(s ?? '').replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/[۰-۹]/g, d => '۰۱۲۳۴۵۶۷۸۹'.indexOf(d));
  // الاسم: بلا تشكيل ولا تطويل ولا مسافات ولا علامات، وأشكال الألف والتاء المربوطة والياء والهمزة واحدة
  const nameKey = s => dig(s).toLowerCase().replace(/[\u064B-\u065F\u0670\u0640]/g, '').replace(/[أإآٱ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي').replace(/ؤ/g, 'و').replace(/ئ/g, 'ي')
    .replace(/[\s\u00A0\u200B-\u200F\u202A-\u202E\u2066-\u2069.,،؛:_\/\\()'"-]/g, '');
  const idKey = s => /•/.test(String(s ?? '')) ? '' : dig(s).toUpperCase().replace(/[^A-Z0-9]/g, '');
  // الهاتف بمفتاح دولته: 8 أرقام بلا مفتاح = الكويت، وما لا يُعرف مفتاحه يبقى كما هو ويُقارن بآخر الرقم
  const telKey = s => { const r = dig(s).trim(), d = r.replace(/\D/g, ''); if (/^(\+|00)/.test(r)) return d.replace(/^0+/, ''); const x = d.replace(/^0+/, ''); return d.length === 8 ? '965' + d : x; };
  const telBare = s => { const r = dig(s).trim(); return !/^(\+|00)/.test(r) && r.replace(/\D/g, '').length !== 8; };
  const sameTel = (a, b) => { const x = telKey(a), y = telKey(b); if (x.length < 7 || y.length < 7) return false; return x === y || (telBare(a) && y.endsWith(x)) || (telBare(b) && x.endsWith(y)); };
  // رقما هوية مختلفان فعلاً: من النوع نفسه (رقم مع رقم، أو جواز مع جواز). والمخفي يُقارن بآخر 4 أرقام
  const idDiff = (a, b) => { a = String(a ?? ''); b = String(b ?? ''); const pa = /^[A-Z]/i.test(a.trim()), pb = /^[A-Z]/i.test(b.trim()); if (!a || !b || pa !== pb) return false;
    if (idKey(a) && idKey(b)) return idKey(a) !== idKey(b); const l = s => { const m = /([A-Z0-9]{4})$/i.exec(dig(s).trim()); return m ? m[1].toUpperCase() : ''; }; return !!l(a) && !!l(b) && l(a) !== l(b); };
  function tenant(a, b) {
    const id = !!idKey(a.civil) && idKey(a.civil) === idKey(b.civil), tel = sameTel(a.phone, b.phone), nm = !!nameKey(a.name) && nameKey(a.name) === nameKey(b.name), df = idDiff(a.civil, b.civil);
    const lvl = id || (nm && tel && !df) ? 3 : tel ? 2 : nm && !df ? 1 : 0;
    return { lvl, why: lvl ? [id && 'id', nm && 'name', tel && 'tel', lvl > 1 && df && 'idx'].filter(Boolean) : [] };
  }
  function prop(a, b) {
    const eq = (x, y) => !!x && x === y, k = nameKey, pc = eq(idKey(a.paci), idKey(b.paci)), nm = eq(k(a.name), k(b.name)), ar = eq(k(a.area), k(b.area)), ad = ar && eq(k(a.block), k(b.block)) && eq(k(a.plot), k(b.plot));
    const lvl = pc || (nm && ar) ? 3 : ad || nm ? 2 : 0;
    return { lvl, why: lvl ? [pc && 'paci', nm && 'name', ad ? 'addr' : nm && ar && 'area'].filter(Boolean) : [] };
  }
  const WHY = { id: 'رقم الهوية نفسه', idx: 'رقما الهوية مختلفان', name: 'الاسم نفسه', tel: 'الهاتف نفسه', paci: 'الرقم الآلي نفسه', area: 'المنطقة نفسها', addr: 'المنطقة والقطعة والقسيمة نفسها' };
  const rule = c => c === 'props' ? prop : tenant;
  // المتشابهون مع السجل x من قائمة، الأقوى أولاً. min أقل درجة
  const find = (c, list, x, min = 2) => list.filter(o => o.id !== x.id).map(o => ({ id: o.id, o, ...rule(c)(x, o) })).filter(r => r.lvl >= min).sort((a, b) => b.lvl - a.lvl);
  root.AqarMatch = { nameKey, idKey, telKey, sameTel, tenant, prop, find, WHY, whyT: w => w.map(k => WHY[k]).join('، ') };
})(typeof window === 'undefined' ? globalThis : window);
