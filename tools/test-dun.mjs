// اختبار assets/dun.js: node tools/test-dun.mjs
await import('../assets/dun.js');
const D = globalThis.AqarDun; let n = 0, bad = 0;
const eq = (name, a, b) => { n++; if (JSON.stringify(a) !== JSON.stringify(b)) { bad++; console.log('FAIL', name, JSON.stringify(a), '≠', JSON.stringify(b)); } };
const c = D.cfg(null);
eq('الافتراضي', [c.before, c.after, c.deadline, c.days], [3, 30, 7, 7]);
eq('قيمة خارج الحدود', D.cfg({ days: 0, deadline: 400, after: '5' }).days, 7);
eq('قيمة مقبولة', D.cfg({ deadline: 15, before: 0 }), { ...c, deadline: 15, before: 0 });
eq('قالب فارغ يرجع للأصل', D.cfg({ tpl: { rem: '  ' } }).tpl.rem, D.TPL.rem);
eq('ملء', D.fill('{المستأجر}: {المبلغ} {مجهول}', { 'المستأجر': 'أ', 'المبلغ': '5' }), 'أ: 5 {مجهول}');
eq('تذكير', D.level(0, 0, 30), 'rem');
eq('مطالبة', D.level(10, 29, 30), 'claim');
eq('إنذار', D.level(10, 30, 30), 'notice');
eq('غير معتمد', D.approved(c), false);
eq('معتمد', D.approved(D.cfg({ ok: { text: D.TPL.notice } })), true);
eq('تغيّر النص يلغي الاعتماد', D.approved(D.cfg({ ok: { text: D.TPL.notice }, tpl: { notice: 'نص آخر' } })), false);
eq('كل متغيرات القوالب معروفة', Object.values(D.TPL).flatMap(t => [...t.matchAll(/\{([^{}]+)\}/g)].map(m => m[1])).filter(k => !D.VARS.includes(k)), []);
console.log(bad ? bad + ' من ' + n + ' فشل' : 'نجحت ' + n + ' حالة'); process.exit(bad ? 1 : 0);
