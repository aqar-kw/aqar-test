/* سلّم المطالبات (0.113.0، النقطة 29): الدرجات والقوالب وملء النص. حساب ونص فقط، بلا شاشة. الاختبار: tools/test-dun.mjs
 * الإعدادات في print_cfg.msg = { tpl: {rem, claim, notice}, before, after, deadline, days, ok: {text, by, at} } */
(function (root) {
  'use strict';
  const KIND = { rem: 'تذكير', claim: 'مطالبة', notice: 'إنذار', receipt: 'سند قبض', stmt: 'كشف حساب', lease: 'عقد إيجار', chat: 'محادثة' };
  const CH = { wa: 'واتساب', link: 'رابط بواتساب', print: 'طباعة' };
  const VARS = ['المستأجر', 'العقار', 'الوحدة', 'رقم_العقد', 'المبلغ', 'أيام_التأخير', 'تاريخ_الاستحقاق', 'مهلة_السداد', 'آخر_موعد', 'التاريخ', 'المكتب'];
  const TPL = {
    rem: 'السلام عليكم {المستأجر}\nنذكّركم بأن دفعة بمبلغ {المبلغ} عن {الوحدة} تستحق بتاريخ {تاريخ_الاستحقاق}.\nشاكرين لكم.\n{المكتب}',
    claim: 'السلام عليكم {المستأجر}\nعلى حسابكم مبلغ متأخر قدره {المبلغ} عن {الوحدة}، وأقدم دفعة متأخرة منذ {أيام_التأخير} يوماً.\nنرجو سداده.\n{المكتب}',
    notice: 'السيد/ {المستأجر}\nالموضوع: إنذار بسداد أجرة متأخرة، عقد رقم {رقم_العقد}\nتأخر عليكم سداد مبلغ {المبلغ} عن {الوحدة}، وأقدم دفعة متأخرة منذ {أيام_التأخير} يوماً.\nنرجو سداد المبلغ كاملاً خلال {مهلة_السداد} يوماً من تاريخ هذا الإنذار، أي في موعد أقصاه {آخر_موعد}.\nوإذا لم يتم السداد خلال المهلة يحتفظ المؤجر بحقه في اتخاذ الإجراءات القانونية المقررة.\nوإن كنتم قد سددتم فنرجو تزويدنا بما يثبت ذلك.\n{المكتب}',
  };
  const NUM = { before: [3, 0, 60], after: [30, 1, 365], deadline: [7, 1, 90], days: [7, 1, 90] };
  function cfg(raw) {
    const c = raw && typeof raw === 'object' ? raw : {}, tpl = c.tpl || {}, out = { tpl: {}, ok: c.ok && typeof c.ok === 'object' ? c.ok : null };
    for (const k in TPL) out.tpl[k] = typeof tpl[k] === 'string' && tpl[k].trim() ? tpl[k] : TPL[k];
    for (const [k, [d, lo, hi]] of Object.entries(NUM)) out[k] = Number.isInteger(c[k]) && c[k] >= lo && c[k] <= hi ? c[k] : d;
    return out;
  }
  const fill = (text, v) => String(text).replace(/\{([^{}]+)\}/g, (m, k) => k in v ? v[k] : m);
  // الدرجة المقترحة: لا متأخر = تذكير، ومتأخر = مطالبة، وبعد «after» يوماً = إنذار
  const level = (late, age, after) => late > 0.0005 ? (age >= after ? 'notice' : 'claim') : 'rem';
  // الإنذار لا يُرسل قبل اعتماد نصه الحالي كما هو
  const approved = c => !!(c.ok && c.ok.text === c.tpl.notice);
  root.AqarDun = { KIND, CH, VARS, TPL, NUM, cfg, fill, level, approved };
})(typeof window === 'undefined' ? globalThis : window);
