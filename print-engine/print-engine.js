/*
 * print-engine.js: محرك الطباعة المعياري (الإصدار 1.3.0)
 * مستقل عن أي نظام: يستقبل (إعدادات المنشأة org + بيانات المستند doc + تفضيلات الطباعة prefs) ويولّد صفحات جاهزة للطباعة.
 * لا يحتاج إلا print-engine.css بجانبه. لا مكتبات خارجية، وQR وCode 128 يُولَّدان هنا كـ SVG.
 *
 *   PrintEngine.print({ org, doc, prefs })            طباعة
 *   PrintEngine.render(element, { org, doc, prefs })  معاينة داخل عنصر
 *   PrintEngine.mountSettings(element, { ... })       صفحة الإعدادات الكاملة
 *
 * الأقسام: 1) المقاسات  2) التفضيلات  3) التنسيق  4) Code 128 وQR  5) الرأس والتذييل  6) المحتوى  7) توزيع الصفحات
 *          8) الحراري  9) الملصق والظرف  10) العرض والطباعة  11) الأمثلة والقوالب  12) صفحة الإعدادات
 */
(function (root, factory) {
  const api = factory(root);
  if (typeof module === 'object' && module.exports) module.exports = api;
  root.PrintEngine = api;
})(typeof window !== 'undefined' ? window : globalThis, function (W) {
'use strict';
const VERSION = '1.5.0';
const D = W.document;
const SELF = D && D.currentScript && D.currentScript.src || '';
let cssUrl = SELF ? SELF.replace(/print-engine\.js/, 'print-engine.css') : 'print-engine.css';

/* ===== 1) المقاسات بالمليمتر =====
 * w/h الورقة، mx/my الهوامش، hd ارتفاع الرأس، ft التذييل، qr، bcW/bcH الباركود، pg خانة الترقيم، logo ارتفاع الشعار.
 * lim: الحد الأدنى والأقصى المسموح في الإعدادات. lines: أقصى سطور للتذييل. */
const P4 = { mx: 10, my: 6, pg: 45, lines: 2, def: { hd: 28, ft: 10, qr: 20, bcW: 50, bcH: 9, logo: 20 }, lim: { hd: [24, 28], ft: [9, 11], qr: [18, 21], bcW: [45, 55], bcH: [8, 10], logo: [10, 24] } };
const L4 = { mx: 10, my: 6, pg: 45, lines: 1, land: 1, def: { hd: 16, ft: 6, qr: 13, bcW: 50, bcH: 5.5, logo: 11.5 }, lim: { hd: [14, 16], ft: [5, 7], qr: [13, 14], bcW: [45, 55], bcH: [5.5, 6], logo: [11, 12] } };
const L5 = { hd: [16, 20], qr: [16, 16], bcW: [35, 40], bcH: [7, 8], logo: [8, 16] };
const SIZES = {
  A4: { n: 'A4 طولي', w: 210, h: 297, ...P4 },
  A4L: { n: 'A4 عرضي', w: 297, h: 210, ...L4 },
  A5: { n: 'A5 طولي', w: 148, h: 210, mx: 8, my: 6, pg: 35, lines: 2, def: { hd: 20, ft: 12, qr: 16, bcW: 38, bcH: 7.5, logo: 11 }, lim: { ...L5, ft: [9, 12] } },
  A5L: { n: 'A5 عرضي', w: 210, h: 148, mx: 8, my: 6, pg: 35, lines: 1, land: 1, def: { hd: 20, ft: 7, qr: 16, bcW: 38, bcH: 7.5, logo: 15 }, lim: { ...L5, ft: [5, 12] } },
  T80: { n: 'حراري 80 مم', w: 80, th: 1, mx: 3, def: { qr: 24, bcW: 60, bcH: 10, logo: 14 }, lim: { qr: [18, 34], bcW: [40, 68], bcH: [8, 16], logo: [8, 24] } },
  T58: { n: 'حراري 58 مم', w: 58, th: 1, mx: 2, def: { qr: 21, bcW: 48, bcH: 9, logo: 11 }, lim: { qr: [16, 28], bcW: [34, 48], bcH: [8, 14], logo: [6, 18] } },
  LT: { n: 'Letter طولي', w: 215.9, h: 279.4, ...P4 },
  LTL: { n: 'Letter عرضي', w: 279.4, h: 215.9, ...L4 },
  A3: { n: 'A3 طولي', w: 297, h: 420, ...P4 },
  A3L: { n: 'A3 عرضي', w: 420, h: 297, ...L4 },
  LB50: { n: 'ملصق 50 × 25 مم', w: 50, h: 25, lb: 1, mx: 1.5, my: 1.5, def: { bcW: 41, bcH: 8, qr: 12, logo: 6 }, lim: { bcW: [30, 41], bcH: [5, 12], qr: [10, 16], logo: [4, 8] } },
  LB40: { n: 'ملصق 40 × 30 مم', w: 40, h: 30, lb: 1, mx: 1.5, my: 1.5, def: { bcW: 31, bcH: 10, qr: 13, logo: 6 }, lim: { bcW: [26, 31], bcH: [5, 14], qr: [10, 18], logo: [4, 8] } },
  DL: { n: 'ظرف DL ‏220 × 110 مم', w: 220, h: 110, env: 1, mx: 10, my: 8, def: { qr: 16, bcW: 45, bcH: 8, logo: 14 }, lim: { qr: [13, 20], bcW: [35, 55], bcH: [6, 10], logo: [8, 20] } }
};
const isTh = s => !!SIZES[s].th;
const isPaged = s => !SIZES[s].th && !SIZES[s].lb && !SIZES[s].env;

/* ===== 2) تفضيلات الطباعة ===== */
const FONTS = {
  'IBM Plex Sans Arabic': { q: 'IBM+Plex+Sans+Arabic:wght@400;500;600;700', g: 'sans-serif' },
  Cairo: { q: 'Cairo:wght@400;500;600;700', g: 'sans-serif' },
  Tajawal: { q: 'Tajawal:wght@400;500;700', g: 'sans-serif' },
  Amiri: { q: 'Amiri:wght@400;700', g: 'serif' }
};
const FN = Object.keys(FONTS), FONT_KEYS = ['headFont', 'bodyFont', 'footFont'];
// اسم الخط يدخل في CSS، فلا يُقبل فيه إلا حروف وأرقام ومسافة ونقطة وشرطة
const fontName = n => typeof n === 'string' && /^[\p{L}\p{M}\p{N}][\p{L}\p{M}\p{N} ._-]{0,59}$/u.test(n) ? n : '';
const DOC_TYPES = { lease: 'العقود', statement: 'الكشوف والتقارير', receipt: 'سندات القبض', payment: 'سندات الصرف', booking: 'الحجوزات', table: 'طباعة الجداول', invoice: 'الفواتير', order: 'طلبات المطاعم والمتاجر', request: 'طلبات الصرف', label: 'ملصقات الباركود', envelope: 'الأظرف' };
const REF_PREFIX = { lease: 'LS', statement: 'ST', receipt: 'RC', payment: 'PV', booking: 'BK', table: 'TB', invoice: 'INV', order: 'OR', request: 'RQ', label: 'LB', envelope: 'EN' };
const SHOW = { logo: 'الشعار', name: 'اسم الشركة', sub: 'الوصف', reg: 'السجل التجاري', tax: 'الرقم الضريبي', barcode: 'الباركود Code 128', qr: 'رمز QR', code: 'كود التحقق', pages: 'ترقيم الصفحات', datetime: 'التاريخ والوقت', footer: 'التذييل', frame: 'الإطار (كلاسيكي)', initials: 'التأشير المصغّر', count: 'عدّاد إعادة الطباعة', stamp: 'الختم والتوقيع الرقمي' };
/* عناصر الرأس التي تُحرَّك بالسحب: المفتاح ← الاسم، مكانها في الصفحة، ومفتاح إظهارها */
const HEAD = { title: ['العنوان', '.pe-title'], no: ['الرقم والتاريخ', '.pe-no'], logo: ['الشعار', '.pe-logo', 'logo'], org: ['الاسم والبيانات', '.pe-org', 'name'], barcode: ['الباركود', '.pe-bc', 'barcode'], qr: ['رمز QR', '.pe-qr', 'qr'], code: ['كود التحقق', '.pe-code', 'code'] };
const sizeDefaults = k => {
  const z = SIZES[k], th = !!z.th, small = z.lb;
  return {
    ...z.def, headFont: FN[0], bodyFont: FN[0], footFont: FN[0],
    headSize: th ? (k === 'T58' ? 12 : 14) : small ? 12 : 16, headWeight: 700,
    bodySize: th ? (k === 'T58' ? 9 : 10) : small ? 9 : 14, bodyWeight: 400,
    footSize: 9, footOneLine: !!z.land, reverse: false,
    pos: {}, // إزاحة عناصر الرأس عن مكانها الأصلي بالمم: { title: [يمين+، أسفل+] }
    show: Object.fromEntries(Object.keys(SHOW).map(s => [s, s === 'frame' ? false : th || small || z.env ? !['initials', 'pages'].includes(s) : true]))
  };
};
function defaults() {
  return {
    v: 1,
    fonts: [], // خطوط أضافها المستخدم: { name, src: 'file' | 'device' }
    general: {
      accent: '#1B2733',
      logoShape: 'square', dense: true, highlight: 'bold', digits: 'west', neg: 'paren', dateFmt: 'dmy', smallFrac: true,
      layout: 'multi', eco: false, watermark: 'auto', dual: false, duplex: false, copy1: 'نسخة للمكتب', copy2: 'نسخة للعميل',
      stampMode: 'digital', stampSize: 24, stampOpacity: 85, thanks: 'شكراً لتعاملكم معنا'
    },
    sizes: Object.fromEntries(Object.keys(SIZES).map(k => [k, sizeDefaults(k)])),
    docTypes: Object.fromEntries(Object.keys(DOC_TYPES).map(k => [k, {
      size: { lease: 'A4', statement: 'A4L', receipt: 'A5L', payment: 'A5L', booking: 'A5L', table: 'A4L', invoice: 'A4', order: 'T80', request: 'A4', label: 'LB50', envelope: 'DL' }[k],
      layout: '', frame: '', dual: ''
    }]))
  };
}
const ENUMS = {
  logoShape: ['square', 'rect'], highlight: ['none', 'bold', 'dot'], digits: ['west', 'hindi'], neg: ['paren', 'minus'], dateFmt: ['dmy', 'ymd'],
  layout: ['multi', 'single'], watermark: ['auto', 'none', 'draft', 'void', 'copy'], stampMode: ['digital', 'always']
};
const RANGES = { headSize: [12, 24], bodySize: [8, 18], footSize: [6, 12], stampSize: [12, 45], stampOpacity: [20, 100], headWeight: [400, 700], bodyWeight: [400, 700] };
const clamp = (v, r) => Math.min(r[1], Math.max(r[0], v));
/* أي ملف إعدادات (مستورد أو محفوظ) يمر من هنا: لا يُقبل إلا حقل معروف بنوعه وحدوده */
function normalize(p) {
  const d = defaults(); p = p && typeof p === 'object' ? p : {};
  if (Array.isArray(p.fonts)) for (const f of p.fonts.slice(0, 40)) if (f && fontName(f.name) && !FONTS[f.name] && !d.fonts.some(x => x.name === f.name)) d.fonts.push({ name: f.name, src: f.src === 'file' ? 'file' : 'device' });
  const names = FN.concat(d.fonts.map(f => f.name));
  const take = (dst, src, lim) => {
    if (!src || typeof src !== 'object') return;
    for (const k of Object.keys(dst)) {
      const v = src[k], c = dst[k];
      if (v === undefined || c && typeof c === 'object') continue;
      if (FONT_KEYS.includes(k)) { if (names.includes(v)) dst[k] = v; }
      else if (ENUMS[k]) { if (ENUMS[k].includes(v)) dst[k] = v; }
      else if (k === 'accent') { if (/^#[0-9a-f]{6}$/i.test(v)) dst[k] = v; }
      else if (typeof c === 'number') { const r = lim && lim[k] || RANGES[k]; if (typeof v === 'number' && isFinite(v)) dst[k] = r ? clamp(v, r) : v; }
      else if (typeof c === 'boolean') { if (typeof v === 'boolean') dst[k] = v; }
      else if (typeof v === 'string') dst[k] = v.slice(0, 400);
    }
  };
  take(d.general, p.general);
  for (const k of Object.keys(d.sizes)) {
    const s = p.sizes && p.sizes[k];
    take(d.sizes[k], p.general && { headFont: p.general.headFont, bodyFont: p.general.bodyFont, footFont: p.general.footFont }); // ملفات 1.0.0: خط واحد لكل المقاسات
    take(d.sizes[k], s, SIZES[k].lim); take(d.sizes[k].show, s && s.show);
    for (const h of Object.keys(HEAD)) { const v = s && s.pos && s.pos[h]; if (Array.isArray(v) && v.length === 2 && v.every(n => typeof n === 'number' && isFinite(n)) && (v[0] || v[1])) d.sizes[k].pos[h] = v.map(n => clamp(Math.round(n * 10) / 10, [-450, 450])); }
  }
  for (const k of Object.keys(d.docTypes)) {
    const s = p.docTypes && p.docTypes[k], t = d.docTypes[k]; if (!s) continue;
    if (Object.prototype.hasOwnProperty.call(SIZES, s.size)) t.size = s.size;
    if (['', 'multi', 'single'].includes(s.layout)) t.layout = s.layout;
    if (['', 'modern', 'classic'].includes(s.frame)) t.frame = s.frame;
    if (['', 'on', 'off'].includes(s.dual)) t.dual = s.dual;
  }
  return d;
}
/* الفرق عن الافتراضي فقط، لحفظ صغير في قاعدة النظام. normalize يعيده كاملاً */
function compactPrefs(p) {
  const diff = (a, b) => { const o = {}; for (const k of Object.keys(a)) if (a[k] && typeof a[k] === 'object' && !Array.isArray(a[k])) { const x = diff(a[k], b[k]); if (Object.keys(x).length) o[k] = x; } else if (JSON.stringify(a[k]) !== JSON.stringify(b[k])) o[k] = a[k]; return o; };
  return diff(normalize(p), defaults());
}
const exportPrefs = p => JSON.stringify({ kind: 'print-engine-prefs', engine: VERSION, prefs: normalize(p) }, null, 2);
function importPrefs(text) {
  let j; try { j = JSON.parse(text); } catch (e) { throw new Error('الملف ليس JSON صالحاً'); }
  if (!j || j.kind !== 'print-engine-prefs' || !j.prefs) throw new Error('هذا ليس ملف إعدادات محرك الطباعة');
  return normalize(j.prefs);
}

/* ===== 3) التنسيق: النصوص والأرقام والتواريخ والمبالغ ===== */
const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const safeImg = u => typeof u === 'string' && (/^(data:image\/(png|jpeg|webp|gif|svg\+xml)[;,]|blob:|https?:\/\/)/i.test(u) || !/^[a-z][a-z0-9+.-]*:/i.test(u)) ? u : '';
const hindi = s => String(s).replace(/[0-9]/g, c => '٠١٢٣٤٥٦٧٨٩'[c]);
const LABELS = { page: 'صفحة', of: 'من', no: 'الرقم', date: 'التاريخ', period: 'الفترة', reg: 'السجل التجاري', tax: 'الرقم الضريبي', printed: 'طُبع', reprint: 'نسخة معاد طباعتها', code: 'كود التحقق', start: 'تاريخ بداية العقد', term: 'مدة العقد', initials: 'التأشير', stamp: 'الختم', from: 'من', to: 'إلى' };
const WM = { draft: 'مسودة — غير معتمدة', void: 'ملغي', copy: 'نسخة طبق الأصل' };

/* مدة بالعربية: 12 → سنة واحدة، 18 → سنة واحدة و6 أشهر */
function duration(months) {
  const w = (n, one, two, few, many) => n === 1 ? one : n === 2 ? two : n % 100 >= 3 && n % 100 <= 10 ? `${n} ${few}` : `${n} ${many}`;
  const m = Math.max(0, Math.round(+months || 0)), y = Math.floor(m / 12), r = m % 12;
  return [y && w(y, 'سنة واحدة', 'سنتان', 'سنوات', 'سنة'), (r || !y) && w(r, 'شهر واحد', 'شهران', 'أشهر', 'شهراً')].filter(Boolean).join(' و');
}
/* c = سياق التنسيق: { g: التفضيلات العامة، cur: العملة، L: المسميات، data } */
const dg = (c, s) => c.g.digits === 'hindi' ? hindi(s) : String(s);
const text = (c, s) => dg(c, esc(s));
function money(c, v, o) {
  const n = Number(v); if (v === '' || v == null || !isFinite(n)) return text(c, v);
  const dec = o && o.dec != null ? o.dec : c.cur.decimals, [i, f] = Math.abs(n).toFixed(dec).split('.');
  const neg = n < 0 && Number(Math.abs(n).toFixed(dec)) !== 0, hi = c.g.digits === 'hindi';
  const int = dg(c, i.replace(/\B(?=(\d{3})+$)/g, hi ? '٬' : ','));
  const fr = f ? (hi ? '٫' : '.') + dg(c, f) : '', b = int + (c.g.smallFrac && fr ? `<span class="pe-frac">${fr}</span>` : fr);
  const s = `<bdi class="pe-num" dir="ltr">${neg ? c.g.neg === 'paren' ? `(${b})` : `-${b}` : b}</bdi>`;
  return o && o.cur ? `<span class="pe-money">${s} <span class="pe-cur">${text(c, c.cur.label)}</span></span>` : s;
}
function date(c, v) {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(v instanceof Date ? isoDay(v) : String(v || ''));
  if (!m) return text(c, v);
  return `<bdi class="pe-date" dir="ltr">${dg(c, c.g.dateFmt === 'ymd' ? `${m[1]}/${m[2]}/${m[3]}` : `${m[3]}/${m[2]}/${m[1]}`)}</bdi>`;
}
const p2 = n => String(n).padStart(2, '0');
const isoDay = d => `${d.getFullYear()}-${p2(d.getMonth() + 1)}-${p2(d.getDate())}`;
const ref = v => `<bdi class="pe-ref" dir="ltr">${esc(v)}</bdi>`;
/* المرجع الذي فيه حروف عربية يبقى باتجاهه الطبيعي، وأرقامه غربية دائماً */
const refAny = v => /[\u0600-\u06ff]/.test(String(v)) ? `<bdi>${esc(v)}</bdi>` : ref(v);
function val(c, v, kind) {
  if (v && typeof v === 'object' && !(v instanceof Date)) { kind = v.kind || kind; v = v.v; }
  if (v === '' || v == null) return '';
  switch (kind) {
    case 'money': return money(c, v, { cur: 1 });
    case 'amount': return money(c, v);
    case 'num': return `<bdi class="pe-num" dir="ltr">${dg(c, esc(v))}</bdi>`;
    case 'date': return date(c, v);
    case 'ref': return refAny(v);
    case 'mixed': return dg(c, c.g.smallFrac ? esc(v).replace(/(\d)(\.\d{2,3})(?![\d.])/g, '$1<span class="pe-frac">$2</span>') : esc(v)); // نص فيه مبلغ
    case 'months': return text(c, duration(v));
    default: return text(c, v);
  }
}
/* نص فيه {{حقل}}: القيمة من doc.data وتُميَّز، والحقل الناقص يظهر فراغاً منقّطاً مع تنبيه */
function rich(c, s) {
  return String(s == null ? '' : s).split(/(\{\{[^}]+\}\})/).map(p => {
    const m = /^\{\{\s*([^}|]+?)\s*(?:\|\s*(\w+)\s*)?\}\}$/.exec(p);
    if (!m) return text(c, p);
    const h = val(c, c.data[m[1]], m[2]);
    if (!h) { c.warn('missing', `الحقل «${m[1]}» بلا قيمة`); return '<span class="pe-blank"></span>'; }
    return `<span class="pe-v">${h}</span>`;
  }).join('').replace(/\n/g, '<br>');
}

/* ===== 4) Code 128 وQR كـ SVG ===== */
const C128 = '212222222122222221121223121322131222122213122312132212221213221312231212112232122132122231113222123122123221223211221132221231213212223112312131311222321122321221312212322112322211212123212321232121111323131123131321112313132113132311211313231113231311112133112331132131113123113321133121313121211331231131213113213311213131311123311321331121312113312311332111314111221411431111111224111422121124121421141122141221112214112412122114122411142112142211241211221114413111241112134111111242121142121241114212124112124211411212421112421211212141214121412121111143111341131141114113114311411113411311113141114131311141411131211412211214211232'.match(/.{6}/g);
function code128(s) {
  s = String(s); if (!s || /[^\x20-\x7e]/.test(s)) return null;
  const run = i => /^\d*/.exec(s.slice(i))[0].length, c = []; let i = 0, set = '';
  while (i < s.length) {
    const r = run(i), useC = set === 'C' ? r >= 2 : r >= 4 && (r % 2 === 0 || i === 0 && r >= 5) || r === s.length && r === 2;
    if (useC) { if (set !== 'C') { c.push(set ? 99 : 105); set = 'C'; } c.push(+s.substr(i, 2)); i += 2; }
    else { if (set !== 'B') { c.push(set ? 100 : 104); set = 'B'; } c.push(s.charCodeAt(i) - 32); i++; }
  }
  c.push(c.reduce((a, v, k) => a + v * (k || 1), 0) % 103);
  return c.map(v => C128[v]).join('') + '2331112';
}
/* dot: حجم نقطة الطابعة الحرارية بالمم، فتقع حدود الخطوط على نقاط كاملة */
function code128Svg(value, wMm, hMm, dot) {
  const p = code128(value); if (!p) return null;
  const n = [...p].reduce((a, b) => a + +b, 0); let w = wMm, mod = wMm / n;
  if (dot) { mod = Math.max(1, Math.floor(mod / dot + 1e-6)) * dot; w = mod * n; }
  let x = 0, d = '';
  [...p].forEach((b, i) => { if (i % 2 === 0) d += `M${x} 0h${b}v1h-${b}z`; x += +b; });
  return { mod, w, svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${n} 1" preserveAspectRatio="none" shape-rendering="crispEdges" style="width:${+w.toFixed(3)}mm;height:${hMm}mm" role="img"><path d="${d}" fill="#000"/></svg>` };
}
/* QR (بايت، مستوى تصحيح M، كل الإصدارات 1 إلى 40) */
const QE = [0, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28, 28, 26, 26, 26, 26, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28];
const QB = [0, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10, 11, 13, 14, 16, 17, 17, 18, 20, 21, 23, 25, 26, 28, 29, 31, 33, 35, 37, 38, 40, 43, 45, 47, 49];
function qrMatrix(str) {
  const data = [...new TextEncoder().encode(String(str))];
  const raw = v => { let r = (16 * v + 128) * v + 64; if (v > 1) { const a = Math.floor(v / 7) + 2; r -= (25 * a - 10) * a - 55; if (v > 6) r -= 36; } return r; };
  let v = 1; const cap = x => Math.floor(raw(x) / 8) - QE[x] * QB[x];
  while (v <= 40 && 4 + (v < 10 ? 8 : 16) + data.length * 8 > cap(v) * 8) v++;
  if (v > 40) return null;
  const bits = [], put = (x, n) => { for (let i = n - 1; i >= 0; i--) bits.push(x >>> i & 1); };
  put(4, 4); put(data.length, v < 10 ? 8 : 16); data.forEach(b => put(b, 8));
  const total = cap(v) * 8; put(0, Math.min(4, total - bits.length)); put(0, (8 - bits.length % 8) % 8);
  for (let p = 0xec; bits.length < total; p ^= 0xec ^ 0x11) put(p, 8);
  const cw = []; for (let i = 0; i < bits.length; i += 8) cw.push(bits.slice(i, i + 8).reduce((a, b) => a << 1 | b, 0));
  const mul = (x, y) => { let z = 0; for (let i = 7; i >= 0; i--) { z = z << 1 ^ (z >>> 7) * 0x11d; z ^= (y >>> i & 1) * x; } return z; };
  const el = QE[v], div = Array(el).fill(0); div[el - 1] = 1;
  for (let i = 0, r = 1; i < el; i++) { for (let j = 0; j < el; j++) { div[j] = mul(div[j], r); if (j + 1 < el) div[j] ^= div[j + 1]; } r = mul(r, 2); }
  const rem = d => { const r = Array(el).fill(0); d.forEach(b => { const f = b ^ r.shift(); r.push(0); div.forEach((c, i) => r[i] ^= mul(c, f)); }); return r; };
  const nb = QB[v], tc = Math.floor(raw(v) / 8), ns = nb - tc % nb, sl = Math.floor(tc / nb), blocks = [];
  for (let i = 0, k = 0; i < nb; i++) { const d = cw.slice(k, k += sl - el + (i < ns ? 0 : 1)), e = rem(d); if (i < ns) d.push(null); blocks.push(d.concat(e)); }
  const all = []; for (let i = 0; i < blocks[0].length; i++) blocks.forEach(b => { if (b[i] != null) all.push(b[i]); });
  const n = v * 4 + 17, m = Array.from({ length: n }, () => Array(n).fill(0)), fn = Array.from({ length: n }, () => Array(n).fill(0));
  const set = (x, y, b) => { m[y][x] = b ? 1 : 0; fn[y][x] = 1; };
  for (let i = 0; i < n; i++) { set(6, i, i % 2 === 0); set(i, 6, i % 2 === 0); }
  [[3, 3], [n - 4, 3], [3, n - 4]].forEach(([cx, cy]) => { for (let dy = -4; dy <= 4; dy++) for (let dx = -4; dx <= 4; dx++) { const q = Math.max(Math.abs(dx), Math.abs(dy)), x = cx + dx, y = cy + dy; if (x >= 0 && x < n && y >= 0 && y < n) set(x, y, q !== 2 && q !== 4); } });
  if (v > 1) {
    const na = Math.floor(v / 7) + 2, st = v === 32 ? 26 : Math.ceil((v * 4 + 4) / (na * 2 - 2)) * 2, ps = [6];
    for (let p = n - 7; ps.length < na; p -= st) ps.splice(1, 0, p);
    ps.forEach((x, i) => ps.forEach((y, j) => { if (i === 0 && j === 0 || i === 0 && j === na - 1 || i === na - 1 && j === 0) return; for (let dy = -2; dy <= 2; dy++) for (let dx = -2; dx <= 2; dx++) set(x + dx, y + dy, Math.max(Math.abs(dx), Math.abs(dy)) !== 1); }));
  }
  const format = mask => {
    const d = mask; let r = d; for (let i = 0; i < 10; i++) r = r << 1 ^ (r >>> 9) * 0x537;
    const b = (d << 10 | r) ^ 0x5412, g = i => b >>> i & 1;
    for (let i = 0; i <= 5; i++) set(8, i, g(i)); set(8, 7, g(6)); set(8, 8, g(7)); set(7, 8, g(8)); for (let i = 9; i < 15; i++) set(14 - i, 8, g(i));
    for (let i = 0; i < 8; i++) set(n - 1 - i, 8, g(i)); for (let i = 8; i < 15; i++) set(8, n - 15 + i, g(i)); set(8, n - 8, 1);
  };
  format(0);
  if (v >= 7) { let r = v; for (let i = 0; i < 12; i++) r = r << 1 ^ (r >>> 11) * 0x1f25; const b = v << 12 | r; for (let i = 0; i < 18; i++) { const a = n - 11 + i % 3, q = Math.floor(i / 3); set(a, q, b >>> i & 1); set(q, a, b >>> i & 1); } }
  let k = 0;
  for (let right = n - 1; right >= 1; right -= 2) {
    if (right === 6) right = 5;
    for (let t = 0; t < n; t++) for (let j = 0; j < 2; j++) { const x = right - j, y = (right + 1 & 2) === 0 ? n - 1 - t : t; if (!fn[y][x] && k < all.length * 8) { m[y][x] = all[k >>> 3] >>> 7 - (k & 7) & 1; k++; } }
  }
  const MASK = [(x, y) => (x + y) % 2, (x, y) => y % 2, x => x % 3, (x, y) => (x + y) % 3, (x, y) => (Math.floor(x / 3) + Math.floor(y / 2)) % 2, (x, y) => x * y % 2 + x * y % 3, (x, y) => (x * y % 2 + x * y % 3) % 2, (x, y) => ((x + y) % 2 + x * y % 3) % 2];
  const apply = q => { for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if (!fn[y][x] && MASK[q](x, y) === 0) m[y][x] ^= 1; };
  const score = () => {
    let s = 0, dark = 0;
    for (const get of [(a, b) => m[a][b], (a, b) => m[b][a]]) for (let a = 0; a < n; a++) {
      let run = 1, line = ''; for (let b = 0; b < n; b++) { line += get(a, b); if (b && get(a, b) === get(a, b - 1)) { run++; if (run === 5) s += 3; else if (run > 5) s++; } else run = 1; }
      for (let i = line.indexOf('1011101'); i >= 0; i = line.indexOf('1011101', i + 1)) if (('0000' + line).substr(i, 4) === '0000' || (line + '0000').substr(i + 7, 4) === '0000') s += 40;
    }
    for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) { dark += m[y][x]; if (x && y && m[y][x] === m[y - 1][x] && m[y][x] === m[y][x - 1] && m[y][x] === m[y - 1][x - 1]) s += 3; }
    return s + Math.floor(Math.abs(dark * 20 / (n * n) - 10)) * 10;
  };
  let best = 0, min = Infinity;
  for (let q = 0; q < 8; q++) { apply(q); format(q); const s = score(); if (s < min) { min = s; best = q; } apply(q); }
  apply(best); format(best);
  return m;
}
function qrSvg(value, mm, dot) {
  const m = qrMatrix(value); if (!m) return null;
  const n = m.length; let w = mm; if (dot) w = Math.max(1, Math.floor(mm / n / dot + 1e-6)) * dot * n;
  let d = '';
  m.forEach((r, y) => { for (let x = 0; x < n; x++) if (r[x]) { let e = x; while (e < n && r[e]) e++; d += `M${x} ${y}h${e - x}v1h-${e - x}z`; x = e; } });
  return { mod: w / n, w, svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${n} ${n}" shape-rendering="crispEdges" style="width:${+w.toFixed(3)}mm;height:${+w.toFixed(3)}mm" role="img"><path d="${d}" fill="#000"/></svg>` };
}
/* كود تحقق ثابت لنفس المستند (VRF-8K2P9). للتحقق الحقيقي يُحفظ الكود في قاعدة النظام ويُمرَّر في doc.verify.code */
function verifyCode(doc) {
  const s = [doc.type, doc.number, doc.date, doc.total].join('|'), A = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  let h = 0x811c9dc5, k = 0x1000193; for (const ch of s) { h ^= ch.codePointAt(0); h = Math.imul(h, 0x1000193) >>> 0; k = Math.imul(k ^ h, 0x5bd1e995) >>> 0; }
  let o = ''; for (let i = 0; i < 5; i++) { o += A[(i < 3 ? h : k) >>> i * 5 & 31]; }
  return 'VRF-' + o;
}

/* ===== السياق: يجمع المنشأة والمستند والتفضيلات في قيم نهائية ===== */
function context({ org, doc, prefs, size, target, sample }) {
  const p = normalize(prefs), t = p.docTypes[doc.type] || {}, warnings = [];
  size = SIZES[size] ? size : SIZES[doc.size] ? doc.size : t.size || 'A4';
  const g = { ...p.general }, s = { ...p.sizes[size], show: { ...p.sizes[size].show } };
  if (t.layout) g.layout = t.layout; if (doc.layout) g.layout = doc.layout;
  if (t.frame) s.show.frame = t.frame === 'classic';
  if (t.dual) g.dual = t.dual === 'on';
  // مستند لا سجل له في النظام (كشف أو جدول): verify: false فلا يُطبع عليه كود ولا QR
  if (doc.verify === false) s.show.code = s.show.qr = false;
  org = org || {}; const cur = { label: '', decimals: 2, ...(org.currency || {}) };
  // بياض 2 مم تحت QR مضمون دائماً: الرأس لا يقل عن مقاس QR + 2 مم
  if (s.hd && s.show.qr) s.hd = Math.max(s.hd, s.qr + 2);
  const c = {
    org, doc, g, s, size, z: SIZES[size], cur, L: { ...LABELS, ...(org.labels || {}) }, data: doc.data || {}, target: target || 'paper', warnings,
    warn: (code, msg) => { if (!warnings.some(w => w.msg === msg)) warnings.push({ code, msg }); }, now: doc.printedAt ? new Date(doc.printedAt) : new Date(), sample
  };
  const num = String(doc.number == null ? '' : doc.number);
  c.barcode = String(doc.barcode || num);
  if (/[^\x20-\x7e]/.test(c.barcode)) c.barcode = (REF_PREFIX[doc.type] || 'DOC') + '-' + c.barcode.replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/[^0-9A-Za-z/-]/g, '');
  const vr = doc.verify || {};
  c.code = vr.code || verifyCode(doc);
  c.qr = vr.url || (org.verifyUrl ? org.verifyUrl + encodeURIComponent(c.code) : [c.code, c.barcode, String(doc.date || '')].filter(Boolean).join(' '));
  const st = g.watermark === 'auto' ? doc.status : g.watermark;
  c.wm = WM[st] || '';
  return c;
}
const barcodeHtml = (c, dot) => {
  if (!c.s.show.barcode || !c.barcode) return '';
  const b = code128Svg(c.barcode, c.s.bcW, c.s.bcH, dot);
  if (b && b.mod < .15) c.warn('barcode', 'رقم الباركود طويل على هذا المقاس، وقد لا يقرؤه الماسح');
  return b ? `<div class="pe-bc" style="--bcx:${b.w}mm">${b.svg}</div>` : '';
};
const qrHtml = (c, dot) => {
  if (!c.s.show.qr) return '';
  const q = qrSvg(c.qr, c.s.qr, dot); if (!q) { c.warn('qr', 'نص رمز QR أطول من المسموح'); return ''; }
  if (q.mod < .25) c.warn('qr', 'نص رمز QR طويل على هذا المقاس، وقد لا تقرؤه الكاميرا');
  return `<div class="pe-qr" style="--qrx:${q.w}mm">${q.svg}</div>`;
};

/* ===== 5) الرأس والتذييل ===== */
function logoHtml(c) {
  const src = c.s.show.logo && safeImg(c.logoSrc || c.org.logo);
  return src ? `<div class="pe-logo ${c.g.logoShape === 'rect' ? 'rc' : 'sq'}"><img src="${esc(src)}" alt=""></div>` : '';
}
function orgHtml(c) {
  const { org, s, L } = c, regs = [
    s.show.reg && org.reg && `<span>${text(c, org.regLabel || L.reg)}: ${ref(org.reg)}</span>`,
    s.show.tax && org.tax && `<span>${text(c, org.taxNoLabel || L.tax)}: ${ref(org.tax)}</span>`].filter(Boolean).join('');
  const h = (s.show.name && org.name ? `<div class="pe-name">${text(c, org.name)}</div>` : '') + (s.show.sub && org.sub ? `<div>${text(c, org.sub)}</div>` : '') + (regs ? `<div class="pe-regs">${regs}</div>` : '');
  return h ? `<div class="pe-org">${h}</div>` : '';
}
function titleHtml(c) {
  const { doc, L } = c, per = doc.period && (doc.period.from || doc.period.to);
  const line = [doc.number != null && doc.number !== '' && `<span>${text(c, L.no)}: ${refAny(doc.number)}</span>`, doc.date && !(c.z.land && per) && `<span>${text(c, L.date)}: ${date(c, doc.date)}</span>`,
    per && `<span>${text(c, L.from)} ${date(c, doc.period.from)} ${text(c, L.to)} ${date(c, doc.period.to)}</span>`].filter(Boolean).join('');
  return `<div class="pe-title">${text(c, doc.title)}</div>${line ? `<div class="pe-no">${line}</div>` : ''}`;
}
/* الشعار المستطيل في المقاسات الطولية فوق الاسم، وغير ذلك بجانبه */
const stacked = c => isPaged(c.size) && c.g.logoShape === 'rect' && !c.z.land && c.s.show.logo && !!c.org.logo;
function headHtml(c) {
  const stack = stacked(c);
  const code = c.s.show.code ? `<div class="pe-code">${esc(c.code)}</div>` : '';
  const side = c.z.land || c.size === 'A5' || c.s.hd - c.s.qr < 7;
  return `<header class="pe-head"><div class="pe-brand${stack ? ' stack' : ''}">${logoHtml(c)}${orgHtml(c)}</div><div class="pe-mid">${titleHtml(c)}${barcodeHtml(c)}</div><div class="pe-end"><div class="pe-qrbox${side ? ' side' : ''}">${side ? code + qrHtml(c) : qrHtml(c) + code}</div></div></header>`;
}
const stampText = c => `<bdi class="pe-date" dir="ltr">${dg(c, `${p2(c.now.getHours())}:${p2(c.now.getMinutes())}`)}</bdi>`;
const countText = c => c.s.show.count && c.count > 1 ? `<b>${text(c, c.L.reprint)} <bdi dir="ltr">#${dg(c, c.count)}</bdi></b>` : '';
function footHtml(c, copy) {
  const { s, g, org } = c; if (!s.show.footer) return '';
  const one = s.footOneLine || c.z.lines === 1;
  const lines = String(org.footerText || '').split('\n').map(x => x.trim()).filter(Boolean).map(x => text(c, x));
  const extra = [copy && `<b>${text(c, copy)}</b>`, countText(c)].filter(Boolean);
  // في وضع السطرين: يبقى تقسيم المستخدم إن كان سطرين أو أقل، ثم تُلحق العلامات بآخر سطر
  const parts = !one && lines.length === 2 ? lines[0] + '<br>' + [lines[1], ...extra].join(' · ') : [...lines, ...extra].join(' · ');
  return `<footer class="pe-foot${s.show.pages ? '' : ' nopg'}"><div class="pe-ftx${one ? ' one' : ''}">${parts}</div><div class="pe-ftm">${s.show.datetime ? `${text(c, c.L.printed)} ${date(c, c.now)} ${stampText(c)}` : ''}</div>${s.show.pages ? '<div class="pe-ftp"></div>' : ''}</footer>`;
}
const pageLabel = (c, x, y) => `${text(c, c.L.page)} ${dg(c, x)} ${text(c, c.L.of)} ${dg(c, y)}`;

/* ===== 6) المحتوى: كل قسم يتحول إلى قطع (atoms) لا تنقسم، إلا الفقرات فتنقسم عند الكلمات ===== */
const el = h => { const t = D.createElement('template'); t.innerHTML = h.trim(); return t.content.firstElementChild; };
/* الختم والتوقيع: «النسخة الرقمية فقط» يخفيهما في الطباعة الورقية */
const stampOn = c => c.s.show.stamp && (c.g.stampMode === 'always' || c.target === 'digital');
function taxLabel(c) { const o = c.org; return `${o.taxName || 'الضريبة'}${o.taxRate != null ? ` ${o.taxRate}%` : ''}`; }
function fieldHtml(c, f) {
  const v = f.text ? rich(c, f.text) : `<span class="pe-v">${val(c, f.value, f.kind)}</span>`;
  return `<div class="pe-f${f.wide ? ' wide' : ''}"><span class="k">${text(c, f.label)}</span><span class="x">${v}</span></div>`;
}
/* العقود: تاريخ البداية ثم المدة، ولا يُعرض تاريخ الانتهاء */
const expandFields = (c, items) => (items || []).flatMap(f => f.kind === 'term' ? [{ label: c.L.start, value: f.start, kind: 'date' }, { label: c.L.term, value: f.months, kind: 'months' }] : [f]).filter(f => f.text || f.value !== '' && f.value != null);
const cell = (c, col, r) => { const v = r[col.key]; return v === '' || v == null ? '' : col.kind === 'money' ? money(c, v) : val(c, v, col.kind); };
function rowHtml(c, cols, r, cls) { return `<tr class="${cls}">${cols.map(k => `<td${k.align === 'center' ? ' class="c"' : ''}>${cell(c, k, r)}</td>`).join('')}</tr>`; }
function totalsHtml(c, b) {
  return `<div class="pe-tot">${b.items.map(i => `<div class="${i.grand ? 'grand' : ''}"><span>${text(c, i.tax ? taxLabel(c) : i.label)}</span><span>${val(c, i.value, i.kind || 'money')}</span></div>`).join('')}</div>`;
}
function signHtml(c, b) {
  const on = stampOn(c), cells = b.items.map(i => ({ ...i, img: i.org && on && safeImg(c.org.signature) }));
  if (b.stamp !== false) cells.push({ label: c.L.stamp, img: on && safeImg(c.org.stamp), st: 1 });
  return `<div class="pe-sign" style="--cols:${cells.length}">${cells.map(i => `<div class="pe-sg"><b>${text(c, i.label)}</b>${i.img ? `<img src="${esc(i.img)}" alt="">` : ''}${i.st ? '' : `<div class="ln">${i.name ? text(c, i.name) : '&nbsp;'}</div>`}</div>`).join('')}</div>`;
}
function amountHtml(c, b) { return `<div class="pe-amt"><span>${text(c, b.label || 'المبلغ')}</span><span class="val pe-v">${money(c, b.value, { cur: 1 })}</span>${b.words ? `<span class="words">${text(c, b.words)}</span>` : ''}</div>`; }
/* فقرة قابلة للقسمة: words قطع HTML لا يُقطع داخلها وسم */
function paraAtom(c, html, wrap) {
  const words = []; let buf = '', depth = 0;
  for (const p of html.split(/(<[^>]+>|\s+)/)) {
    if (!p) continue;
    if (/^</.test(p)) { if (!/^<br/.test(p)) depth += /^<\//.test(p) ? -1 : 1; buf += p; }
    else if (/^\s+$/.test(p) && !depth) { if (buf) words.push(buf); buf = ''; }
    else buf += p;
  }
  if (buf) words.push(buf);
  const make = (ws, cont) => el(wrap(ws.join(' '), cont));
  const atom = (ws, cont) => ({ node: () => make(ws, cont), split: ws.length > 12 ? { n: ws.length, take: k => make(ws.slice(0, k), cont), rest: k => atom(ws.slice(k), true) } : null });
  return atom(words, false);
}
function atomsOf(c, blocks) {
  const out = [], narrow = c.z.w < 160; let tid = 0;
  (blocks || []).forEach(b => {
    if (!b) return;
    switch (b.type) {
      case 'heading': out.push({ html: `<div class="pe-h">${text(c, b.text)}</div>`, keepNext: true }); break;
      case 'text': String(b.text || '').split(/\n{2,}/).forEach(t => out.push(paraAtom(c, rich(c, t), h => `<div class="pe-p">${h}</div>`))); break;
      case 'clauses': (b.items || []).forEach((t, i) => out.push(paraAtom(c, rich(c, t), (h, cont) => `<div class="pe-cl"><b>${cont ? '' : dg(c, (b.start || 1) + i) + '.'}</b><div class="pe-p">${h}</div></div>`))); break;
      case 'fields': {
        const cols = b.cols || (narrow ? 1 : 2); let row = [];
        const push = () => { if (row.length) out.push({ html: `<div class="pe-fields" style="--cols:${cols}">${row.map(f => fieldHtml(c, f)).join('')}</div>`, tight: true }); row = []; };
        expandFields(c, b.items).forEach(f => { if (f.wide) { push(); row = [f]; push(); } else { row.push(f); if (row.length === cols) push(); } }); push(); break;
      }
      case 'amount': out.push({ html: amountHtml(c, b) }); break;
      case 'table': {
        const id = ++tid, rows = b.rows || [], t = { id, cols: b.columns, table: true };
        rows.forEach((r, i) => out.push({ ...t, tr: rowHtml(c, b.columns, r, i % 2 ? 'z' : '') }));
        if (b.totals) out.push({ ...t, tr: rowHtml(c, b.columns, b.totals, 'sum'), keepPrev: rows.length > 0 });
        break;
      }
      case 'totals': out.push({ html: totalsHtml(c, b), keepPrev: true }); break;
      case 'note': out.push(paraAtom(c, rich(c, b.text), h => `<div class="pe-note">${h}</div>`)); break;
      case 'signatures': out.push({ html: signHtml(c, b), sign: true }); break;
      case 'space': out.push({ html: `<div class="pe-sp" style="--sp:${+b.mm || 5}mm"></div>` }); break;
      case 'pagebreak': out.push({ brk: true }); break;
      default: c.warn('block', `نوع قسم غير معروف: ${b.type}`);
    }
  });
  // التوقيع لا ينزل وحده في صفحة: يأخذ معه القطعة التي قبله
  out.forEach((a, i) => { if (a.sign && i && !out[i - 1].brk) a.keepPrev = true; });
  return out;
}
const nodeOf = a => a.node ? a.node() : el(a.html);

/* ===== 7) توزيع الصفحات ===== */
const fam = f => !FONTS[f] ? `'${f}','${FN[0]}','Segoe UI',Tahoma,Arial,sans-serif` : `'${f}',${FONTS[f].g === 'serif' ? "'Traditional Arabic','Times New Roman',serif" : "'Segoe UI',Tahoma,Arial,sans-serif"}`;
function contrast(hex) { const [r, g, b] = [1, 3, 5].map(i => parseInt(hex.substr(i, 2), 16)); return (r * 299 + g * 587 + b * 114) / 1000 > 150 ? '#000' : '#fff'; }
function pageStyle(c, body) {
  const { s, g, z } = c, d = g.dense, b = body || s.bodySize, eco = g.eco || z.th;
  const v = {
    w: z.w + 'mm', h: z.h ? z.h + 'mm' : 'auto', mx: z.mx + 'mm', my: (z.my || 0) + 'mm', hd: (s.hd || 0) + 'mm', ft: (s.ft || 0) + 'mm', pg: (z.pg || 0) + 'mm', minh: z.w + 1 + 'mm',
    logo: (stacked(c) ? Math.min(s.logo, s.hd * .45) : s.logo) + 'mm', qr: s.qr + 'mm', bcw: s.bcW + 'mm', bch: s.bcH + 'mm', g: d ? '1px' : '3px', gap: d ? '1.2mm' : '2.6mm', cp: d ? '.35mm' : '1mm',
    lh: z.th ? (d ? 1.2 : 1.35) : d ? 1.3 : 1.6, lht: d ? 1.15 : 1.35, 'f-head': fam(s.headFont), 'f-body': fam(s.bodyFont), 'f-foot': fam(s.footFont),
    's-head': s.headSize + 'pt', 'w-head': s.headWeight, 's-body': b + 'pt', 'w-body': s.bodyWeight, 's-foot': s.footSize + 'pt', 's-hd': (c.size === 'A5' ? 7.5 : c.z.land ? 8 : 8.5) + 'pt', ac: eco ? '#000' : g.accent, act: eco ? '#000' : contrast(g.accent),
    sgh: Math.max(z.w < 160 || z.land ? 18 : 22, stampOn(c) && (c.org.stamp || c.org.signature) ? g.stampSize + 1 : 0) + 'mm', stw: g.stampSize + 'mm', sto: g.stampOpacity / 100, wms: Math.min(z.w, z.h || z.w) * .3 + 'pt'
  };
  return Object.entries(v).map(([k, x]) => `--${k}:${x}`).join(';');
}
const pageCls = c => ['print-page', c.z.land ? 'land' : '', c.g.digits === 'hindi' ? 'hin' : '', 'hl-' + c.g.highlight, c.g.eco || c.z.th ? 'eco' : '', c.s.show.frame && !c.z.th ? 'framed' : ''].join(' ');
/* تصغير الخط خطوة بخطوة حتى يتسع العنصر في حاويته */
function autofit(node, fits, minPt, step) {
  let pt = parseFloat(getComputedStyle(node).fontSize) * .75; const from = pt;
  while (!fits() && pt > minPt) { pt = Math.max(minPt, pt - (step || .25)); node.style.fontSize = pt + 'pt'; }
  return { pt, shrunk: pt < from, ok: fits() };
}
const inside = (a, b) => a.width <= b.width + .5 && a.height <= b.height + .5;
const contentRect = n => { const r = D.createRange(); r.selectNodeContents(n); return r.getBoundingClientRect(); };
const headRect = n => n.matches('.pe-org') ? contentRect(n) : n.getBoundingClientRect();
/* يطبق إزاحات المستخدم بعد ضبط المقاسات. الإزاحة عن المكان الأصلي، وتُقصر على حدود النطاق، فلا يخرج عنصر من الرأس مهما طال نصه */
function moveHead(c, pg, zones) {
  const k = pg.getBoundingClientRect().width / c.z.w, all = [], up = n => Math.ceil(n * 10 - .01) / 10, dn = n => Math.floor(n * 10 + .01) / 10;
  for (const zone of zones.filter(Boolean)) {
    const b = zone.getBoundingClientRect(), its = []; let any = false;
    for (const [key, [name, q]] of Object.entries(HEAD)) {
      const n = zone.querySelector(q); if (!n) continue;
      const a = headRect(n), lim = [Math.min(0, up((b.left - a.left) / k)), Math.max(0, dn((b.right - a.right) / k)), Math.min(0, up((b.top - a.top) / k)), Math.max(0, dn((b.bottom - a.bottom) / k))];
      const v = c.s.pos[key] || [0, 0], x = clamp(v[0], lim), y = clamp(v[1], lim.slice(2)), on = !!(x || y);
      n.dataset.h = key; n.dataset.lim = lim.join(); n.dataset.x = x; n.dataset.y = y;
      if (on) { n.style.transform = `translate(${x}mm,${y}mm)`; any = true; }
      its.push({ n, name, key, on });
    }
    if (!any) continue;
    // الحراري: ما فرغ أعلى النطاق وأسفله لا يُطبع ورقاً أبيض
    if (c.z.th) {
      const rs = its.map(i => headRect(i.n)).concat([...zone.querySelectorAll('.pe-band')].map(n => n.getBoundingClientRect()));
      zone.style.marginTop = -Math.max(0, Math.min(...rs.map(r => r.top)) - b.top) + 'px'; zone.style.marginBottom = -Math.max(0, b.bottom - Math.max(...rs.map(r => r.bottom))) + 'px';
    }
    all.push(...its);
  }
  all.forEach((a, i) => all.slice(i + 1).forEach(b => {
    if (!a.on && !b.on) return;
    // بياض QR جزء منه: بدونه لا تقرؤه الكاميرا
    const g = [a, b].some(e => e.key === 'qr') && !c.z.th ? 1.5 : -.5, p = headRect(a.n), q = headRect(b.n);
    if (Math.min(p.right, q.right) - Math.max(p.left, q.left) > -g * k && Math.min(p.bottom, q.bottom) - Math.max(p.top, q.top) > -g * k) c.warn('head', `«${a.name}» و«${b.name}» متداخلان أو متلاصقان، حرّك أحدهما`);
  }));
}
function buildShell(c, host, copy, body) {
  const pg = el(`<div class="${pageCls(c)}" style="${esc(pageStyle(c, body))}">${headHtml(c)}<div class="pe-body"><div class="pe-flow"></div></div>${footHtml(c, copy)}${c.wm ? `<div class="pe-wm"><span>${text(c, c.wm)}</span></div>` : ''}</div>`);
  host.appendChild(pg);
  const q = s => pg.querySelector(s), r = n => n.getBoundingClientRect();
  const brand = q('.pe-brand'), org = q('.pe-org'), logo = q('.pe-logo');
  if (org) {
    const st = brand.classList.contains('stack');
    const f = autofit(org, () => r(org).height + (st && logo ? r(logo).height + 2 : 0) <= r(brand).height + .5 && org.scrollWidth <= org.clientWidth + 1, 5.5);
    if (!f.ok) c.warn('head', 'بيانات المنشأة أطول من مساحة الرأس');
  }
  const mid = q('.pe-mid'), ti = q('.pe-title'), no = q('.pe-no'), page = r(pg), used = () => [...mid.children].reduce((a, n) => a + r(n).height, 0) + mid.children.length - 1;
  const maxMid = page.width * (c.z.w < 160 ? .42 : .46);
  if (no) autofit(no, () => r(no).width <= maxMid, 5.5);
  const tf = autofit(ti, () => r(ti).width <= maxMid && used() <= r(mid).height + .5, 8, .5);
  if (!tf.ok) c.warn('head', 'عنوان المستند أطول من مساحة الرأس');
  const ft = q('.pe-foot');
  if (ft) {
    const tx = q('.pe-ftx'), pn = q('.pe-ftp');
    if (pn) { pn.textContent = pageLabel(c, 999, 9999); autofit(ft, () => contentRect(pn).width <= r(pn).width + .5, 6); }
    const one = tx.classList.contains('one'), lh = 1.12 * 96 / 72;
    const f = autofit(tx, () => {
      const cr = contentRect(tx), pt = parseFloat(getComputedStyle(tx).fontSize) * .75;
      return cr.height <= r(ft).height + .5 && (one ? tx.scrollWidth <= tx.clientWidth + .5 && cr.width <= r(tx).width + .5 : r(tx).height <= pt * lh * 2 + 1.5);
    }, 3, .25);
    if (!f.ok) c.warn('foot', 'نص التذييل أطول من أن يتسع، اختصره');
    else if (f.pt < 6) c.warn('foot', `نص التذييل طويل، وصُغّر خطه إلى ${f.pt} نقطة`);
  }
  const wm = q('.pe-wm span'); if (wm) autofit(wm, () => wm.offsetWidth <= page.width * .85, 14, 2);
  moveHead(c, pg, [q('.pe-head')]);
  return pg;
}
function paginate(c, host, shell, atoms, opt) {
  const pages = []; let pg, flow, limit, placed;
  const widths = {};
  // عرض أعمدة الجدول يُقاس مرة واحدة على الجدول كله ويثبت في كل الصفحات
  const colw = a => {
    if (widths[a.id]) return widths[a.id];
    const t = el(`<table class="pe-t"><thead><tr>${a.cols.map(k => `<th${k.align === 'center' ? ' class="c"' : ''}${k.width ? ` style="width:${+k.width}mm"` : ''}>${text(c, k.label)}</th>`).join('')}</tr></thead><tbody>${atoms.filter(x => x.id === a.id).map(x => x.tr).join('')}</tbody></table>`);
    flow.appendChild(t); const total = t.getBoundingClientRect().width, w = [...t.rows[0].cells].map(x => x.getBoundingClientRect().width / total * 100); t.remove();
    return widths[a.id] = w;
  };
  const newPage = () => {
    pg = shell.cloneNode(true); host.appendChild(pg); flow = pg.querySelector('.pe-flow'); placed = [];
    const mm = pg.getBoundingClientRect().width / c.z.w, b = pg.querySelector('.pe-body'), cs = getComputedStyle(b), h = b.getBoundingClientRect().height - ['paddingTop', 'paddingBottom', 'borderTopWidth', 'borderBottomWidth'].reduce((s, k) => s + parseFloat(cs[k]), 0);
    // 1 مم احتياط لفروق قياس الخط بين الشاشة والطابعة
    limit = h - mm - (opt.bar(pages.length) ? 10 * mm : 0); pages.push(pg);
  };
  const over = () => flow.getBoundingClientRect().height > limit + .5;
  const place = a => {
    if (a.table) {
      let t = flow.lastElementChild;
      if (!t || +t.dataset.t !== a.id) {
        t = el(`<table class="pe-t" data-t="${a.id}" style="table-layout:fixed"><colgroup>${colw(a).map(w => `<col style="width:${w.toFixed(3)}%">`).join('')}</colgroup><thead><tr>${a.cols.map(k => `<th${k.align === 'center' ? ' class="c"' : ''}>${text(c, k.label)}</th>`).join('')}</tr></thead><tbody></tbody></table>`);
        flow.appendChild(t);
      }
      const b = el(`<table><tbody>${a.tr}</tbody></table>`).rows[0]; t.tBodies[0].appendChild(b);
      placed.push({ a, undo: () => { b.remove(); if (!t.tBodies[0].rows.length) t.remove(); } });
    } else { const n = nodeOf(a); if (a.tight && placed.length && placed[placed.length - 1].a.tight) flow.lastElementChild.style.marginBottom = '0'; flow.appendChild(n); placed.push({ a, undo: () => n.remove() }); }
  };
  const q = atoms.slice(); newPage();
  for (let i = 0; i < q.length; i++) {
    const a = q[i];
    if (a.brk) { if (placed.length) newPage(); continue; }
    place(a); if (!over()) continue;
    // فقرة طويلة: ضع ما يتسع منها وأكمل الباقي في الصفحة التالية
    if (a.split) {
      placed.pop().undo(); let lo = 0, hi = a.split.n - 6;
      while (lo < hi) { const m = Math.ceil((lo + hi) / 2), n = a.split.take(m); flow.appendChild(n); const bad = over(); n.remove(); if (bad) hi = m - 1; else lo = m; }
      if (lo >= 8) { flow.appendChild(a.split.take(lo)); q.splice(i, 1, a, a.split.rest(lo)); newPage(); continue; }
      if (!placed.length) { flow.appendChild(nodeOf(a)); c.warn('overflow', 'قسم أطول من الصفحة'); newPage(); continue; }
      place(a);
    }
    // ارجع إلى أول قطعة مرتبطة بما بعدها (عنوان يتيم، إجمالي، توقيع)
    let k = placed.length - 1; while (k > 0 && (placed[k].a.keepPrev || placed[k - 1].a.keepNext)) k--;
    if (k === 0) { if (placed.length === 1) { c.warn('overflow', 'قسم أو صف أطول من الصفحة، فلن يظهر كاملاً'); if (i < q.length - 1) newPage(); continue; } k = placed.length - 1; }
    const back = placed.length - k; for (let j = 0; j < back; j++) placed.pop().undo();
    i -= back; newPage();
  }
  if (pages.length > 1 && !flow.childElementCount) { pages.pop().remove(); }
  return pages;
}
/* كل نسخة: القشرة (الرأس والتذييل) تُبنى وتُضبط مرة واحدة ثم تتكرر */
function layoutPaged(c, host, copy) {
  const atoms = atomsOf(c, c.doc.blocks), sg = (c.doc.blocks || []).find(b => b && b.type === 'signatures'), run = (body, bar) => {
    host.textContent = ''; const shell = buildShell(c, host, copy, body); shell.remove(); return paginate(c, host, shell, atoms, { bar });
  };
  let pages;
  if (c.g.layout === 'single') {
    let b = c.s.bodySize; pages = run(b, () => false); const full = pages.length;
    while (pages.length > 1 && b > 8) { b = Math.max(8, b - (pages.length > 2 ? 1 : .5)); pages = run(b, () => false); }
    if (pages.length > 1) { c.warn('overflow', `المحتوى لا يتسع في صفحة واحدة حتى بخط 8، فطُبع على ${pages.length === 2 ? 'صفحتين' : pages.length < 11 ? pages.length + ' صفحات' : pages.length + ' صفحة'}. اختر «صفحات متعددة مريحة» أو مقاساً أكبر`); }
    else if (full > 1 && c.sample) c.note = `صُغّر خط المتن إلى ${b} نقطة ليتسع في صفحة واحدة`;
  } else {
    const ini = !!sg && c.s.show.initials; pages = run(null, () => ini);
    if (ini) {
      // الصفحة الأخيرة بلا شريط تأشير، فقد يوفر ذلك صفحة كاملة
      const n = pages.length;
      if (n > 1) { const p = run(null, i => i < n - 2); pages = p.length < n ? p : run(null, () => true); }
      pages.slice(0, -1).forEach(p => p.querySelector('.pe-body').after(el(`<div class="pe-ini"><span class="t">${text(c, c.L.initials)}</span>${sg.items.map(i => `<span>${text(c, i.label)}<i></i></span>`).join('')}</div>`)));
    }
  }
  pages.forEach((p, i) => { const n = p.querySelector('.pe-ftp'); if (n) n.innerHTML = pageLabel(c, i + 1, pages.length); p.remove(); });
  return pages;
}

/* ===== 8) الحراري: إيصال متصل، طوله يُقاس بعد الرسم ===== */
const DOT = .125; // نقطة طابعة 203 dpi
function thermalTable(c, b) {
  const cols = b.columns, stack = cols.length > (c.size === 'T58' ? 3 : 4);
  if (!stack) return `<table class="pe-t"><thead><tr>${cols.map(k => `<th${k.align === 'center' ? ' class="c"' : ''}>${text(c, k.label)}</th>`).join('')}</tr></thead><tbody>${(b.rows || []).map(r => rowHtml(c, cols, r, '')).join('')}${b.totals ? rowHtml(c, cols, b.totals, 'sum') : ''}</tbody></table>`;
  // أعمدة كثيرة: اسم الصنف في سطر، وباقي أعمدته تحته
  const main = cols.find(k => k.main) || cols.find(k => !k.kind) || cols[0], rest = cols.filter(k => k !== main);
  const row = (r, cl) => `<tr class="main ${cl}"><td>${cell(c, main, r)}</td></tr><tr class="sub"><td><div class="pe-subs">${rest.map(k => [k, cell(c, k, r)]).filter(x => x[1]).map(([k, v]) => `<span>${text(c, k.label)}: ${v}</span>`).join('')}</div></td></tr>`;
  return `<table class="pe-t"><tbody>${(b.rows || []).map(r => row(r, '')).join('')}${b.totals ? row(b.totals, 'sum') : ''}</tbody></table>`;
}
function thermalBlock(c, b) {
  switch (b && b.type) {
    case 'heading': return `<div class="pe-h">${text(c, b.text)}</div>`;
    case 'text': return `<div class="pe-p">${rich(c, b.text)}</div>`;
    case 'note': return `<div class="pe-note">${rich(c, b.text)}</div>`;
    case 'clauses': return b.items.map((t, i) => `<div class="pe-cl"><b>${dg(c, (b.start || 1) + i)}.</b><div class="pe-p">${rich(c, t)}</div></div>`).join('');
    case 'fields': return `<div class="pe-fields">${expandFields(c, b.items).map(f => fieldHtml(c, f)).join('')}</div>`;
    case 'table': return thermalTable(c, b);
    case 'signatures': return signHtml(c, { ...b, items: b.items.slice(0, 1) });
    default: return '';
  }
}
function layoutThermal(c, host, copy) {
  const bl = c.doc.blocks || [], tot = b => b.type === 'totals' || b.type === 'amount', join = a => a.filter(Boolean).join('');
  const top = [logoHtml(c), orgHtml(c), join([c.wm && `<div class="pe-band">${text(c, c.wm)}</div>`, `<div class="pe-mid">${titleHtml(c)}</div>`])];
  if (c.s.reverse) top.reverse();
  const sec = [
    `<div class="pe-thh">${join(top)}</div>`,
    '<hr>', `<div class="pe-flow">${bl.filter(b => !tot(b) && b.type !== 'signatures').map(b => thermalBlock(c, b)).join('')}</div>`,
    `<div class="pe-flow">${bl.filter(tot).map(b => b.type === 'amount' ? amountHtml(c, b) : totalsHtml(c, b)).join('')}</div>`,
    bl.filter(b => b.type === 'signatures').map(b => thermalBlock(c, b)).join(''),
    `<div class="pe-codes">${qrHtml(c, DOT)}${c.s.show.code ? `<div class="pe-code">${esc(c.code)}</div>` : ''}${barcodeHtml(c, DOT)}</div>`,
    c.s.show.footer || c.s.show.datetime ? `<div class="pe-thanks">${join([
      c.s.show.footer && c.g.thanks && `<div>${text(c, c.g.thanks)}</div>`,
      c.s.show.footer && c.org.footerText && `<div>${text(c, c.org.footerText).replace(/\n/g, '<br>')}</div>`,
      c.s.show.datetime && `<div>${text(c, c.L.printed)} ${date(c, c.now)} ${stampText(c)}</div>`,
      (copy || countText(c)) && `<div>${[copy && `<b>${text(c, copy)}</b>`, countText(c)].filter(Boolean).join(' · ')}</div>`])}</div>` : ''
  ].filter(h => h && !/^<div class="pe-(flow|codes)"><\/div>$/.test(h));
  if (c.s.reverse) sec.reverse();
  host.textContent = '';
  const pg = el(`<div class="${pageCls(c)} th" style="${esc(pageStyle(c))}">${sec.join('')}</div>`);
  host.appendChild(pg);
  const w = pg.clientWidth; if ([...pg.querySelectorAll('*')].some(n => n.scrollWidth > n.clientWidth + 2 && n.clientWidth && getComputedStyle(n).display !== 'inline')) c.warn('overflow', 'بعض المحتوى أعرض من الرول، صغّر خط المتن');
  moveHead(c, pg, [...pg.querySelectorAll('.pe-thh,.pe-codes')]);
  // الطول الفعلي بالمم، ويُثبَّت على الصفحة وعلى @page
  c.hMm = Math.max(c.hMm || 0, Math.ceil(pg.getBoundingClientRect().height / (w / c.z.w) + .5)); pg.remove();
  return [pg];
}

/* ===== 9) الملصق والظرف ===== */
function layoutLabel(c, host) {
  const items = c.doc.items && c.doc.items.length ? c.doc.items : [{ title: c.doc.title, number: c.doc.number }];
  host.textContent = '';
  return items.map(it => {
    const k = { ...c, barcode: /^[\x20-\x7e]+$/.test(it.barcode || it.number || '') ? String(it.barcode || it.number) : c.barcode, qr: it.url || c.qr };
    const useQr = c.s.show.qr && !c.s.show.barcode, bc = barcodeHtml(k, DOT);
    const pg = el(`<div class="${pageCls(c)} lb" style="${esc(pageStyle(c))}">${c.s.show.name && c.org.name ? `<div class="n o">${text(c, c.org.name)}</div>` : ''}<div class="n i">${text(c, it.title)}</div>${it.price != null || it.sub ? `<div class="t">${it.price != null ? money(c, it.price, { cur: 1 }) : text(c, it.sub)}</div>` : ''}${useQr ? qrHtml(k, DOT) : bc}<div class="pe-code">${esc(it.barcode || it.number || k.barcode)}</div></div>`);
    host.appendChild(pg); const w = pg.clientWidth - 2 * c.z.mx * pg.clientWidth / c.z.w;
    pg.querySelectorAll('.n,.t').forEach(n => { n.style.whiteSpace = 'nowrap'; autofit(n, () => n.getBoundingClientRect().width <= w && n.scrollWidth <= Math.ceil(n.clientWidth) + .5, 5); });
    if (pg.scrollHeight > pg.clientHeight + 1) c.warn('overflow', 'محتوى الملصق أطول من مساحته');
    pg.remove(); return pg;
  });
}
function layoutEnvelope(c, host) {
  const r = c.doc.recipient || {}; host.textContent = '';
  const pg = el(`<div class="${pageCls(c)} env" style="${esc(pageStyle(c))}"><div class="from">${logoHtml(c)}${orgHtml(c)}</div><div class="rf">${barcodeHtml(c)}</div><div class="to"><div>${text(c, r.prefix || 'السادة')}</div><b>${text(c, r.name)}</b>${(r.lines || []).map(x => `<div>${text(c, x)}</div>`).join('')}</div></div>`);
  host.appendChild(pg); const to = pg.querySelector('.to'), room = pg.clientHeight * (110 - 46 - 8) / 110;
  autofit(to, () => to.getBoundingClientRect().height <= room, 8); pg.remove(); return [pg];
}

/* ===== 10) العرض والطباعة ===== */
const fontsAsked = {};
/* خطوط Google بأوزانها مع font-display: swap، ثم انتظار تحميلها قبل القياس (حتى 5 ثوانٍ) */
async function loadFonts(list) {
  const need = [...new Set(list)].filter(f => FONTS[f]);
  need.forEach(f => {
    if (fontsAsked[f]) return;
    fontsAsked[f] = new Promise(ok => {
      const l = D.createElement('link'); l.rel = 'stylesheet'; l.href = `https://fonts.googleapis.com/css2?family=${FONTS[f].q}&display=swap`; l.onload = () => ok(true); l.onerror = () => { l.remove(); delete fontsAsked[f]; ok(false); };
      D.head.appendChild(l);
    });
  });
  const work = Promise.all(need.map(async f => {
    if (!await fontsAsked[f]) return false;
    const r = await Promise.all([400, 700].map(w => D.fonts.load(`${w} 16px "${f}"`, 'عقد إيجار ABC 0123 ٠١٢٣')));
    return r.every(x => x.length > 0);
  })).then(a => a.every(Boolean), () => false);
  return Promise.race([work, new Promise(ok => setTimeout(() => ok(false), 5000))]);
}
/* الخطوط المضافة: الملفات تُحفظ في IndexedDB على الجهاز، أو يمررها النظام بـ addFont */
const files = {}; // الاسم ← { الوزن: ArrayBuffer }
const idb = (mode, fn) => new Promise((ok, no) => {
  const q = W.indexedDB.open('print-engine-fonts', 1); q.onupgradeneeded = () => q.result.createObjectStore('f'); q.onerror = () => no(q.error);
  q.onsuccess = () => { const t = q.result.transaction('f', mode), r = fn(t.objectStore('f')); t.oncomplete = () => { q.result.close(); ok(r && r.result); }; t.onerror = t.onabort = () => { q.result.close(); no(t.error); }; };
});
async function addFont(name, data, weight, keep) {
  if (!fontName(name) || FONTS[name]) throw new Error('اسم الخط غير مقبول');
  weight = weight === 700 ? 700 : 400;
  let face; try { face = await new FontFace(name, data, { weight: String(weight) }).load(); } catch (e) { throw new Error('الملف ليس خطاً صالحاً'); }
  const f = files[name] = files[name] || {}; if (f['face' + weight]) D.fonts.delete(f['face' + weight]);
  D.fonts.add(face); f['face' + weight] = face; f[weight] = data;
  if (keep) await idb('readwrite', s => s.put({ 400: f[400], 700: f[700] }, name));
}
async function removeFont(name) {
  const f = files[name]; if (f) [400, 700].forEach(w => f['face' + w] && D.fonts.delete(f['face' + w])); delete files[name];
  try { await idb('readwrite', s => s.delete(name)); } catch (e) { /* لا تخزين على هذا المتصفح */ }
}
async function fileFont(name) {
  if (files[name]) return true;
  try { const v = await idb('readonly', s => s.get(name)); if (!v) return false; for (const w of [400, 700]) if (v[w]) await addFont(name, v[w], w); return !!files[name]; } catch (e) { return false; }
}
/* هل الخط مثبّت؟ يختلف عرض النص عن عرضه بالخطوط البديلة الثلاثة */
function installed(name) {
  if (!fontName(name)) return false;
  const x = D.createElement('canvas').getContext('2d'), w = f => { x.font = `72px ${f}`; return x.measureText('عقد إيجار mmWil 0123').width; };
  return ['monospace', 'serif', 'sans-serif'].some(b => w(`'${name}',${b}`) !== w(b));
}
/* جذر معزول بملف التنسيق نفسه */
function shadow(host) {
  if (host.__pe) return host.__pe;
  const sr = host.shadowRoot || host.attachShadow({ mode: 'open' }), l = D.createElement('link'); l.rel = 'stylesheet'; l.href = cssUrl;
  const ready = new Promise((ok, no) => { l.onload = ok; l.onerror = () => no(new Error('تعذّر تحميل print-engine.css')); });
  const box = D.createElement('div'); box.className = 'pe-root'; sr.append(l, box);
  return host.__pe = { box, ready };
}
let measure;
function measureBox() {
  if (!measure || !measure.isConnected) { measure = D.createElement('div'); measure.setAttribute('aria-hidden', 'true'); measure.style.cssText = 'position:fixed;top:0;left:-20000px;width:3000px;visibility:hidden;pointer-events:none;z-index:-1'; D.body.appendChild(measure); }
  return shadow(measure);
}
const imgReady = src => new Promise(ok => { const i = new Image(); i.onload = () => ok(i); i.onerror = () => ok(null); i.src = src; });
/* الشعار على الحراري: أسود وأبيض صريح بلا رمادي */
async function monoLogo(src, mmH) {
  const i = await imgReady(src); if (!i) return '';
  try {
    const h = Math.max(8, Math.round(mmH / DOT)) * 2, w = Math.max(8, Math.round(h * (i.naturalWidth || 1) / (i.naturalHeight || 1))), cv = D.createElement('canvas'); cv.width = w; cv.height = h;
    const x = cv.getContext('2d'); x.fillStyle = '#fff'; x.fillRect(0, 0, w, h); x.drawImage(i, 0, 0, w, h);
    const d = x.getImageData(0, 0, w, h); for (let k = 0; k < d.data.length; k += 4) { const v = d.data[k] * .299 + d.data[k + 1] * .587 + d.data[k + 2] * .114 < 140 ? 0 : 255; d.data[k] = d.data[k + 1] = d.data[k + 2] = v; }
    x.putImageData(d, 0, 0); return cv.toDataURL('image/png');
  } catch (e) { return src; }
}
let queue = Promise.resolve();
/* يبني الصفحات ويعيدها عناصر جاهزة. الطلبات تتسلسل لأن صندوق القياس واحد */
function build(input) {
  const job = queue.then(async () => {
    const c = context(input), m = measureBox(); await m.ready;
    const used = [...new Set([c.s.headFont, c.s.bodyFont, ...(isPaged(c.size) ? [c.s.footFont] : [])])];
    for (const f of used.filter(n => !FONTS[n])) if (!await fileFont(f) && !installed(f)) { c.warn('fonts', `الخط «${f}» غير موجود على هذا الجهاز، فاستُعمل خط بديل`); used.push(FN[0]); }
    const okF = await loadFonts(used); if (!okF) c.warn('fonts', 'تعذّر تحميل الخطوط، فاستُعمل خط الجهاز');
    c.count = input.count || +c.doc.printCount || 1;
    const lg = safeImg(c.org.logo);
    if (lg && c.s.show.logo) { if (c.z.th) c.logoSrc = await monoLogo(lg, c.s.logo); else if (!await imgReady(lg)) { c.s.show.logo = false; c.warn('logo', 'تعذّر تحميل الشعار'); } }
    if (stampOn(c)) await Promise.all([c.org.stamp, c.org.signature].map(safeImg).filter(Boolean).map(imgReady));
    const one = copy => c.z.th ? layoutThermal(c, m.box, copy) : c.z.lb ? layoutLabel(c, m.box) : c.z.env ? layoutEnvelope(c, m.box) : layoutPaged(c, m.box, copy);
    const dual = c.g.dual && !c.z.lb && !c.z.env, duplex = c.g.duplex && isPaged(c.size), pages = one(dual ? c.g.copy1 : '');
    // الطباعة على وجهين: النسخة الثانية تبدأ على ورقة جديدة، لا على ظهر الأولى
    if (dual && duplex && pages.length % 2) pages.push(el(`<div class="print-page pe-blank-page" style="${esc(pageStyle(c))}"></div>`));
    if (dual) pages.push(...one(c.g.copy2));
    if (c.z.th) pages.forEach(p => { p.style.height = c.hMm + 'mm'; });
    m.box.textContent = '';
    return { pages, warnings: c.warnings, note: c.note || '', duplexHint: duplex ? `للطباعة على وجهين: اخترها من نافذة الطباعة مع القلب على الحافة ${c.z.land ? 'القصيرة' : 'الطويلة'}` : '', size: c.size, sizeName: c.z.n, widthMm: c.z.w, heightMm: c.z.h || c.hMm, copies: dual ? 2 : 1, code: c.code };
  });
  queue = job.catch(() => {}); return job;
}
async function render(target, input) {
  const s = shadow(target), r = await build(input); await s.ready; s.box.textContent = ''; s.box.append(...r.pages); return r;
}
/* عدّاد الطباعة: من doc.printCount إن وفّره النظام، وإلا يُحفظ على الجهاز لكل نوع ورقم */
const cKey = d => `pe-count:${d.type}:${d.number}`;
function nextCount(d) { if (d.printCount != null) return +d.printCount || 1; if (!d.number) return 1; try { return (+W.localStorage.getItem(cKey(d)) || 0) + 1; } catch (e) { return 1; } }
function saveCount(d, n) { if (d.printCount == null && d.number) try { W.localStorage.setItem(cKey(d), n); } catch (e) { /* التخزين ممنوع: يبقى العدّ من النظام */ } }
function ask(msg) {
  return new Promise(ok => {
    const h = D.createElement('div'), s = shadow(h); D.body.appendChild(h);
    s.box.innerHTML = `<div class="pe-dlg" role="alertdialog" aria-modal="true"><div><h3>تنبيه قبل الطباعة</h3><p>${esc(msg)}</p><div class="acts"><button class="pe-btn w150 pri" type="button">متابعة الطباعة</button><button class="pe-btn" type="button">إلغاء</button></div></div></div>`;
    const [y, n] = s.box.querySelectorAll('button'), done = v => { h.remove(); ok(v); }; y.onclick = () => done(true); n.onclick = () => done(false); s.ready.then(() => y.focus(), () => {});
  });
}
let cleanup;
/* target: 'paper' للورق، 'digital' لنسخة PDF (يظهر فيها الختم والتوقيع الرقميان) */
async function print(input) {
  const count = input.test ? 1 : nextCount(input.doc), r = await build({ ...input, count });
  const ov = r.warnings.filter(w => w.code === 'overflow');
  if (ov.length && !(input.onWarning ? await input.onWarning(ov) : await ask(ov.map(w => w.msg).join('، ')))) return { ...r, printed: false };
  if (cleanup) cleanup();
  const h = D.createElement('div'); h.id = 'pe-print-host'; const s = shadow(h), st = D.createElement('style');
  st.textContent = `@page{size:${r.widthMm}mm ${r.heightMm}mm;margin:0}
@media screen{#pe-print-host{display:none!important}}
@media print{html,body{display:block!important;margin:0!important;padding:0!important;border:0!important;background:#fff!important;width:auto!important;height:auto!important;min-height:0!important;max-height:none!important;overflow:visible!important;position:static!important;transform:none!important}
body>*:not(#pe-print-host){display:none!important}#pe-print-host{display:block!important}}`;
  D.body.appendChild(h); await s.ready; s.box.append(...r.pages); D.head.appendChild(st);
  await Promise.all([...s.box.querySelectorAll('img')].map(i => i.decode ? i.decode().catch(() => {}) : 0));
  const title = D.title; if (input.doc.number) D.title = `${input.doc.title || ''} ${String(input.doc.number).replace(/[\\/:*?"<>|]/g, '-')}`.trim();
  cleanup = () => { cleanup = null; h.remove(); st.remove(); D.title = title; W.removeEventListener('afterprint', late); };
  // بعض متصفحات الهاتف تعود قبل إغلاق نافذة الطباعة، فلا تُزال الصفحات فوراً
  const late = () => setTimeout(() => cleanup && cleanup(), 1500);
  W.addEventListener('afterprint', late);
  if (!input.test) { saveCount(input.doc, count); if (input.onPrint) input.onPrint({ count, code: r.code, pages: r.pages.length }); }
  W.print();
  return { ...r, printed: true, count };
}

/* ===== 11) الأمثلة والقوالب الجاهزة ===== */
const SAMPLE_LOGO = 'data:image/svg+xml,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 64 64"><rect width="64" height="64" rx="6" fill="#1B2733"/><path d="M12 54V26l14-10 14 10v28M40 54V34h12v20M8 54h48" fill="none" stroke="#D4AF37" stroke-width="3.5"/><path d="M20 30h4v5h-4zM29 30h4v5h-4zM20 40h4v5h-4zM29 40h4v5h-4z" fill="#D4AF37"/></svg>');
const SAMPLE_STAMP = 'data:image/svg+xml,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="300" height="300" viewBox="0 0 100 100"><g fill="none" stroke="#1F3F8F"><circle cx="50" cy="50" r="46" stroke-width="3"/><circle cx="50" cy="50" r="38" stroke-width="1.2"/></g><text x="50" y="47" text-anchor="middle" font-family="Tahoma,Arial" font-size="13" font-weight="700" fill="#1F3F8F">ختم تجريبي</text><text x="50" y="63" text-anchor="middle" font-family="Tahoma,Arial" font-size="10" fill="#1F3F8F">للمعاينة فقط</text></svg>');
const SAMPLE_SIGN = 'data:image/svg+xml,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="300" height="300" viewBox="0 0 100 100"><path d="M10 58c12-30 20-34 20-14s-8 24 2 12 14-24 18-12-4 18 6 8 10-14 14-6 6 8 20-2" fill="none" stroke="#1F3F8F" stroke-width="2.4" stroke-linecap="round"/></svg>');
const sampleOrg = () => ({ name: 'شركة المثال للإدارة', sub: 'إدارة أملاك الغير وخدماتها', reg: '000000', tax: '300000000000003', currency: { label: 'د.ك', decimals: 3 }, taxName: 'ضريبة القيمة المضافة', taxRate: 5, verifyUrl: 'https://example.com/v/', footerText: 'العنوان: شارع المثال، مبنى 10 · الهاتف: 00000000\nالبريد: info@example.com', logo: SAMPLE_LOGO, stamp: SAMPLE_STAMP, signature: SAMPLE_SIGN });
function samples() {
  const today = isoDay(new Date()), y = today.slice(0, 4), cols = (...a) => a.map(([key, label, kind, align]) => ({ key, label, kind, align }));
  const st = []; let bal = 0;
  for (let i = 0; i < 46; i++) { const due = i % 2 === 0, m = Math.floor(i / 2), v = due ? 350 : i === 7 ? 200.5 : 350; bal += due ? v : -v; if (i === 21) bal -= 400; st.push({ i: i + 1, d: `${y - 1 + Math.floor(m / 12)}-${p2(m % 12 + 1)}-${due ? '01' : '05'}`, r: (due ? 'INV-' : 'RC-') + (1001 + i), t: due ? 'استحقاق إيجار الشهر' : i === 21 ? 'سداد مع دفعة مقدمة' : 'سداد إيجار نقداً', a: due ? v : '', b: due ? '' : i === 21 ? v + 400 : v, c: bal }); }
  return {
    lease: { type: 'lease', title: 'عقد إيجار', number: `LS-${y}-00042`, date: today, total: 350, data: { مؤجر: 'شركة المثال للإدارة', مستأجر: 'سالم أحمد (مثال)', وحدة: 'شقة 12، الدور الثالث', عقار: 'عمارة المثال', إيجار: { v: 350, kind: 'money' }, تأمين: { v: 350, kind: 'money' }, بداية: { v: `${y}-01-01`, kind: 'date' }, مدة: { v: 12, kind: 'months' }, يوم: { v: 5, kind: 'num' } },
      blocks: [{ type: 'fields', items: [{ label: 'الطرف الأول (المؤجر)', value: 'شركة المثال للإدارة' }, { label: 'الطرف الثاني (المستأجر)', value: 'سالم أحمد (مثال)' }, { label: 'العقار', value: 'عمارة المثال' }, { label: 'الوحدة', value: 'شقة 12' }, { kind: 'term', start: `${y}-01-01`, months: 12 }, { label: 'الإيجار الشهري', value: 350, kind: 'money' }, { label: 'التأمين', value: 350, kind: 'money' }] },
        { type: 'heading', text: 'بنود العقد' }, { type: 'clauses', items: ['أجّر الطرف الأول {{مؤجر}} إلى الطرف الثاني {{مستأجر}} الوحدة {{وحدة}} في {{عقار}}، بعد أن عاينها الطرف الثاني المعاينة التامة وقبلها بحالتها.', 'يبدأ العقد في {{بداية}} ومدته {{مدة}}، ويتجدد لمدة مماثلة ما لم يُخطر أحد الطرفين الآخر كتابةً قبل نهاية المدة بشهر على الأقل.', 'القيمة الإيجارية الشهرية {{إيجار}} تُدفع مقدماً خلال أول {{يوم}} أيام من كل شهر، ولا يُعتد بأي سداد إلا بسند قبض صادر من الطرف الأول.', 'دفع الطرف الثاني مبلغ {{تأمين}} تأميناً يُرد عند الإخلاء بعد خصم ما قد يستحق من أضرار أو فواتير، ولا يجوز اعتباره إيجاراً عن أي شهر.', 'لا يجوز للطرف الثاني التنازل عن الوحدة أو تأجيرها من الباطن كلها أو بعضها إلا بموافقة كتابية من الطرف الأول.', 'يلتزم الطرف الثاني بالمحافظة على الوحدة واستعمالها في الغرض المخصص لها، وبعدم إجراء أي تعديل في البناء أو التمديدات إلا بموافقة كتابية.', 'يتحمل الطرف الثاني قيمة استهلاك الكهرباء والماء والاتصالات طوال مدة العقد، ويتحمل الطرف الأول الصيانة الإنشائية.', 'يحق للطرف الأول معاينة الوحدة في وقت مناسب بعد إخطار الطرف الثاني، لإجراء الصيانة أو للتأكد من سلامة المبنى.', 'إذا تأخر الطرف الثاني عن السداد جاز للطرف الأول اتخاذ الإجراءات القانونية بعد إخطاره كتابةً.', 'يلتزم الطرف الثاني عند الإخلاء بتسليم الوحدة خالية من الشواغل وبالحالة التي استلمها بها مع مراعاة الاستعمال العادي.', 'تعتبر العناوين المذكورة في هذا العقد عناوين صحيحة للمراسلات والإخطارات ما لم يُبلَّغ كتابةً بتغييرها.', 'تختص محاكم الدولة التي يقع فيها العقار بنظر أي نزاع ينشأ عن هذا العقد، وحُرر من نسختين بيد كل طرف نسخة.'] },
        { type: 'signatures', items: [{ label: 'الطرف الأول (المؤجر)', name: 'شركة المثال للإدارة', org: true }, { label: 'الطرف الثاني (المستأجر)', name: 'سالم أحمد (مثال)' }] }] },
    statement: { type: 'statement', title: 'كشف حساب مستأجر', number: `ST-${y}-0007`, date: today, period: { from: `${y - 1}-01-01`, to: today }, total: bal,
      blocks: [{ type: 'fields', cols: 3, items: [{ label: 'المستأجر', value: 'سالم أحمد (مثال)' }, { label: 'العقار', value: 'عمارة المثال' }, { label: 'الوحدة', value: 'شقة 12' }] }, { type: 'table', columns: cols(['i', 'م', 'num', 'center'], ['d', 'التاريخ', 'date'], ['r', 'المرجع', 'ref'], ['t', 'البيان'], ['a', 'مدين', 'money'], ['b', 'دائن', 'money'], ['c', 'الرصيد', 'money']), rows: st, totals: { t: 'الإجمالي', a: st.reduce((s, x) => s + (+x.a || 0), 0), b: st.reduce((s, x) => s + (+x.b || 0), 0), c: bal } }] },
    receipt: { type: 'receipt', title: 'سند قبض', number: `RC-${y}-00128`, date: today, total: 350.25, blocks: [{ type: 'amount', label: 'المبلغ', value: 350.25, words: 'ثلاثمائة وخمسون ديناراً و250 فلساً لا غير' }, { type: 'fields', items: [{ label: 'استلمنا من', value: 'سالم أحمد (مثال)', wide: true }, { label: 'العقار', value: 'عمارة المثال' }, { label: 'الوحدة', value: 'شقة 12' }, { label: 'طريقة الدفع', value: 'تحويل' }, { label: 'رقم مرجعي', value: 'TRX-88120', kind: 'ref' }, { label: 'عن', value: 'إيجار شهر يناير', wide: true }] }, { type: 'signatures', items: [{ label: 'المستلم', org: true }, { label: 'المسدِّد' }] }] },
    payment: { type: 'payment', title: 'سند صرف', number: `PV-${y}-00031`, date: today, total: 45, blocks: [{ type: 'amount', label: 'المبلغ', value: 45, words: 'خمسة وأربعون ديناراً لا غير' }, { type: 'fields', items: [{ label: 'صرفنا إلى', value: 'مؤسسة الصيانة (مثال)', wide: true }, { label: 'البند', value: 'صيانة تكييف' }, { label: 'رقم الشيك', value: '000451', kind: 'ref' }, { label: 'البيان', value: 'تنظيف وتعبئة غاز لوحدة تكييف واحدة', wide: true }] }, { type: 'signatures', stamp: false, items: [{ label: 'المستلم' }, { label: 'المحاسب' }, { label: 'المعتمد', org: true }] }] },
    booking: { type: 'booking', title: 'تأكيد حجز', number: `BK-${y}-0014`, date: today, total: 180, blocks: [{ type: 'amount', label: 'مبلغ الحجز', value: 180, words: 'مائة وثمانون ديناراً لا غير' }, { type: 'fields', items: [{ label: 'الضيف', value: 'سالم أحمد (مثال)' }, { label: 'المكان', value: 'شاليه المثال' }, { label: 'الدخول', value: 'الخميس الساعة 16:00' }, { label: 'الخروج', value: 'السبت الساعة 12:00' }, { label: 'المدفوع', value: 80, kind: 'money' }, { label: 'المتبقي', value: 100, kind: 'money' }] }, { type: 'signatures', items: [{ label: 'المكتب', org: true }, { label: 'توقيع الضيف' }] }] },
    table: { type: 'table', title: 'قائمة المستأجرين', date: today, verify: false, blocks: [{ type: 'table', columns: cols(['n', 'المستأجر'], ['u', 'الوحدة'], ['p', 'الهاتف', 'ref'], ['r', 'الإيجار', 'money'], ['s', 'السداد']), rows: Array.from({ length: 24 }, (_, i) => ({ n: `مستأجر مثال ${i + 1}`, u: `عمارة المثال، شقة ${i + 1}`, p: '00000000', r: 250 + i * 5, s: i % 5 ? 'مدفوع' : 'متأخر' })), totals: { n: 'الإجمالي', r: 7380 } }] },
    invoice: { type: 'invoice', title: 'فاتورة', number: `INV-${y}-0310`, date: today, total: 157.5, blocks: [{ type: 'fields', items: [{ label: 'العميل', value: 'متجر المثال' }, { label: 'شروط الدفع', value: 'خلال 30 يوماً' }] }, { type: 'table', columns: cols(['n', 'الصنف'], ['q', 'الكمية', 'num', 'center'], ['p', 'السعر', 'money'], ['s', 'الإجمالي', 'money']), rows: [{ n: 'خدمة إدارة شهرية', q: 1, p: 100, s: 100 }, { n: 'زيارة فنية', q: 3, p: 20, s: 60 }, { n: 'خصم تعاقد', q: 1, p: -10, s: -10 }] }, { type: 'totals', items: [{ label: 'المجموع', value: 150 }, { tax: true, value: 7.5 }, { label: 'الإجمالي المستحق', value: 157.5, grand: true }] }, { type: 'signatures', items: [{ label: 'المحاسب', org: true }, { label: 'المستلم' }] }] },
    order: { type: 'order', title: 'طلب رقم 57', number: `OR-${y}-0057`, date: today, total: 7.875, blocks: [{ type: 'fields', items: [{ label: 'الطاولة', value: 8, kind: 'num' }, { label: 'الكاشير', value: 'كاشير 1' }] }, { type: 'table', columns: cols(['n', 'الصنف'], ['q', 'العدد', 'num', 'center'], ['p', 'السعر', 'money'], ['s', 'المبلغ', 'money']), rows: [{ n: 'مشاوي مشكلة', q: 1, p: 4.5, s: 4.5 }, { n: 'سلطة', q: 2, p: 0.75, s: 1.5 }, { n: 'عصير برتقال', q: 2, p: 0.75, s: 1.5 }] }, { type: 'totals', items: [{ label: 'المجموع', value: 7.5 }, { tax: true, value: .375 }, { label: 'الإجمالي', value: 7.875, grand: true }] }] },
    request: { type: 'request', title: 'طلب صرف', number: `RQ-${y}-0019`, date: today, total: 320, status: 'draft', blocks: [{ type: 'fields', items: [{ label: 'مقدم الطلب', value: 'قسم الصيانة' }, { label: 'المستفيد', value: 'مؤسسة الصيانة (مثال)' }, { label: 'سبب الصرف', value: 'توريد قطع غيار للمصعد', wide: true }] }, { type: 'table', columns: cols(['n', 'البند'], ['q', 'الكمية', 'num', 'center'], ['s', 'المبلغ', 'money']), rows: [{ n: 'محرك باب', q: 1, s: 240 }, { n: 'لوحة أزرار', q: 2, s: 80 }], totals: { n: 'الإجمالي', s: 320 } }, { type: 'signatures', stamp: false, items: [{ label: 'مقدم الطلب' }, { label: 'المدير المالي' }, { label: 'المعتمد', org: true }] }] },
    label: { type: 'label', title: 'ملصق أصل', number: 'AST-00451', items: [{ title: 'مكيف سبليت، شقة 12', number: 'AST-00451' }] },
    envelope: { type: 'envelope', title: 'ظرف', number: `EN-${y}-011`, recipient: { prefix: 'السيد المحترم', name: 'سالم أحمد (مثال)', lines: ['عمارة المثال، شقة 12', 'شارع المثال، المدينة'] } }
  };
}
const allSizes = (p, k, v, f) => Object.keys(p.sizes).filter(s => !f || f(s)).forEach(s => { p.sizes[s][k] = v; });
const showAll = (p, k, v, f) => Object.keys(p.sizes).filter(s => !f || f(s)).forEach(s => { p.sizes[s].show[k] = v; });
const fontAll = (p, f) => FONT_KEYS.forEach(k => allSizes(p, k, f));
const PRESETS = {
  modern: { n: 'عصري', tip: 'خط IBM Plex بلا إطار، والبيانات المتغيرة عريضة', fn: p => { fontAll(p, FN[0]); Object.assign(p.general, { accent: '#1B2733', highlight: 'bold', eco: false }); showAll(p, 'frame', false); } },
  classic: { n: 'رسمي كلاسيكي', tip: 'خط Amiri وإطار رفيع وخط منقّط تحت البيانات', fn: p => { fontAll(p, 'Amiri'); Object.assign(p.general, { accent: '#1B2733', highlight: 'dot', eco: false }); showAll(p, 'frame', true, isPaged); } },
  compact: { n: 'مضغوط', tip: 'خط أصغر وتذييل في سطر واحد لتوفير الورق', fn: p => { p.general.dense = true; allSizes(p, 'bodySize', 11, isPaged); allSizes(p, 'headSize', 14, isPaged); allSizes(p, 'footOneLine', true, isPaged); } },
  eco: { n: 'موفّر الحبر', tip: 'أبيض وأسود وحدود بدل الخلفيات الداكنة', fn: p => { p.general.eco = true; } },
  books: { n: 'محاسبي', tip: 'خط Cairo، والسالب بين قوسين، والكسور أصغر', fn: p => { fontAll(p, 'Cairo'); Object.assign(p.general, { neg: 'paren', smallFrac: true, highlight: 'none', eco: false }); allSizes(p, 'bodySize', 12, isPaged); } },
  pos: { n: 'مطعم وكاشير', tip: 'الطلبات والفواتير والسندات على حراري 80 مم', fn: p => { ['order', 'invoice', 'receipt', 'payment'].forEach(k => { p.docTypes[k].size = 'T80'; }); } }
};
function applyPreset(prefs, key) { const p = normalize(prefs); if (PRESETS[key]) PRESETS[key].fn(p); return p; }

/* ===== 12) صفحة الإعدادات والمعاينة الحية ===== */
const TABS = [['A4', 'A4 طولي', ['A4']], ['A4L', 'A4 عرضي', ['A4L']], ['A5', 'A5', ['A5', 'A5L']], ['TH', 'الحراري', ['T80', 'T58']], ['EX', 'مقاسات إضافية', ['LT', 'LTL', 'A3', 'A3L', 'LB50', 'LB40', 'DL']], ['GN', 'إعدادات عامة', []]];
const SAMPLE_FOR = { A4: 'lease', A4L: 'statement', A5: 'receipt', A5L: 'receipt', T80: 'order', T58: 'order', LT: 'invoice', LTL: 'statement', A3: 'statement', A3L: 'statement', LB50: 'label', LB40: 'label', DL: 'envelope' };
const DIMS = { hd: ['ارتفاع الرأس', .5], ft: ['ارتفاع التذييل', .5], logo: ['ارتفاع الشعار', .5], qr: ['مقاس QR', .5], bcW: ['عرض الباركود', 1], bcH: ['ارتفاع الباركود', .5] };
/* opts: { prefs, org, samples, storageKey, theme, onSave({prefs, org}), onChange,
 *   types: ['lease', ...]  أنواع المستندات التي يستعملها النظام، فيختفي غيرها ومقاساته
 *   noFoot: true           يخفي شريط الأزرار، ويشغّلها النظام من شريطه بـ action('save' | 'test' | 'export' | 'import' | 'reset' | 'more') } */
function mountSettings(target, opts) {
  opts = opts || {}; const key = opts.storageKey || 'print-engine-settings', s = shadow(target);
  let saved = null; try { saved = JSON.parse(W.localStorage.getItem(key)); } catch (e) { /* محفوظات تالفة: نبدأ بالافتراضي */ }
  let prefs = normalize(opts.prefs || saved && saved.prefs), org = { ...sampleOrg(), ...(opts.org || saved && saved.org || {}) };
  const types = Object.keys(DOC_TYPES).filter(k => !opts.types || opts.types.includes(k)), docs = Object.fromEntries(Object.entries({ ...samples(), ...(opts.samples || {}) }).filter(([k, d]) => types.includes(d.type || k)));
  const tabs = TABS.map(([k, n, z]) => [k, n, z.filter(x => !(SIZES[x].lb && !types.includes('label') || SIZES[x].env && !types.includes('envelope')))]);
  const sampleFor = z => docs[SAMPLE_FOR[z]] ? SAMPLE_FOR[z] : docs.receipt && SIZES[z].th ? 'receipt' : Object.keys(docs)[0];
  const st = { tab: 'A4', size: 'A4', doc: sampleFor('A4'), zoom: 'fit', target: 'paper', last: null, sel: '', pg: 0, late: false };
  s.box.style.height = '100%';
  s.box.innerHTML = `<div class="pe-ui${opts.noFoot ? ' nofoot' : ''}" data-theme="${opts.theme === 'dark' ? 'dark' : 'light'}"><div class="ui-tabs" role="tablist">${tabs.map(([k, n]) => `<button type="button" role="tab" data-tab="${k}">${n}</button>`).join('')}</div>
<div class="ui-set"></div>
<div class="ui-pv"><div class="ui-bar"><select data-pv="doc" aria-label="المستند في المعاينة">${Object.keys(docs).map(k => `<option value="${esc(k)}">${esc(docs[k].title)}</option>`).join('')}</select><div class="ui-zoom">${[['50', '50%'], ['75', '75%'], ['100', '100%'], ['fit', 'ملاءمة']].map(([k, n]) => `<button type="button" class="pe-btn${k === 'fit' ? ' fit' : ''}" data-zoom="${k}"${k === 'fit' ? ' title="ملاءمة الشاشة"' : ''}>${n}</button>`).join('')}</div><span class="ui-info"></span></div><div class="ui-warn" hidden></div><div class="ui-stage"></div></div>
<div class="ui-foot"><button type="button" class="pe-btn pri" data-a="save">حفظ</button><button type="button" class="pe-btn w150 gold" data-a="test" title="يطبع المستند الظاهر في المعاينة">طباعة صفحة اختبار</button><div class="ui-ex"><button type="button" class="pe-btn w150" data-a="export" title="ملف JSON لنقل التنسيق إلى نظام آخر">تصدير الإعدادات</button><button type="button" class="pe-btn w150" data-a="import">استيراد الإعدادات</button><button type="button" class="pe-btn w150 red" data-a="reset" title="استعادة الإعدادات الافتراضية">استعادة الافتراضي</button></div><button type="button" class="pe-btn w70 ui-more" data-a="more">المزيد</button><div class="ui-msg" role="status"></div><input type="file" accept="application/json,.json" data-file="prefs" hidden></div></div>`;
  const ui = s.box.firstElementChild, $ = q => ui.querySelector(q), set = $('.ui-set'), stage = $('.ui-stage'), msgEl = $('.ui-msg');
  let msgT; const msg = (t, cls) => { clearTimeout(msgT); msgEl.className = 'ui-msg ' + (cls || ''); msgEl.innerHTML = t ? `<i></i><span>${esc(t)}</span>` : ''; if (t && cls !== 'dirty') msgT = setTimeout(() => { msgEl.innerHTML = ''; }, 5000); };

  /* عناصر التحكم. path مثل general.digits أو sizes.A4.hd أو org.name */
  const get = p => p.split('.').reduce((o, k) => o && o[k], { ...prefs, org }), put = (p, v) => { const a = p.split('.'), k = a.pop(); a.reduce((o, x) => o[x], { general: prefs.general, sizes: prefs.sizes, docTypes: prefs.docTypes, org })[k] = v; };
  const tip = t => t ? `<button type="button" class="ui-i" data-tip="${esc(t)}" aria-label="شرح">i</button>` : '';
  const cSel = (p, n, o, t) => `<div class="ui-c"><span class="lb">${n}${tip(t)}</span><select data-p="${p}" aria-label="${esc(n)}">${o.map(([v, l]) => `<option value="${esc(v)}"${String(get(p)) === String(v) ? ' selected' : ''}>${esc(l)}</option>`).join('')}</select></div>`;
  const cRng = (p, n, r, step, u, t) => r[0] === r[1] ? '' : `<div class="ui-c"><span class="lb">${n} (${u})${tip(t)}</span><div class="ui-rg"><input type="range" data-p="${p}" data-n="1" min="${r[0]}" max="${r[1]}" step="${step}" value="${get(p)}" aria-label="${esc(n)}"><input type="number" data-p="${p}" data-n="1" min="${r[0]}" max="${r[1]}" step="${step}" value="${get(p)}" aria-label="${esc(n)} رقماً"></div></div>`;
  const cSw = (p, n, t) => `<label class="ui-sw"><span>${n} ${tip(t)}</span><input type="checkbox" role="switch" data-p="${p}"${get(p) ? ' checked' : ''}></label>`;
  const cTxt = (p, n, t, full) => `<div class="ui-c${full ? ' full' : ''}"><span class="lb">${n}${tip(t)}</span><input type="text" data-p="${p}" value="${esc(get(p))}" aria-label="${esc(n)}"></div>`;
  const cImg = (k, n, hint) => `<div class="ui-c full"><span class="lb">${n}</span><div class="ui-up">${safeImg(org[k]) ? `<img class="th" src="${esc(safeImg(org[k]))}" alt="">` : ''}<button type="button" class="pe-btn" data-up="${k}">رفع صورة</button>${org[k] ? `<button type="button" class="pe-btn w70" data-rm="${k}">إزالة</button>` : ''}<span class="hint">${hint}</span><input type="file" accept="image/png,image/jpeg,image/webp,image/svg+xml" data-file="${k}" hidden></div></div>`;
  const sec = (n, h, t) => `<section class="ui-sec"><h3>${n}${tip(t)}</h3>${h}</section>`, grid = h => `<div class="ui-grid">${h}</div>`;
  const WEIGHTS = [[400, 'عادي 400'], [500, 'متوسط 500'], [600, 'شبه عريض 600'], [700, 'عريض 700']];

  function sizeTab() {
    const tab = tabs.find(t => t[0] === st.tab), k = st.size, z = SIZES[k], b = `sizes.${k}.`, L = z.lim, paged = isPaged(k), f = FN.concat(prefs.fonts.map(x => x.name)).map(x => [x, x]);
    const seg = tab[2].length > 4 ? `<div class="ui-seg"><div class="ui-c" style="width:100%"><select data-size aria-label="المقاس">${tab[2].map(x => `<option value="${x}"${x === k ? ' selected' : ''}>${SIZES[x].n}</option>`).join('')}</select></div></div>` : tab[2].length > 1 ? `<div class="ui-seg">${tab[2].map(x => `<button type="button" class="pe-btn" data-size="${x}" aria-pressed="${x === k}">${SIZES[x].n.replace(' مم', '')}</button>`).join('')}</div>` : '';
    const keys = Object.keys(SHOW).filter(x => paged || (z.th ? !['pages', 'frame', 'initials'].includes(x) : z.lb ? ['name', 'barcode', 'qr'].includes(x) : ['logo', 'name', 'sub', 'reg', 'tax', 'barcode', 'frame'].includes(x) && x !== 'frame'));
    const h = HEAD[st.sel], hw = h && (!h[2] || prefs.sizes[k].show[h[2]]), hs = { title: () => cRng(b + 'headSize', 'حجم العنوان', RANGES.headSize, 1, 'pt') + cSel(b + 'headFont', 'خط العناوين', f), logo: () => cRng(b + 'logo', ...DIMS.logo.slice(0, 1), L.logo, .5, 'مم'), barcode: () => cRng(b + 'bcW', DIMS.bcW[0], L.bcW, 1, 'مم') + cRng(b + 'bcH', DIMS.bcH[0], L.bcH, .5, 'مم'), qr: () => cRng(b + 'qr', DIMS.qr[0], L.qr, .5, 'مم') }[st.sel];
    return seg
      + (paged || z.th ? sec('ترتيب رأس الصفحة', `<div class="ui-hd"><select data-hsel aria-label="عنصر الرأس"><option value="">اختر عنصراً لتحريكه</option>${Object.entries(HEAD).filter(([, a]) => !a[2] || prefs.sizes[k].show[a[2]]).map(([x, a]) => `<option value="${x}"${x === st.sel ? ' selected' : ''}>${a[0]}</option>`).join('')}</select><button type="button" class="pe-btn" data-a="posall" title="يرجع كل عناصر رأس هذا المقاس إلى مكانها الأصلي">إرجاع الكل</button></div>`
        + (hw ? `<div class="ui-hd">${[['1,0', 'يمين', 'M9 5l7 7-7 7'], ['0,-1', 'أعلى', 'M5 15l7-7 7 7'], ['0,1', 'أسفل', 'M5 9l7 7 7-7'], ['-1,0', 'يسار', 'M15 5l-7 7 7 7']].map(([v, n, d]) => `<button type="button" class="pe-btn ar" data-mv="${v}" title="${n} 1 مم" aria-label="تحريك إلى ${n}"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="${d}"/></svg></button>`).join('')}<button type="button" class="pe-btn w70" data-a="posone" title="يرجع هذا العنصر إلى مكانه الأصلي">إرجاع</button></div>${hs || paged ? grid((hs ? hs() : '') + (paged ? cRng(b + 'hd', DIMS.hd[0], L.hd, .5, 'مم') : '')) : ''}` : ''),
      z.th ? 'اختر العنصر من القائمة أو اضغط عليه في المعاينة فيظهر حوله مربع، ثم اسحبه. الشعار والاسم والعنوان تتحرك في أعلى الإيصال، والباركود وQR في أسفله. المواضع لهذا المقاس وحده.' : 'اختر العنصر من القائمة أو اضغط عليه في المعاينة فيظهر حوله مربع، ثم اسحبه داخل الرأس. المواضع لهذا المقاس وحده، وتكبير «ارتفاع الرأس» يوسّع المكان.') : '')
      + (z.th ? sec('اتجاه الطباعة', cSel(b + 'reverse', 'ترتيب الإيصال', [['false', 'عادي (من الأعلى للأسفل)'], ['true', 'مقلوب (من الأسفل للأعلى)']], 'المقلوب يبدأ بعبارة الشكر والرموز وينتهي بالشعار. ومسافة القص 10 مم تبقى في نهاية الورقة.')) : '')
      + sec('الخطوط', grid(cSel(b + 'headFont', 'خط العناوين', f) + cSel(b + 'bodyFont', 'خط المتن', f)
        + cRng(b + 'headSize', 'حجم العنوان', RANGES.headSize, 1, 'pt') + cRng(b + 'bodySize', 'حجم المتن', RANGES.bodySize, .5, 'pt', 'خط الجداول أصغر من المتن بنقطتين')
        + cSel(b + 'headWeight', 'وزن العنوان', WEIGHTS) + cSel(b + 'bodyWeight', 'وزن المتن', WEIGHTS)
        + (paged ? cSel(b + 'footFont', 'خط التذييل', f) + cRng(b + 'footSize', 'حجم التذييل', RANGES.footSize, .5, 'pt') : ''))
        + `<div class="ui-fbtn"><button type="button" class="pe-btn" data-a="fontfile" title="ملف TTF أو OTF أو WOFF أو WOFF2">رفع خط</button><button type="button" class="pe-btn" data-a="fontdev" title="اختيار خط مثبّت على هذا الجهاز">خطوط الجهاز</button><button type="button" class="pe-btn" data-a="fontall" title="ينسخ خطوط هذا المقاس إلى باقي المقاسات">تطبيق على الكل</button><input type="file" accept=".ttf,.otf,.woff,.woff2" multiple data-file="font" hidden></div>`
        + prefs.fonts.map(x => `<div class="ui-frow"><span style="font-family:'${esc(x.name)}'">${esc(x.name)}</span><span>${x.src === 'file' ? 'ملف مرفوع' : 'من الجهاز'}</span><button type="button" class="pe-btn w70" data-rmfont="${esc(x.name)}">إزالة</button></div>`).join(''),
      'الخط المضاف يظهر في قوائم كل المقاسات. ارفع الملف العادي Regular والعريض Bold معاً ليظهر العريض بشكله الأصلي. «تطبيق على الكل» ينسخ خطوط هذا المقاس إلى الباقي دون الأحجام.')
      + (paged && z.lines > 1 ? sec('التذييل', cSw(b + 'footOneLine', 'تذييل في سطر واحد (تصغير تلقائي للخط)', 'يُصغَّر الخط خطوة بخطوة حتى يتسع النص كله بلا التفاف ولا قص')) : '')
      + sec('الأبعاد', grid(Object.keys(DIMS).filter(d => L[d] && (paged || !(z.lb && d === 'logo') && !(z.env && d === 'qr'))).map(d => cRng(b + d, DIMS[d][0], L[d], DIMS[d][1], 'مم')).join('')), 'الحدود محسوبة لكل مقاس ورق. يبقى حول QR بياض 2 مم وحول الباركود 3 مم دائماً.')
      + sec('إظهار وإخفاء', grid(keys.map(x => cSw(b + 'show.' + x, SHOW[x])).join('')));
  }
  function generalTab() {
    const rect = prefs.general.logoShape === 'rect', g = 'general.';
    return sec('قوالب جاهزة', `<div class="ui-pre">${Object.entries(PRESETS).map(([k, p]) => `<button type="button" class="pe-btn" data-preset="${k}" title="${esc(p.tip)}">${p.n}</button>`).join('')}</div>`, 'نقرة واحدة تغيّر التنسيق كله، ولا تُحفظ إلا بزر «حفظ»')
      + sec('المنشأة', grid(cTxt('org.name', 'اسم الشركة') + cTxt('org.sub', 'الوصف') + cTxt('org.reg', 'السجل التجاري') + cTxt('org.tax', 'الرقم الضريبي') + cTxt('org.currency.label', 'العملة') + cSel('org.currency.decimals', 'خانات الكسر', [[0, '0'], [2, '2'], [3, '3']]) + cTxt('org.taxName', 'مسمى الضريبة') + cTxt('org.verifyUrl', 'رابط التحقق في QR', 'يُضاف كود التحقق في آخر الرابط')
        + `<div class="ui-c full"><span class="lb">نص التذييل${tip('العنوان والهاتف والبريد وأي ملاحظات')}</span><textarea data-p="org.footerText" aria-label="نص التذييل">${esc(org.footerText)}</textarea></div>` + cTxt(g + 'thanks', 'عبارة الشكر في الحراري', '', 1)))
      + sec('الشعار والختم', grid(cSel(g + 'logoShape', 'إطار الشعار', [['square', 'مربع'], ['rect', 'مستطيل']]) + cSel(g + 'stampMode', 'ظهور الختم والتوقيع', [['digital', 'النسخة الرقمية فقط'], ['always', 'الورقية والرقمية']], 'النسخة الرقمية هي ملف PDF. في الورقية تبقى الخانة فارغة للختم باليد.')
        + cImg('logo', 'صورة الشعار', rect ? 'المقاس الأنسب: 600 × 240 بكسل (2.5:1)' : 'المقاس الأنسب: 512 × 512 بكسل (1:1)') + cImg('stamp', 'صورة الختم', 'PNG بخلفية شفافة') + cImg('signature', 'صورة التوقيع', 'PNG بخلفية شفافة') + cRng(g + 'stampSize', 'مقاس الختم', RANGES.stampSize, 1, 'مم') + cRng(g + 'stampOpacity', 'وضوح الختم', RANGES.stampOpacity, 5, '%') + cSel('@target', 'المعاينة والاختبار', [['paper', 'نسخة ورقية'], ['digital', 'نسخة رقمية PDF']])))
      + sec('اللون', grid(`<div class="ui-c"><span class="lb">لون الرؤوس والخطوط</span><input type="color" data-p="general.accent" value="${esc(prefs.general.accent)}" aria-label="لون الرؤوس"></div>`))
      + sec('الأرقام والتواريخ', grid(cSel(g + 'digits', 'نظام الأرقام', [['west', '0123456789'], ['hindi', '٠١٢٣٤٥٦٧٨٩']], 'في الطباعة فقط. الباركود وQR والأرقام المرجعية تبقى 0-9 دائماً.') + cSel(g + 'neg', 'الأرقام السالبة', [['paren', 'أقواس (150)'], ['minus', 'ناقص -150']]) + cSel(g + 'dateFmt', 'التاريخ', [['dmy', 'DD/MM/YYYY'], ['ymd', 'YYYY/MM/DD']]) + cSel(g + 'highlight', 'تمييز البيانات المتغيرة', [['none', 'بدون تمييز'], ['bold', 'عريض'], ['dot', 'عريض مع خط منقّط']])) + cSw(g + 'smallFrac', 'كسر المبلغ بخط أصغر'))
      + sec('الصفحات والمظهر', grid(cSel(g + 'layout', 'المستندات الطويلة', [['multi', 'صفحات متعددة مريحة'], ['single', 'صفحة واحدة مضغوطة']], 'المضغوطة تصغّر خط المتن حتى 8، وتنبّهك إن لم يتسع المحتوى') + cSel(g + 'watermark', 'العلامة المائية', [['auto', 'حسب حالة المستند'], ['none', 'بدون'], ['draft', WM.draft], ['void', WM.void], ['copy', WM.copy]])) + cSw(g + 'dense', 'مسافات مصغّرة') + cSw(g + 'eco', 'أبيض وأسود / توفير الحبر') + cSw(g + 'duplex', 'تجهيز للطباعة على وجهين', 'تشغيل الوجهين نفسه من نافذة الطباعة أو الطابعة. هذا الخيار يبدأ كل نسخة على ورقة جديدة، ويذكّرك باتجاه القلب.') + cSw(g + 'dual', 'الطباعة بنسختين') + (prefs.general.dual ? grid(cTxt(g + 'copy1', 'وسم النسخة الأولى') + cTxt(g + 'copy2', 'وسم النسخة الثانية')) : ''))
      + sec('تخصيص حسب نوع المستند', `<table class="ui-dt"><thead><tr><th>المستند</th><th>المقاس</th><th>الصفحات</th><th>الإطار</th><th>النسختان</th></tr></thead><tbody>${types.map(k => [k, DOC_TYPES[k]]).map(([k, n]) => { const o = (f, l, a) => `<td><select data-p="docTypes.${k}.${f}" aria-label="${n}: ${l}" title="${l}">${a.map(([v, t]) => `<option value="${v}"${prefs.docTypes[k][f] === v ? ' selected' : ''}>${t}</option>`).join('')}</select></td>`; return `<tr><td><b>${n}</b></td>${o('size', 'المقاس', tabs.flatMap(x => x[2]).map(a => [a, SIZES[a].n]))}${o('layout', 'الصفحات', [['', 'صفحات: العام'], ['multi', 'متعددة'], ['single', 'واحدة']])}${o('frame', 'الإطار', [['', 'إطار: العام'], ['modern', 'عصري'], ['classic', 'كلاسيكي']])}${o('dual', 'النسختان', [['', 'نسختان: العام'], ['on', 'نعم'], ['off', 'لا']])}</tr>`; }).join('')}</tbody></table>`, 'كل نوع مستند يفتح على مقاسه تلقائياً');
  }
  const draw = keep => {
    const y = set.scrollTop; ui.querySelectorAll('[data-tab]').forEach(b => b.setAttribute('aria-selected', b.dataset.tab === st.tab));
    set.innerHTML = st.tab === 'GN' ? generalTab() : sizeTab(); const t = set.querySelector('[data-p="@target"]'); if (t) t.value = st.target; set.scrollTop = keep ? y : 0; $('[data-pv=doc]').value = st.doc;
  };

  /* ترتيب الرأس: مربع حول العنصر المختار يُسحب بالفأرة أو الإصبع، وتُحفظ إزاحته في sizes.<المقاس>.pos */
  const pages = () => [...stage.querySelectorAll('.wrap')], find = (w, key) => w.querySelector(`[data-h="${key}"]`);
  let boxEl = null, drag = null;
  function drawBox() {
    if (boxEl) { boxEl.remove(); boxEl = null; }
    const on = st.tab !== 'GN' && !!st.sel; stage.classList.toggle('ed', on); if (!on) return;
    const w = pages().find((x, i) => i >= st.pg && find(x, st.sel)) || pages().find(x => find(x, st.sel)); if (!w) return;
    const a = headRect(find(w, st.sel)), o = w.getBoundingClientRect(); boxEl = D.createElement('div'); boxEl.className = 'ui-box'; boxEl.tabIndex = 0; boxEl.setAttribute('role', 'application'); boxEl.setAttribute('aria-label', HEAD[st.sel][0] + ': اسحبه أو حرّكه بالأسهم');
    boxEl.style.cssText = `left:${a.left - o.left - 4}px;top:${a.top - o.top - 4}px;width:${a.width + 8}px;height:${a.height + 8}px`; w.appendChild(boxEl);
  }
  const select = (key, pg) => { st.sel = key; st.pg = pg || 0; draw(1); fit();
    // المختار من القائمة قد يكون خارج الظاهر (باركود الإيصال الحراري في آخره)
    if (boxEl) { const a = boxEl.getBoundingClientRect(), o = stage.getBoundingClientRect(); if (a.top < o.top) stage.scrollTop -= o.top - a.top + 12; else if (a.bottom > o.bottom) stage.scrollTop += a.bottom - o.bottom + 12; }
    if (key && !boxEl && st.last) msg(`«${HEAD[key][0]}» غير موجود في المستند الظاهر، اختر مستنداً آخر للمعاينة`, 'err'); };
  const posNow = () => { const n = boxEl && find(boxEl.parentNode, st.sel); return n && { x: +n.dataset.x, y: +n.dataset.y, lim: n.dataset.lim.split(',').map(Number) }; };
  const place = (o, x, y) => [clamp(x, o.lim), clamp(y, o.lim.slice(2))];
  function store(x, y) {
    const p = prefs.sizes[st.size].pos, v = [x, y].map(n => Math.round(n * 10) / 10);
    pages().forEach(w => { const n = find(w, st.sel); if (n) { n.dataset.x = v[0]; n.dataset.y = v[1]; n.style.transform = `translate(${v[0]}mm,${v[1]}mm)`; } }); drawBox();
    if (v[0] || v[1]) p[st.sel] = v; else delete p[st.sel]; changed();
  }
  const nudge = (dx, dy) => { const o = posNow(); if (!o) return; const v = place(o, o.x + dx, o.y + dy); if (v[0] !== o.x || v[1] !== o.y) store(...v); };
  /* أقرب عنصر للضغطة. الإصبع أعرض من الفأرة فله سماحية أكبر */
  const hit = e => {
    const slop = e.pointerType === 'mouse' ? 3 : 14; let best = null;
    pages().forEach((w, i) => w.querySelectorAll('[data-h]').forEach(n => { const a = headRect(n), d = Math.hypot(Math.max(a.left - e.clientX, 0, e.clientX - a.right), Math.max(a.top - e.clientY, 0, e.clientY - a.bottom)), sz = a.width * a.height; if (d <= slop && (!best || d < best.d || d === best.d && sz < best.sz)) best = { key: n.dataset.h, i, d, sz }; }));
    return best;
  };
  stage.addEventListener('pointerdown', e => {
    if (st.tab === 'GN' || e.button || drag) return;
    if (!(boxEl && e.composedPath().includes(boxEl))) {
      if (e.pointerType !== 'mouse') return; // الإصبع: الاختيار عند الرفع، حتى يبقى تمرير الصفحة ممكناً
      const h = hit(e); if (!h) return; select(h.key, h.i);
    }
    const o = posNow(); if (!o) return; e.preventDefault(); boxEl.focus({ preventScroll: true });
    drag = { ...o, id: e.pointerId, cx: e.clientX, cy: e.clientY, k: boxEl.parentNode.getBoundingClientRect().width / st.last.widthMm, l: boxEl.offsetLeft, t: boxEl.offsetTop, v: [o.x, o.y], el: boxEl };
    boxEl.setPointerCapture(e.pointerId); boxEl.classList.add('on');
  });
  stage.addEventListener('pointermove', e => {
    if (!drag || e.pointerId !== drag.id) return;
    // خطوة نصف مليمتر، ويلتصق بالمكان الأصلي حين يقترب منه مليمتراً
    const step = (from, d) => { const n = Math.round((from + d / drag.k) * 2) / 2; return Math.abs(n) < 1 ? 0 : n; };
    drag.v = place(drag, step(drag.x, e.clientX - drag.cx), step(drag.y, e.clientY - drag.cy)); if (e.clientX === drag.cx && e.clientY === drag.cy) drag.v = [drag.x, drag.y];
    pages().forEach(w => { const n = find(w, st.sel); if (n) n.style.transform = `translate(${drag.v[0]}mm,${drag.v[1]}mm)`; });
    drag.el.style.left = drag.l + (drag.v[0] - drag.x) * drag.k + 'px'; drag.el.style.top = drag.t + (drag.v[1] - drag.y) * drag.k + 'px';
  });
  const drop = e => { if (!drag || e.pointerId !== drag.id) return; const d = drag, v = e.type === 'pointerup' ? d.v : [d.x, d.y]; drag = null; d.el.classList.remove('on'); if (v[0] !== d.x || v[1] !== d.y) store(...v); else { pages().forEach(w => { const n = find(w, st.sel); if (n) n.style.transform = `translate(${d.x}mm,${d.y}mm)`; }); drawBox(); if (st.late) preview(1); } st.late = false; };
  stage.addEventListener('pointerup', drop); stage.addEventListener('pointercancel', drop);
  stage.addEventListener('click', e => { if (st.tab === 'GN' || boxEl && e.composedPath().includes(boxEl)) return; const h = hit(e); if (h) { if (h.key !== st.sel) select(h.key, h.i); } else if (st.sel) select(''); });
  stage.addEventListener('keydown', e => { const m = { ArrowRight: [1, 0], ArrowLeft: [-1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key]; if (e.key === 'Escape' && st.sel) return select(''); if (!m || e.target !== boxEl) return; e.preventDefault(); nudge(...m); if (boxEl) boxEl.focus({ preventScroll: true }); });

  /* المعاينة */
  // عند ترتيب الرأس على شاشة صغيرة تملأ الصفحة العرض، ليسهل السحب بالإصبع
  const fit = () => {
    const r = st.last; ui.querySelectorAll('[data-zoom]').forEach(b => b.setAttribute('aria-pressed', b.dataset.zoom === st.zoom)); if (!r) return;
    const px = 96 / 25.4, pad = 26, w = r.widthMm * px, h = r.heightMm * px, wide = st.sel && st.tab !== 'GN' && W.innerWidth <= 860, auto = Math.min((stage.clientWidth - pad) / w, wide || r.heightMm > r.widthMm * 1.8 ? 9 : (stage.clientHeight - pad) / h, 2), z = st.zoom === 'fit' ? Math.max(.15, auto) : +st.zoom / 100;
    stage.querySelectorAll('.wrap').forEach(n => { n.style.width = w * z + 'px'; n.style.height = h * z + 'px'; n.firstElementChild.style.transform = `scale(${z})`; });
    drawBox();
  };
  let seq = 0, timer;
  const preview = now => {
    clearTimeout(timer); timer = setTimeout(async () => {
      const my = ++seq;
      try {
        const r = await build({ org, doc: docs[st.doc], prefs, size: st.size, target: st.target, count: 2, sample: true }); if (my !== seq) return;
        if (drag) { st.late = true; return; }
        st.last = r; const y = stage.scrollTop, foc = boxEl && s.box.getRootNode().activeElement === boxEl; stage.textContent = '';
        r.pages.forEach(p => { const w = D.createElement('div'); w.className = 'wrap'; w.appendChild(p); if (p.matches('.pe-blank-page')) w.insertAdjacentHTML('beforeend', '<span class="bl">ظهر الورقة فارغ</span>'); stage.appendChild(w); }); fit(); stage.scrollTop = y; if (foc && boxEl) boxEl.focus({ preventScroll: true });
        const all = r.warnings.map(w => [w.msg, '']).concat([r.note, r.duplexHint].filter(Boolean).map(m => [m, 'ok'])), n = r.pages.filter(p => !p.matches('.pe-blank-page')).length; $('.ui-warn').hidden = !all.length; $('.ui-warn').innerHTML = all.map(([m, k]) => `<div class="${k}"><i></i><span>${esc(m)}</span></div>`).join('');
        $('.ui-info').textContent = `${r.sizeName} · ${n === 1 ? 'صفحة واحدة' : n === 2 ? 'صفحتان' : n + (n < 11 ? ' صفحات' : ' صفحة')}`; if (r.copies === 2) $('.ui-info').textContent += ' (نسختان)';
      } catch (e) { if (my === seq) { $('.ui-warn').hidden = false; $('.ui-warn').textContent = 'تعذّرت المعاينة: ' + e.message; } }
    }, now ? 0 : 120);
  };
  const changed = () => { msg('تعديلات لم تُحفظ', 'dirty'); if (opts.onChange) opts.onChange({ prefs, org }); preview(); };

  const onInput = e => {
    const t = e.target, p = t.dataset.p;
    if (t.dataset.size !== undefined && t.tagName === 'SELECT') { if (e.type === 'change') { st.size = t.value; st.doc = sampleFor(st.size); draw(); preview(1); } return; }
    if (t.dataset.hsel !== undefined) { if (e.type === 'change') select(t.value); return; }
    if (t.dataset.pv === 'doc') { if (e.type === 'change') { st.doc = t.value; if (st.tab === 'GN') st.size = (prefs.docTypes[docs[st.doc].type] || {}).size || st.size; preview(1); } return; }
    if (t.dataset.file) { if (e.type === 'change') readFile(t); return; }
    if (!p) return;
    if (p === '@target') { st.target = t.value; return preview(1); }
    let v = t.type === 'checkbox' ? t.checked : t.dataset.n || /Weight$|decimals$/.test(p) ? parseFloat(t.value) : /reverse$/.test(p) ? t.value === 'true' : t.value;
    if (typeof v === 'number') { if (!isFinite(v)) return; if (t.dataset.n) { const r = [+t.min, +t.max]; if (e.type === 'change' || t.type === 'range') v = clamp(v, r); else if (v < r[0] || v > r[1]) return; set.querySelectorAll(`[data-p="${p}"]`).forEach(x => { if (x !== t || e.type === 'change') x.value = v; }); } }
    if (e.type === 'change' && t.type !== 'checkbox' && String(get(p)) === String(v)) return;
    put(p, v); if (t.tagName === 'SELECT') set.querySelectorAll(`select[data-p="${p}"]`).forEach(x => { x.value = t.value; }); if (/logoShape$|general\.dual$/.test(p)) draw(1);
    if (/^docTypes\./.test(p)) { const ty = p.split('.')[1]; if (docs[ty]) { st.doc = ty; st.size = prefs.docTypes[ty].size; $('[data-pv=doc]').value = ty; } }
    changed();
  };
  ui.addEventListener('input', onInput); ui.addEventListener('change', onInput);
  const listFont = (name, src) => { const o = prefs.fonts.find(x => x.name === name); if (o) o.src = src; else prefs.fonts.push({ name, src }); };
  /* Cairo-Bold.ttf ← الاسم Cairo والوزن 700، فيجتمع الملفان في خط واحد */
  async function readFonts(list) {
    const done = [], bad = [];
    for (const f of list) {
      const raw = f.name.replace(/\.[^.]+$/, ''), bold = /bold/i.test(raw), base = raw.replace(/[-_ ]*(regular|bold)$/i, '').replace(/[^\p{L}\p{M}\p{N} ._-]+/gu, ' ').trim().slice(0, 50) || 'خط', name = FONTS[base] ? base + ' ملف' : base;
      try {
        if (f.size > 8e6) throw new Error('أكبر من 8 ميجابايت');
        const data = await f.arrayBuffer(); await addFont(name, data, bold ? 700 : 400);
        try { await addFont(name, data, bold ? 700 : 400, true); } catch (e) { bad.push(`${name}: لم يُحفظ على الجهاز وسيختفي عند إغلاق الصفحة`); }
        listFont(name, 'file'); if (!done.includes(name)) done.push(name);
      } catch (e) { bad.push(`${f.name}: ${e.message}`); }
    }
    if (done.length) { draw(1); changed(); }
    msg(bad.length ? bad.join('، ') : `أُضيف ${done.join('، ')}. اختره من القوائم ثم اضغط «حفظ»`, bad.length ? 'err' : '');
  }
  /* نافذة خطوط الجهاز: القائمة في Chrome وEdge على الكمبيوتر، وكتابة الاسم في كل المتصفحات */
  async function pickDevice() {
    let fams = [], why = 'هذا المتصفح لا يعرض قائمة الخطوط. اكتب اسم الخط كما هو على جهازك.';
    if (W.queryLocalFonts) try { fams = [...new Set((await W.queryLocalFonts()).map(f => f.family))].filter(n => fontName(n) && !FONTS[n]).sort((a, b) => a.localeCompare(b)); if (!fams.length) why = 'لم يسمح المتصفح بقراءة الخطوط. اسمح بها من إعدادات الموقع، أو اكتب اسم الخط.'; } catch (e) { why = 'لم يسمح المتصفح بقراءة الخطوط. اسمح بها من إعدادات الموقع، أو اكتب اسم الخط.'; }
    const box = D.createElement('div'); box.className = 'ui-pick';
    box.innerHTML = `<div role="dialog" aria-modal="true" aria-label="خطوط الجهاز"><h3>خطوط الجهاز</h3><input type="text" placeholder="${fams.length ? 'ابحث باسم الخط' : 'مثال: Sakkal Majalla'}" aria-label="اسم الخط"><div class="list"></div><p class="er" role="alert"></p><div class="acts"><button type="button" class="pe-btn pri" data-k="add">إضافة</button><button type="button" class="pe-btn" data-k="x">إغلاق</button></div></div>`;
    ui.appendChild(box); const inp = box.querySelector('input'), list = box.querySelector('.list'), er = box.querySelector('.er'), close = () => box.remove();
    const show = () => { const q = inp.value.trim().toLowerCase(), m = fams.filter(n => n.toLowerCase().includes(q)); list.innerHTML = fams.length ? m.map(n => `<button type="button" data-f="${esc(n)}"><b>${esc(n)}</b><span style="font-family:'${esc(n)}'">عقد إيجار 123</span></button>`).join('') || '<p>لا يوجد خط بهذا الاسم</p>' : `<p>${why}</p>`; };
    const add = n => { n = n.trim(); const hit = fams.find(x => x.toLowerCase() === n.toLowerCase()) || n; if (FONTS[hit]) { er.textContent = 'هذا الخط موجود في القوائم أصلاً'; return; } if (!installed(hit)) { er.textContent = n ? `الخط «${n}» غير موجود على هذا الجهاز` : 'اكتب اسم الخط أو اختره من القائمة'; return; } if (!prefs.fonts.some(x => x.name === hit)) listFont(hit, 'device'); close(); draw(1); changed(); msg(`أُضيف ${hit}. اختره من القوائم ثم اضغط «حفظ»`); };
    inp.addEventListener('input', e => { e.stopPropagation(); er.textContent = ''; show(); });
    box.addEventListener('keydown', e => { if (e.key === 'Escape') close(); if (e.key === 'Enter' && e.target === inp) add(inp.value); });
    box.addEventListener('click', e => { e.stopPropagation(); const b = e.target.closest('button'); if (!b) return; if (b.dataset.k === 'x') close(); else add(b.dataset.f || inp.value); });
    show(); inp.focus();
  }
  async function readFile(t) {
    if (t.dataset.file === 'font') { const l = [...t.files]; t.value = ''; return l.length ? readFonts(l) : undefined; }
    const f = t.files[0], k = t.dataset.file; t.value = ''; if (!f) return;
    if (k === 'prefs') { try {
      const raw = await f.text(); prefs = importPrefs(raw); const ff = JSON.parse(raw).fontFiles || {};
      for (const x of prefs.fonts) if (x.src === 'file' && ff[x.name]) for (const w of [400, 700]) if (typeof ff[x.name][w] === 'string') await addFont(x.name, Uint8Array.from(atob(ff[x.name][w]), ch => ch.charCodeAt(0)).buffer, w, true);
      draw(1); changed(); msg('تم الاستيراد، اضغط «حفظ» لاعتماده'); } catch (e) { msg(e.message, 'err'); } return; }
    if (!/^image\/(png|jpeg|webp|svg\+xml)$/.test(f.type)) return msg('الصور المقبولة: PNG وJPG وWEBP وSVG', 'err');
    const u = URL.createObjectURL(f), i = await imgReady(u); if (!i) { URL.revokeObjectURL(u); return msg('تعذّرت قراءة الصورة', 'err'); }
    // تصغير الصور الكبيرة فقط، بنفس النسبة
    const w = i.naturalWidth || 512, h = i.naturalHeight || 512, z = Math.min(1, 1000 / Math.max(w, h)), cv = D.createElement('canvas'); cv.width = Math.round(w * z); cv.height = Math.round(h * z); cv.getContext('2d').drawImage(i, 0, 0, cv.width, cv.height); URL.revokeObjectURL(u);
    org[k] = cv.toDataURL('image/png'); draw(1); changed();
  }
  let tipEl; const hideTip = () => { if (tipEl) { tipEl.remove(); tipEl = null; } };
  ui.addEventListener('click', async e => {
    const b = e.target.closest('button'), had = tipEl; hideTip(); if (!e.target.closest('.ui-ex') && !(b && b.dataset.a === 'more')) $('.ui-ex').classList.remove('open'); if (!b) return; const d = b.dataset;
    if (d.tip) { e.preventDefault(); if (had && had.src === b) return; tipEl = D.createElement('div'); tipEl.src = b; tipEl.className = 'ui-tip'; tipEl.textContent = d.tip; ui.appendChild(tipEl); const r = b.getBoundingClientRect(), w = tipEl.offsetWidth; tipEl.style.top = Math.min(r.bottom + 6, W.innerHeight - tipEl.offsetHeight - 8) + 'px'; tipEl.style.left = clamp(r.right - w, [8, Math.max(8, W.innerWidth - w - 8)]) + 'px'; return; }
    if (d.tab) { st.tab = d.tab; const t = tabs.find(x => x[0] === d.tab)[2]; if (t.length) { st.size = t[0]; st.doc = sampleFor(st.size); } draw(); b.scrollIntoView({ inline: 'nearest', block: 'nearest' }); return preview(1); }
    if (d.size) { st.size = d.size; st.doc = sampleFor(st.size); draw(); return preview(1); }
    if (d.mv) return nudge(...d.mv.split(',').map(Number));
    if (d.a === 'posone') { if (prefs.sizes[st.size].pos[st.sel]) { delete prefs.sizes[st.size].pos[st.sel]; changed(); } return; }
    if (d.a === 'posall') { if (Object.keys(prefs.sizes[st.size].pos).length) { prefs.sizes[st.size].pos = {}; changed(); } return; }
    if (d.zoom) { st.zoom = d.zoom; return fit(); }
    if (d.preset) { prefs = applyPreset(prefs, d.preset); draw(1); changed(); return; }
    if (d.up) return ui.querySelector(`[data-file="${d.up}"]`).click();
    if (d.rm) { org[d.rm] = ''; draw(1); return changed(); }
    if (d.a === 'more') return $('.ui-ex').classList.toggle('open');
    if (d.a) $('.ui-ex').classList.remove('open');
    if (d.a === 'save') {
      try { let done; if (opts.onSave) done = await opts.onSave({ prefs: normalize(prefs), org: { ...org } }); else W.localStorage.setItem(key, JSON.stringify({ prefs, org })); msg(typeof done === 'string' ? done : 'تم الحفظ'); } catch (x) { msg('تعذّر الحفظ: ' + x.message, 'err'); }
    }
    if (d.a === 'test') { b.disabled = true; try { await print({ org, doc: docs[st.doc], prefs, size: st.size, target: st.target, test: true }); } catch (x) { msg('تعذّرت الطباعة: ' + x.message, 'err'); } b.disabled = false; }
    if (d.a === 'fontfile') return ui.querySelector('[data-file=font]').click();
    if (d.a === 'fontdev') return pickDevice();
    if (d.rmfont) { const n = d.rmfont, o = prefs.fonts.find(x => x.name === n); prefs.fonts = prefs.fonts.filter(x => x.name !== n); if (o && o.src === 'file') await removeFont(n); prefs = normalize(prefs); draw(1); changed(); return; }
    if (d.a === 'fontall') { FONT_KEYS.forEach(k => allSizes(prefs, k, prefs.sizes[st.size][k])); changed(); msg('طُبّقت الخطوط على كل المقاسات، اضغط «حفظ» لاعتمادها'); }
    if (d.a === 'export') {
      // ملفات الخطوط المرفوعة ترافق الإعدادات حتى تظهر على الجهاز الآخر
      const j = JSON.parse(exportPrefs(prefs)), b64 = b => { const u = new Uint8Array(b); let o = ''; for (let i = 0; i < u.length; i += 32768) o += String.fromCharCode(...u.subarray(i, i + 32768)); return btoa(o); };
      for (const x of prefs.fonts) if (x.src === 'file' && await fileFont(x.name)) { const f = files[x.name], o = (j.fontFiles = j.fontFiles || {})[x.name] = {}; for (const w of [400, 700]) if (f[w]) o[w] = b64(f[w]); }
      const a = D.createElement('a'), u = URL.createObjectURL(new Blob([JSON.stringify(j)], { type: 'application/json' })); a.href = u; a.download = 'print-settings.json'; a.click(); setTimeout(() => URL.revokeObjectURL(u), 5000); msg('تم تصدير الملف'); }
    if (d.a === 'import') $('[data-file=prefs]').click();
    if (d.a === 'reset') { prefs = { ...defaults(), fonts: prefs.fonts }; draw(1); changed(); msg('رجع التنسيق للافتراضي، اضغط «حفظ» لاعتماده'); }
  });
  const ro = new ResizeObserver(() => { if (st.zoom === 'fit') fit(); }); ro.observe(stage);
  draw(); s.ready.then(() => preview(1)); Promise.all(prefs.fonts.filter(x => x.src === 'file').map(x => fileFont(x.name)));
  return { get: () => ({ prefs: normalize(prefs), org: { ...org } }), set: v => { if (v.prefs) prefs = normalize(v.prefs); if (v.org) org = { ...org, ...v.org }; draw(1); preview(); }, theme: t => { ui.dataset.theme = t; }, action: a => { const b = $(`.ui-foot [data-a="${a}"]`); if (b) b.click(); }, message: msg, destroy: () => { ro.disconnect(); s.box.textContent = ''; } };
}

return { VERSION, SIZES, DOC_TYPES, PRESETS, defaults, normalize, compactPrefs, exportPrefs, importPrefs, applyPreset, render, build, print, addFont, removeFont, fontData: async n => await fileFont(n) ? { 400: files[n][400], 700: files[n][700] } : null, mountSettings, samples, sampleOrg, qrSvg, qrMatrix, code128Svg, duration, setCssUrl: u => { cssUrl = u; } };
});
