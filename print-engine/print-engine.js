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
const VERSION = '1.25.6';
const D = W.document;

/* ===== العملات والتفقيط =====
   العملة: [الاسم المعرّف، الرمز العربي، خانات الكسر، مؤنث؟، صيغ الوحدة، مؤنث الكسر؟، صيغ الكسر، رمز دولي إن وُجد]
   الصيغ: مفرد | مفرد مع «واحد» | مثنى | جمع (3 إلى 10). الخانات حسب الاستعمال الفعلي (الليرة اللبنانية والدينار العراقي بلا كسور) */
const FILS = 'فلس|فلس واحد|فلسان|فلوس', QRSH = 'قرش|قرش واحد|قرشان|قروش', SANT = 'سنتيم|سنتيم واحد|سنتيمان|سنتيمات', SENT = 'سنت|سنت واحد|سنتان|سنتات', DRHM = 'درهم|درهم واحد|درهمان|دراهم';
const dinar = (m, f) => `دينار ${m}|دينار ${m} واحد|ديناران ${m}ان|دنانير ${f}`, riyal = (m, f) => `ريال ${m}|ريال ${m} واحد|ريالان ${m}ان|ريالات ${f}`, junayh = (m, f) => `جنيه ${m}|جنيه ${m} واحد|جنيهان ${m}ان|جنيهات ${f}`, dirham = (m, f) => `درهم ${m}|درهم ${m} واحد|درهمان ${m}ان|دراهم ${f}`, lira = f => `ليرة ${f}|ليرة ${f} واحدة|ليرتان ${f.slice(0, -1)}تان|ليرات ${f}`, franc = (m, f) => `فرنك ${m}|فرنك ${m} واحد|فرنكان ${m}ان|فرنكات ${f}`;
const CURS = {
  KWD: ['الدينار الكويتي', 'د.ك', 3, 0, dinar('كويتي', 'كويتية'), 0, FILS], SAR: ['الريال السعودي', 'ر.س', 2, 0, riyal('سعودي', 'سعودية'), 1, 'هللة|هللة واحدة|هللتان|هللات'],
  AED: ['الدرهم الإماراتي', 'د.إ', 2, 0, dirham('إماراتي', 'إماراتية'), 0, FILS], QAR: ['الريال القطري', 'ر.ق', 2, 0, riyal('قطري', 'قطرية'), 0, DRHM],
  BHD: ['الدينار البحريني', 'د.ب', 3, 0, dinar('بحريني', 'بحرينية'), 0, FILS], OMR: ['الريال العماني', 'ر.ع', 3, 0, riyal('عماني', 'عمانية'), 1, 'بيسة|بيسة واحدة|بيستان|بيسات'],
  EGP: ['الجنيه المصري', 'ج.م', 2, 0, junayh('مصري', 'مصرية'), 0, QRSH, 'E£'], JOD: ['الدينار الأردني', 'د.أ', 3, 0, dinar('أردني', 'أردنية'), 0, FILS],
  LBP: ['الليرة اللبنانية', 'ل.ل', 0, 1, lira('لبنانية'), 0, QRSH], SYP: ['الليرة السورية', 'ل.س', 0, 1, lira('سورية'), 0, QRSH],
  IQD: ['الدينار العراقي', 'د.ع', 0, 0, dinar('عراقي', 'عراقية'), 0, FILS], YER: ['الريال اليمني', 'ر.ي', 0, 0, riyal('يمني', 'يمنية'), 0, FILS],
  ILS: ['الشيكل', 'شيكل', 2, 0, 'شيكل|شيكل واحد|شيكلان|شواكل', 1, 'أغورة|أغورة واحدة|أغورتان|أغورات', '₪'], SDG: ['الجنيه السوداني', 'ج.س', 2, 0, junayh('سوداني', 'سودانية'), 0, QRSH],
  LYD: ['الدينار الليبي', 'د.ل', 3, 0, dinar('ليبي', 'ليبية'), 0, DRHM], TND: ['الدينار التونسي', 'د.ت', 3, 0, dinar('تونسي', 'تونسية'), 0, 'مليم|مليم واحد|مليمان|مليمات'],
  DZD: ['الدينار الجزائري', 'د.ج', 2, 0, dinar('جزائري', 'جزائرية'), 0, SANT], MAD: ['الدرهم المغربي', 'د.م', 2, 0, dirham('مغربي', 'مغربية'), 0, SANT],
  MRU: ['الأوقية الموريتانية', 'أ.م', 2, 1, 'أوقية موريتانية|أوقية موريتانية واحدة|أوقيتان موريتانيتان|أوقيات موريتانية', 0, 'خمس|خمس واحد|خمسان|أخماس'], SOS: ['الشلن الصومالي', 'ش.ص', 0, 0, 'شلن صومالي|شلن صومالي واحد|شلنان صوماليان|شلنات صومالية', 0, SENT],
  DJF: ['الفرنك الجيبوتي', 'ف.ج', 0, 0, franc('جيبوتي', 'جيبوتية'), 0, SANT], KMF: ['الفرنك القمري', 'ف.ق', 0, 0, franc('قمري', 'قمرية'), 0, SANT],
  TRY: ['الليرة التركية', 'ل.ت', 2, 1, lira('تركية'), 0, QRSH, '₺'], USD: ['الدولار الأمريكي', 'دولار', 2, 0, 'دولار أمريكي|دولار أمريكي واحد|دولاران أمريكيان|دولارات أمريكية', 0, SENT, '$'],
  EUR: ['اليورو', 'يورو', 2, 0, 'يورو|يورو واحد|اثنان يورو|يورو', 0, SENT, '€'], GBP: ['الجنيه الإسترليني', 'ج.إ', 2, 0, junayh('إسترليني', 'إسترلينية'), 0, 'بنس|بنس واحد|بنسان|بنسات', '£']
};
const CTRY = { KW: ['الكويت', 'KWD'], SA: ['السعودية', 'SAR'], AE: ['الإمارات', 'AED'], QA: ['قطر', 'QAR'], BH: ['البحرين', 'BHD'], OM: ['عُمان', 'OMR'], EG: ['مصر', 'EGP'], JO: ['الأردن', 'JOD'], LB: ['لبنان', 'LBP'], SY: ['سوريا', 'SYP'], IQ: ['العراق', 'IQD'], YE: ['اليمن', 'YER'],
  PS: ['فلسطين', 'ILS'], SD: ['السودان', 'SDG'], LY: ['ليبيا', 'LYD'], TN: ['تونس', 'TND'], DZ: ['الجزائر', 'DZD'], MA: ['المغرب', 'MAD'], MR: ['موريتانيا', 'MRU'], SO: ['الصومال', 'SOS'], DJ: ['جيبوتي', 'DJF'], KM: ['جزر القمر', 'KMF'], TR: ['تركيا', 'TRY'], XX: ['دولة أخرى', 'USD'] };
// fem: المعدود مؤنث (ثلاث ليرات، خمس وعشرون هللة)
function numWords(n, fem) {
  const ones = ['', 'واحد', 'اثنان', 'ثلاثة', 'أربعة', 'خمسة', 'ستة', 'سبعة', 'ثمانية', 'تسعة'], teens = ['عشرة', 'أحد عشر', 'اثنا عشر', 'ثلاثة عشر', 'أربعة عشر', 'خمسة عشر', 'ستة عشر', 'سبعة عشر', 'ثمانية عشر', 'تسعة عشر'];
  const onesF = ['', 'واحدة', 'اثنتان', 'ثلاث', 'أربع', 'خمس', 'ست', 'سبع', 'ثمانٍ', 'تسع'], teensF = ['عشر', 'إحدى عشرة', 'اثنتا عشرة', 'ثلاث عشرة', 'أربع عشرة', 'خمس عشرة', 'ست عشرة', 'سبع عشرة', 'ثماني عشرة', 'تسع عشرة'];
  const tens = ['', '', 'عشرون', 'ثلاثون', 'أربعون', 'خمسون', 'ستون', 'سبعون', 'ثمانون', 'تسعون'], hund = ['', 'مائة', 'مائتان', 'ثلاثمائة', 'أربعمائة', 'خمسمائة', 'ستمائة', 'سبعمائة', 'ثمانمائة', 'تسعمائة'];
  const three = (x, w) => { const p = [], h = Math.floor(x / 100), r = x % 100, t = Math.floor(r / 10), o = r % 10; if (h) p.push(hund[h]); if (r >= 10 && r < 20) p.push((w ? teensF : teens)[r - 10]); else { if (o) p.push(w && t && o === 1 ? 'إحدى' : (w ? onesF : ones)[o]); if (t >= 2) p.push(tens[t]); } return p.join(' و'); };
  const grp = (x, s1, s2, pl) => x === 1 ? s1 : x === 2 ? s2 : x <= 10 ? three(x) + ' ' + pl : three(x) + ' ' + s1;
  if (!n) return 'صفر'; const r = [], b = Math.floor(n / 1e9), m = Math.floor(n % 1e9 / 1e6), th = Math.floor(n % 1e6 / 1e3), rest = n % 1000;
  if (b) r.push(grp(b, 'مليار', 'ملياران', 'مليارات')); if (m) r.push(grp(m, 'مليون', 'مليونان', 'ملايين')); if (th) r.push(grp(th, 'ألف', 'ألفان', 'آلاف')); if (rest) r.push(three(rest, fem));
  return r.join(' و');
}
function amountWords(amount, cur) {
  const c = CURS[cur], k = 10 ** c[2], tf = Math.round(Math.abs(+amount || 0) * k), d = Math.floor(tf / k), f = tf % k;
  const w = (n, fem, forms) => { const [one, one1, two, few] = forms.split('|'), r = n % 100; return n === 1 ? one1 : n === 2 ? two : (numWords(n, fem) + ' ' + (r >= 3 && r <= 10 ? few : one)).replace('ثمانٍ ' + few, 'ثماني ' + few); };
  const t = [d && w(d, c[3], c[4]), f && w(f, c[5], c[6])].filter(Boolean).join(' و');
  return 'فقط ' + (t || 'صفر ' + c[4].split('|')[0]) + ' لا غير';
}

const SELF = D && D.currentScript && D.currentScript.src || '';
let cssUrl = SELF ? SELF.replace(/print-engine\.js/, 'print-engine.css') : 'print-engine.css';

/* ===== 1) المقاسات بالمليمتر =====
 * w/h الورقة، mx/my الهوامش، hd ارتفاع الرأس، ft التذييل، qr، bcW/bcH الباركود، pg خانة الترقيم، logo ارتفاع الشعار.
 * lim: الحد الأدنى والأقصى المسموح في الإعدادات. lines: أقصى سطور للتذييل. */
const P4 = { mx: 10, my: 6, pg: 45, lines: 2, def: { hd: 28, ft: 10, qr: 20, bcW: 50, bcH: 9, logo: 20 }, lim: { hd: [20, 70], ft: [7, 30], qr: [18, 21], bcW: [45, 55], bcH: [8, 10], logo: [8, 60] } };
const L4 = { mx: 10, my: 6, pg: 45, lines: 1, land: 1, def: { hd: 16, ft: 6, qr: 13, bcW: 50, bcH: 5.5, logo: 11.5 }, lim: { hd: [14, 50], ft: [5, 20], qr: [13, 14], bcW: [45, 55], bcH: [5.5, 6], logo: [6, 45] } };
const L5 = { hd: [16, 50], qr: [16, 16], bcW: [35, 40], bcH: [7, 8], logo: [6, 45] };
const SIZES = {
  A4: { n: 'A4 طولي', w: 210, h: 297, ...P4 },
  A4L: { n: 'A4 عرضي', w: 297, h: 210, ...L4 },
  A5: { n: 'A5 طولي', w: 148, h: 210, mx: 8, my: 6, pg: 35, lines: 2, def: { hd: 20, ft: 12, qr: 16, bcW: 38, bcH: 7.5, logo: 11 }, lim: { ...L5, ft: [7, 25] } },
  A5L: { n: 'A5 عرضي', w: 210, h: 148, mx: 8, my: 6, pg: 35, lines: 1, land: 1, def: { hd: 20, ft: 7, qr: 16, bcW: 38, bcH: 7.5, logo: 15 }, lim: { ...L5, ft: [5, 20] } },
  T80: { n: 'حراري 80 مم', w: 80, th: 1, mx: 3, def: { qr: 24, bcW: 60, bcH: 10, logo: 14 }, lim: { qr: [18, 34], bcW: [40, 68], bcH: [8, 16], logo: [8, 50] } },
  T58: { n: 'حراري 58 مم', w: 58, th: 1, mx: 2, def: { qr: 21, bcW: 48, bcH: 9, logo: 11 }, lim: { qr: [16, 28], bcW: [34, 48], bcH: [8, 14], logo: [6, 40] } },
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
/* نسبة عرض إطار الشعار إلى ارتفاعه. auto نسبة الصورة نفسها، وsty.logo.bw عرض بالمم يحدده المستخدم لمقاس وحده */
const LOGO_R = { square: 1, tall: .75, r15: 1.5, r2: 2, rect: 2.5, r3: 3, r4: 4 };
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
const SHOW = { header: 'الرأس كله', title: 'العنوان', num: 'رقم المستند', date: 'التاريخ', logo: 'الشعار', name: 'اسم الشركة', sub: 'الوصف', reg: 'السجل التجاري', tax: 'الرقم الضريبي', barcode: 'الباركود Code 128', qr: 'رمز QR', code: 'كود التحقق', pages: 'ترقيم الصفحات', datetime: 'التاريخ والوقت', ftext: 'نص التذييل', footer: 'التذييل كله', frame: 'الإطار (كلاسيكي)', initials: 'التأشير المصغّر', usign: 'توقيع من سجّل المستند', ustamp: 'الختم الشخصي وختم الحالة', count: 'عدّاد إعادة الطباعة', stamp: 'الختم والتوقيع الرقمي' };
/* عناصر الصفحة التي تُحرَّك وتُنسَّق: المفتاح ← الاسم، مكانه في الصفحة، نطاقه، مفتاح إظهاره */
const ELS = {
  title: ['العنوان', '.pe-title', 'head', 'title'], num: ['رقم المستند', '.e-num', 'head', 'num'], date: ['التاريخ', '.e-date', 'head', 'date'], logo: ['الشعار', '.pe-logo', 'head', 'logo'],
  name: ['اسم الشركة', '.pe-name', 'head', 'name'], info: ['بيانات الشركة', '.e-info', 'head', 'sub'], barcode: ['الباركود', '.pe-bc', 'head', 'barcode'], qr: ['رمز QR', '.pe-qr', 'head', 'qr'], code: ['كود التحقق', '.pe-code', 'head', 'code'],
  ftext: ['نص التذييل', '.pe-ftx,.e-ftx', 'foot', 'ftext'], ftime: ['وقت الطباعة', '.pe-ftm,.e-ftm', 'foot', 'datetime'], fpage: ['رقم الصفحة', '.pe-ftp', 'foot', 'pages'], thanks: ['عبارة الشكر', '.e-thx', 'foot', 'ftext']
};
/* عناصر يضيفها المستخدم: { id: 'x1', kind: 'text' | 'image' | 'date', zone: 'head' | 'body' | 'foot', text, color, align, cal, src, at, on }.
 * مربع النص: sty.<id>.bw عرضه وbh ارتفاعه بالمم، والنص يلتف داخله. fit يختار أكبر خط يتسع له المربع.
 * في المتن: at مكانه بين الكلام (before أوله، sign قبل التوقيع، after آخره). ومن له مكان في pos يخرج من الكلام ويقف حيث سُحب، في صفحات on (all، first، last).
 * مكانها وتنسيقها لكل مقاس في pos وsty */
/* of: عنصر أصلي نُقل من مكانه، فاسمه اسم الأصل ويخفى الأصل في المقاس الذي نُقل فيه. barcode وqr وlogo بلا مقاس في sty تأخذ مقاس الأصل */
const ITEM_KINDS = { text: 'نص', image: 'صورة', date: 'تاريخ', barcode: 'الباركود', qr: 'رمز QR', logo: 'الشعار', sign: 'توقيع من سجّل المستند', shape: 'شكل' }, MAX_ITEMS = 24, GFX = { barcode: [5, 30], qr: [10, 60], logo: [4, 70], sign: [5, 40] }, SIGN_H = 12;
/* الأشكال (kind: 'shape'): خلف الكلام، ولا يُحسب تداخلها. في sty: bw وbh المقاس، lw وlc وls سماكة الخط ولونه ونوعه، bg التعبئة، r استدارة الزوايا.
 * وأي عنصر آخر حوله إطار بمفاتيح fs النوع، fw السماكة، fc اللون، fp المسافة بالمم، fr الاستدارة. on الصفحات التي يظهر فيها */
const SHAPES = { line: 'خط أفقي', vline: 'خط رأسي', rect: 'مربع', oval: 'دائرة' }, STROKES = [['solid', 'متصل'], ['dashed', 'متقطع'], ['dotted', 'منقط'], ['double', 'خطان']], ON = [['all', 'كل الصفحات'], ['first', 'الصفحة الأولى'], ['last', 'الصفحة الأخيرة']];
const SHAPE_R = { bw: [2, 400], bh: [2, 420], lw: [.25, 10], r: [0, 40] }, FRAME_R = { fw: [.25, 5], fp: [0, 10], fr: [0, 20] }, isHex = v => /^#[0-9a-f]{6}$/i.test(v), isStroke = v => STROKES.some(x => x[0] === v), isShape = i => !!i && i.kind === 'shape';
/* الطبقة z من -5 إلى 5 وافتراضها 0. عند تساوي الرقم يبقى الشكل والإطار خلف الكلام */
const LAYERS = [-40, 40];
const itemName = i => i.of ? ELS[i.of][0] : isShape(i) ? `${SHAPES[i.shape]} ${i.id.slice(1)}` : GFX[i.kind] ? `${ITEM_KINDS[i.kind]} (نسخة ${i.id.slice(1)})` : i.kind === 'image' ? 'صورة مضافة ' + i.id.slice(1) : (i.kind === 'date' ? (i.cal === 'hijri' ? 'تاريخ هجري' : 'تاريخ ميلادي') + ': ' : 'نص: ') + (String(i.text).split('\n')[0].slice(0, 24) || 'فارغ');
const isText = (key, item) => item ? !GFX[item.kind] && !['image', 'shape'].includes(item.kind) : !!ELS[key] && !['logo', 'barcode', 'qr'].includes(key);
const elements = items => Object.entries(ELS).map(([key, [name, q, zone, show]]) => ({ key, name, q, zone, show })).concat(items.map(i => ({ key: i.id, name: itemName(i), q: `[data-i="${i.id}"]`, zone: i.zone, item: i })));
/* النطاق نفسه يُنسَّق: الرأس والتذييل (الارتفاع، وخط الفاصل line، ولون الخلفية bg)، والمتن (bg، وتباعد السطور lh، وحجم خط الجداول ts، والشعار خلف الكلام wm بوضوح wo% وعرض wz%) */
const ZONES = { head: ['الرأس كله', '.pe-head', 'header', 'hd'], body: ['المتن كله', '.pe-body,.pe-flow'], foot: ['التذييل كله', '.pe-foot,.pe-thanks', 'footer', 'ft'] };
const STY = { s: [5, 40], w: [400, 700], lh: [1, 2.4], ts: [6, 18], wo: [3, 30], wz: [20, 90], bw: [5, 400], bh: [3, 150], lw: [.25, 5] }, IMG_H = { head: [4, 70], body: [4, 150], foot: [4, 30] };
/* أشكال خط الفاصل: [الاسم، السماكة الافتراضية بالنقطة]. بلا اختيار يبقى خط المقاس الأصلي، وthin للحراري لأن أصله متقطع في الأعلى وبلا خط في الأسفل */
const LINES = { thin: ['رفيع', .75], bold: ['سميك', 2], double: ['خطان', .75], thickthin: ['عريض فوق رفيع', 2], thinthick: ['رفيع فوق عريض', 2], dashed: ['متقطع', 1], dotted: ['منقط', 1.5], dashdot: ['شرطة ونقطة', 1], none: ['بدون', 0] };
const sizeDefaults = k => {
  const z = SIZES[k], th = !!z.th, small = z.lb;
  return {
    ...z.def, headFont: FN[0], bodyFont: FN[0], footFont: FN[0],
    headSize: th ? (k === 'T58' ? 12 : 14) : small ? 12 : 16, headWeight: 700,
    bodySize: th ? (k === 'T58' ? 9 : 10) : small ? 9 : 14, bodyWeight: 400,
    footSize: 9, footOneLine: !!z.land, reverse: false,
    pos: {}, // إزاحة العناصر عن مكانها الأصلي بالمم: { title: [يمين+، أسفل+] }. العنصر المضاف: بعده عن أعلى يمين نطاقه، وبلا قيمة يأخذ أول مكان فارغ
    sty: {}, // تنسيق عنصر وحده: { num: { f: الخط، s: الحجم، w: الوزن } }، و{ off: true } يخفي العنصر المضاف في هذا المقاس
    show: Object.fromEntries(Object.keys(SHOW).map(s => [s, s === 'frame' ? false : th || small || z.env ? !['initials', 'pages'].includes(s) : true]))
  };
};
function defaults() {
  return {
    v: 1,
    fonts: [], // خطوط أضافها المستخدم: { name, src: 'file' | 'device' }
    items: [], // عناصر أضافها المستخدم في الرأس أو التذييل
    general: {
      accent: '#1B2733',
      logoShape: 'square', dense: true, highlight: 'bold', digits: 'west', neg: 'paren', dateFmt: 'dmy', dateCal: 'greg', smallFrac: true,
      layout: 'multi', eco: false, watermark: 'auto', dual: false, twoUp: false, duplex: false, copy1: 'نسخة للمكتب', copy2: 'نسخة للعميل',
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
  logoShape: ['auto', ...Object.keys(LOGO_R)], highlight: ['none', 'bold', 'dot'], digits: ['west', 'hindi'], neg: ['paren', 'minus'], dateFmt: ['dmy', 'ymd'], dateCal: ['greg', 'hijri', 'both'],
  layout: ['multi', 'single'], watermark: ['auto', 'none', 'logo', 'both'], stampMode: ['digital', 'always']
};
const RANGES = { headSize: [12, 24], bodySize: [8, 18], footSize: [6, 12], stampSize: [12, 45], stampOpacity: [20, 100], headWeight: [400, 700], bodyWeight: [400, 700] };
const clamp = (v, r) => Math.min(r[1], Math.max(r[0], v));
/* أي ملف إعدادات (مستورد أو محفوظ) يمر من هنا: لا يُقبل إلا حقل معروف بنوعه وحدوده */
function normalize(p) {
  const d = defaults(); p = p && typeof p === 'object' ? p : {};
  if (Array.isArray(p.fonts)) for (const f of p.fonts.slice(0, 40)) if (f && fontName(f.name) && !FONTS[f.name] && !d.fonts.some(x => x.name === f.name)) d.fonts.push({ name: f.name, src: f.src === 'file' ? 'file' : 'device' });
  if (Array.isArray(p.items)) for (const i of p.items) if (i && d.items.length < MAX_ITEMS && /^x\d{1,4}$/.test(i.id) && ITEM_KINDS[i.kind] && !d.items.some(x => x.id === i.id)) {
    const o = { id: i.id, kind: i.kind, zone: ZONES[i.zone] ? i.zone : 'head' }; if (Object.prototype.hasOwnProperty.call(ELS, i.of)) o.of = i.of;
    if (o.zone === 'body') { o.at = ['before', 'sign'].includes(i.at) ? i.at : 'after'; o.on = ['first', 'last'].includes(i.on) ? i.on : 'all'; }
    if (i.kind === 'image') o.src = typeof i.src === 'string' && i.src.length < 3e6 ? safeImg(i.src) : '';
    else if (GFX[i.kind] || isShape(i)) { if (isShape(i)) o.shape = SHAPES[i.shape] ? i.shape : 'rect'; o.align = ['right', 'center', 'left'].includes(i.align) ? i.align : 'center'; }
    else { o.text = String(i.text == null ? '' : i.text).slice(0, 300); o.color = /^#[0-9a-f]{6}$/i.test(i.color) ? i.color : '#111111'; o.align = ['right', 'center', 'left'].includes(i.align) ? i.align : 'center'; }
    if (i.kind === 'date') o.cal = ['hijri', 'both'].includes(i.cal) ? i.cal : 'greg';
    d.items.push(o);
  }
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
    // 1.5.0 كان يحرّك «الرقم والتاريخ» معاً (no) و«الاسم والبيانات» معاً (org)
    const o = s && s.pos && typeof s.pos === 'object' ? s.pos : {}, pos = { ...(o.no && { num: o.no, date: o.no }), ...(o.org && { name: o.org, info: o.org }), ...o };
    for (const z of Object.keys(ZONES)) {
      const y = s && s.sty && s.sty[z], t = {}; if (!y || typeof y !== 'object') continue;
      if (/^#[0-9a-f]{6}$/i.test(y.bg)) t.bg = y.bg; if (z !== 'body') { if (LINES[y.line]) t.line = y.line; if (/^#[0-9a-f]{6}$/i.test(y.lc)) t.lc = y.lc; if (typeof y.lw === 'number' && isFinite(y.lw)) t.lw = clamp(y.lw, STY.lw); } if (z === 'body' && y.wm === true) t.wm = true; if (z === 'body' && isHex(y.tc)) t.tc = y.tc; if (z === 'body') for (const q of ['lh', 'ts', 'wo', 'wz']) if (typeof y[q] === 'number' && isFinite(y[q])) t[q] = clamp(y[q], STY[q]); if (Object.keys(t).length) d.sizes[k].sty[z] = t;
    }
    for (const { key, item } of elements(d.items)) {
      const v = pos[key], y = s && s.sty && s.sty[key], t = {};
      if (Array.isArray(v) && v.length === 2 && v.every(n => typeof n === 'number' && isFinite(n)) && (item || v[0] || v[1])) d.sizes[k].pos[key] = v.map(n => clamp(Math.round(n * 10) / 10, [-450, 450]));
      if (!y || typeof y !== 'object') continue;
      const nums = R => { for (const q of Object.keys(R)) if (typeof y[q] === 'number' && isFinite(y[q])) t[q] = clamp(y[q], R[q]); };
      if (ON.some(x => x[0] === y.on)) t.on = y.on;
      if (Number.isInteger(y.z) && y.z) t.z = clamp(y.z, LAYERS);
      if (isShape(item)) { nums(SHAPE_R); if (isHex(y.lc)) t.lc = y.lc; if (isHex(y.bg)) t.bg = y.bg; if (isStroke(y.ls)) t.ls = y.ls; if (y.off === true) t.off = true; if (Object.keys(t).length) d.sizes[k].sty[key] = t; continue; }
      if (isStroke(y.fs)) { t.fs = y.fs; nums(FRAME_R); if (isHex(y.fc)) t.fc = y.fc; }
      if (isText(key, item) && isHex(y.tc)) t.tc = y.tc;
      if (names.includes(y.f)) t.f = y.f; for (const q of ['s', 'w']) if (typeof y[q] === 'number' && isFinite(y[q])) t[q] = clamp(y[q], q === 's' && item && (GFX[item.kind] || item.kind === 'image' && IMG_H[item.zone]) || STY[q]);
      if ((key === 'logo' || item || isText(key)) && typeof y.bw === 'number' && isFinite(y.bw)) t.bw = clamp(y.bw, STY.bw);
      if (isText(key, item)) { if (typeof y.bh === 'number' && isFinite(y.bh)) t.bh = clamp(y.bh, STY.bh); if (y.fit === true) t.fit = true; }
      if (item && y.off === true) t.off = true; if (Object.keys(t).length) d.sizes[k].sty[key] = t;
    }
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
  const diff = (a, b) => { const o = {}; b = b || {}; for (const k of Object.keys(a)) if (a[k] && typeof a[k] === 'object' && !Array.isArray(a[k])) { const x = diff(a[k], b[k]); if (Object.keys(x).length) o[k] = x; } else if (JSON.stringify(a[k]) !== JSON.stringify(b[k])) o[k] = a[k]; return o; };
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
const LABELS = { page: 'صفحة', of: 'من', no: 'الرقم', date: 'التاريخ', period: 'الفترة', reg: 'السجل التجاري', tax: 'الرقم الضريبي', printed: 'طُبع', reprint: 'نسخة معاد طباعتها', code: 'كود التحقق', start: 'تاريخ بداية العقد', term: 'مدة العقد', initials: 'التأشير', stamp: 'الختم', state: 'الحالة', from: 'من', to: 'إلى' };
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
/* الهجري بتقويم أم القرى. قد يختلف يوماً عن الرؤية في بعض الدول */
let hijriFmt;
function hijriDate(c, v) {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(v instanceof Date ? isoDay(v) : String(v || '')); if (!m) return '';
  hijriFmt = hijriFmt || new Intl.DateTimeFormat('en-u-ca-islamic-umalqura-nu-latn', { timeZone: 'UTC', year: 'numeric', month: 'numeric', day: 'numeric' });
  const o = Object.fromEntries(hijriFmt.formatToParts(new Date(Date.UTC(+m[1], m[2] - 1, +m[3]))).map(x => [x.type, x.value])), a = [p2(o.day), p2(o.month), o.year];
  return `<bdi class="pe-date" dir="ltr">${dg(c, (c.g.dateFmt === 'ymd' ? a.reverse() : a).join('/'))}</bdi> هـ`;
}
const calDate = (c, v, cal) => cal === 'hijri' ? hijriDate(c, v) : cal === 'both' ? `${date(c, v)} م - ${hijriDate(c, v)}` : date(c, v);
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
function context({ org, doc, prefs, size, target, sample, vars }) {
  const p = normalize(prefs), t = p.docTypes[doc.type] || {}, warnings = [];
  size = SIZES[size] ? size : SIZES[doc.size] ? doc.size : t.size || 'A4';
  const g = { ...p.general }, s = { ...p.sizes[size], show: { ...p.sizes[size].show } };
  if (t.layout) g.layout = t.layout; if (doc.layout) g.layout = doc.layout;
  if (t.frame) s.show.frame = t.frame === 'classic';
  if (t.dual) g.dual = t.dual === 'on';
  // مستند لا سجل له في النظام (كشف أو جدول): verify: false فلا يُطبع عليه كود ولا QR
  if (doc.verify === false) s.show.code = s.show.qr = false;
  org = org || {}; const cur = { label: '', decimals: 2, ...(org.currency || {}) };
  // رمز عملة معروف (KWD…): منه الرمز وخانات الكسر ما لم يُكتبا، ومنه التفقيط
  const known = CURS[cur.code]; if (known) { if (!cur.label) cur.label = known[1]; if (!org.currency || org.currency.decimals === undefined) cur.decimals = known[2]; }
  // بياض 2 مم تحت QR مضمون دائماً: الرأس لا يقل عن مقاس QR + 2 مم
  if (s.hd && s.show.qr) s.hd = Math.max(s.hd, s.qr + 2);
  const c = {
    org, doc, g, s, items: p.items, imgs: {}, size, z: SIZES[size], cur, L: { ...LABELS, ...(org.labels || {}) }, vars: { ...(vars || {}), ...(doc.vars || {}) }, data: doc.data || {}, target: target || 'paper', warnings,
    warn: (code, msg) => { if (!warnings.some(w => w.msg === msg)) warnings.push({ code, msg }); }, now: doc.printedAt ? new Date(doc.printedAt) : new Date(), sample
  };
  const num = String(doc.number == null ? '' : doc.number);
  c.barcode = String(doc.barcode || num);
  if (/[^\x20-\x7e]/.test(c.barcode)) c.barcode = (REF_PREFIX[doc.type] || 'DOC') + '-' + c.barcode.replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/[^0-9A-Za-z/-]/g, '');
  const vr = doc.verify || {};
  c.code = vr.code || verifyCode(doc);
  c.qr = vr.url || (org.verifyUrl ? org.verifyUrl + encodeURIComponent(c.code) : [c.code, c.barcode, String(doc.date || '')].filter(Boolean).join(' '));
  c.wm = g.watermark === 'auto' || g.watermark === 'both' ? WM[doc.status] || '' : ''; // كلمة الحالة من المستند نفسه، لا تُختار يدوياً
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
/* تنسيق عنصر وحده (sty)، وبدونه يبقى تنسيق المقاس */
function sx(c, key, extra) {
  const y = c.s.sty[key] || {}, a = [y.f && key === 'name' ? `--f-head:${fam(y.f)}` : y.f && `font-family:${fam(y.f)}`, y.s && `font-size:${y.s}pt`, y.w && `font-weight:${y.w}`, extra, y.tc && !c.g.eco && !c.z.th && `color:${y.tc}`].filter(Boolean).join(';');
  return a ? ` style="${esc(a)}"` : '';
}
/* خط الفاصل: t ارتفاعه كله بالنقطة، وcss حد على الجهة e. ما لا يرسمه المتصفح حداً عادياً يُرسم تدرجاً داخل الحد نفسه */
function ruleOf(c, z, e) {
  const y = c.s.sty[z] || {}; if (!y.line && !y.lc && !y.lw) return null;
  const k = y.line || (c.z.th && z === 'head' ? 'dashed' : 'thin'), mono = c.g.eco || c.z.th, col = mono ? '#000' : y.lc || 'var(--ac)', w = y.lw || (y.line ? LINES[k][1] : z === 'foot' && !c.z.th ? .5 : .75), r = n => +n.toFixed(2);
  if (k === 'none') return { t: 0, css: `border-${e}-color:transparent` };
  if (['thin', 'bold', 'dashed', 'dotted'].includes(k)) return { t: w, css: `border-${e}:${w}pt ${k === 'dashed' || k === 'dotted' ? k : 'solid'} ${col}` };
  const gap = Math.max(1.25, w * .75), fine = r(Math.max(.5, w / 4)), l = { double: [w, w], thickthin: [w, fine], thinthick: [fine, w] }[k], t = l ? r(l[0] + gap + l[1]) : w;
  const p = n => +(n / t * 100).toFixed(1) + '%', dot = r(5 + w * .3528), img = l ? `linear-gradient(to bottom,${col} ${p(l[0])},transparent ${p(l[0])} ${p(l[0] + gap)},${col} ${p(l[0] + gap)})` : `repeating-linear-gradient(to left,${col} 0 4mm,transparent 4mm 5mm,${col} 5mm ${dot}mm,transparent ${dot}mm ${r(dot + 1)}mm)`;
  return { t, css: `border-${e}:${t}pt solid transparent;border-image:${img} ${e === 'top' ? '100% 0 0 0' : '0 0 100% 0'}` };
}
/* الخلفية تتجاوز النص 1.2 مم من كل جهة، ولون النص يتبعها ليبقى واضحاً */
function zoneStyle(c, z) {
  const y = c.s.sty[z] || {}, e = z === 'head' ? 'bottom' : 'top', bg = !c.g.eco && !c.z.th && y.bg, l = z !== 'body' && ruleOf(c, z, e); // الخط العريض يزيد ارتفاع النطاق ولا يأخذ من مكان عناصره
  // المتن: نصوصه وجداوله داكنة، فلا تصلح تحتها خلفية غامقة
  if (z === 'body') { const dark = bg && contrast(bg) === '#fff'; if (dark) c.warn('body', 'لون خلفية المتن غامق فلا يظهر الكلام فوقه، اختر لوناً أفتح'); const a = [bg && !dark && `background:${bg}`, y.tc && !c.g.eco && !c.z.th && `color:${y.tc}`].filter(Boolean).join(';'); return a ? ` style="${a}"` : ''; }
  const a = [bg && `background:${bg};box-shadow:0 0 0 1.2mm ${bg};color:${contrast(bg)}`, l && l.css, l && l.t > 1 && `height:calc(var(--${z === 'head' ? 'hd' : 'ft'}) + ${+(l.t - .75).toFixed(2)}pt)`].filter(Boolean).join(';');
  return a ? ` style="${a}"` : '';
}
/* مقاس مربع النص. الارتفاع حد أدنى يزيد مع الكلام، إلا مع fit فهو ثابت والخط يتبعه */
const boxed = y => !!y && !!(y.bw || y.bh);
const boxCss = (c, y, z) => [y.bw && `width:${Math.min(y.bw, c.z.w - 2 * c.z.mx)}mm`, y.bh && `${y.fit ? '' : 'min-'}height:${+Math.min(y.bh, zoneH(c, z)).toFixed(2)}mm`].filter(Boolean).join(';');
const boxCls = y => boxed(y) ? ` bx${y.fit ? ' fit' : ''}` : '';
/* ارتفاع المكان المتاح لصورة أو رمز مضاف، بالمم */
const zoneH = (c, z) => z === 'body' ? (c.z.th ? 80 : Math.min(150, c.z.h * .6)) : isPaged(c.size) ? c.s[z === 'foot' ? 'ft' : 'hd'] - .5 : 70;
function gfxHtml(c, i) {
  const y = c.s.sty[i.id] || {}, top = zoneH(c, i.zone) - (i.kind === 'qr' && !c.z.th ? 3 : 0), dot = c.z.th && DOT, wide = c.z.w - 2 * c.z.mx; let h = '', cut = 0;
  if (i.kind === 'logo' || i.kind === 'sign') { const m = c.imgs[i.id]; h = m ? `<img src="${esc(m.src)}" alt="" style="width:${m.w}mm;height:${m.h}mm">` : ''; }
  else if (i.kind === 'qr') { if (c.doc.verify === false) return ''; const want = Math.min(y.s || c.s.qr, wide), v = Math.min(want, top); cut = want - v; const q = v >= 8 && qrSvg(c.qr, v, dot); if (!q) c.warn('qr', cut ? `«${itemName(i)}» لا يتسع له المكان، زد ارتفاع ${i.zone === 'foot' ? 'التذييل' : 'الرأس'}` : 'نص رمز QR أطول من المسموح'); else { h = q.svg; if (q.mod < .25) c.warn('qr', 'نص رمز QR طويل على هذا المقاس، وقد لا تقرؤه الكاميرا'); } }
  else if (c.barcode) { const want = y.s || c.s.bcH, v = Math.min(want, top); cut = want - v; const b = code128Svg(c.barcode, Math.min(y.bw || c.s.bcW, wide - (c.z.th ? 0 : 6)), v, dot); if (b) { h = b.svg; if (b.mod < .15) c.warn('barcode', 'رقم الباركود طويل على هذا المقاس، وقد لا يقرؤه الماسح'); } }
  if (h && cut > .3) c.warn(i.kind, `«${itemName(i)}» صُغّر ليتسع له المكان، زد ارتفاع ${i.zone === 'foot' ? 'التذييل' : 'الرأس'}`);
  return h ? `<div class="pe-it g-${i.kind}${i.zone === 'body' ? ' al-' + i.align : ''}" data-i="${i.id}">${h}</div>` : '';
}
/* شكل مرسوم. المسحوب في المتن قد يأخذ ارتفاعه كله، وما بين الكلام محدود كالصورة */
function shapeHtml(c, i) {
  const y = c.s.sty[i.id] || {}, mono = c.g.eco || c.z.th, col = mono ? '#000' : y.lc || '#111111', b = `${y.lw || 1}pt ${y.ls || 'solid'} ${col}`, w = Math.min(y.bw || 40, c.z.w - 2 * c.z.mx), free = i.zone === 'body' && !c.z.th && c.s.pos[i.id], h = free ? y.bh || 15 : Math.min(y.bh || 15, zoneH(c, i.zone));
  const css = { line: `width:${w}mm;height:0;border-top:${b}`, vline: `width:0;height:${h}mm;border-right:${b}`, rect: `width:${w}mm;height:${h}mm;border:${b};border-radius:${Math.min(y.r || 0, w / 2, h / 2)}mm`, oval: `width:${w}mm;height:${h}mm;border:${b};border-radius:50%` }[i.shape];
  return `<div class="pe-it g-shape${i.zone === 'body' ? ' al-' + i.align : ''}" data-i="${i.id}" style="${css}${y.bg && !mono && ['rect', 'oval'].includes(i.shape) ? `;background:${y.bg}` : ''}${free ? ';max-height:100%' : ''}"></div>`;
}
/* الإطار حول عنصر: يُرسم خلفه على مقاسه الظاهر، ولا يغيّر مكان شيء. x وy إزاحة العنصر الآن، ليتبعه الإطار أثناء السحب */
const frameOf = (c, key) => { const y = c.s.sty[key] || {}; return !c.z.th && y.fs ? { p: Math.max(y.fp === undefined ? 1 : y.fp, key === 'qr' ? 1.5 : 0), /* بياض QR */ w: y.fw || .75, r: y.fr || 0, ls: y.fs, col: c.g.eco ? '#000' : y.fc || '#111111' } : null; };
const outRect = (n, k) => { const a = elRect(n), p = (+n.dataset.fp || 0) * k; return p ? { left: a.left - p, right: a.right + p, top: a.top - p, bottom: a.bottom + p, width: a.width + 2 * p, height: a.height + 2 * p } : a; };
const markFrame = (c, n, key) => { const f = frameOf(c, key); if (f) n.dataset.fp = +(f.p + f.w * .3528).toFixed(2); };
function drawFrame(c, n, key, zone, k, x, y) {
  const f = frameOf(c, key); if (!f) return; const a = outRect(n, k), z = zone.getBoundingClientRect(), mm = v => +(v / k).toFixed(2) + 'mm';
  const lv = parseInt(getComputedStyle(n).zIndex, 10) || 0; // الإطار في طبقة عنصره، ويُرسم بعد الجميع فيها
  zone.appendChild(el(`<div class="pe-fr" data-fr="${key}" data-x="${x}" data-y="${y}" style="left:${mm(a.left - z.left - zone.clientLeft)};top:${mm(a.top - z.top - zone.clientTop)};width:${mm(a.width)};height:${mm(a.height)};border:${f.w}pt ${f.ls} ${f.col};border-radius:${f.r}mm;z-index:${lv}"></div>`));
}
const onOf = (c, key, item) => (c.s.sty[key] || {}).on || item && item.zone === 'body' && item.on || 'all', offPage = (on, n, len) => on === 'first' && n > 0 || on === 'last' && n < len - 1;
/* عنصر الرأس أو التذييل يُخفى من الصفحات التي لم تُختر له، ويبقى مكانه فارغاً فلا يتحرك جيرانه */
function pickPages(c, pages) {
  for (const { key, q, zone, item } of elements(c.items)) {
    const on = onOf(c, key, item); if (zone === 'body' || on === 'all') continue;
    pages.forEach((pg, i) => { const z = offPage(on, i, pages.length) && pg.querySelector(ZONES[zone][1]), n = z && z.querySelector(q); if (!n) return; n.classList.add('pe-off'); delete n.dataset.h; delete n.dataset.lim; const f = z.querySelector(`[data-fr="${key}"]`); if (f) f.remove(); });
  }
}
/* العناصر المضافة في نطاق. في الصفحات تُوضع فوق النطاق حيث اختار المستخدم، وفي الحراري سطراً في مكانها */
function itemHtml(c, i) {
  if (i.kind === 'image') { const m = c.imgs[i.id]; return m ? `<div class="pe-it${i.zone === 'body' ? ' al-' + (i.align || 'center') : ''}" data-i="${i.id}" style="width:${m.w}mm;height:${m.h}mm"><img src="${esc(m.src)}" alt=""></div>` : ''; }
  if (isShape(i)) return shapeHtml(c, i);
  if (GFX[i.kind]) return gfxHtml(c, i);
  // الأسود الافتراضي يتبع خلفية النطاق، واللون المختار يبقى كما هو
  const bg = i.zone !== 'body' && !c.g.eco && !c.z.th && (c.s.sty[i.zone] || {}).bg, col = bg && i.color === '#111111' ? contrast(bg) : i.color;
  const h = i.kind === 'date' ? i.of ? whenHtml(c, i.cal, i.text) : `${i.text ? tv(c, i.text) + ': ' : ''}${calDate(c, c.doc.date || c.now, i.cal)}` : tv(c, i.text);
  const y = c.s.sty[i.id] || {}, css = boxed(y) ? ';' + boxCss(c, y, i.zone) : '';
  return h ? `<div class="pe-it${boxCls(y)}${i.zone === 'body' ? ' al-' + i.align : ''}" data-i="${i.id}"${sx(c, i.id, `color:${col};text-align:${i.align}${css}`)}>${h}</div>` : '';
}
/* بيانات تلقائية داخل النص: {اسم المستخدم}. بعضها من المستند نفسه، والباقي يمرره النظام في vars. الاسم غير المعروف يبقى كما كُتب */
const VARS = {
  'تاريخ الطباعة': c => date(c, c.now), 'تاريخ الطباعة الهجري': c => hijriDate(c, c.now), 'وقت الطباعة': c => stampText(c), 'تاريخ المستند': c => date(c, c.doc.date || c.now), 'تاريخ المستند الهجري': c => hijriDate(c, c.doc.date || c.now),
  'رقم المستند': c => c.doc.number == null ? '' : refAny(c.doc.number), 'عنوان المستند': c => text(c, c.doc.title), 'اسم الشركة': c => text(c, c.org.name),
  'وصف الشركة': c => tv(c, c.org.sub), 'السجل التجاري': c => c.org.reg ? ref(c.org.reg) : '', 'الرقم الضريبي': c => c.org.tax ? ref(c.org.tax) : '', 'كود التحقق': c => c.doc.verify === false ? '' : esc(c.code),
  'نص التذييل': c => tv(c, c.org.footerText), 'عبارة الشكر': c => tv(c, c.g.thanks), 'رقم الصفحة': c => `<span class="pe-pgn">${pageLabel(c, 1, 1)}</span>`
};
const VAR_RE = /\{([^{}\n<>]{1,40})\}/g;
const varHtml = (c, v) => { v = String(v == null ? '' : v); return /^\+?\d[\d ]*$/.test(v) ? ref(v) : text(c, v); };
/* سطر مثل «الهاتف: {هاتف المستأجر}» بلا قيمة لا يُطبع. deep: نص التذييل قد يحوي {نص التذييل} نفسه */
function tv(c, s) {
  if ((c.deep || 0) > 2) return ''; c.deep = (c.deep || 0) + 1;
  const own = (o, k) => Object.prototype.hasOwnProperty.call(o, k), out = text(c, s).split('\n').map(l => {
    let n = 0, full = 0; const rest = l.replace(VAR_RE, ''), h = l.replace(VAR_RE, (m, k) => { k = k.trim(); const v = own(VARS, k) ? VARS[k](c) : own(c.vars, k) ? varHtml(c, c.vars[k]) : m; n++; if (v !== '') full++; return v; });
    return n && !full && /^\s*$|:\s*$/.test(rest) ? null : h;
  }).filter(x => x !== null).join('\n');
  c.deep--; return out;
}
const itemsOf = (c, zone) => c.items.filter(i => i.zone === zone && !(c.s.sty[i.id] || {}).off);
const itemsHtml = (c, zone) => itemsOf(c, zone).map(i => itemHtml(c, i)).join('');
/* عناصر المتن التي لم تُسحب تدخل بين أقسام المستند في مكانها */
const inFlow = (c, at) => itemsOf(c, 'body').filter(i => i.at === at && (c.z.th || !c.s.pos[i.id])).map(i => ({ type: 'item', item: i }));
function withItems(c, blocks) {
  const a = (blocks || []).slice(), n = a.findIndex(b => b && b.type === 'signatures'); a.splice(n < 0 ? a.length : n, 0, ...inFlow(c, 'sign'));
  return [...inFlow(c, 'before'), ...a, ...inFlow(c, 'after')];
}
/* إطار الشعار: عرضه من النسبة أو مما حدده المستخدم. الصورة تُعرض فيه كاملة بلا مط ولا قص */
function logoBox(c) {
  const bw = (c.s.sty.logo || {}).bw, q = LOGO_R[c.g.logoShape] || c.logoQ || 1, stack = isPaged(c.size) && !c.z.land && c.s.show.logo && !!c.org.logo && (bw ? bw / c.s.logo : q) >= 1.8;
  const h = stack ? Math.min(c.s.logo, c.s.hd * .45) : isPaged(c.size) ? Math.min(c.s.logo, c.s.hd - 1) : c.s.logo; return { bw, stack, h, w: Math.min(bw || h * q, c.z.w - 2 * c.z.mx) };
}
function logoHtml(c) {
  const src = c.s.show.logo && safeImg(c.logoSrc || c.org.logo);
  return src ? `<div class="pe-logo${logoBox(c).bw ? ' bw' : ''}"><img src="${esc(src)}" alt=""></div>` : '';
}
function orgHtml(c) {
  const { org, s, L } = c, regs = [
    s.show.reg && org.reg && `<span>${text(c, org.regLabel || L.reg)}: ${ref(org.reg)}</span>`,
    s.show.tax && org.tax && `<span>${text(c, org.taxNoLabel || L.tax)}: ${ref(org.tax)}</span>`].filter(Boolean).join('');
  const info = (s.show.sub && org.sub ? `<div>${tv(c, org.sub)}</div>` : '') + (regs ? `<div class="pe-regs">${regs}</div>` : '');
  const h = (s.show.name && org.name ? `<div class="pe-name"${sx(c, 'name')}>${text(c, org.name)}</div>` : '') + (info ? `<div class="e-info"${sx(c, 'info')}>${info}</div>` : '');
  return h ? `<div class="pe-org">${h}</div>` : '';
}
/* تاريخ المستند، أو فترته في الكشوف */
function whenHtml(c, cal, label) {
  const { doc, L } = c, per = doc.period && (doc.period.from || doc.period.to);
  return [doc.date && !(c.z.land && per) && `${label === '' ? '' : text(c, label || L.date) + ': '}${calDate(c, doc.date, cal)}`, per && `${text(c, L.from)} ${calDate(c, doc.period.from, cal)} ${text(c, L.to)} ${calDate(c, doc.period.to, cal)}`].filter(Boolean).join(' · ');
}
function titleHtml(c) {
  const { doc, L } = c;
  const num = c.s.show.num && doc.number != null && doc.number !== '' && `${text(c, L.no)}: ${refAny(doc.number)}`, when = c.s.show.date && whenHtml(c, c.g.dateCal);
  // ما حُرّك وحده لا تتبعه النقطة الفاصلة
  const mv = c.s.pos.num || c.s.pos.date || boxed(c.s.sty.num) || boxed(c.s.sty.date) ? ' mv' : '';
  return (c.s.show.title ? `<div class="pe-title"${sx(c, 'title')}>${text(c, doc.title)}</div>` : '') + (num || when ? `<div class="pe-no${mv}">${num ? `<span class="e-num"${sx(c, 'num')}>${num}</span>` : ''}${when ? `<span class="e-date"${sx(c, 'date')}>${when}</span>` : ''}</div>` : '');
}
/* الشعار العريض في المقاسات الطولية فوق الاسم، وغير ذلك بجانبه */
const stacked = c => logoBox(c).stack;
/* الشعار باهتاً في وسط المتن خلف الكلام */
function logoWm(c) {
  const y = c.s.sty.body || {}, src = (y.wm || c.g.watermark === 'logo' || c.g.watermark === 'both') && safeImg(c.org.logo);
  return src ? `<div class="pe-lwm" style="opacity:${(y.wo || 8) / 100}"><img src="${esc(src)}" alt="" style="width:${y.wz || 50}%"></div>` : '';
}
function headHtml(c) {
  if (!c.s.show.header) return '';
  const stack = stacked(c);
  const code = c.s.show.code ? `<div class="pe-code"${sx(c, 'code')}>${esc(c.code)}</div>` : '';
  const side = c.z.land || c.size === 'A5' || c.s.hd - c.s.qr < 7;
  return `<header class="pe-head${!c.g.eco && (c.s.sty.head || {}).bg ? ' bgd' : ''}${itemsOf(c, 'head').some(i => isShape(i) && (c.s.sty[i.id] || {}).bg) ? ' shq' : ''}"${zoneStyle(c, 'head')}><div class="pe-brand${stack ? ' stack' : ''}">${logoHtml(c)}${orgHtml(c)}</div><div class="pe-mid">${titleHtml(c)}${barcodeHtml(c)}</div><div class="pe-end"><div class="pe-qrbox${side ? ' side' : ''}">${side ? code + qrHtml(c) : qrHtml(c) + code}</div></div>${itemsHtml(c, 'head')}</header>`;
}
const stampText = c => `<bdi class="pe-date" dir="ltr">${dg(c, `${p2(c.now.getHours())}:${p2(c.now.getMinutes())}`)}</bdi>`;
const countText = c => c.s.show.count && c.count > 1 ? `<b>${text(c, c.L.reprint)} <bdi dir="ltr">#${dg(c, c.count)}</bdi></b>` : '';
function footHtml(c, copy) {
  const { s, g, org } = c; if (!s.show.footer) return '';
  const one = s.footOneLine || c.z.lines === 1;
  const lines = String(s.show.ftext && org.footerText || '').split('\n').map(x => x.trim()).filter(Boolean).map(x => tv(c, x)).filter(Boolean);
  const extra = [copy && `<b>${text(c, copy)}</b>`, countText(c)].filter(Boolean);
  // في وضع السطرين: يبقى تقسيم المستخدم إن كان سطرين أو أقل، ثم تُلحق العلامات بآخر سطر
  const parts = !one && lines.length === 2 ? lines[0] + '<br>' + [lines[1], ...extra].join(' · ') : [...lines, ...extra].join(' · ');
  return `<footer class="pe-foot${s.show.pages ? '' : ' nopg'}"${zoneStyle(c, 'foot')}><div class="pe-ftx${one ? ' one' : ''}"${sx(c, 'ftext')}>${parts}</div><div class="pe-ftm"${sx(c, 'ftime')}>${s.show.datetime ? `${text(c, c.L.printed)} ${date(c, c.now)} ${stampText(c)}` : ''}</div>${s.show.pages ? `<div class="pe-ftp"${sx(c, 'fpage')}></div>` : ''}${itemsHtml(c, 'foot')}</footer>`;
}
const pageLabel = (c, x, y) => `${text(c, c.L.page)} ${dg(c, x)} ${text(c, c.L.of)} ${dg(c, y)}`;

/* ===== 6) المحتوى: كل قسم يتحول إلى قطع (atoms) لا تنقسم، إلا الفقرات فتنقسم عند الكلمات ===== */
const el = h => { const t = D.createElement('template'); t.innerHTML = h.trim(); return t.content.firstElementChild; };
/* الختم والتوقيع: «النسخة الرقمية فقط» يخفيهما في الطباعة الورقية */
const stampOn = c => c.s.show.stamp && (c.g.stampMode === 'always' || c.target === 'digital');
function taxLabel(c) { const o = c.org; return `${o.taxName || 'الضريبة'}${o.taxRate != null ? ` ${o.taxRate}%` : ''}`; }
// لون المعنى للخانة: color = #RRGGBB فقط
const tone = v => /^#[0-9a-f]{6}$/i.test(v || '') ? ` style="color:${v}"` : '';
function fieldHtml(c, f) {
  if (f.blank) return '<div></div>'; // خانة فارغة تثبّت ما بعدها في عموده
  const v = f.text ? rich(c, f.text) : `<span class="pe-v">${val(c, f.value, f.kind)}</span>`;
  // التاريخ داخل العنوان («المتأخر حتى 02-01-2027») لا ينقسم على سطرين
  const k = text(c, f.label).replace(/[0-9٠-٩]{2}([-\/])[0-9٠-٩]{2}\1[0-9٠-٩]{4}/g, '<span class="pe-nw">$&</span>');
  return `<div class="pe-f${f.wide ? ' wide' : ''}${f.end ? (Number(f.value) < 0 ? ' pe-al pe-neg' : ' pe-al') : ''}"${tone(f.color)}><span class="k">${k}</span><span class="x">${v}</span></div>`;
}
/* العقود: تاريخ البداية ثم المدة، ولا يُعرض تاريخ الانتهاء */
const expandFields = (c, items) => (items || []).flatMap(f => f.kind === 'term' ? [{ label: c.L.start, value: f.start, kind: 'date' }, { label: c.L.term, value: f.months, kind: 'months' }] : [f]).filter(f => f.blank || f.text || f.value !== '' && f.value != null);
const cell = (c, col, r) => { const v = r[col.key]; return v === '' || v == null ? '' : col.kind === 'money' ? money(c, v) : val(c, v, col.kind); };
// لون العمود (color) بمعناه، والصفر رمادي حتى لا يزاحم المبالغ
function rowHtml(c, cols, r, cls) { return `<tr class="${cls}">${cols.map(k => `<td${k.align === 'center' ? ' class="c"' : ''}${tone(r[k.key] !== '' && Number(r[k.key]) === 0 && k.color ? '#6F767D' : k.color)}>${cell(c, k, r)}</td>`).join('')}</tr>`; }
function totalsHtml(c, b) {
  return `<div class="pe-tot">${b.items.map(i => `<div class="${i.grand ? 'grand' : ''}"><span>${text(c, i.tax ? taxLabel(c) : i.label)}</span><span>${val(c, i.value, i.kind || 'money')}</span></div>`).join('')}</div>`;
}
function signHtml(c, b) {
  // user: خانة من سجّل المستند. توقيعه (doc.userSign) يُطبع على الورق أيضاً، ويسبق توقيع المنشأة
  const on = stampOn(c), cells = b.items.map(i => { const us = i.user && c.userSign; return { ...i, us, um: us && c.userSignMm, ust: i.user && c.userStamp, name: us && i.userName || i.name, img: us || i.org && on && safeImg(c.org.signature) }; });
  if (b.stamp !== false) cells.push({ label: c.L.stamp, img: on && safeImg(c.org.stamp), st: 1 });
  if (c.stateStamp) cells.push({ label: c.L.state, ust: c.stateStamp, name: c.stateStamp.date ? date(c, c.stateStamp.date) : '', html: 1 });
  const mm = m => ` style="width:${m[0]}mm;height:${m[1]}mm"`;
  /* الختم بمقاسه الحقيقي: خانته تتسع له ويضيق غيرها. وإن لم يتسع السطر للجميع انتقلت خانات لسطر ثانٍ، ولا يصغر ختم */
  const need = cells.map(i => i.ust ? i.ust.mm[0] + 3.5 : 0), room = c.z.w - 2 * c.z.mx - (c.s.show.frame ? 5 : 0), gaps = 3 * (cells.length - 1), other = 22;
  const wide = need.some(n => n > (room - gaps) / cells.length), wrap = wide && need.reduce((a, n) => a + (n || other), gaps) > room;
  const cols = wide && !wrap ? `;grid-template-columns:${need.map(n => `minmax(${n ? n + 'mm' : 0},1fr)`).join(' ')}` : '';
  return `<div class="pe-sign${wrap ? ' wrap' : ''}" style="--cols:${cells.length}${cols}">${cells.map((i, x) => `<div class="pe-sg"${wrap ? ` style="flex-basis:${need[x] || other}mm"` : ''}><b>${text(c, i.label)}</b>${i.img ? `<img${i.us ? ` class="us${i.um ? ' mm' : ''}${i.ust ? ' by' : ''}"${i.um ? mm(i.um) : ''}` : ''} src="${esc(i.img)}" alt="">` : ''}${i.ust ? `<img class="ust${i.us ? ' by' : ''}"${mm(i.ust.mm)} src="${esc(i.ust.src)}" alt="">` : ''}${i.st ? '' : `<div class="ln">${i.html ? i.name || '&nbsp;' : i.name ? text(c, i.name) : '&nbsp;'}</div>`}</div>`).join('')}</div>`;
}
function amountHtml(c, b) { return `<div class="pe-amt"><span>${text(c, b.label || 'المبلغ')}</span><span class="val pe-v">${money(c, b.value, { cur: 1 })}</span>${b.words ? `<span class="words">${text(c, CURS[c.cur.code] ? amountWords(b.value, c.cur.code) : b.words)}</span>` : ''}</div>`; }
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
      case 'item': if (b.item && c.items.includes(b.item)) { const h = itemHtml(c, b.item); const f = frameOf(c, b.item.id); if (h) out.push({ html: f ? `<div style="padding:${+(f.p + f.w * .3528).toFixed(2)}mm 0">${h}</div>` : h }); } break;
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
    logo: logoBox(c).h + 'mm', logow: +logoBox(c).w.toFixed(3) + 'mm', qr: s.qr + 'mm', bcw: s.bcW + 'mm', bch: s.bcH + 'mm', g: d ? '1px' : '3px', gap: d ? '1.2mm' : '2.6mm', cp: d ? '.35mm' : '1mm',
    lh: (s.sty.body || {}).lh || (z.th ? (d ? 1.2 : 1.35) : d ? 1.3 : 1.6), lht: d ? 1.15 : 1.35, ...((s.sty.body || {}).ts && { 's-tb': s.sty.body.ts + 'pt' }), 'f-head': fam(s.headFont), 'f-body': fam(s.bodyFont), 'f-foot': fam(s.footFont),
    's-head': s.headSize + 'pt', 'w-head': s.headWeight, 's-body': b + 'pt', 'w-body': s.bodyWeight, 's-foot': s.footSize + 'pt', 's-hd': (c.size === 'A5' ? 7.5 : c.z.land ? 8 : 8.5) + 'pt', ac: eco ? '#000' : g.accent, act: eco ? '#000' : contrast(g.accent),
    sgh: Math.max(z.w < 160 || z.land ? 18 : 22, c.signNeed || 0, stampOn(c) && (c.org.stamp || c.org.signature) ? g.stampSize + 1 : 0) + 'mm', stw: g.stampSize + 'mm', sto: g.stampOpacity / 100, wms: Math.min(z.w, z.h || z.w) * .3 + 'pt'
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
const elRect = n => !n.classList.contains('bx') && n.matches('.pe-name,.e-info,.pe-ftx,.pe-ftm,.pe-ftp,.e-thx,.e-ftx,.e-ftm') ? contentRect(n) : n.getBoundingClientRect();
const hits = (p, q, g) => Math.min(p.right, q.right) - Math.max(p.left, q.left) > -g && Math.min(p.bottom, q.bottom) - Math.max(p.top, q.top) > -g;
/* أكبر خط يتسع له المربع بعد لف النص */
function fillBox(n) {
  const b = n.getBoundingClientRect(), h = n.style.height, ok = pt => { n.style.fontSize = pt + 'pt'; return contentRect(n).width <= b.width + .5 && n.getBoundingClientRect().height <= b.height + .5; };
  n.style.height = 'auto'; let lo = 8, hi = 160; while (lo < hi) { const m = Math.ceil((lo + hi) / 2); if (ok(m / 2)) lo = m; else hi = m - 1; }
  const fits = ok(lo / 2); n.style.height = h; return fits;
}
/* عنصر أصلي حُدد مقاس مربعه: يخرج من ترتيب نطاقه وتبقى مكانه نسخة خفية، فلا يتحرك جيرانه. pt خطه المختار قبل أن يصغّره ضيق مكانه الأصلي */
function boxText(c, n, y, zone, k, pt) {
  const head = zone.matches('.pe-head'), css = boxCss(c, y, head ? 'head' : 'foot');
  if (c.z.th) { n.className += boxCls(y); n.style.cssText += ';margin-inline:auto;' + css; return () => {}; }
  const a = elRect(n), z = zone.getBoundingClientRect(), al = getComputedStyle(n).textAlign, ph = n.cloneNode(true);
  ph.style.visibility = 'hidden'; ph.setAttribute('aria-hidden', 'true'); if (!n.previousElementSibling) ph.classList.add('ph'); n.after(ph);
  n.className += boxCls(y); n.style.cssText += `;position:absolute;margin:0;${y.bw ? '' : `width:${(a.width / k + .3).toFixed(2)}mm;`}${css}`; if (pt) n.style.fontSize = pt + 'pt';
  return () => {
    const b = n.getBoundingClientRect(), x = z.right - (al === 'center' ? (a.left + a.right + b.width) / 2 : al === 'left' ? a.left + b.width : a.right), t = a.top - z.top;
    n.style.right = (clamp(x, [0, Math.max(0, z.width - b.width)]) / k).toFixed(2) + 'mm'; n.style.top = ((clamp(t, [0, Math.max(0, z.height - b.height)]) - zone.clientTop) / k).toFixed(2) + 'mm';
  };
}
/* أول مكان فارغ في النطاق لعنصر مضاف لم يحرّكه المستخدم: من الأعلى، ومن اليمين */
function freeSpot(a, b, taken, k) {
  const w = a.width, h = a.height, ox = (b.right - a.right) / k, oy = (b.top - a.top) / k, fr = a.framed; // الإطار يخرج عن العنصر، فيُطرح
  for (const gap of [1.5, .3]) for (let y = 0; y + h <= b.height + .5; y += k) for (let x = 0; x + w <= b.width + .5; x += k) {
    const q = { right: b.right - x, left: b.right - x - w, top: b.top + y, bottom: b.top + y + h };
    if (!taken.some(t => hits(q, t, gap * k))) return fr ? [ox - x / k, oy + y / k] : [-x / k, y / k];
  }
  return [-(b.width - w) / 2 / k, Math.max(0, b.height - h) / k];
}
/* يطبق إزاحات المستخدم بعد ضبط المقاسات. الإزاحة تُقصر على حدود النطاق، فلا يخرج عنصر من الرأس أو التذييل مهما طال نصه */
function moveEls(c, pg, zones, own = {}) {
  const k = pg.getBoundingClientRect().width / c.z.w, all = [], up = n => Math.ceil(n * 10 - .01) / 10, dn = n => Math.floor(n * 10 + .01) / 10, els = elements(c.items); c.late = [];
  for (const zone of zones.filter(Boolean)) {
    const b = zone.getBoundingClientRect(), its = [], th = c.z.th, l = !th && ruleOf(c, zone.matches('.pe-head') ? 'head' : 'foot', ''), in1 = l && l.t > 1 ? l.t * .3528 * k : 0, hd = zone.matches('.pe-head'), top = b.top + (hd ? 0 : in1), bot = b.bottom - (hd ? in1 : 0); let any = false;
    for (const { key, name, q, item } of els) {
      const n = zone.querySelector(q); if (!n) continue;
      const free = item && !c.z.th, y = c.s.sty[key], bx = isText(key, item) && boxed(y), put = bx && !item && boxText(c, n, y, zone, k, own[key]), shape = isShape(item); if (!c.z.th) markFrame(c, n, key);
      if (shape) { /* مقاسه ثابت */ } else if (bx && y.fit) { if (!fillBox(n)) c.warn('head', `«${name}» لا يتسع له المربع، كبّر العرض أو الارتفاع`); }
      else if (item || y && (y.s || bx)) autofit(n, () => { const a = outRect(n, k); return a.width <= b.width + .5 && (c.z.th || a.height <= bot - top + .5); }, 4, .5);
      if (put) put();
      const a = outRect(n, k); if (a.width < 1 && !shape) continue; a.framed = !!n.dataset.fp;
      const lim = [Math.min(0, up((b.left - a.left) / k)), Math.max(0, dn((b.right - a.right) / k)), Math.min(0, up((top - a.top) / k)), Math.max(0, dn((bot - a.bottom) / k))];
      const v = c.s.pos[key] || (free && !shape ? freeSpot(a, b, its.filter(i => !i.shape).map(i => outRect(i.n, k)), k) : [0, 0]), x = clamp(v[0], lim), t = clamp(v[1], lim.slice(2)), on = !!(x || t);
      n.dataset.h = key; n.dataset.lim = lim.join(); n.dataset.g = [a.left - b.left, a.top - b.top, a.width, a.height].map(v => +(v / k).toFixed(2)).join(); n.dataset.x = Math.round(x * 10) / 10; n.dataset.y = Math.round(t * 10) / 10;
      if (on) { n.style.transform = `translate(${x}mm,${t}mm)`; any = true; }
      if (y && y.z && !c.z.th) { if (getComputedStyle(n).position === 'static') n.style.position = 'relative'; n.style.zIndex = 2 * y.z - (shape ? 1 : 0); }
      if (n.dataset.fp) drawFrame(c, n, key, zone, k, n.dataset.x, n.dataset.y);
      its.push({ n, name, key, shape, pages: onOf(c, key, item), mv: on, on: on || !!item || !!y && Object.keys(y).some(k => k !== 'z' && k !== 'tc') }); // الطبقة واللون لا يغيّران مكاناً ولا مقاساً
    }
    // الحراري: ما فرغ أعلى النطاق وأسفله لا يُطبع ورقاً أبيض
    if (any && c.z.th) {
      const rs = its.map(i => elRect(i.n)).concat([...zone.querySelectorAll('.pe-band,.e-cp')].map(n => n.getBoundingClientRect()));
      zone.style.marginTop = -Math.max(0, Math.min(...rs.map(r => r.top)) - b.top) + 'px'; zone.style.marginBottom = -Math.max(0, b.bottom - Math.max(...rs.map(r => r.bottom))) + 'px';
    }
    all.push(its);
  }
  for (const its of all) its.forEach((a, i) => its.slice(i + 1).forEach(b => {
    if (a.shape || b.shape) return; if (!a.on && !b.on || c.z.th && !a.mv && !b.mv) return; if (!a.mv && !b.mv && [a, b].some(e => e.key === 'logo') && [a, b].some(e => ['name', 'info'].includes(e.key))) return; // متجاوران في مكانهما الأصلي
    // بياض QR جزء منه: بدونه لا تقرؤه الكاميرا
    if (!hits(outRect(a.n, k), outRect(b.n, k), ([a, b].some(e => e.key === 'qr') && !c.z.th ? 1.5 : -.5) * k)) return; const m = `«${a.name}» و«${b.name}» متداخلان أو متلاصقان، حرّك أحدهما`;
    // واحد في الأولى وآخر في الأخيرة لا يلتقيان إلا في مستند من صفحة واحدة
    if ([a, b].some(e => e.pages === 'first') && [a, b].some(e => e.pages === 'last')) c.late.push(m); else c.warn('head', m);
  }));
}
/* عناصر المتن بعد توزيع الصفحات: المسحوب يُضاف إلى صفحاته في مكانه، ويُسجَّل لكل عنصر حدود حركته داخل المتن */
function placeBody(c, pages) {
  const its = itemsOf(c, 'body'), r1 = n => Math.round(n * 10) / 10; if (!its.length) return;
  const boxFill = d => { if (!d.classList.contains('fit')) return false; if (!fillBox(d)) c.warn('body', 'نص مضاف لا يتسع له مربعه، كبّر العرض أو الارتفاع'); return true; };
  pages.forEach((pg, n) => {
    const k = pg.getBoundingClientRect().width / c.z.w, bd = pg.querySelector('.pe-body'), b = bd.getBoundingClientRect();
    for (const i of its) {
      const v = c.s.pos[i.id]; let d = pg.querySelector(`[data-i="${i.id}"]`);
      if (v) {
        if (offPage(onOf(c, i.id, i), n, pages.length)) continue;
        d = el(itemHtml(c, i) || '<i></i>'); if (!d.dataset.i) continue; bd.appendChild(d); if (!isShape(i) && !boxFill(d)) autofit(d, () => d.getBoundingClientRect().height <= b.height + .5, 4, .5);
      }
      if (!d) continue; if (!v) boxFill(d);
      if (!c.z.th) markFrame(c, d, i.id); const a = outRect(d, k), x = (a.right - b.right) / k, y = (a.top - b.top) / k;
      // الإزاحة تُقاس من أعلى يمين المتن للعنصرين، ليبقى العنصر تحت الإصبع حين يخرج من الكلام
      const lim = [-(b.width - a.width) / k, 0, 0, (b.height - a.height) / k].map(r1); d.dataset.h = i.id; d.dataset.lim = lim.join(); d.dataset.g = [b.width - a.width, 0, a.width, a.height].map(v => +(v / k).toFixed(2)).join();
      if (v) { const t = [clamp(v[0], lim), clamp(v[1], lim.slice(2))]; d.style.transform = `translate(${t[0] - x}mm,${t[1] - y}mm)`; d.dataset.ox = x; d.dataset.oy = y; d.dataset.x = t[0]; d.dataset.y = t[1]; }
      else { d.dataset.ox = d.dataset.x = r1(x); d.dataset.oy = d.dataset.y = r1(y); }
      const lv = v && !c.z.th && (c.s.sty[i.id] || {}).z; if (lv) d.style.zIndex = 4 * lv + (isShape(i) ? 0 : 2);
      if (d.dataset.fp) drawFrame(c, d, i.id, bd, k, d.dataset.x, d.dataset.y);
    }
  });
}
function buildShell(c, host, copy, body) {
  const pg = el(`<div class="${pageCls(c)}" style="${esc(pageStyle(c, body))}">${headHtml(c)}<div class="pe-body"${zoneStyle(c, 'body')}>${logoWm(c)}<div class="pe-flow"></div></div>${footHtml(c, copy)}${c.wm ? `<div class="pe-wm"><span>${text(c, c.wm)}</span></div>` : ''}</div>`);
  host.appendChild(pg);
  const q = s => pg.querySelector(s), r = n => n.getBoundingClientRect();
  // خط العناصر ذات المربع قبل أن يصغّره ضيق مكانها الأصلي
  const own = {}; for (const { key, q: sel } of elements([])) { const y = c.s.sty[key], n = isText(key) && boxed(y) && q(sel); if (n) own[key] = key === 'title' || y.s ? parseFloat(getComputedStyle(n).fontSize) * .75 : 0; }
  const brand = q('.pe-brand'), org = q('.pe-org'), logo = q('.pe-logo');
  if (org) {
    const st = brand.classList.contains('stack');
    const f = autofit(org, () => r(org).height + (st && logo ? r(logo).height + 2 : 0) <= r(brand).height + .5 && org.scrollWidth <= org.clientWidth + 1, 5.5);
    if (!f.ok && !('name' in own) && !('info' in own)) c.warn('head', 'بيانات المنشأة أطول من مساحة الرأس');
  }
  const mid = q('.pe-mid') || el('<i></i>'), ti = q('.pe-title'), no = q('.pe-no'), page = r(pg), used = () => [...mid.children].reduce((a, n) => a + r(n).height, 0) + mid.children.length - 1;
  const maxMid = page.width * (c.z.w < 160 ? .42 : .46);
  if (no) autofit(no, () => r(no).width <= maxMid, 5.5);
  const tf = !ti ? { ok: true } : autofit(ti, () => r(ti).width <= maxMid && used() <= r(mid).height + .5, 8, .5);
  if (!tf.ok && !own.title) c.warn('head', 'عنوان المستند أطول من مساحة الرأس');
  const ft = q('.pe-foot');
  if (ft) {
    const tx = q('.pe-ftx'), pn = q('.pe-ftp');
    if (pn) { pn.textContent = pageLabel(c, 999, 9999); autofit(ft, () => contentRect(pn).width <= r(pn).width + .5, 6); }
    const one = tx.classList.contains('one'), lh = 1.12 * 96 / 72;
    const f = autofit(tx, () => {
      const cr = contentRect(tx), pt = parseFloat(getComputedStyle(tx).fontSize) * .75;
      return cr.height <= r(ft).height + .5 && (one ? tx.scrollWidth <= tx.clientWidth + .5 && cr.width <= r(tx).width + .5 : r(tx).height <= pt * lh * 2 + 1.5);
    }, 3, .25);
    if ('ftext' in own) { /* مربعه يحدد مكانه وخطه */ } else if (!f.ok) c.warn('foot', 'نص التذييل أطول من أن يتسع، اختصره');
    else if (f.pt < 6) c.warn('foot', `نص التذييل طويل، وصُغّر خطه إلى ${f.pt} نقطة`);
  }
  const wm = q('.pe-wm span'); if (wm) autofit(wm, () => wm.offsetWidth <= page.width * .85, 14, 2);
  const pn = q('.pe-ftp'); if (pn) pn.textContent = pageLabel(c, 99, 99); // عرض تقريبي لحدود الحركة
  moveEls(c, pg, [q('.pe-head'), q('.pe-foot')], own);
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
  const atoms = atomsOf(c, withItems(c, c.doc.blocks)), sg = (c.doc.blocks || []).find(b => b && b.type === 'signatures'), run = (body, bar) => {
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
  placeBody(c, pages); pickPages(c, pages); if (pages.length === 1) (c.late || []).forEach(m => c.warn('head', m));
  pages.forEach((p, i) => { const n = p.querySelector('.pe-ftp'); if (n) n.innerHTML = pageLabel(c, i + 1, pages.length); p.querySelectorAll('.pe-pgn').forEach(x => { x.innerHTML = pageLabel(c, i + 1, pages.length); }); p.remove(); });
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
    case 'item': return c.items.includes(b.item) ? itemHtml(c, b.item).replace('data-i=', `data-h="${b.item.id}" data-i=`) : '';
    case 'signatures': return signHtml(c, { ...b, items: b.items.slice(0, 1) });
    default: return '';
  }
}
function layoutThermal(c, host, copy) {
  const bl = c.doc.blocks || [], tot = b => b.type === 'totals' || b.type === 'amount', join = a => a.filter(Boolean).join(''), its = at => inFlow(c, at).map(b => thermalBlock(c, b)).join(''), flow = h => h ? `<div class="pe-flow">${h}</div>` : '';
  const top = [logoHtml(c), orgHtml(c), join([c.wm && `<div class="pe-band">${text(c, c.wm)}</div>`, `<div class="pe-mid">${titleHtml(c)}</div>`]), itemsHtml(c, 'head')];
  if (c.s.reverse) top.reverse();
  const hr = z => { const l = ruleOf(c, z, 'top'); return !l ? z === 'head' ? '<hr>' : '' : l.t ? `<hr style="${l.css}">` : ''; };
  const sec = [
    `<div class="pe-thh">${join(top)}</div>`,
    hr('head'), `<div class="pe-flow">${its('before')}${bl.filter(b => !tot(b) && b.type !== 'signatures').map(b => thermalBlock(c, b)).join('')}</div>`,
    `<div class="pe-flow">${bl.filter(tot).map(b => b.type === 'amount' ? amountHtml(c, b) : totalsHtml(c, b)).join('')}</div>`,
    flow(its('sign')), bl.filter(b => b.type === 'signatures').map(b => thermalBlock(c, b)).join(''), flow(its('after')),
    `<div class="pe-codes">${qrHtml(c, DOT)}${c.s.show.code ? `<div class="pe-code"${sx(c, 'code')}>${esc(c.code)}</div>` : ''}${barcodeHtml(c, DOT)}</div>`,
    c.s.show.footer && hr('foot'),
    c.s.show.footer || c.s.show.datetime ? `<div class="pe-thanks">${join([
      c.s.show.footer && c.s.show.ftext && c.g.thanks && `<div class="e-thx"${sx(c, 'thanks')}>${tv(c, c.g.thanks)}</div>`,
      c.s.show.footer && c.s.show.ftext && c.org.footerText && `<div class="e-ftx"${sx(c, 'ftext')}>${tv(c, c.org.footerText).replace(/\n/g, '<br>')}</div>`,
      c.s.show.footer && itemsHtml(c, 'foot'),
      c.s.show.datetime && `<div class="e-ftm"${sx(c, 'ftime')}>${text(c, c.L.printed)} ${date(c, c.now)} ${stampText(c)}</div>`,
      (copy || countText(c)) && `<div class="e-cp">${[copy && `<b>${text(c, copy)}</b>`, countText(c)].filter(Boolean).join(' · ')}</div>`])}</div>` : ''
  ].filter(h => h && !/^<div class="pe-(flow|codes)"><\/div>$/.test(h));
  if (c.s.reverse) sec.reverse();
  host.textContent = '';
  const pg = el(`<div class="${pageCls(c)} th" style="${esc(pageStyle(c))}">${sec.join('')}</div>`);
  host.appendChild(pg);
  const w = pg.clientWidth; if ([...pg.querySelectorAll('*')].some(n => n.scrollWidth > n.clientWidth + 2 && n.clientWidth && getComputedStyle(n).display !== 'inline')) c.warn('overflow', 'بعض المحتوى أعرض من الرول، صغّر خط المتن');
  pg.querySelectorAll('.pe-flow .pe-it.fit').forEach(fillBox);
  moveEls(c, pg, [...pg.querySelectorAll('.pe-thh,.pe-codes,.pe-thanks')]);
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
    const r = await Promise.all([400, 600, 700].map(w => D.fonts.load(`${w} 16px "${f}"`, 'عقد إيجار ABC 0123 ٠١٢٣')));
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
    const used = [...new Set([...Object.values(c.s.sty).map(y => y.f).filter(Boolean), c.s.headFont, c.s.bodyFont, ...(isPaged(c.size) ? [c.s.footFont] : [])])];
    for (const f of used.filter(n => !FONTS[n])) if (!await fileFont(f) && !installed(f)) { c.warn('fonts', `الخط «${f}» غير موجود على هذا الجهاز، فاستُعمل خط بديل`); used.push(FN[0]); }
    const okF = await loadFonts(used); if (!okF) c.warn('fonts', 'تعذّر تحميل الخطوط، فاستُعمل خط الجهاز');
    c.count = input.count || +c.doc.printCount || 1;
    const lg = safeImg(c.org.logo);
    const li = lg && await imgReady(lg); if (li) c.logoQ = clamp((li.naturalWidth || 1) / (li.naturalHeight || 1), [.4, 6]);
    if (lg && c.s.show.logo && isPaged(c.size) && logoBox(c).h < c.s.logo - .3 && ((c.s.sty.logo || {}).bw || !['square', 'rect'].includes(c.g.logoShape))) c.warn('logo', `ارتفاع الشعار صار ${Math.round(logoBox(c).h)} مم ليتسع في الرأس. زد «ارتفاع الرأس» ليكبر`);
    if (lg && c.s.show.logo) { if (c.z.th) c.logoSrc = await monoLogo(lg, c.s.logo); else if (!li) { c.s.show.logo = false; c.warn('logo', 'تعذّر تحميل الشعار'); } }
    if (lg && (c.s.sty.body || {}).wm && !li) delete c.s.sty.body.wm;
    // الصور المضافة: تُحمَّل قبل القياس لتُعرف نسبتها، ولا تتجاوز عرض الورقة ولا ارتفاع نطاقها
    for (const i of c.items.filter(x => x.kind === 'image' && x.src)) {
      const m = await imgReady(i.src); if (!m) { c.warn('logo', `تعذّر تحميل «${itemName(i)}»`); continue; }
      const q = (m.naturalWidth || 1) / (m.naturalHeight || 1), top = Math.min(zoneH(c, i.zone), c.z.th && i.zone !== 'body' ? 40 : 150), wide = c.z.w - 2 * c.z.mx, { s, bw } = c.s.sty[i.id] || {}; let h = Math.min(s || 10, top); if (!bw) h = Math.min(h, wide / q);
      // الصورة كاملة داخل العرض والارتفاع، بلا مط ولا قص
      c.imgs[i.id] = { w: +(bw ? Math.min(bw, wide) : h * q).toFixed(2), h: +h.toFixed(2), src: c.z.th ? await monoLogo(i.src, h) : i.src };
    }
    if (li) for (const i of c.items.filter(x => x.kind === 'logo' && !(c.s.sty[x.id] || {}).off)) {
      const y = c.s.sty[i.id] || {}, q = LOGO_R[c.g.logoShape] || c.logoQ || 1, h = Math.min(y.s || c.s.logo, zoneH(c, i.zone)), w = Math.min(y.bw || h * q, c.z.w - 2 * c.z.mx); c.imgs[i.id] = { w: +w.toFixed(2), h: +(y.bw ? h : w / q).toFixed(2), src: c.z.th ? await monoLogo(lg, h) : lg };
    }
    // توقيع من سجّل المستند: يمرره النظام في doc.userSign، وفي شاشة الإعدادات مثال مكانه
    const us = safeImg(c.doc.userSign), uo = us && await imgReady(us); if (us && !uo) c.warn('sign', 'تعذّر تحميل توقيع من سجّل المستند');
    c.userSign = uo && c.s.show.usign ? c.z.th ? await monoLogo(us, SIGN_H) : us : '';
    // المقاس الحقيقي بالمم كما حفظه صاحبه، والختم الشخصي بجانب التوقيع، وختم الحالة في خانته. لا أختام على الحراري: عرضه لا يكفي
    const mmOk = m => Array.isArray(m) && m[0] >= 8 && m[0] <= 80 && m[1] >= 8 && m[1] <= 60 ? [+m[0], +m[1]] : null;
    c.userSignMm = uo && !c.z.th && mmOk(c.doc.userSignMm);
    const stp = async (o, m) => { const src = o && !c.z.th && c.s.show.ustamp && safeImg(o.src); if (!src) return null; if (!await imgReady(src)) { c.warn('sign', 'تعذّر تحميل الختم'); return null; } return { src, mm: mmOk(o.mm) || m, date: o.date }; };
    c.userStamp = await stp(c.doc.userStamp, [30, 30]); c.stateStamp = c.wm && c.doc.status === 'void' ? null : await stp(c.doc.stateStamp, [40, 15]);
    c.signNeed = Math.max(c.userSign && c.userSignMm ? c.userSignMm[1] + 8.4 : 0, c.userStamp ? c.userStamp.mm[1] + 1 : 0, c.stateStamp ? c.stateStamp.mm[1] + 8.4 : 0);
    for (const i of c.items.filter(x => x.kind === 'sign' && !(c.s.sty[x.id] || {}).off)) {
      const src = uo ? us : c.sample && SAMPLE_SIGN; if (!src) continue; const o = uo || await imgReady(src); if (!o) continue;
      const y = c.s.sty[i.id] || {}, q = (o.naturalWidth || 1) / (o.naturalHeight || 1), h = Math.min(y.s || SIGN_H, zoneH(c, i.zone)), w = Math.min(y.bw || h * q, c.z.w - 2 * c.z.mx); c.imgs[i.id] = { w: +w.toFixed(2), h: +(y.bw ? h : w / q).toFixed(2), src: c.z.th ? await monoLogo(src, h) : src };
    }
    if (stampOn(c)) await Promise.all([c.org.stamp, c.org.signature].map(safeImg).filter(Boolean).map(imgReady));
    const one = copy => c.z.th ? layoutThermal(c, m.box, copy) : c.z.lb ? layoutLabel(c, m.box) : c.z.env ? layoutEnvelope(c, m.box) : layoutPaged(c, m.box, copy);
    const dual = c.g.dual && !c.z.lb && !c.z.env, duplex = c.g.duplex && isPaged(c.size), pages = one(dual ? c.g.copy1 : '');
    // الطباعة على وجهين: النسخة الثانية تبدأ على ورقة جديدة، لا على ظهر الأولى
    if (dual && duplex && pages.length % 2) pages.push(el(`<div class="print-page pe-blank-page" style="${esc(pageStyle(c))}"></div>`));
    if (dual) pages.push(...one(c.g.copy2));
    if (c.z.th) pages.forEach(p => { p.style.height = c.hMm + 'mm'; });
    m.box.textContent = '';
    return { pages, logoQ: c.logoQ, warnings: c.warnings, note: c.note || '', duplexHint: duplex ? `للطباعة على وجهين: اخترها من نافذة الطباعة مع القلب على الحافة ${c.z.land ? 'القصيرة' : 'الطويلة'}` : '', size: c.size, sizeName: c.z.n, widthMm: c.z.w, heightMm: c.z.h || c.hMm, copies: dual ? 2 : 1, twoUp: !!(dual && c.g.twoUp && !c.z.th && c.z.w === 210 && c.z.h === 148), code: c.code };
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
/* docs: عدة مستندات في طباعة واحدة، كل مستند بترقيم صفحاته وعدّاده. على الوجهين يبدأ كل مستند بورقة جديدة */
async function buildAll(input) {
  const ds = input.docs && input.docs.length ? input.docs : [input.doc], counts = ds.map(d => input.test ? 1 : nextCount(d)); let r;
  for (let i = 0; i < ds.length; i++) {
    const x = await build({ ...input, doc: ds[i], count: counts[i] }); if (!r) { r = x; continue; }
    if (r.duplexHint && r.pages.length % 2) r.pages.push(el(`<div class="print-page pe-blank-page" style="width:${r.widthMm}mm;height:${r.heightMm}mm"></div>`));
    r.pages.push(...x.pages); r.warnings.push(...x.warnings);
  }
  return { r, ds, counts };
}
/* ملف PDF من صور JPEG، صورة لكل صفحة بمقاسها بالمم. لا يحتاج مكتبة */
function pdfFile(pages) {
  const enc = new TextEncoder(), parts = [], offs = []; let at = 0;
  const put = x => { const b = typeof x === 'string' ? enc.encode(x) : x; parts.push(b); at += b.length; };
  const obj = (n, body, stream) => { offs[n] = at; put(`${n} 0 obj\n${body}\n`); if (stream) { put('stream\n'); put(stream); put('\nendstream\n'); } put('endobj\n'); };
  put('%PDF-1.4\n');
  obj(1, '<< /Type /Catalog /Pages 2 0 R >>');
  obj(2, `<< /Type /Pages /Count ${pages.length} /Kids [${pages.map((p, i) => `${3 + i * 3} 0 R`).join(' ')}] >>`);
  pages.forEach((p, i) => {
    const n = 3 + i * 3, w = +(p.wMm * 72 / 25.4).toFixed(2), h = +(p.hMm * 72 / 25.4).toFixed(2), draw = `q ${w} 0 0 ${h} 0 0 cm /I Do Q`;
    obj(n, `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${w} ${h}] /Resources << /XObject << /I ${n + 2} 0 R >> >> /Contents ${n + 1} 0 R >>`);
    obj(n + 1, `<< /Length ${draw.length} >>`, draw);
    obj(n + 2, `<< /Type /XObject /Subtype /Image /Width ${p.pw} /Height ${p.ph} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${p.jpg.length} >>`, p.jpg);
  });
  const xref = at, size = 3 + pages.length * 3;
  put(`xref\n0 ${size}\n0000000000 65535 f \n`);
  for (let n = 1; n < size; n++) put(String(offs[n]).padStart(10, '0') + ' 00000 n \n');
  put(`trailer\n<< /Size ${size} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF`);
  return new Blob(parts, { type: 'application/pdf' });
}
/* أداة الصورة لا ترى خطوط الصفحة، فتُضمَّن فيها بياناتها: خطوط Google المحمّلة والخطوط المرفوعة. بدونها يتداخل الكلام */
const fontData = {};
const b64 = buf => { const a = new Uint8Array(buf); let s = ''; for (let i = 0; i < a.length; i += 32768) s += W.String.fromCharCode.apply(null, a.subarray(i, i + 32768)); return W.btoa(s); };
async function fontCss() {
  let out = '';
  for (const href of new Set([...D.querySelectorAll('link[rel="stylesheet"][href^="https://fonts.googleapis.com/"]')].map(l => l.href))) {
    fontData[href] = fontData[href] || (async () => {
      let css = await (await W.fetch(href)).text();
      // العربي واللاتيني يكفيان
      const own = css.split('/* ').filter(x => /^(arabic|latin) \*\//.test(x)).map(x => '/* ' + x).join(''); if (own) css = own;
      for (const u of new Set([...css.matchAll(/url\((https:\/\/fonts\.gstatic\.com\/[^)]+)\)/g)].map(m => m[1]))) css = css.split(u).join('data:font/woff2;base64,' + b64(await (await W.fetch(u)).arrayBuffer()));
      return css;
    })().catch(e => { delete fontData[href]; throw e; });
    out += await fontData[href];
  }
  for (const [n, f] of Object.entries(files)) for (const w of [400, 700]) if (f[w]) out += `@font-face{font-family:'${n}';font-weight:${w};src:url(data:font/ttf;base64,${b64(f[w])})}`;
  return out;
}
/* نفس صفحات الطباعة ملف PDF للمشاركة، ولا يمس الطباعة. يحتاج مكتبة modern-screenshot محمّلة في الصفحة */
async function pdf(input) {
  const shot = W.modernScreenshot; if (!shot) throw new Error('لم تُحمَّل أداة إنشاء الملف');
  const { r, ds, counts } = await buildAll({ ...input, target: 'digital' });
  const h = D.createElement('div'); h.setAttribute('aria-hidden', 'true'); h.style.cssText = 'position:fixed;top:0;left:-20000px;width:3000px;pointer-events:none;z-index:-1';
  const s = shadow(h), pages = []; D.body.appendChild(h);
  try {
    await s.ready; s.box.append(...r.pages);
    await Promise.all([...s.box.querySelectorAll('img')].map(i => i.decode ? i.decode().catch(() => {}) : 0));
    const list = r.pages.filter(p => !p.classList.contains('pe-blank-page')), cssText = await fontCss();
    // الكشف الطويل بدقة أقل قليلاً حتى يبقى الملف صالحاً للإرسال
    const long = list.length > 4, opts = { scale: long ? 1.6 : 2.2, backgroundColor: '#fff', font: { cssText }, style: { margin: '0', boxShadow: 'none', transform: 'none' } };
    for (const el of list) {
      if (input.onProgress) input.onProgress(pages.length + 1, list.length);
      // Safari يرسم الصور المضمّنة من المحاولة الثانية
      if (/^((?!chrome|android).)*safari/i.test(W.navigator.userAgent)) await shot.domToCanvas(el, opts);
      const cv = await shot.domToCanvas(el, opts);
      const bin = W.atob(cv.toDataURL('image/jpeg', long ? .8 : .92).split(',')[1]), jpg = new Uint8Array(bin.length); for (let k = 0; k < bin.length; k++) jpg[k] = bin.charCodeAt(k);
      pages.push({ jpg, pw: cv.width, ph: cv.height, wMm: el.offsetWidth * 25.4 / 96, hMm: el.offsetHeight * 25.4 / 96 });
    }
  } finally { h.remove(); }
  ds.forEach((d, k) => saveCount(d, counts[k])); if (input.onPrint) input.onPrint({ count: counts[0], code: r.code, pages: pages.length });
  return { blob: pdfFile(pages), pages: pages.length, warnings: r.warnings };
}
/* target: 'paper' للورق، 'digital' لنسخة PDF (يظهر فيها الختم والتوقيع الرقميان) */
async function print(input) {
  const { r, ds, counts } = await buildAll(input), doc = ds[0], count = counts[0];
  const ov = r.warnings.filter(w => w.code === 'overflow');
  if (ov.length && !(input.onWarning ? await input.onWarning(ov) : await ask(ov.map(w => w.msg).join('، ')))) return { ...r, printed: false };
  if (cleanup) cleanup();
  const h = D.createElement('div'); h.id = 'pe-print-host'; const s = shadow(h), st = D.createElement('style');
  st.textContent = `@page{size:${r.widthMm}mm ${r.twoUp ? 297 : r.heightMm}mm;margin:0}
@media screen{#pe-print-host{display:none!important}}
@media print{html,body{display:block!important;margin:0!important;padding:0!important;border:0!important;background:#fff!important;width:auto!important;height:auto!important;min-height:0!important;max-height:none!important;overflow:visible!important;position:static!important;transform:none!important}
body>*:not(#pe-print-host){display:none!important}#pe-print-host{display:block!important}}`;
  D.body.appendChild(h); await s.ready; s.box.append(...r.pages); D.head.appendChild(st);
  // نسختان على ورقة A4: كل ورقة صفحتان A5 عرضي، بينهما خط قص
  if (r.twoUp) s.box.append(el('<style>@media print{.print-page{break-after:auto!important;page-break-after:auto!important}.print-page:nth-of-type(2n){break-after:page!important;page-break-after:always!important}.print-page:last-of-type{break-after:auto!important;page-break-after:auto!important}.print-page:nth-of-type(odd){border-bottom:.2mm dashed #888}}</style>'));
  await Promise.all([...s.box.querySelectorAll('img')].map(i => i.decode ? i.decode().catch(() => {}) : 0));
  const title = D.title; if (doc.number) D.title = `${doc.title || ''} ${String(doc.number).replace(/[\\/:*?"<>|]/g, '-')}`.trim();
  cleanup = () => { cleanup = null; h.remove(); st.remove(); D.title = title; W.removeEventListener('afterprint', late); };
  // بعض متصفحات الهاتف تعود قبل إغلاق نافذة الطباعة، فلا تُزال الصفحات فوراً
  const late = () => setTimeout(() => cleanup && cleanup(), 1500);
  W.addEventListener('afterprint', late);
  if (!input.test) { ds.forEach((d, k) => saveCount(d, counts[k])); if (input.onPrint) input.onPrint({ count, code: r.code, pages: r.pages.length }); }
  W.print();
  return { ...r, printed: true, count };
}

/* ===== 11) الأمثلة والقوالب الجاهزة ===== */
const SAMPLE_LOGO = 'data:image/svg+xml,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 64 64"><rect width="64" height="64" rx="6" fill="#1B2733"/><path d="M12 54V26l14-10 14 10v28M40 54V34h12v20M8 54h48" fill="none" stroke="#D4AF37" stroke-width="3.5"/><path d="M20 30h4v5h-4zM29 30h4v5h-4zM20 40h4v5h-4zM29 40h4v5h-4z" fill="#D4AF37"/></svg>');
const SAMPLE_STAMP = 'data:image/svg+xml,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="300" height="300" viewBox="0 0 100 100"><g fill="none" stroke="#1F3F8F"><circle cx="50" cy="50" r="46" stroke-width="3"/><circle cx="50" cy="50" r="38" stroke-width="1.2"/></g><text x="50" y="47" text-anchor="middle" font-family="Tahoma,Arial" font-size="13" font-weight="700" fill="#1F3F8F">ختم تجريبي</text><text x="50" y="63" text-anchor="middle" font-family="Tahoma,Arial" font-size="10" fill="#1F3F8F">للمعاينة فقط</text></svg>');
const SAMPLE_SIGN = 'data:image/svg+xml,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="300" height="300" viewBox="0 0 100 100"><path d="M10 58c12-30 20-34 20-14s-8 24 2 12 14-24 18-12-4 18 6 8 10-14 14-6 6 8 20-2" fill="none" stroke="#1F3F8F" stroke-width="2.4" stroke-linecap="round"/></svg>');
const sampleOrg = () => ({ name: 'شركة المثال للإدارة', sub: 'إدارة أملاك الغير وخدماتها', reg: '000000', tax: '300000000000003', currency: { code: 'KWD', label: 'د.ك', decimals: 3 }, taxName: 'ضريبة القيمة المضافة', taxRate: 5, verifyUrl: 'https://example.com/v/', footerText: 'العنوان: شارع المثال، مبنى 10 · الهاتف: 00000000\nالبريد: info@example.com', logo: SAMPLE_LOGO, stamp: SAMPLE_STAMP, signature: SAMPLE_SIGN });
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
/* أشكال الرأس: كل جهة صفوف من أعلى لأسفل، وعناصر الصف من اليمين لليسار. ما لم يُذكر يُخفى */
const HEADS = {
  base: { n: 'الأصلي' },
  mid: { n: 'الشعار في الوسط', right: [['name'], ['info']], center: [['logo'], ['title'], ['num', 'date']], left: [['qr'], ['code']] },
  flip: { n: 'معكوس', right: [['qr'], ['code']], center: [['title'], ['num', 'date'], ['barcode']], left: [['name', 'logo'], ['info']] },
  dark: { n: 'خلفية ملونة', bg: true },
  lite: { n: 'بسيط', right: [['logo', 'name']], left: [['title'], ['num'], ['date']] }
};
/* اقتراحات «ترتيب تلقائي». كل عمود عناصر فوق بعضها، و[..] صف جنب بعض. extra العناصر المضافة. ما لا يظهر في الرأس أو التذييل يُحذف من الاقتراح */
const AUTO = {
  head: [
    { right: [['logo', { col: ['name', 'info'] }]], center: ['title', ['num', 'date'], 'barcode', 'extra'], left: ['qr', 'code'] },
    { right: ['name', 'info'], center: ['logo', 'title', ['num', 'date']], left: ['qr', 'code', 'barcode', 'extra'] },
    { right: ['title', 'num', 'date', 'extra'], center: ['logo', 'name', 'info'], left: ['qr', 'code', 'barcode'] },
    { right: ['qr', 'code'], center: ['title', ['num', 'date'], 'barcode', 'extra'], left: [[{ col: ['name', 'info'] }, 'logo']] },
    { right: ['logo', 'name', 'info'], center: ['title', 'num', 'date', 'extra'], left: ['qr', 'code', 'barcode'] },
    { right: [['logo', { col: ['name', 'info'] }]], center: ['extra'], left: [[{ col: ['title', 'num', 'date', 'barcode'] }, { col: ['qr', 'code'] }]] }
  ],
  foot: [
    { right: ['ftext'], center: [['extra']], left: ['ftime', 'fpage'] },
    { right: ['ftext', 'ftime'], center: [['extra']], left: ['fpage'] },
    { right: ['ftext'], center: ['ftime'], left: [['extra', 'fpage']] },
    { right: [['extra']], center: ['ftext', 'ftime'], left: ['fpage'] },
    { right: ['fpage'], center: ['ftext', 'ftime'], left: [['extra']] },
    { right: [['extra']], center: ['ftext'], left: ['ftime', 'fpage'] }
  ],
  // عناصر المتن سطور بين الكلام فلا تغطيه: [موضع النصوص، محاذاتها، موضع الصور والرموز، محاذاتها]
  body: [['before', 'right', 'after', 'center'], ['after', 'right', 'after', 'right'], ['after', 'center', 'after', 'center'], ['before', 'center', 'after', 'right'], ['sign', 'right', 'after', 'left'], ['after', 'left', 'after', 'left']]
};
function applyPreset(prefs, key) { const p = normalize(prefs); if (PRESETS[key]) PRESETS[key].fn(p); return p; }

/* ===== 12) صفحة الإعدادات والمعاينة الحية ===== */
const TABS = [['A4', 'A4', ['A4', 'A4L']], ['A5', 'A5', ['A5', 'A5L']], ['TH', 'الحراري', ['T80', 'T58']], ['EX', 'مقاسات إضافية', ['LT', 'LTL', 'A3', 'A3L', 'LB50', 'LB40', 'DL']]];
const SAMPLE_FOR = { A4: 'lease', A4L: 'statement', A5: 'receipt', A5L: 'receipt', T80: 'order', T58: 'order', LT: 'invoice', LTL: 'statement', A3: 'statement', A3L: 'statement', LB50: 'label', LB40: 'label', DL: 'envelope' };
const DIMS = { hd: ['ارتفاع الرأس', .5], ft: ['ارتفاع التذييل', .5], logo: ['ارتفاع الشعار', .5], qr: ['مقاس QR', .5], bcW: ['عرض الباركود', 1], bcH: ['ارتفاع الباركود', .5] };
/* opts: { prefs, org, samples, storageKey, theme, onSave({prefs, org}), onChange,
 *   types: ['lease', ...]  أنواع المستندات التي يستعملها النظام، فيختفي غيرها ومقاساته
 *   vars: { 'اسم المستخدم': 'قيمة للمعاينة' }  بيانات تلقائية يعرفها النظام، تظهر في «إدراج بيان تلقائي»
 *   noFoot: true           يخفي شريط الأزرار، ويشغّلها النظام من شريطه بـ action('save' | 'test' | 'export' | 'import' | 'copypos' | 'reset' | 'more') } */
function mountSettings(target, opts) {
  opts = opts || {}; const key = opts.storageKey || 'print-engine-settings', s = shadow(target);
  let saved = null; try { saved = JSON.parse(W.localStorage.getItem(key)); } catch (e) { /* محفوظات تالفة: نبدأ بالافتراضي */ }
  let prefs = normalize(opts.prefs || saved && saved.prefs), org = { ...sampleOrg(), ...(opts.org || saved && saved.org || {}) };
  const types = Object.keys(DOC_TYPES).filter(k => !opts.types || opts.types.includes(k)), docs = Object.fromEntries(Object.entries({ ...samples(), ...(opts.samples || {}) }).filter(([k, d]) => types.includes(d.type || k)));
  const tabs = TABS.map(([k, n, z]) => [k, n, z.filter(x => !(SIZES[x].lb && !types.includes('label') || SIZES[x].env && !types.includes('envelope')))]);
  const sampleFor = z => docs[SAMPLE_FOR[z]] ? SAMPLE_FOR[z] : docs.receipt && SIZES[z].th ? 'receipt' : Object.keys(docs)[0];
  const st = { al: false, more: [], tab: 'A4', size: 'A4', doc: sampleFor('A4'), zoom: 'fit', target: 'paper', last: null, sel: '', pg: 0, add: false, late: false, pt: 'el', gsub: 'pre', closed: {} };
  // المقاسات صف أعلى اللوحة، واللوحة ثلاثة تبويبات: العناصر، الصفحة، كل المقاسات (st.tab = 'GN')
  const tabOf = z => (tabs.find(t => t[2].includes(z)) || tabs[0])[0], isUi2 = z => isPaged(z) || !!SIZES[z].th;
  s.box.style.height = '100%';
  s.box.innerHTML = `<div class="pe-ui tabbed${opts.noFoot ? ' nofoot' : ''}" data-theme="${opts.theme === 'dark' ? 'dark' : 'light'}"><div class="ui-tabs" role="tablist">${tabs.map(([k, n]) => `<button type="button" role="tab" data-tab="${k}">${n}</button>`).join('')}</div>
<div class="ui-set"></div><div class="ui-win" role="dialog" hidden></div>
<div class="ui-pv"><div class="ui-bar"><select data-pv="doc" aria-label="المستند في المعاينة">${Object.keys(docs).map(k => `<option value="${esc(k)}">${esc(docs[k].title)}</option>`).join('')}</select><div class="ui-zoom">${[['50', '50%'], ['75', '75%'], ['100', '100%'], ['fit', 'ملاءمة']].map(([k, n]) => `<button type="button" class="pe-btn${k === 'fit' ? ' fit' : ''}" data-zoom="${k}"${k === 'fit' ? ' title="ملاءمة الشاشة"' : ''}>${n}</button>`).join('')}</div><div class="ui-un"><button type="button" class="pe-btn ic" data-a="undo" disabled title="تراجع عن آخر تعديل (Ctrl+Z)" aria-label="تراجع عن آخر تعديل (Ctrl+Z)"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l-5 5 5 5M4 11h11a5 5 0 0 1 0 10h-3"/></svg></button><button type="button" class="pe-btn ic" data-a="redo" disabled title="إعادة ما تراجعت عنه (Ctrl+Y)" aria-label="إعادة ما تراجعت عنه (Ctrl+Y)"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 6l5 5-5 5M20 11H9a5 5 0 0 0 0 10h3"/></svg></button></div><span class="ui-info"></span><div class="ui-notes"><div class="ui-dirty" role="status" hidden><i></i><span>تعديلات لم تُحفظ</span></div><div class="ui-msg" role="status"></div></div></div><div class="ui-warn" hidden></div><div class="ui-stage"></div></div>
<div class="ui-foot"><button type="button" class="pe-btn pri" data-a="save">حفظ</button><button type="button" class="pe-btn w150 gold" data-a="test" title="يطبع المستند الظاهر في المعاينة">طباعة صفحة اختبار</button><div class="ui-ex"><button type="button" class="pe-btn w150" data-a="export" title="ملف JSON لنقل التنسيق إلى نظام آخر">تصدير الإعدادات</button><button type="button" class="pe-btn w150" data-a="import">استيراد الإعدادات</button><button type="button" class="pe-btn w150" data-a="copypos" title="ينسخ ترتيب هذا المقاس إلى باقي المقاسات">نسخ الترتيب</button><button type="button" class="pe-btn w150 red" data-a="reset" title="استعادة الإعدادات الافتراضية">استعادة الافتراضي</button></div><button type="button" class="pe-btn w70 ui-more" data-a="more">المزيد</button><input type="file" accept="application/json,.json" data-file="prefs" hidden></div></div>`;
  const ui = s.box.firstElementChild, $ = q => ui.querySelector(q), set = $('.ui-set'), stage = $('.ui-stage'), msgEl = $('.ui-msg');
  // رسالة التعديلات تبقى ظاهرة حتى الحفظ، وباقي الرسائل تختفي وحدها
  const unsaved = on => { $('.ui-dirty').hidden = !on; };
  let msgT; const msg = (t, cls) => { clearTimeout(msgT); msgEl.className = 'ui-msg ' + (cls || '') + (t.length < 25 ? ' sm' : ''); msgEl.innerHTML = t ? `<i></i><span>${esc(t)}</span>` : ''; if (t) msgT = setTimeout(() => { msgEl.innerHTML = ''; }, 5000); };

  /* عناصر التحكم. path مثل general.digits أو sizes.A4.hd أو org.name */
  const get = p => p.split('.').reduce((o, k) => o && o[k], { ...prefs, org }), put = (p, v) => { const a = p.split('.'), k = a.pop(), o = a.reduce((o, x) => o[x] || (o[x] = {}), { general: prefs.general, sizes: prefs.sizes, docTypes: prefs.docTypes, items: prefs.items, org }); if (v === '' && /\.sty\./.test(p)) delete o[k]; else o[k] = v; };
  const val0 = (p, d) => { const v = get(p); return v === undefined ? d : v; };
  const tip = t => t ? `<button type="button" class="ui-i" data-tip="${esc(t)}" aria-label="شرح">i</button>` : '';
  const cSel = (p, n, o, t, d) => `<div class="ui-c"><span class="lb">${n}${tip(t)}</span><select data-p="${p}" aria-label="${esc(n)}">${o.map(([v, l]) => `<option value="${esc(v)}"${String(val0(p, d)) === String(v) ? ' selected' : ''}>${esc(l)}</option>`).join('')}</select></div>`;
  const cRng = (p, n, r, step, u, t, d) => r[0] === r[1] ? '' : `<div class="ui-c"><span class="lb">${n} (${u})${tip(t)}</span><div class="ui-rg"><input type="range" data-p="${p}" data-n="1" min="${r[0]}" max="${r[1]}" step="${step}" value="${val0(p, d)}" aria-label="${esc(n)}"><input type="number" data-p="${p}" data-n="1" min="${r[0]}" max="${r[1]}" step="${step}" value="${val0(p, d)}" aria-label="${esc(n)} رقماً"></div></div>`;
  const cSw = (p, n, t) => `<label class="ui-sw"><span>${n} ${tip(t)}</span><input type="checkbox" role="switch" data-p="${p}"${get(p) ? ' checked' : ''}></label>`;
  const cTxt = (p, n, t, full) => `<div class="ui-c${full ? ' full' : ''}"><span class="lb">${n}${tip(t)}</span><input type="text" data-p="${p}" value="${esc(get(p))}" aria-label="${esc(n)}"></div>`;
  const cArea = (p, n, t) => `<div class="ui-c full"><span class="lb">${n}${tip(t)}</span><textarea data-p="${p}" aria-label="${esc(n)}">${esc(get(p))}</textarea></div>`;
  const varNames = [...Object.keys(VARS), ...Object.keys(opts.vars || {})];
  const cVar = p => `<div class="ui-c full"><select data-var="${p}" aria-label="إدراج بيان تلقائي"><option value="">+ إدراج بيان تلقائي داخل النص</option><optgroup label="داخل النص">${varNames.map(n => `<option>${esc(n)}</option>`).join('')}</optgroup><optgroup label="عنصر مستقل بجانبه">${Object.keys(GFX).map(k => `<option value="@${k}">${ITEM_KINDS[k]}</option>`).join('')}</optgroup></select></div>`;
  const cCol = (p, n, d) => `<div class="ui-c"><span class="lb">${n}</span><input type="color" data-p="${p}" value="${esc(val0(p, d))}" aria-label="${esc(n)}"></div>`;
  const cImg = (k, n, hint) => `<div class="ui-c full"><span class="lb">${n}</span><div class="ui-up">${safeImg(org[k]) ? `<img class="th" src="${esc(safeImg(org[k]))}" alt="">` : ''}<button type="button" class="pe-btn" data-up="${k}">رفع صورة</button>${org[k] ? `<button type="button" class="pe-btn w70" data-rm="${k}">إزالة</button>` : ''}<span class="hint">${hint}</span><input type="file" accept="image/png,image/jpeg,image/webp,image/svg+xml" data-file="${k}" hidden></div></div>`;
  const sec = (n, h, t) => `<section class="ui-sec"><h3>${n}${tip(t)}</h3>${h}</section>`, grid = h => `<div class="ui-grid">${h}</div>`;
  const WEIGHTS = [[400, 'عادي 400'], [500, 'متوسط 500'], [600, 'شبه عريض 600'], [700, 'عريض 700']];

  /* عناصر الصفحة: قائمة واحدة، وتحتها كل ما يخص العنصر المختار */
  const els = () => elements(prefs.items), elOf = key => els().find(e => e.key === key), item = () => prefs.items.find(i => i.id === st.sel);
  const shown = (e, z) => (!ZONES[e.zone][2] || z.show[ZONES[e.zone][2]]) && (e.item ? !(z.sty[e.key] || {}).off : e.key === 'info' ? z.show.sub || z.show.reg || z.show.tax : z.show[e.show]);
  const movedTo = (k, z) => prefs.items.find(i => i.of === k && !(z.sty[i.id] || {}).off);
  /* نص يساوي العنصر الأصلي، ليُطبع في مكان آخر */
  const asText = (k, z) => ({ title: '{عنوان المستند}', num: 'الرقم: {رقم المستند}', name: '{اسم الشركة}', code: '{كود التحقق}', ftime: 'طُبع {تاريخ الطباعة} {وقت الطباعة}', fpage: '{رقم الصفحة}',
    ftext: SIZES[st.size].th ? '{عبارة الشكر}\n{نص التذييل}' : '{نص التذييل}', info: [z.show.sub && '{وصف الشركة}', z.show.reg && (org.regLabel || LABELS.reg) + ': {السجل التجاري}', z.show.tax && (org.taxNoLabel || LABELS.tax) + ': {الرقم الضريبي}'].filter(Boolean).join('\n') || '{وصف الشركة}' })[k];
  const asItem = (k, z) => GFX[k] ? { kind: k } : k === 'date' ? { kind: 'date', text: LABELS.date, cal: prefs.general.dateCal } : { kind: 'text', text: asText(k, z) };
  const BASE = sz => { const n = SIZES[st.size].land ? 7.5 : 8.5; return { title: sz.headSize, num: n, date: n, name: 13, info: 9, code: 8, ftext: sz.footSize, ftime: sz.footSize, fpage: sz.footSize, thanks: sz.bodySize }; }, BASE_W = { num: 600, date: 600, name: 700, code: 700 };
  const styOf = (k, z) => GFX[k] ? {} : { s: BASE(z)[k], w: k === 'title' ? z.headWeight : BASE_W[k] || 400, ...z.sty[k] };
  const nextId = () => 'x' + (Math.max(0, ...prefs.items.map(i => +i.id.slice(1))) + 1);
  /* الرمز لا يُقص: يرتفع نطاقه بقدر ما يحتاج */
  const makeRoom = (kind, z, y) => { const key = z === 'foot' ? 'ft' : 'hd', sz = prefs.sizes[st.size], L = SIZES[st.size].lim[key], need = { qr: (y.s || sz.qr) + 3, barcode: y.s || sz.bcH, logo: Math.min(y.s || sz.logo, 14), sign: y.s || SIGN_H }[kind]; if (L && z !== 'body' && need) sz[key] = clamp(Math.max(sz[key], Math.ceil((need + 1) * 2) / 2), L); };
  /* نقل عنصر إلى نطاق آخر في هذا المقاس وحده. الرجوع إلى نطاقه الأول يعيد العنصر الأصلي نفسه */
  function place(to) {
    const sz = prefs.sizes[st.size], it = item(), of = it ? it.of : st.sel, all = Object.entries(prefs.sizes), flags = of === 'info' ? ['sub', 'reg', 'tax'] : [ELS[of][3]]; let sel = of;
    const y = it ? { ...sz.sty[it.id] } : styOf(of, sz), o = it ? { kind: it.kind, ...(it.text !== undefined && { text: it.text, color: it.color }), ...(it.cal && { cal: it.cal }) } : asItem(of, sz); delete y.off;
    let t = to !== ELS[of][2] && prefs.items.find(i => i.of === of && i.zone === to && i !== it && i.text === o.text && i.cal === o.cal);
    if (to !== ELS[of][2] && !t && prefs.items.length >= MAX_ITEMS) return msg(`الحد الأعلى ${MAX_ITEMS} عنصراً مضافاً`, 'err');
    if (it) { sz.sty[it.id] = { off: true }; delete sz.pos[it.id]; }
    if (to === ELS[of][2]) { delete sz.pos[of]; const back = of === 'info' && it.text ? flags.filter((k, i) => it.text.includes(['{وصف الشركة}', '{السجل التجاري}', '{الرقم الضريبي}'][i])) : flags; (back.length ? back : flags).forEach(k => { sz.show[k] = true; }); }
    else {
      if (!t) { t = { id: nextId(), of, zone: to, color: '#111111', align: to === 'body' ? 'right' : 'center', ...(to === 'body' && { at: 'after', on: 'all' }), ...o }; prefs.items.push(t); all.forEach(([, z]) => { if (z !== sz) z.sty[t.id] = { off: true }; }); }
      sz.sty[t.id] = y; delete sz.pos[t.id]; flags.forEach(k => { sz.show[k] = false; }); makeRoom(o.kind, to, y); sel = t.id;
    }
    if (ZONES[to][2]) sz.show[ZONES[to][2]] = true;
    const gone = prefs.items.filter(i => i.of && all.every(([, z]) => (z.sty[i.id] || {}).off)); prefs.items = prefs.items.filter(i => !gone.includes(i)); gone.forEach(i => all.forEach(([, z]) => { delete z.sty[i.id]; delete z.pos[i.id]; }));
    prefs = normalize(prefs); select(sel); changed();
  }
  function addCopy(k) { if (prefs.items.length >= MAX_ITEMS) return msg(`الحد الأعلى ${MAX_ITEMS} عنصراً مضافاً`, 'err'); const sz = prefs.sizes[st.size], y = styOf(k, sz); makeRoom(k, ZONES[st.addZone] ? st.addZone : 'head', y); addItem(asItem(k, sz), y); }
  const SHARED = 'النص والصورة لكل المقاسات. المكان والحجم والخط لهذا المقاس وحده.';
  const logoW = sz => Math.round(sz.logo * (LOGO_R[prefs.general.logoShape] || st.q || 1) * 2) / 2;
  const cLine = (Y, key) => { const th = SIZES[st.size].th, v = get(Y + 'line') || '', def = th ? key === 'head' ? 'dashed' : 'none' : 'thin', k = v || def, d = v ? LINES[k][1] : key === 'foot' && !th ? .5 : .75; return cSel(Y + 'line', 'خط الفاصل', [['', LINES[def][0]], ...Object.keys(LINES).filter(x => x !== def).map(x => [x, LINES[x][0]])], '', '') + (k === 'none' ? '' : cRng(Y + 'lw', 'سماكة الخط', STY.lw, .25, 'pt', 'في «عريض ورفيع» هي سماكة العريض، والرفيع ربعها', d) + (th ? '' : `<div class="ui-c"><span class="lb">لون الخط</span><div class="ui-up"><input type="color" data-p="${Y}lc" value="${esc(val0(Y + 'lc', prefs.general.accent))}" aria-label="لون الخط">${get(Y + 'lc') ? '<button type="button" class="pe-btn w70" data-a="nolc">إزالة</button>' : ''}</div></div>`)); };
  const cBg = (Y, n = 'لون الخلفية') => `<div class="ui-c"><span class="lb">${n}</span><div class="ui-up"><input type="color" data-p="${Y}bg" value="${esc(val0(Y + 'bg', '#ffffff'))}" aria-label="${n}">${get(Y + 'bg') ? '<button type="button" class="pe-btn w70" data-a="nobg">إزالة</button>' : ''}</div></div>`;
  const ALIGN = [['right', 'يمين'], ['center', 'وسط'], ['left', 'يسار']];
  const PLACE = [['head', 'الرأس'], ['body', 'المتن'], ['foot', 'التذييل']];
  const headIcon = k => { const r = (x, y, w, h) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="1"/>`; return `<svg viewBox="0 0 64 22" aria-hidden="true"${k === 'dark' ? ' class="dk"' : ''}>${{ base: r(52, 4, 10, 12) + r(38, 5, 12, 3) + r(40, 10, 10, 2) + r(24, 4, 12, 4) + r(22, 11, 16, 6) + r(2, 3, 13, 13), mid: r(46, 5, 16, 3) + r(50, 10, 12, 2) + r(27, 2, 10, 9) + r(24, 13, 16, 3) + r(26, 18, 12, 2) + r(2, 3, 13, 13), flip: r(2, 4, 10, 12) + r(14, 5, 12, 3) + r(14, 10, 10, 2) + r(28, 4, 12, 4) + r(26, 11, 16, 6) + r(49, 3, 13, 13), dark: r(52, 4, 10, 12) + r(38, 5, 12, 3) + r(40, 10, 10, 2) + r(24, 4, 12, 4) + r(22, 11, 16, 6) + r(2, 3, 13, 13), lite: r(52, 4, 10, 12) + r(36, 8, 14, 4) + r(2, 4, 18, 4) + r(2, 10, 12, 2) + r(2, 14, 10, 2) }[k]}</svg>`; };
  /* المحاذاة: المرجع أول عنصر اختير، وإن كان واحداً فالمرجع حدود مكانه */
  function alPanel() {
    const a = all(), row = (n, l) => `<div class="ui-al"><span>${n}</span>${l.map(([k, t, off]) => `<button type="button" class="pe-btn w70" data-al="${k}"${off ? ' disabled' : ''}>${t}</button>`).join('')}</div>`;
    const checks = `<div class="ui-cks">${PLACE.map(([v, n]) => { const l = listed(SIZES[st.size], prefs.sizes[st.size]).filter(e => e.zone === v && shown(e, prefs.sizes[st.size])); return l.length ? `<h4>${n}</h4>` + l.map(e => `<label><input type="checkbox" data-alk="${esc(e.key)}"${a.includes(e.key) ? ' checked' : ''}><span>${esc(e.name)}${a.length > 1 && a[0] === e.key ? ' <b>(المرجع)</b>' : ''}</span></label>`).join('') : ''; }).join('')}</div>`;
    if (!a.length) return '<p class="ui-n">علّم العناصر هنا أو اضغطها في المعاينة. الأول هو المرجع.</p>' + checks;
    return checks + `${a.length > 1 ? '' : '<p class="ui-n">اختر عنصراً آخر، أو حاذه مع حدود مكانه</p>'}`
      + arrowsRow(true) + row('تحت بعض', [['r', 'يمين'], ['cx', 'وسط'], ['l', 'يسار']]) + row('جنب بعض', [['t', 'أعلى'], ['cy', 'وسط'], ['b', 'أسفل']]) + row('مسافات متساوية', [['dx', 'أفقي', a.length < 3], ['dy', 'رأسي', a.length < 3]]);
  }
  const arrowsRow = grp => `<div class="ui-hd">${[['1,0', 'يمين', 'M9 5l7 7-7 7'], ['0,-1', 'أعلى', 'M5 15l7-7 7 7'], ['0,1', 'أسفل', 'M5 9l7 7 7-7'], ['-1,0', 'يسار', 'M15 5l-7 7 7 7']].map(([v, n, d]) => `<button type="button" class="pe-btn ar" data-mv="${v}" title="${n} 1 مم" aria-label="تحريك إلى ${n}"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="${d}"/></svg></button>`).join('')}<button type="button" class="pe-btn w70" data-a="posone" title="${grp ? 'يرجع العناصر المختارة إلى مكانها الأصلي' : 'يرجع هذا العنصر إلى مكانه الأصلي'}">إرجاع</button></div>`;
  /* مقاس العنصر كما هو في المعاينة، لتبدأ منه خانات العرض والارتفاع */
  const cFrame = Y => { const on = get(Y + 'fs'); return cSel(Y + 'fs', 'إطار حول العنصر', [['', 'بدون'], ...STROKES], 'يُرسم على مقاس العنصر ويتحرك معه', '') + (on ? cRng(Y + 'fw', 'سماكة الإطار', FRAME_R.fw, .25, 'pt', '', .75) + cRng(Y + 'fp', 'المسافة حول العنصر', [st.sel === 'qr' ? 1.5 : 0, FRAME_R.fp[1]], .5, 'مم', '', st.sel === 'qr' ? 1.5 : 1) + cRng(Y + 'fr', 'استدارة الزوايا', FRAME_R.fr, .5, 'مم', '', 0) + cCol(Y + 'fc', 'لون الإطار', '#111111') : ''); };
  const natural = key => { const w = pages()[0], n = w && find(w, key), g = n && n.dataset.g ? n.dataset.g.split(',').map(Number) : [0, 0, 30, 6]; return [g[2], g[3]].map(v => Math.ceil((v - 2 * (n && +n.dataset.fp || 0)) * 2) / 2); };
  /* لون الخط: لهذا المقاس، وزر ينقله إلى باقي مقاسات الورق */
  const cTc = (Y, d) => `<div class="ui-c full"><span class="lb">لون الخط</span><div class="ui-up"><input type="color" data-p="${Y}tc" value="${esc(val0(Y + 'tc', d || '#111111'))}" aria-label="لون الخط"><button type="button" class="pe-btn w70" data-a="notc" title="يرجع اللون الأصلي">الأصلي</button><button type="button" class="pe-btn w220" data-a="tcall">تطبيق على كل المقاسات</button></div></div>`;
  function colorAll() {
    const k = st.sel, tc = (prefs.sizes[st.size].sty[k] || {}).tc;
    Object.entries(prefs.sizes).forEach(([z, sz]) => { if (z === st.size || SIZES[z].th) return; if (tc) (sz.sty[k] = sz.sty[k] || {}).tc = tc; else if (sz.sty[k]) delete sz.sty[k].tc; });
    changed(); msg(tc ? 'طُبّق اللون على كل المقاسات' : 'رجع اللون الأصلي في كل المقاسات');
  }
  function elPanel(b, z, L, paged, f) {
    const key = st.sel, sz = prefs.sizes[st.size], Y = `${b}sty.${key}.`, zone = ZONES[key], it = item(), e = elOf(key), sw = (x, n) => cSw(b + 'show.' + x, n || SHOW[x]);
    if (key === 'body') return grid(cSel(b + 'bodyFont', 'الخط', f) + cRng(b + 'bodySize', 'الحجم', RANGES.bodySize, .5, 'pt') + cSel(b + 'bodyWeight', 'الوزن', WEIGHTS) + (z.th ? '' : cTc(Y))
      + cRng(Y + 'ts', 'خط الجداول', STY.ts, .5, 'pt', 'تلقائياً أصغر من المتن بنقطتين', Math.max(STY.ts[0], sz.bodySize - 2)) + cRng(Y + 'lh', 'تباعد السطور', STY.lh, .05, 'سطر', '', z.th ? (prefs.general.dense ? 1.2 : 1.35) : prefs.general.dense ? 1.3 : 1.6) + (paged ? cBg(Y) : '')) + (paged ? sw('frame', 'إطار حول المتن') + cSw(Y + 'wm', 'الشعار علامة مائية خلف الكلام', org.logo ? '' : 'ارفع الشعار أولاً من عنصر «الشعار»') + (get(Y + 'wm') || /logo|both/.test(prefs.general.watermark) ? grid(cRng(Y + 'wo', 'الوضوح', STY.wo, 1, '%', '', 8) + cRng(Y + 'wz', 'العرض', STY.wz, 5, '%', '', 50)) : '') : '');
    const heads = key === 'head' ? `<div class="ui-c"><span class="lb">أشكال جاهزة${tip('يرتب عناصر الرأس في هذا المقاس، ثم تعدّل عليه كما تريد. ويمكنك التراجع.')}</span><div class="ui-tpl">${Object.entries(HEADS).map(([k, h]) => `<button type="button" data-head="${k}">${headIcon(k)}<span>${h.n}</span></button>`).join('')}</div></div>` : '';
    if (zone) return `${sw(zone[2], 'إظهار')}${sz.show[zone[2]] ? heads + (paged ? grid(cRng(b + zone[3], DIMS[zone[3]][0], L[zone[3]], .5, 'مم') + cLine(Y, key) + (key === 'head' ? '' : cSel(b + 'footFont', 'خط التذييل', f) + cRng(b + 'footSize', 'حجم الخط', RANGES.footSize, .5, 'pt')) + cBg(Y)) : grid(cLine(Y, key))) : ''}`;
    if (!e) return '';
    const free = !it || it.zone !== 'body' || !z.th, arrows = shown(e, sz) && free ? arrowsRow() : '';
    const base = BASE(sz), bw = BASE_W, zoneAt = it ? it.zone : e.zone, maxW = z.w - 2 * z.mx;
    const nat = natural(key), auto = `<button type="button" class="pe-btn w70" data-a="nobox" title="يرجع العرض والارتفاع إلى مقاس المحتوى">تلقائي</button>`, hMax = z.th || zoneAt === 'body' ? STY.bh[1] : Math.floor((sz[zoneAt === 'foot' ? 'ft' : 'hd'] || 40) * 2 - 1) / 2;
    const box = () => cRng(Y + 'bw', 'عرض المربع', [8, maxW], .5, 'مم', 'النص يلتف داخل العرض. وإن زادت كلمة عنه اتسع المربع لها', nat[0]) + cRng(Y + 'bh', 'ارتفاع المربع', [STY.bh[0], Math.max(STY.bh[0] + 1, hMax)], .5, 'مم', 'النص في وسط الارتفاع. وإن زاد الكلام عنه اتسع المربع. وحده الأعلى ارتفاع مكانه', nat[1])
      + `<div class="ui-hd full">${cSw(Y + 'fit', 'تصغير أو تكبير الخط لملء المساحة', 'الكلمة الواحدة تكبر لتملأ المربع، والنص الطويل يصغر ليتسع له')}${auto}</div>`;
    // مع الملء لا معنى لخانة الحجم، فالمربع يحدده
    const txt = h => get(Y + 'fit') ? box() + font() : h + font() + box();
    const size = d => cRng(Y + 's', 'الحجم', it ? STY.s : [5, 24], .5, 'pt', 'إن لم يتسع المكان صُغّر الخط تلقائياً', d), font = () => cSel(Y + 'f', 'الخط', [['', 'تلقائي'], ...f], '', ''), wt = d => cSel(Y + 'w', 'الوزن', WEIGHTS, '', d);
    const i = it && prefs.items.indexOf(it), P = `items.${i}.`;
    const inFlowAlign = it && it.zone === 'body' && (!sz.pos[key] || z.th) ? cSel(P + 'align', 'المحاذاة', ALIGN, '', 'center') : '', G = it && GFX[it.kind], low = 'لا يتجاوز ارتفاع مكانه. إن صغر فزد ارتفاع الرأس أو التذييل';
    const bodyH = Math.floor((z.h || 100) - 2 * (z.my || 0) - (sz.hd || 0) - (sz.ft || 0) - 3), long = (q, n, m, d) => cRng(Y + q, n, [SHAPE_R[q][0], m], .5, 'مم', q === 'bh' && zoneAt !== 'body' ? 'حده الأعلى ارتفاع مكانه' : '', d);
    const draw1 = () => (it.shape === 'vline' ? '' : long('bw', it.shape === 'line' ? 'الطول' : 'العرض', maxW, 40)) + (it.shape === 'line' ? '' : long('bh', it.shape === 'vline' ? 'الطول' : 'الارتفاع', z.th ? 80 : zoneAt === 'body' ? bodyH : hMax, 15)) + cRng(Y + 'lw', 'سماكة الخط', SHAPE_R.lw, .25, 'pt', '', 1) + cSel(Y + 'ls', 'نوع الخط', STROKES, '', 'solid')
      + (it.shape === 'rect' ? cRng(Y + 'r', 'استدارة الزوايا', [0, 20], .5, 'مم', '', 0) : '') + (z.th ? '' : cCol(Y + 'lc', 'لون الخط', '#111111') + (['rect', 'oval'].includes(it.shape) ? cBg(Y, 'لون التعبئة') : '')) + inFlowAlign;
    const body = isShape(it) ? draw1 : it ? (G ? (it.kind === 'qr' ? cRng(Y + 's', 'المقاس', [G[0], Math.min(G[1], maxW)], .5, 'مم', low, sz.qr) + inFlowAlign + cTxt('org.verifyUrl', 'رابط التحقق', 'يُضاف كود التحقق في آخر الرابط')
        : cRng(Y + 'bw', 'العرض', it.kind === 'logo' ? [STY.bw[0], maxW] : [25, Math.min(120, maxW)], it.kind === 'logo' ? .5 : 1, 'مم', '', it.kind === 'logo' ? logoW(sz) : it.kind === 'sign' ? 33 : sz.bcW) + cRng(Y + 's', 'الارتفاع', G, .5, 'مم', low, it.kind === 'logo' ? sz.logo : it.kind === 'sign' ? SIGN_H : sz.bcH) + inFlowAlign) : it.kind === 'image' ? cRng(Y + 's', 'ارتفاع الصورة', IMG_H[it.zone], .5, 'مم', 'لا تتجاوز الصورة ارتفاع مكانها', 10) + cRng(Y + 'bw', 'عرض الصورة', [STY.bw[0], maxW], .5, 'مم', 'الصورة تظهر كاملة داخل العرض والارتفاع، بلا مط ولا قص', nat[0]) + `<div class="ui-c"><span class="lb">نسبة الصورة</span>${auto}</div>` + (it.zone === 'body' && !sz.pos[key] ? cSel(P + 'align', 'المحاذاة', ALIGN, '', 'center') : '') + `<div class="ui-c full"><div class="ui-up">${it.src ? `<img class="th" src="${esc(it.src)}" alt="">` : ''}<button type="button" class="pe-btn" data-a="itemimg">تغيير الصورة</button></div></div>`
      : (it.kind === 'date' ? cTxt(P + 'text', 'الكلمة قبل التاريخ') + cSel(P + 'cal', 'التقويم', [['greg', 'ميلادي'], ['hijri', 'هجري'], ['both', 'الاثنان']]) : cArea(P + 'text', 'النص', 'يمكن كتابة أكثر من سطر. البيان التلقائي يُكتب بين قوسين مثل {اسم المستخدم}، وتظهر قيمته عند الطباعة.') + cVar(P + 'text')) + txt(size(10)) + wt(600) + cSel(P + 'align', 'المحاذاة', ALIGN))
      : { title: () => txt(cRng(b + 'headSize', 'الحجم', RANGES.headSize, 1, 'pt')) + cSel(b + 'headWeight', 'الوزن', WEIGHTS),
        logo: () => cSel('general.logoShape', 'شكل الشعار', [['auto', 'حسب الصورة'], ['square', 'مربع 1:1'], ['tall', 'طولي 3:4'], ['r15', 'مستطيل 1.5:1'], ['r2', 'مستطيل 2:1'], ['rect', 'مستطيل 2.5:1'], ['r3', 'مستطيل 3:1'], ['r4', 'مستطيل 4:1']], 'الشكل لكل المقاسات، والارتفاع والعرض لهذا المقاس وحده. الصورة تظهر كاملة دائماً، بلا مط ولا قص.')
          + cRng(b + 'logo', 'الارتفاع', L.logo, .5, 'مم') + cRng(Y + 'bw', 'العرض', [STY.bw[0], Math.min(STY.bw[1], z.w - 2 * z.mx)], .5, 'مم', 'اختيار «شكل الشعار» يعيد العرض إلى نسبته', logoW(sz)) + cImg('logo', 'صورة الشعار', 'أي أبعاد: مربعة أو مستطيلة'),
        barcode: () => cRng(b + 'bcW', 'العرض', L.bcW, 1, 'مم') + cRng(b + 'bcH', 'الارتفاع', L.bcH, .5, 'مم'),
        qr: () => cRng(b + 'qr', 'المقاس', L.qr, .5, 'مم') + cTxt('org.verifyUrl', 'رابط التحقق', 'يُضاف كود التحقق في آخر الرابط'),
        date: () => cSel('general.dateCal', 'التقويم', [['greg', 'ميلادي'], ['hijri', 'هجري'], ['both', 'الاثنان']], 'لكل المقاسات. الهجري بتقويم أم القرى. وللتاريخين في مكانين مختلفين أضف عنصر تاريخ آخر.') + txt(size(base.date)) + wt(600),
        name: () => cTxt('org.name', 'الاسم', '', 1) + txt(size(base.name)) + wt(700),
        info: () => cTxt('org.sub', 'الوصف', '', 1) + sw('sub') + cTxt('org.reg', 'السجل التجاري') + cTxt('org.tax', 'الرقم الضريبي') + sw('reg') + sw('tax') + txt(size(base.info)) + wt(400),
        ftext: () => cArea('org.footerText', 'النص', 'العنوان والهاتف والبريد وأي ملاحظات') + cVar('org.footerText') + (paged && z.lines > 1 ? cSw(b + 'footOneLine', 'سطر واحد', 'يُصغَّر الخط خطوة بخطوة حتى يتسع النص كله') : '') + sw('count') + txt(size(base.ftext)) + wt(400),
        thanks: () => cTxt('general.thanks', 'النص', '', 1) + txt(size(base.thanks)) + wt(400)
      }[key] || (() => txt(size(base[key])) + wt(bw[key] || 400));
    const show = it ? `<div class="ui-hd"><label class="ui-sw"><span>إظهار في هذا المقاس</span><input type="checkbox" role="switch" data-on${(sz.sty[key] || {}).off ? '' : ' checked'}></label><button type="button" class="pe-btn w70 red" data-a="itemdel">حذف</button></div>` : key === 'info' ? '' : sw(e.show, key === 'thanks' ? 'إظهار (مع نص التذييل)' : 'إظهار');
    // المسحوب في المتن واقف في مكانه، فيُسأل عن صفحاته. وغير المسحوب بين الكلام، فيُسأل عن موضعه
    const at = it ? it.zone : e.zone, home = it ? it.of : key !== 'thanks' && key;
    const spot = home ? `<div class="ui-c"><span class="lb">المكان${tip('ينقل العنصر في هذا المقاس وحده، و«نسخ الترتيب» ينقله إلى الباقي')}</span><select data-place aria-label="المكان">${PLACE.map(([v, n]) => `<option value="${v}"${v === at ? ' selected' : ''}>${n}</option>`).join('')}</select></div>` : it ? cSel(P + 'zone', 'المكان', PLACE) : '';
    const where = it ? spot + (it.zone !== 'body' ? '' : sz.pos[key] && !z.th ? '' : cSel(P + 'at', 'الموضع', [['before', 'أول المتن'], ['sign', 'قبل التوقيع'], ['after', 'آخر المتن']], 'يأخذ سطره بين الكلام ولا يغطي شيئاً. اسحبه في المعاينة إن أردته في مكان ثابت.')) : spot;
    const onSel = paged && !(at === 'body' && !sz.pos[key]) ? cSel(Y + 'on', 'يظهر في', ON, at === 'body' ? 'العنصر المسحوب ثابت في مكانه. «إرجاع» يعيده بين الكلام.' : 'في مستند من صفحة واحدة تكون هي الأولى والأخيرة. ومكان العنصر يبقى فارغاً في الصفحات الأخرى.', at === 'body' && it.on || 'all') : '';
    const order = layered(z, sz, at).map(x => x.key), pos = order.indexOf(key), layer = paged && shown(e, sz) && !(at === 'body' && !sz.pos[key]) ? `<div class="ui-al"><span>الطبقة: ${pos + 1} من ${order.length}${tip('1 هي الأعلى وتظهر فوق غيرها. ويمكنك أيضاً سحب العنصر في القائمة. تحذير التداخل يبقى.')}</span>${[[-1, 'إلى الأمام'], [1, 'إلى الخلف']].map(([v, n]) => `<button type="button" class="pe-btn w105" data-step="${v}"${order[pos + v] === undefined ? ' disabled' : ''}>${n}</button>`).join('')}</div>` : '';
    const inner = (typeof body === 'function' ? body() : body) + (!z.th && isText(key, it) ? cTc(Y, it && it.color) : ''), frame = paged && !isShape(it) ? cFrame(Y) : '';
    const parts = [['المكان', arrows + layer + grid(where + onSel)], ['الشكل', grid(inner)], ['الإطار', frame && grid(frame)]].filter(x => x[1] && x[1] !== grid(''));
    return show + parts.map(x => `<div class="ui-gp"><h4>${x[0]}</h4>${x[1]}</div>`).join('');
  }
  /* عناصر المقاس مرتبة بالطبقة: الأعلى أولاً، وعند التساوي يبقى الشكل تحت */
  const zOf = (sz, k) => (sz.sty[k] || {}).z || 0;
  const listed = (z, sz) => els().filter(e => (z.th ? e.key !== 'fpage' : e.key !== 'thanks') && (e.item ? !(e.item.of && (sz.sty[e.key] || {}).off) || e.key === st.sel : !movedTo(e.key, sz) || shown(e, sz)));
  const layered = (z, sz, zone) => listed(z, sz).filter(e => e.zone === zone).sort((a, c) => zOf(sz, c.key) - zOf(sz, a.key) || !!isShape(a.item) - !!isShape(c.item));
  function reorder(keys) { const y = prefs.sizes[st.size].sty; keys.forEach((k, i) => { (y[k] = y[k] || {}).z = keys.length - i; }); draw(1); changed(); }
  function setVisible(k, on) {
    const e = elOf(k), sz = prefs.sizes[st.size], Z = ZONES[e.zone][2]; if (on && Z) sz.show[Z] = true;
    if (e.item) { const o = sz.sty[k] = sz.sty[k] || {}; if (on) delete o.off; else o.off = true; } else (k === 'info' ? ['sub', 'reg', 'tax'] : [e.show]).forEach(x => { sz.show[x] = on; });
    draw(1); changed();
  }
  const addPanel = (z, paged) => `<div class="ui-pan ui-add"><select data-addz aria-label="مكان العنصر الجديد">${PLACE.map(([v, n]) => `<option value="${v}"${v === (ZONES[st.sel] ? st.sel : (elOf(st.sel) || {}).zone) ? ' selected' : ''}>في ${n}</option>`).join('')}</select>${[['text', 'نص'], ['image', 'صورة'], ['greg', 'تاريخ ميلادي'], ['hijri', 'تاريخ هجري']].map(([k, n]) => `<button type="button" class="pe-btn" data-add="${k}">${n}</button>`).join('')}${paged ? '<button type="button" class="pe-btn" data-a="addwm" title="الشعار شفافاً خلف كلام المتن">علامة مائية</button>' : ''}<select data-adds aria-label="رسم شكل"><option value="">رسم شكل…</option>${Object.entries(SHAPES).filter(x => !(z.th && x[0] === 'vline')).map(([k, n]) => `<option value="${k}">${n}</option>`).join('')}</select><select data-addk aria-label="نسخة من عنصر"><option value="">نسخة من عنصر…</option>${Object.keys(ELS).filter(k => k !== 'thanks' && k !== 'date' && !(z.th && k === 'fpage')).map(k => `<option value="${k}">${ELS[k][0]}</option>`).join('')}<option value="sign">${ITEM_KINDS.sign}</option></select></div>`;
  function winHtml() {
    if (st.tab === 'GN' || st.pt !== 'el' || !st.add && !st.al || !isUi2(st.size)) return '';
    return `<div class="ui-wh"><b>${st.al ? 'محاذاة العناصر' : 'إضافة عنصر'}</b><button type="button" class="pe-btn w70" data-a="winx">إغلاق</button></div><div class="ui-wb">${st.al ? alPanel() : addPanel(SIZES[st.size], isPaged(st.size))}</div>`;
  }
  function elSection(b, z, L, paged, f) {
    const sz = prefs.sizes[st.size];
    const rows = k => { const own = layered(z, sz, k), zone = !st.al && !(z.th && k === 'head'), n = PLACE.find(x => x[0] === k)[1];
      const shut = !!st.closed[k];
      return `<div class="ui-zh"><button type="button" class="ui-zone" data-fold="${k}" aria-expanded="${!shut}" title="${shut ? 'إظهار العناصر' : 'طي العناصر'}"><i aria-hidden="true"></i><b>${n}</b><span>${own.length}</span></button>${zone ? `<button type="button" class="pe-btn w150" data-pick="${k}">إعدادات ${n}</button>` : ''}</div>`
        + `<div class="ui-els"${shut ? ' hidden' : ''}>${own.map(e => { const on = shown(e, sz), p = st.al && all().includes(e.key); return `<div class="ui-row${p ? ' on' : ''}" data-k="${esc(e.key)}">${z.th ? '' : '<span class="ui-grip" title="اسحب لتغيير الطبقة: الأعلى يظهر فوق غيره">⠿</span>'}<input type="checkbox" data-vis="${esc(e.key)}"${on ? ' checked' : ''} aria-label="إظهار ${esc(e.name)}"><button type="button" data-pick="${esc(e.key)}"><span title="${esc(e.name)}">${esc(e.name)}</span>${p ? '<em>مختار</em>' : ''}</button></div>`; }).join('')}</div>`; };
    const posall = Object.keys(sz.pos).length ? '<div class="ui-hd"><button type="button" class="pe-btn w150" data-a="posall" title="يرجع عناصر هذا المقاس إلى مكانها الأصلي">إرجاع كل المواضع</button></div>' : '', file = '<input type="file" accept="image/png,image/jpeg,image/webp,image/svg+xml" data-file="item" hidden>';
    if (st.sel && !st.al) return `<div class="ui-eh"><b>${esc(nameOf(st.sel))}</b></div>` + elPanel(b, z, L, paged, f) + file;
    /* القائمة أولاً، وتحتها أزرار الإضافة والمحاذاة والترتيب */
    return `${PLACE.map(x => rows(x[0])).join('')}<div class="ui-hd ui-3"><button type="button" class="pe-btn pri" data-a="additem" aria-expanded="${!!st.add}" aria-pressed="${!!st.add}">إضافة عنصر</button><button type="button" class="pe-btn" data-a="align" aria-pressed="${st.al}" title="محاذاة عنصرين أو أكثر، وتحريكها معاً">محاذاة</button></div>${paged && !st.al ? `<div class="ui-al"><span>ترتيب تلقائي${tip('يقترح ترتيباً للعناصر الظاهرة بلا تداخل، وكل ضغطة اقتراح آخر. لا يُظهر ولا يُخفي شيئاً، وسهم التراجع يرجع ترتيبك.')}</span>${[['head', 'الرأس'], ['body', 'المتن'], ['foot', 'التذييل']].map(([k, n]) => `<button type="button" class="pe-btn w70" data-auto="${k}">${n}</button>`).join('')}</div>` : ''}${posall}${file}`;
  }
  function sizeTab() {
    const k = st.size, z = SIZES[k], b = `sizes.${k}.`, L = z.lim, paged = isPaged(k), f = FN.concat(prefs.fonts.map(x => x.name)).map(x => [x, x]);
    const keys = Object.keys(SHOW).filter(x => paged || (z.th ? !['pages', 'frame', 'initials'].includes(x) : z.lb ? ['name', 'barcode', 'qr'].includes(x) : ['logo', 'name', 'sub', 'reg', 'tax', 'barcode', 'frame'].includes(x) && x !== 'frame'));
    const ui2 = paged || z.th, rest = ['initials', 'stamp', 'usign', 'ustamp'];
    if (ui2 && st.pt === 'el') return elSection(b, z, L, paged, f);
    return (z.th ? sec('اتجاه الطباعة', cSel(b + 'reverse', 'ترتيب الإيصال', [['false', 'عادي (من الأعلى للأسفل)'], ['true', 'مقلوب (من الأسفل للأعلى)']], 'المقلوب يبدأ بعبارة الشكر والرموز وينتهي بالشعار. ومسافة القص 10 مم تبقى في نهاية الورقة.')) : '')
      + (paged && L.hd ? sec('الارتفاعات', grid(cRng(b + 'hd', DIMS.hd[0], L.hd, .5, 'مم') + cRng(b + 'ft', DIMS.ft[0], L.ft, .5, 'مم')), 'باقي إعدادات الرأس والتذييل (الخط الفاصل والخلفية): تبويب «العناصر»، ثم «إعدادات الرأس» أو «إعدادات التذييل»') : '')
      + sec('الخطوط', grid(cSel(b + 'headFont', 'خط العناوين', f) + cSel(b + 'bodyFont', 'خط المتن', f)
        + (ui2 ? '' : cRng(b + 'headSize', 'حجم العنوان', RANGES.headSize, 1, 'pt')) + (ui2 ? '' : cRng(b + 'bodySize', 'حجم المتن', RANGES.bodySize, .5, 'pt'))
        + (ui2 ? '' : cSel(b + 'headWeight', 'وزن العنوان', WEIGHTS) + cSel(b + 'bodyWeight', 'وزن المتن', WEIGHTS)))
        + `<div class="ui-fbtn"><button type="button" class="pe-btn" data-a="fontfile" title="ملف TTF أو OTF أو WOFF أو WOFF2">رفع خط</button><button type="button" class="pe-btn" data-a="fontdev" title="اختيار خط مثبّت على هذا الجهاز">خطوط الجهاز</button><button type="button" class="pe-btn" data-a="fontall" title="ينسخ خطوط هذا المقاس إلى باقي المقاسات">تطبيق على الكل</button><input type="file" accept=".ttf,.otf,.woff,.woff2" multiple data-file="font" hidden></div>`
        + prefs.fonts.map(x => `<div class="ui-frow"><span style="font-family:'${esc(x.name)}'">${esc(x.name)}</span><span>${x.src === 'file' ? 'ملف مرفوع' : 'من الجهاز'}</span><button type="button" class="pe-btn w70" data-rmfont="${esc(x.name)}">إزالة</button></div>`).join(''),
      'حجم خط المتن ووزنه في «العناصر»، ثم «إعدادات المتن». الخط المضاف يظهر في قوائم كل المقاسات. ارفع الملف العادي Regular والعريض Bold معاً ليظهر العريض بشكله الأصلي. «تطبيق على الكل» ينسخ خطوط هذا المقاس إلى الباقي دون الأحجام.')
      + (ui2 ? '' : sec('الأبعاد', grid(Object.keys(DIMS).filter(d => L[d] && (paged || !(z.lb && d === 'logo') && !(z.env && d === 'qr'))).map(d => cRng(b + d, DIMS[d][0], L[d], DIMS[d][1], 'مم')).join('')), 'الحدود محسوبة لكل مقاس ورق. يبقى حول QR بياض 2 مم وحول الباركود 3 مم دائماً.'))
      + sec('إظهار وإخفاء', grid(keys.filter(x => !ui2 || rest.includes(x)).map(x => cSw(b + 'show.' + x, SHOW[x])).join('')));
  }
  /* «المظهر»: لون كل عنصر نصي على حدة، للمقاس الظاهر في المعاينة، وزر ينقلها كلها */
  const textKeys = () => [...els().filter(e => isText(e.key, e.item) && e.key !== 'thanks').map(e => [e.key, e.name, e.item && e.item.color]), ['body', 'المتن']];
  function colorsSec() {
    const z = SIZES[st.size]; if (z.th) return sec('ألوان العناصر', '<p class="ui-n">الحراري يطبع بالأسود وحده. اختر مقاساً ورقياً لتلوين العناصر.</p>');
    return sec(`ألوان العناصر: ${esc(z.n)}`, `<div class="ui-cols">${textKeys().map(([k, n, d]) => `<label><input type="color" data-p="sizes.${st.size}.sty.${k}.tc" value="${esc(val0(`sizes.${st.size}.sty.${k}.tc`, d || '#111111'))}" aria-label="لون ${esc(n)}"><span>${esc(n)}</span></label>`).join('')}</div><div class="ui-fbtn"><button type="button" class="pe-btn w220" data-a="colsall">تطبيق على كل المقاسات</button><button type="button" class="pe-btn w150" data-a="colsoff" title="يرجع ألوان هذا المقاس الأصلية">الألوان الأصلية</button></div>`,
      prefs.general.eco ? 'خيار «أبيض وأسود» مفعّل، فلا تظهر الألوان حتى تلغيه' : 'لون كل عنصر لهذا المقاس. «تطبيق على كل المقاسات» ينقلها إلى الباقي.');
  }
  function colsAll(off) {
    textKeys().forEach(([k]) => { const tc = !off && (prefs.sizes[st.size].sty[k] || {}).tc; Object.entries(prefs.sizes).forEach(([z, sz]) => { if (SIZES[z].th || (off ? z !== st.size : z === st.size)) return; if (tc) (sz.sty[k] = sz.sty[k] || {}).tc = tc; else if (sz.sty[k]) delete sz.sty[k].tc; }); });
    draw(1); changed(); msg(off ? 'رجعت الألوان الأصلية' : 'طُبّقت الألوان على كل المقاسات');
  }
  /* الدولة وعملتها: منها رمز العملة والتفقيط. النظام المستضيف يمرر دولته في org.currency.system، فتكون هي المختارة */
  function cCur() {
    const u = org.currency || {}, sys = CURS[u.system] ? u.system : '', land = k => (Object.entries(CTRY).find(([c, x]) => c !== 'XX' && x[1] === k) || [])[1];
    const list = Object.keys(CURS).filter(k => k !== sys).map(k => [k, `${land(k) ? land(k)[0] + ': ' : ''}${CURS[k][0]}`]);
    return `<div class="ui-c full"><span class="lb">الدولة والعملة${tip('منها رمز العملة والمبلغ بالحروف في المطبوع. تغييرها لا يحوّل المبالغ.')}</span><select data-cur aria-label="الدولة والعملة">${(sys ? [[sys, 'حسب النظام: ' + CURS[sys][0]]] : u.code && CURS[u.code] ? [] : [['', 'غير محددة']]).concat(list).map(([v, n]) => `<option value="${v}"${v === (u.code || sys) ? ' selected' : ''}>${esc(n)}</option>`).join('')}</select></div>`;
  }
  function setCur(code) {
    const u = org.currency || {}; if (!CURS[code]) return;
    org.currency = { ...u, code, label: code === u.system && u.systemLabel || CURS[code][1], decimals: CURS[code][2] }; draw(1); changed();
  }
  function generalTab() {
    const g = 'general.';
    const all = [
      ['pre', sec('قوالب جاهزة', `<div class="ui-pre">${Object.entries(PRESETS).map(([k, p]) => `<button type="button" class="pe-btn" data-preset="${k}" title="${esc(p.tip)}">${p.n}</button>`).join('')}</div>`, 'نقرة واحدة تغيّر التنسيق كله، ولا تُحفظ إلا بزر «حفظ»')],
      ['num', sec('العملة والضريبة', grid(cCur() + cTxt('org.currency.label', 'رمز العملة') + cSel('org.currency.decimals', 'خانات الكسر', [[0, '0'], [2, '2'], [3, '3']]) + cTxt('org.taxName', 'مسمى الضريبة')), 'اسم الشركة وبياناتها والشعار ونص التذييل تجدها عند العنصر نفسه: تبويب «العناصر» في أي مقاس')],
      ['stamp', sec('الختم والتوقيع', grid(cSel(g + 'stampMode', 'ظهور الختم والتوقيع', [['digital', 'النسخة الرقمية فقط'], ['always', 'الورقية والرقمية']], 'النسخة الرقمية هي ملف PDF. في الورقية تبقى الخانة فارغة للختم باليد.')
        + cImg('stamp', 'صورة الختم', 'PNG بخلفية شفافة') + cImg('signature', 'صورة التوقيع', 'PNG بخلفية شفافة') + cRng(g + 'stampSize', 'مقاس الختم', RANGES.stampSize, 1, 'مم') + cRng(g + 'stampOpacity', 'وضوح الختم', RANGES.stampOpacity, 5, '%') + cSel('@target', 'المعاينة والاختبار', [['paper', 'نسخة ورقية'], ['digital', 'نسخة رقمية PDF']])))],
      ['look', sec('اللون', grid(`<div class="ui-c"><span class="lb">لون الرؤوس والخطوط</span><input type="color" data-p="general.accent" value="${esc(prefs.general.accent)}" aria-label="لون الرؤوس"></div>`))],
      ['look', colorsSec()],
      ['num', sec('الأرقام والتواريخ', grid(cSel(g + 'digits', 'نظام الأرقام', [['west', '0123456789'], ['hindi', '٠١٢٣٤٥٦٧٨٩']], 'في الطباعة فقط. الباركود وQR والأرقام المرجعية تبقى 0-9 دائماً.') + cSel(g + 'neg', 'الأرقام السالبة', [['paren', 'أقواس (150)'], ['minus', 'ناقص -150']]) + cSel(g + 'dateFmt', 'التاريخ', [['dmy', 'DD/MM/YYYY'], ['ymd', 'YYYY/MM/DD']]) + cSel(g + 'highlight', 'تمييز البيانات المتغيرة', [['none', 'بدون تمييز'], ['bold', 'عريض'], ['dot', 'عريض مع خط منقّط']])) + cSw(g + 'smallFrac', 'كسر المبلغ بخط أصغر'))],
      ['look', sec('الصفحات والمظهر', grid(cSel(g + 'layout', 'المستندات الطويلة', [['multi', 'صفحات متعددة مريحة'], ['single', 'صفحة واحدة مضغوطة']], 'المضغوطة تصغّر خط المتن حتى 8، وتنبّهك إن لم يتسع المحتوى') + cSel(g + 'watermark', 'العلامة المائية', [['auto', 'حسب حالة المستند'], ['none', 'بدون'], ['logo', 'شعار الشركة'], ['both', 'حالة المستند وشعار الشركة']], 'الشعار باهت خلف المتن، ووضوحه وعرضه من «إعدادات المتن». مع «شعار الشركة» وحده أو «بدون» لا تُطبع «ملغي» على المستند الملغى.')) + cSw(g + 'dense', 'مسافات مصغّرة') + cSw(g + 'eco', 'أبيض وأسود / توفير الحبر') + cSw(g + 'duplex', 'تجهيز للطباعة على وجهين', 'تشغيل الوجهين نفسه من نافذة الطباعة أو الطابعة. هذا الخيار يبدأ كل نسخة على ورقة جديدة، ويذكّرك باتجاه القلب.') + cSw(g + 'dual', 'الطباعة بنسختين') + (prefs.general.dual ? cSw(g + 'twoUp', 'النسختان على ورقة A4 واحدة', 'للمقاس A5 العرضي: أصل وصورة على ورقة واحدة تُقص من المنتصف') + grid(cTxt(g + 'copy1', 'وسم النسخة الأولى') + cTxt(g + 'copy2', 'وسم النسخة الثانية')) : ''))],
      ['docs', sec('تخصيص حسب نوع المستند', `<table class="ui-dt"><thead><tr><th>المستند</th><th>المقاس</th><th>الصفحات</th><th>الإطار</th><th>النسختان</th></tr></thead><tbody>${types.map(k => [k, DOC_TYPES[k]]).map(([k, n]) => { const o = (f, l, a) => `<td><select data-p="docTypes.${k}.${f}" aria-label="${n}: ${l}" title="${l}">${a.map(([v, t]) => `<option value="${v}"${prefs.docTypes[k][f] === v ? ' selected' : ''}>${t}</option>`).join('')}</select></td>`; return `<tr><td><b>${n}</b></td>${o('size', 'المقاس', tabs.flatMap(x => x[2]).map(a => [a, SIZES[a].n]))}${o('layout', 'الصفحات', [['', 'صفحات: العام'], ['multi', 'متعددة'], ['single', 'واحدة']])}${o('frame', 'الإطار', [['', 'إطار: العام'], ['modern', 'عصري'], ['classic', 'كلاسيكي']])}${o('dual', 'النسختان', [['', 'نسختان: العام'], ['on', 'نعم'], ['off', 'لا']])}</tr>`; }).join('')}</tbody></table>`, 'كل نوع مستند يفتح على مقاسه تلقائياً')]
    ];
    return `<div class="ui-pt sub" role="tablist">${[['pre', 'القوالب'], ['num', 'الأرقام'], ['stamp', 'الختم'], ['look', 'المظهر'], ['docs', 'المستندات']].map(([k, n]) => `<button type="button" role="tab" data-gsub="${k}" aria-selected="${k === st.gsub}">${n}</button>`).join('')}</div>` + all.filter(x => x[0] === st.gsub).map(x => x[1]).join('');
  }
  const draw = keep => {
    const y = set.scrollTop; ui.querySelectorAll('[data-tab]').forEach(b => b.setAttribute('aria-selected', b.dataset.tab === tabOf(st.size)));
    const gen = st.tab === 'GN', cur = gen ? 'gen' : isUi2(st.size) ? st.pt : 'page';
    const own = tabs.find(t => t[0] === tabOf(st.size))[2], back = cur === 'el' && st.sel && !st.al ? '<button type="button" class="pe-btn w105 ui-back" data-pick="">رجوع</button>' : '', seg = own.length > 4 ? `<div class="ui-seg"><div class="ui-c"><select data-size aria-label="المقاس">${own.map(x => `<option value="${x}"${x === st.size ? ' selected' : ''}>${SIZES[x].n}</option>`).join('')}</select></div>${back}</div>` : `<div class="ui-seg">${own.map(x => `<button type="button" class="pe-btn" data-size="${x}" aria-pressed="${x === st.size}">${isPaged(x) ? SIZES[x].land ? 'عرضي' : 'طولي' : SIZES[x].n.replace(' مم', '')}</button>`).join('')}${back}</div>`;
    set.innerHTML = `<div class="ui-top">${seg}<div class="ui-pt" role="tablist">${[['el', 'العناصر'], ['page', 'الصفحة'], ['gen', 'كل المقاسات']].filter(x => x[0] !== 'el' || gen || isUi2(st.size)).map(([k, n]) => `<button type="button" role="tab" data-pt="${k}" aria-selected="${k === cur}">${n}</button>`).join('')}</div></div>` + (gen ? generalTab() : sizeTab());
    const w = $('.ui-win'), at = w.querySelector('.ui-wb'), top = at ? at.scrollTop : 0, h = winHtml(); w.innerHTML = h; w.hidden = !h; if (h) w.querySelector('.ui-wb').scrollTop = top;
    $('[data-a=copypos]').disabled = gen || !isUi2(st.size);
    const t = set.querySelector('[data-p="@target"]'); if (t) t.value = st.target; set.scrollTop = keep ? y : 0; $('[data-pv=doc]').value = st.doc;
  };

  /* ترتيب الرأس: مربع حول العنصر المختار يُسحب بالفأرة أو الإصبع، وتُحفظ إزاحته في sizes.<المقاس>.pos */
  const pages = () => [...stage.querySelectorAll('.wrap')], find = (w, key) => w.querySelector(ZONES[key] ? ZONES[key][1] : `[data-h="${key}"]`);
  let boxEl = null, drag = null, boxes = [];
  const all = () => st.sel && !ZONES[st.sel] ? [st.sel, ...st.more] : [];
  function drawBox() {
    boxes.forEach(n => n.remove()); boxes = []; boxEl = null;
    const on = st.tab !== 'GN' && (!!st.sel || st.al); stage.classList.toggle('ed', on); if (!on || !st.sel) return;
    const w = pages().find((x, i) => i >= st.pg && find(x, st.sel)) || pages().find(x => find(x, st.sel)); if (!w) return;
    const o = w.getBoundingClientRect(), zn = ZONES[st.sel];
    [st.sel, ...st.more].forEach((key, i) => {
      const n = find(w, key); if (!n) return; const a = elRect(n), x = D.createElement('div'); x.className = 'ui-box' + (zn ? ' z' : i ? ' x' : ''); x.dataset.k = key; x.tabIndex = i ? -1 : 0; x.setAttribute('role', 'application'); x.setAttribute('aria-label', nameOf(key) + (zn ? ': اسحبه أعلى أو أسفل لتغيير ارتفاعه' : ': اسحبه أو حرّكه بالأسهم'));
      const px = a.width < 6 ? 8 : 4, py = a.height < 6 ? 8 : 4; x.style.cssText = `left:${a.left - o.left - px}px;top:${a.top - o.top - py}px;width:${a.width + 2 * px}px;height:${a.height + 2 * py}px`; w.appendChild(x); boxes.push(x); if (!i) boxEl = x;
    });
  }
  const nameOf = key => ZONES[key] ? ZONES[key][0] : (elOf(key) || {}).name || '';
  /* في وضع المحاذاة: الضغطة تضيف العنصر إلى المختار أو تخرجه منه */
  const pick = (key, pg) => {
    if (!key || ZONES[key]) return; const a = all(); if (a.includes(key)) a.splice(a.indexOf(key), 1); else { if (!a.length) st.pg = pg || 0; a.push(key); }
    st.sel = a[0] || ''; st.more = a.slice(1); draw(1); fit();
  };
  const select = (key, pg) => { if (key) st.pt = 'el'; st.sel = key; st.more = []; st.al = false; st.pg = pg || 0; st.add = false; draw(1); set.scrollTop = 0; fit(); const e = elOf(key), z = prefs.sizes[st.size];
    // المختار من القائمة قد يكون خارج الظاهر (التذييل، وباركود الإيصال الحراري)
    if (boxEl) { const a = boxEl.getBoundingClientRect(), o = stage.getBoundingClientRect(); if (a.top < o.top) stage.scrollTop -= o.top - a.top + 12; else if (a.bottom > o.bottom) stage.scrollTop += a.bottom - o.bottom + 12; }
    else if (e && !e.item && shown(e, z) && st.last) msg(`«${e.name}» غير موجود في المستند الظاهر، أو لم يُكتب بعد`, 'err'); };
  const posNow = key => { key = key || st.sel; const n = boxEl && find(boxEl.parentNode, key); return n && !ZONES[key] && n.dataset.lim && { key, n, x: +n.dataset.x, y: +n.dataset.y, lim: n.dataset.lim.split(',').map(Number) }; };
  /* المجموعة المختارة، والمدى الذي تتحرك فيه كلها معاً دون أن يخرج أحدها من مكانه */
  const group = () => all().map(k => posNow(k)).filter(Boolean);
  const room = g => [Math.max(...g.map(o => o.lim[0] - o.x)), Math.min(...g.map(o => o.lim[1] - o.x)), Math.max(...g.map(o => o.lim[2] - o.y)), Math.min(...g.map(o => o.lim[3] - o.y))];
  // عنصر المتن له مكان أصلي بين الكلام (ox، oy) تُطرح منه الإزاحة
  const shift = (n, x, y) => { const f = n.dataset.fp && n.closest(ZQ).querySelector(`[data-fr="${n.dataset.h}"]`); if (f) f.style.transform = `translate(${x - f.dataset.x}mm,${y - f.dataset.y}mm)`; n.style.transform = `translate(${x - (+n.dataset.ox || 0)}mm,${y - (+n.dataset.oy || 0)}mm)`; };
  function store(list) {
    const p = prefs.sizes[st.size].pos; let inBody = false;
    for (const [key, x, y] of list) {
      const v = [x, y].map(n => Math.round(n * 10) / 10 || 0), i = prefs.items.find(q => q.id === key);
      pages().forEach(w => { const n = find(w, key); if (n) { n.dataset.x = v[0]; n.dataset.y = v[1]; shift(n, ...v); } });
      if (i && i.zone === 'body' && !p[key]) inBody = true; if (v[0] || v[1] || i) p[key] = v; else delete p[key];
    }
    drawBox(); if (inBody) draw(1); changed();
  }
  const nudge = (dx, dy) => { const g = group(); if (!g.length) return; const r = room(g), x = clamp(dx, r), y = clamp(dy, r.slice(2)); if (x || y) store(g.map(o => [o.key, o.x + x, o.y + y])); };
  const ZQ = '.pe-head,.pe-foot,.pe-body,.pe-thh,.pe-codes,.pe-thanks';
  function align(k) {
    const g = group(); if (!g.length || !st.last) return; const mm = boxEl.parentNode.getBoundingClientRect().width / st.last.widthMm, hor = ['r', 'cx', 'l', 'dx'].includes(k), out = []; let short = 0, far = 0;
    g.forEach(o => { o.a = elRect(o.n); o.z = o.n.closest(ZQ); });
    const side = { r: a => a.right, cx: a => (a.left + a.right) / 2, l: a => a.left, t: a => a.top, cy: a => (a.top + a.bottom) / 2, b: a => a.bottom };
    const put1 = (o, d) => { d /= mm; const v = hor ? [clamp(o.x + d, o.lim), o.y] : [o.x, clamp(o.y + d, o.lim.slice(2))]; if (Math.abs((hor ? v[0] - o.x : v[1] - o.y) - d) > .2) short++; if (Math.abs(d) > .04) out.push([o.key, ...v]); };
    if (k === 'dx' || k === 'dy') {
      // الأول والأخير يبقيان، والفراغ بين الباقي يتساوى
      const lo = hor ? 'left' : 'top', hi = hor ? 'right' : 'bottom', q = g.filter(o => hor || o.z === g[0].z).sort((x, y) => x.a[lo] + x.a[hi] - y.a[lo] - y.a[hi]); far = g.length - q.length; if (q.length < 3) return msg('المسافات المتساوية تحتاج ثلاثة عناصر في مكان واحد', 'err');
      // إن لم يكفِ المكان بينهما تباعدت بنصف مليمتر على الأقل
      const gap = Math.max(mm / 2, (q[q.length - 1].a[hi] - q[0].a[lo] - q.reduce((n, o) => n + o.a[hi] - o.a[lo], 0)) / (q.length - 1)); let at = q[0].a[hi] + gap;
      q.slice(1).forEach(o => { put1(o, at - o.a[lo]); at += o.a[hi] - o.a[lo] + gap; });
    } else {
      const ref = g.length > 1 ? g[0].a : g[0].z.getBoundingClientRect(), f = side[k];
      (g.length > 1 ? g.slice(1) : g).forEach(o => { if (!hor && g.length > 1 && o.z !== g[0].z) far++; else put1(o, f(ref) - f(o.a)); });
    }
    if (out.length) store(out);
    if (far) msg('«جنب بعض» تعمل بين عناصر في مكان واحد: الرأس أو المتن أو التذييل', 'err'); else if (short) msg('وصل عنصر إلى حد مكانه، فلم تكتمل المحاذاة', 'err');
  }
  /* أقرب عنصر للضغطة. الإصبع أعرض من الفأرة فله سماحية أكبر */
  const hit = e => {
    const slop = e.pointerType === 'mouse' ? 3 : 14; let best = null;
    pages().forEach((w, i) => w.querySelectorAll('[data-h]').forEach(n => { const a = elRect(n); let d = Math.hypot(Math.max(a.left - e.clientX, 0, e.clientX - a.right), Math.max(a.top - e.clientY, 0, e.clientY - a.bottom)); if (!d && n.matches('.g-shape') && !n.style.background) d = Math.min(e.clientX - a.left, a.right - e.clientX, e.clientY - a.top, a.bottom - e.clientY); /* الشكل المفرغ يُختار من خطه */ const sz = a.width * a.height; if (d <= slop && (!best || d < best.d || d === best.d && sz < best.sz)) best = { key: n.dataset.h, i, d, sz }; }));
    if (best) return best;
    for (const [i, w] of pages().entries()) for (const z of Object.keys(ZONES)) { const n = find(w, z), a = n && n.getBoundingClientRect(); if (a && !(z === 'head' && SIZES[st.size].th) && e.clientX >= a.left && e.clientX <= a.right && e.clientY >= a.top && e.clientY <= a.bottom) return { key: z, i }; }
    return null;
  };
  /* ارتفاع الرأس أو التذييل بالسحب */
  const zoneH = () => { const z = ZONES[st.sel], lim = z && SIZES[st.size].lim[z[3]]; return lim && lim[0] < lim[1] && isPaged(st.size) ? { key: z[3], lim, sign: st.sel === 'head' ? 1 : -1, h: prefs.sizes[st.size][z[3]] } : null; };
  const setH = v => { const z = zoneH(); if (z && clamp(v, z.lim) !== z.h) { prefs.sizes[st.size][z.key] = clamp(v, z.lim); draw(1); changed(); } };
  const inBox = e => boxes.find(x => e.composedPath().includes(x)), multiKey = e => e.ctrlKey || e.metaKey || e.shiftKey;
  stage.addEventListener('pointerdown', e => {
    moved = false; tap = { clientX: e.clientX, clientY: e.clientY, pointerType: e.pointerType }; if (st.tab === 'GN' || e.button || drag) return; let bx = inBox(e);
    if (!bx) {
      if (e.pointerType !== 'mouse' || st.al || multiKey(e)) return; // الإصبع: الاختيار عند الرفع، حتى يبقى تمرير الصفحة ممكناً
      const h = hit(e); if (!h) return; select(h.key, h.i); bx = boxEl;
    } else if (multiKey(e)) return;
    const zh = zoneH(), g = zh ? [] : group(); if (!bx || !zh && !g.length) return; e.preventDefault(); boxEl.focus({ preventScroll: true });
    const w = boxEl.parentNode, k = w.getBoundingClientRect().width / st.last.widthMm;
    drag = { zh, g, id: e.pointerId, cx: e.clientX, cy: e.clientY, k, t: boxEl.offsetTop, d: [0, 0], el: boxEl, bh: boxEl.offsetHeight, at: boxes.map(x => [x, x.offsetLeft, x.offsetTop]), room: zh ? null : room(g), sn: zh ? null : lines(w, g) };
    bx.setPointerCapture(e.pointerId); boxes.forEach(x => x.classList.add('on'));
  });
  /* خطوط الإرشاد: حواف العناصر الأخرى ووسطها، ووسط الرأس أو التذييل أو المتن. الأفقي منها داخل المكان نفسه فقط */
  function lines(w, g) {
    const o = w.getBoundingClientRect(), keys = g.map(x => x.key), z = g[0].n.closest(ZQ), rs = g.map(x => elRect(x.n)), zr = z.getBoundingClientRect(), X = [(zr.left + zr.right) / 2], Y = [(zr.top + zr.bottom) / 2];
    w.querySelectorAll('[data-h]').forEach(n => { if (keys.includes(n.dataset.h)) return; const a = elRect(n); if (a.width < 1) return; X.push(a.right, a.left, (a.left + a.right) / 2); if (n.closest(ZQ) === z) Y.push(a.top, a.bottom, (a.top + a.bottom) / 2); });
    const l = Math.min(...rs.map(a => a.left)), r = Math.max(...rs.map(a => a.right)), t = Math.min(...rs.map(a => a.top)), b = Math.max(...rs.map(a => a.bottom));
    return { w, o, X, Y, mx: [(l + r) / 2, r, l], my: [(t + b) / 2, t, b] };
  }
  const guide = (v, h) => { stage.querySelectorAll('.ui-gl').forEach(n => n.remove()); if (!drag || !drag.sn) return; const s = drag.sn; [[v, 'v', 'left', s.o.left], [h, 'h', 'top', s.o.top]].forEach(([p, c, k, o]) => { if (p == null) return; const n = D.createElement('div'); n.className = 'ui-gl ' + c; n.style[k] = p - o + 'px'; s.w.appendChild(n); }); };
  stage.addEventListener('pointermove', e => {
    if (!drag || e.pointerId !== drag.id) return;
    // اهتزاز اليد أثناء الضغط ليس سحباً
    if (!drag.go && Math.hypot(e.clientX - drag.cx, e.clientY - drag.cy) < (e.pointerType === 'mouse' ? 3 : 6)) return; drag.go = true;
    if (drag.zh) { const z = drag.zh, n = Math.round((clamp(z.h + z.sign * (e.clientY - drag.cy) / drag.k, z.lim)) * 2) / 2, d = (n - z.h) * drag.k; drag.n = n; drag.el.style.height = drag.bh + d + 'px'; if (z.sign < 0) drag.el.style.top = drag.t - d + 'px'; return; }
    const one = drag.g.length === 1 && drag.g[0], at = [null, null];
    // خطوة نصف مليمتر، ويلتصق بالمكان الأصلي أو بخط عنصر آخر حين يقترب منه مليمتراً. Alt يوقف الالتصاق
    drag.d = [[e.clientX - drag.cx, one.x, drag.sn.mx, drag.sn.X], [e.clientY - drag.cy, one.y, drag.sn.my, drag.sn.Y]].map(([px, from, own, to], i) => {
      const raw = px / drag.k, r = drag.room.slice(i * 2, i * 2 + 2); if (!px) return 0;
      const step = one ? Math.round((from + raw) * 2) / 2 - from : Math.round(raw * 2) / 2; if (e.altKey) return clamp(step, r);
      let best = null; for (const m of own) for (const t of to) { const d = (t - m) / drag.k; if (Math.abs(d - raw) < 1 && d >= r[0] - .05 && d <= r[1] + .05 && (!best || Math.abs(d - raw) < Math.abs(best.d - raw) - .01)) best = { d, t }; }
      if (one && Math.abs(from + raw) < 1 && !(best && Math.abs(best.d - raw) < Math.abs(from + raw))) return clamp(-from, r);
      if (best) { at[i] = best.t; return clamp(best.d, r); } return clamp(step, r);
    });
    const [dx, dy] = drag.d; pages().forEach(w => drag.g.forEach(o => { const n = find(w, o.key); if (n) shift(n, o.x + dx, o.y + dy); }));
    drag.at.forEach(([x, l, t]) => { x.style.left = l + dx * drag.k + 'px'; x.style.top = t + dy * drag.k + 'px'; }); guide(...at);
  });
  let moved = false, tap = null; // الضغطة بعد السحب ليست اختياراً. ومتصفح الهاتف يزيح مكان click إلى أقرب عنصر، فيُؤخذ مكان الإصبع نفسه
  const drop = e => {
    if (!drag || e.pointerId !== drag.id) return; const d = drag, up = e.type === 'pointerup'; guide(); drag = null; boxes.forEach(x => x.classList.remove('on')); stage.querySelectorAll('.ui-gl').forEach(n => n.remove()); moved = !!(d.zh ? d.n != null : d.d[0] || d.d[1]);
    // بلا سحب لا يُعاد رسم المربعات، وإلا ضاع حدث click ولم تلغِ الضغطة الثانية الاختيار
    if (!d.go) { if (st.late) preview(1); st.late = false; return; }
    if (d.zh) { if (up && d.n != null && d.n !== d.zh.h) setH(d.n); else drawBox(); }
    else if (up && moved) store(d.g.map(o => [o.key, o.x + d.d[0], o.y + d.d[1]]));
    else { pages().forEach(w => d.g.forEach(o => { const n = find(w, o.key); if (n) shift(n, o.x, o.y); })); drawBox(); }
    if (st.late) preview(1); st.late = false;
  };
  stage.addEventListener('pointerup', drop); stage.addEventListener('pointercancel', drop);
  stage.addEventListener('click', e => {
    const was = moved, at = tap || e; moved = false; if (st.tab === 'GN' || was) return; const bx = inBox(e);
    if (multiKey(e) && !st.al) { if (ZONES[st.sel]) st.sel = ''; st.al = true; }
    // مربع المختار أوسع من عنصره وقد يغطي جاره: الضغطة على الجار نفسه تختاره
    if (st.al) { const on = hit(at), h = bx && !(on && on.d <= 2 && !all().includes(on.key)) ? { key: bx.dataset.k } : on; return h && !ZONES[h.key] ? pick(h.key, h.i) : undefined; }
    // ما بداخل الشكل المختار يُختار بالضغط عليه
    if (bx) { const h = isShape(item()) && hit(at); if (h && h.key !== st.sel && !ZONES[h.key]) select(h.key, h.i); return; } const h = hit(at); if (h) { if (h.key !== st.sel) select(h.key, h.i); } else if (st.sel) select('');
  });
  stage.addEventListener('keydown', e => { const m = { ArrowRight: [1, 0], ArrowLeft: [-1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key]; if (e.key === 'Escape' && (st.sel || st.al)) return select(''); if (!m || !boxes.includes(e.target)) return; e.preventDefault(); const z = zoneH(); if (z) setH(z.h + z.sign * m[1] * .5); else nudge(...m); if (boxEl) boxEl.focus({ preventScroll: true }); });

  /* المعاينة */
  // عند ترتيب الرأس على شاشة صغيرة تملأ الصفحة العرض، ليسهل السحب بالإصبع
  const fit = () => {
    const r = st.last; ui.querySelectorAll('[data-zoom]').forEach(b => b.setAttribute('aria-pressed', b.dataset.zoom === st.zoom)); if (!r) return;
    const px = 96 / 25.4, pad = 26, w = r.widthMm * px, h = r.heightMm * px, wide = (st.sel || st.al) && st.tab !== 'GN' && W.innerWidth <= 860, auto = Math.min((stage.clientWidth - pad) / w, wide || r.heightMm > r.widthMm * 1.8 ? 9 : (stage.clientHeight - pad) / h, 2), z = st.zoom === 'fit' ? Math.max(.15, auto) : +st.zoom / 100;
    stage.querySelectorAll('.wrap').forEach(n => { n.style.width = w * z + 'px'; n.style.height = h * z + 'px'; n.firstElementChild.style.transform = `scale(${z})`; });
    drawBox();
  };
  let seq = 0, timer;
  const preview = now => {
    clearTimeout(timer); timer = setTimeout(async () => {
      const my = ++seq;
      try {
        const r = await build({ vars: opts.vars, org, doc: docs[st.doc], prefs, size: st.size, target: st.target, count: 2, sample: true }); if (my !== seq) return;
        if (drag) { st.late = true; return; }
        st.last = r; st.q = r.logoQ; const y = stage.scrollTop, foc = boxEl && s.box.getRootNode().activeElement === boxEl; stage.textContent = '';
        r.pages.forEach(p => { const w = D.createElement('div'); w.className = 'wrap'; w.appendChild(p); if (p.matches('.pe-blank-page')) w.insertAdjacentHTML('beforeend', '<span class="bl">ظهر الورقة فارغ</span>'); stage.appendChild(w); }); fit(); stage.scrollTop = y; if (foc && boxEl) boxEl.focus({ preventScroll: true });
        const all = r.warnings.map(w => [w.msg, '']).concat([r.note, r.duplexHint].filter(Boolean).map(m => [m, 'ok'])), n = r.pages.filter(p => !p.matches('.pe-blank-page')).length; $('.ui-warn').hidden = !all.length; $('.ui-warn').innerHTML = all.map(([m, k]) => `<div class="${k}"><i></i><span>${esc(m)}</span></div>`).join('');
        $('.ui-info').textContent = `${r.sizeName} · ${n === 1 ? 'صفحة واحدة' : n === 2 ? 'صفحتان' : n + (n < 11 ? ' صفحات' : ' صفحة')}`; if (r.copies === 2) $('.ui-info').textContent += ' (نسختان)';
      } catch (e) { if (my === seq) { $('.ui-warn').hidden = false; $('.ui-warn').textContent = 'تعذّرت المعاينة: ' + e.message; } }
    }, now ? 0 : 120);
  };
  /* التراجع: نسخة من الإعدادات قبل كل تعديل. تعديلات متتابعة لخانة واحدة (كتابة، تحريك مؤشر) خطوة واحدة */
  const copy = v => Array.isArray(v) ? v.map(copy) : v && typeof v === 'object' ? Object.fromEntries(Object.entries(v).map(([k, x]) => [k, copy(x)])) : v;
  const snap = () => ({ prefs: copy(prefs), org: copy(org) }), hist = { un: [], re: [], cur: snap(), tag: '', t: 0 };
  const unBtns = () => { $('[data-a=undo]').disabled = !hist.un.length; $('[data-a=redo]').disabled = !hist.re.length; };
  const record = tag => { const now = Date.now(); if (!tag || tag !== hist.tag || now - hist.t > 1200) { hist.un.push(hist.cur); if (hist.un.length > 60) hist.un.shift(); } hist.re = []; hist.cur = snap(); hist.tag = tag || ''; hist.t = now; unBtns(); };
  const travel = (from, to) => {
    if (!from.length) return; to.push(hist.cur); hist.cur = from.pop(); hist.tag = '';
    prefs = normalize({ ...copy(hist.cur.prefs), fonts: prefs.fonts }); org = copy(hist.cur.org); // الخطوط المضافة لا يشملها التراجع: ملفاتها محفوظة على الجهاز
    st.more = st.more.filter(elOf); if (st.sel && !ZONES[st.sel] && !elOf(st.sel)) st.sel = st.more.shift() || ''; draw(1); unBtns(); changed('', true);
  };
  const changed = (tag, skip) => { if (!skip) record(tag); unsaved(true); if (opts.onChange) opts.onChange({ prefs, org }); preview(); };

  const onInput = e => {
    const t = e.target, p = t.dataset.p;
    if (t.dataset.size !== undefined && t.tagName === 'SELECT') { if (e.type === 'change') { st.size = t.value; st.tab = tabOf(st.size); st.doc = sampleFor(st.size); draw(); preview(1); } return; }
    if (t.dataset.addz !== undefined) return;
    if (t.dataset.adds !== undefined) { if (e.type === 'change' && t.value) addShape(t.value); return; }
    if (t.dataset.addk !== undefined) { if (e.type === 'change' && t.value) { st.addZone = ui.querySelector('[data-addz]').value; addCopy(t.value); } return; }
    if (t.dataset.place !== undefined) { if (e.type === 'change') place(t.value); return; }
    if (t.dataset.var !== undefined) {
      const x = set.querySelector(`[data-p="${t.dataset.var}"]`); if (e.type !== 'change' || !t.value || !x) return;
      if (t.value[0] === '@') { const it = item(); st.addZone = it ? it.zone : 'foot'; return addCopy(t.value.slice(1)); }
      const a = x.selectionStart == null ? x.value.length : x.selectionStart, z = x.selectionEnd == null ? a : x.selectionEnd, v = `{${t.value}}`; x.value = x.value.slice(0, a) + v + x.value.slice(z); t.value = ''; x.focus(); x.setSelectionRange(a + v.length, a + v.length); x.dispatchEvent(new Event('input', { bubbles: true })); return;
    }
    if (t.dataset.on !== undefined) { if (e.type === 'change') { const y = prefs.sizes[st.size].sty, o = y[st.sel] = y[st.sel] || {}; if (t.checked) delete o.off; else o.off = true; draw(1); changed(); } return; }
    if (t.dataset.cur !== undefined) { if (e.type === 'change') setCur(t.value); return; }
    if (t.dataset.alk !== undefined) { if (e.type === 'change') pick(t.dataset.alk); return; }
    if (t.dataset.vis !== undefined) { if (e.type === 'change') setVisible(t.dataset.vis, t.checked); return; }
    if (t.dataset.pv === 'doc') { if (e.type === 'change') { st.doc = t.value; if (st.tab === 'GN') st.size = (prefs.docTypes[docs[st.doc].type] || {}).size || st.size; preview(1); } return; }
    if (t.dataset.file) { if (e.type === 'change') readFile(t); return; }
    if (!p) return;
    if (p === '@target') { st.target = t.value; return preview(1); }
    let v = t.type === 'checkbox' ? t.checked : t.dataset.n || /Weight$|decimals$|\.sty\.\w+\.w$/.test(p) ? parseFloat(t.value) : /reverse$/.test(p) ? t.value === 'true' : t.value;
    if (typeof v === 'number') { if (!isFinite(v)) return; if (t.dataset.n) { const r = [+t.min, +t.max]; if (e.type === 'change' || t.type === 'range') v = clamp(v, r); else if (v < r[0] || v > r[1]) return; set.querySelectorAll(`[data-p="${p}"]`).forEach(x => { if (x !== t || e.type === 'change') x.value = v; }); } }
    if (e.type === 'change' && t.type !== 'checkbox' && String(get(p)) === String(v)) { if (/\.(bg|lc)$/.test(p)) draw(1); return; } // زر «إزالة» يظهر بعد إغلاق لوح الألوان
    put(p, v); if (p === 'general.logoShape') Object.values(prefs.sizes).forEach(z => { if (z.sty.logo) delete z.sty.logo.bw; });
    if (/^sizes\.\w+\.logo$/.test(p) && !(prefs.sizes[st.size].sty.logo || {}).bw) set.querySelectorAll('[data-p$=".sty.logo.bw"]').forEach(x => { x.value = logoW(prefs.sizes[st.size]); });
    // نُقل العنصر إلى نطاق آخر: مكانه القديم لا معنى له فيه
    if (/^items\.\d+\.zone$/.test(p)) { const i = item(); Object.values(prefs.sizes).forEach(z => { delete z.pos[i.id]; }); if (v === 'body') { i.at = i.at || 'after'; i.on = i.on || 'all'; } if (ZONES[v][2]) prefs.sizes[st.size].show[ZONES[v][2]] = true; if (GFX[i.kind]) makeRoom(i.kind, v, prefs.sizes[st.size].sty[i.id] || {}); draw(1); }
    // الملء يحتاج عرضاً وارتفاعاً، فيبدآن من المقاس الظاهر
    if (/\.fit$/.test(p)) { const y = prefs.sizes[st.size].sty[st.sel], g = natural(st.sel); if (y.fit) { y.bw = y.bw || g[0]; y.bh = y.bh || g[1]; } else delete y.fit; draw(1); }
    if (t.tagName === 'SELECT') set.querySelectorAll(`select[data-p="${p}"]`).forEach(x => { x.value = t.value; }); if (/logoShape$|general\.dual$|\.show\.|\.cal$|\.wm$|\.line$|\.fs$/.test(p)) draw(1); if (/^items\./.test(p)) { const o = set.querySelector('[data-hsel] option:checked, .ui-eh b'); if (o) o.textContent = itemName(item()); }
    if (/^docTypes\./.test(p)) { const ty = p.split('.')[1]; if (docs[ty]) { st.doc = ty; st.size = prefs.docTypes[ty].size; $('[data-pv=doc]').value = ty; } }
    changed(p);
  };
  ui.addEventListener('input', onInput); ui.addEventListener('change', onInput);
  /* سحب العنصر في القائمة يغيّر طبقته. تتحرك الصفوف الأخرى حوله، فيبقى المقبض تحت الإصبع */
  ui.addEventListener('pointerdown', e => {
    const g = e.target.closest('.ui-grip'); if (!g || e.button) return; e.preventDefault();
    const row = g.parentNode, box = row.parentNode, before = [...box.children].map(x => x.dataset.k); g.setPointerCapture(e.pointerId); row.classList.add('drag');
    const move = ev => {
      const r = set.getBoundingClientRect(); if (ev.clientY < r.top + 40) set.scrollTop -= 12; else if (ev.clientY > r.bottom - 40) set.scrollTop += 12;
      for (let p = row.previousElementSibling; p && ev.clientY < p.getBoundingClientRect().bottom - p.offsetHeight / 2; p = row.previousElementSibling) box.insertBefore(p, row.nextSibling);
      for (let n = row.nextElementSibling; n && ev.clientY > n.getBoundingClientRect().top + n.offsetHeight / 2; n = row.nextElementSibling) box.insertBefore(n, row);
    };
    const end = () => { g.removeEventListener('pointermove', move); g.removeEventListener('pointerup', end); g.removeEventListener('pointercancel', end); row.classList.remove('drag'); const now = [...box.children].map(x => x.dataset.k); if (now.join() !== before.join()) reorder(now); };
    g.addEventListener('pointermove', move); g.addEventListener('pointerup', end); g.addEventListener('pointercancel', end);
  });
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
  /* حدود حركة كل عنصر في مقاس، كما يرسمه المحرك */
  const limits = async size => { const r = await build({ vars: opts.vars, org, doc: docs[st.doc], prefs, size, target: st.target, count: 2, sample: true }), o = {}; r.pages.forEach(p => p.querySelectorAll('[data-lim]').forEach(n => { o[n.dataset.h] = o[n.dataset.h] || { lim: n.dataset.lim.split(',').map(Number), x: +n.dataset.x, y: +n.dataset.y, g: n.dataset.g.split(',').map(Number) }; })); return { o, warn: r.warnings.filter(w => w.code === 'head').length, msgs: r.warnings.map(w => w.msg) }; };
  /* ينسخ الترتيب بنسبة المكان لا بالمليمتر: ما كان في أقصى اليسار يبقى في أقصى اليسار مهما كان عرض الورقة */
  async function copyLayout() {
    const from = st.size, src = copy(prefs.sizes[from]), a = SIZES[from], same = x => isTh(from) ? isTh(x) : isPaged(x), to = tabs.flatMap(t => t[2]).filter(x => x !== from && same(x)), first = await limits(from), was = first.o, bad = [], was0 = prefs, zoneOf = k => elOf(k).zone;
    const sides = (m, v, i) => { const l = m.g[i] + v[i], n = m.g[i + 2]; return [l + n, l, l + n / 2]; }, near = (p, q) => p.findIndex((n, i) => Math.abs(n - q[i]) < .3);
    for (const x of to) {
      const t = prefs.sizes[x], z = SIZES[x], keep = t.sty.body || {}, own = src.sty.body || {}, body = Object.fromEntries(Object.entries({ bg: own.bg, wm: own.wm, wo: own.wo, wz: own.wz, lh: keep.lh, ts: keep.ts }).filter(e => e[1] !== undefined));
      t.show = { ...src.show }; t.sty = { ...copy(src.sty), body }; if (!Object.keys(body).length) delete t.sty.body; t.pos = {};
      for (const k of Object.keys(DIMS)) if (a.def[k] && z.def[k]) t[k] = clamp(Math.round(z.def[k] * src[k] / a.def[k] * 2) / 2, z.lim[k]);
      // مربعات النص والصور بنسبة عرض الورقتين، وارتفاعها بنسبة ارتفاع النطاق
      for (const { key, item, zone } of els()) { const y = t.sty[key], d = zone === 'foot' ? 'ft' : 'hd'; if (y && isShape(item)) {
        const q = (z.w - 2 * z.mx) / (a.w - 2 * a.mx), v = zone === 'body' || !src[d] ? (z.h || 1) / (a.h || z.h || 1) : t[d] / src[d], m = item.shape === 'oval' && Math.abs(y.bw - y.bh) < .3 && Math.min(q, v); // الدائرة تبقى دائرة
        for (const [e, f] of [['bw', m || q], ['bh', m || v]]) if (y[e]) y[e] = clamp(Math.round(y[e] * f * 2) / 2, SHAPE_R[e]); continue;
      } if (!y || !isText(key, item) && !(item && item.kind === 'image')) continue; if (y.bw) y.bw = clamp(Math.round(y.bw * (z.w - 2 * z.mx) / (a.w - 2 * a.mx) * 2) / 2, STY.bw); if (y.bh && zone !== 'body' && src[d]) y.bh = clamp(Math.round(y.bh * t[d] / src[d] * 2) / 2, STY.bh); } t.headSize = src.headSize;
      const now = (await limits(x)).o; if (prefs !== was0) return;
      // ما تحرك نصف الطريق إلى الحافة يتحرك نصف الطريق إليها في المقاس الآخر
      const move = (d, p, q) => { const i = d < 0 ? 0 : 1; return Math.abs(p[i]) < .2 ? 0 : clamp(d / p[i], [0, 1]) * q[i]; };
      const keys = Object.keys(now).filter(k => was[k]), done = keys.filter(k => !src.pos[k]), at = Object.fromEntries(done.map(k => [k, [now[k].x, now[k].y]]));
      for (const [k, v] of Object.entries(src.pos)) {
        const p = was[k], q = now[k]; if (!elOf(k)) continue;
        // عنصر غير ظاهر في المستند المعروض: بنسبة عرض الورقتين
        if (!p || !q) { t.pos[k] = [v[0] * z.w / a.w, v[1] * (z.def.hd || 1) / (a.def.hd || 1)]; continue; }
        const r = [move(p.x, p.lim, q.lim), move(p.y, p.lim.slice(2), q.lim.slice(2))];
        // وما كان محاذياً لعنصر آخر يبقى محاذياً له
        for (const i of [0, 1]) for (const j of done) {
          if (i && zoneOf(j) !== zoneOf(k)) continue; const n = near(sides(p, [p.x, p.y], i), sides(was[j], [was[j].x, was[j].y], i)); if (n < 0) continue;
          r[i] = clamp(r[i] + sides(now[j], at[j], i)[n] - sides(q, r, i)[n], q.lim.slice(i * 2)); break;
        }
        at[k] = r; done.push(k); t.pos[k] = r.map(n => Math.round(n * 10) / 10 || 0);
      }
      if (!first.warn && (await limits(x)).warn) bad.push(z.n);
    }
    prefs = normalize(prefs); draw(1); changed(); msg(`نُسخ الترتيب إلى ${to.map(x => SIZES[x].n).join('، ')}.${bad.length ? ` راجع ${bad.join('، ')}: فيه عناصر متداخلة` : ''}`, bad.length ? 'err' : '');
  }
  async function headLayout(key) {
    const h = HEADS[key], sz = prefs.sizes[st.size], z = SIZES[st.size], keys = Object.keys(ELS).filter(k => ELS[k][2] === 'head'), W = z.w - 2 * z.mx, cols = ['right', 'center', 'left'].filter(c => h[c]), used = cols.flatMap(c => h[c].flat());
    const clear = () => { keys.forEach(k => { delete sz.pos[k]; }); prefs.items.forEach(i => { if (i.zone === 'head' && !isShape(i)) delete sz.pos[i.id]; }); };
    const { line, lw, lc } = sz.sty.head || {}, own = Object.fromEntries(Object.entries({ line: line === 'none' ? undefined : line, lw, lc }).filter(e => e[1] !== undefined));
    clear(); delete sz.sty.head; if (Object.keys(own).length) sz.sty.head = own; sz.hd = z.def.hd; sz.show.header = true;
    ['title', 'num', 'date', 'logo', 'name', 'barcode', 'qr', 'code', 'sub', 'reg', 'tax'].forEach(k => { const x = ['sub', 'reg', 'tax'].includes(k) ? 'info' : k; sz.show[k] = !movedTo(x, sz) && (!cols.length || used.includes(x)); });
    if (h.bg) sz.sty.head = { line: 'none', ...own, bg: prefs.general.accent };
    // زيادة الارتفاع تغيّر أحجام العناصر، فيُعاد القياس حتى يتسع الرأس لها
    for (let n = 0; cols.length && n < 4; n++) {
      const m = (await limits(st.size)).o, gap = v => v.x.some(e => e.k === 'qr') ? 1.9 : .8;
      const rows = cols.map(c => { const v = h[c].map(x => x.filter(k => m[k]).map(k => ({ k, g: m[k].g }))).filter(x => x.length).map(x => ({ x, h: Math.max(...x.map(e => e.g[3])), w: x.reduce((n, e) => n + e.g[2], 0) + 2 * (x.length - 1) })); return { c, v, h: v.reduce((n, x, i) => n + x.h + (i < v.length - 1 ? gap(x) : 0), 0) }; });
      const hd = clamp(Math.ceil((Math.max(...rows.map(r => r.h)) + 1.2) * 2) / 2, z.lim.hd); if (hd > sz.hd && n < 3) { sz.hd = hd; continue; }
      for (const r of rows) { let y = Math.max(0, (sz.hd - .7 - r.h) / 2); for (const v of r.v) { let x = r.c === 'right' ? W : r.c === 'center' ? (W + v.w) / 2 : v.w; for (const { k, g } of v.x) { sz.pos[k] = [x - g[2] - g[0], y + (v.h - g[3]) / 2 - g[1]]; x -= g[2] + 2; } y += v.h + gap(v); } }
      break;
    }
    prefs = normalize(prefs); draw(1); changed();
  }
  /* كل ضغطة تنتقل إلى الاقتراح التالي الذي يتسع بلا تداخل. لا يُظهر ولا يُخفي شيئاً */
  async function autoLayout(zone) {
    const size = st.size, z = SIZES[size], name = ZONES[zone][0].replace(' كله', ''), d = ZONES[zone][3], W = z.w - 2 * z.mx, sz = prefs.sizes[size], was = prefs;
    const mine = prefs.items.filter(i => i.zone === zone && !isShape(i) && !(sz.sty[i.id] || {}).off), done = (i, n) => { prefs = normalize(prefs); draw(1); changed(); msg(`${name}: اقتراح ${i + 1} من ${n}`); };
    if (zone === 'body') {
      if (!mine.length) return msg('لا عناصر مضافة في المتن. أضف نصاً أو صورة أو رمزاً من «إضافة عنصر» أولاً', 'err');
      const seen = [], list = AUTO.body.filter(v => { const k = mine.map(i => (isText(i.id, i) ? v.slice(0, 2) : v.slice(2)).join()).join('|'); return !seen.includes(k) && seen.push(k); });
      const now = v => mine.every(i => { const [at, al] = isText(i.id, i) ? v : v.slice(2); return i.at === at && i.align === al && !sz.pos[i.id]; }), n = (list.findIndex(now) + 1) % list.length, v = list[n];
      mine.forEach(i => { [i.at, i.align] = isText(i.id, i) ? v : v.slice(2); delete sz.pos[i.id]; }); return done(n, list.length);
    }
    const first = (await limits(size)).o; if (prefs !== was || st.size !== size) return;
    // عنصر منقول يأخذ مكان أصله، وما عداه مضاف
    const base = Object.keys(ELS).filter(k => ELS[k][2] === zone), here = [...base, ...mine.map(i => i.id)].filter(k => first[k] && els().some(e => e.key === k && e.zone === zone)), role = {}, extra = [];
    here.forEach(k => { const i = mine.find(x => x.id === k), a = i ? i.of || (i.kind === 'date' ? 'date' : i.kind) : k; if (base.includes(a) && !role[a]) role[a] = k; else extra.push(k); });
    if (!here.length) return msg(`لا عناصر ظاهرة في ${name}`, 'err');
    const node = n => Array.isArray(n) ? pack('row', n) : n.col ? pack('col', n.col) : n === 'extra' ? extra : role[n] ? [role[n]] : [], pack = (t, l) => { const a = l.flatMap(node); return a.length > 1 ? [{ t, a }] : a; };
    const list = [], seen = []; for (const t of AUTO[zone]) { const o = Object.fromEntries(Object.entries(t).map(([c, l]) => [c, pack('col', l)[0]]).filter(e => e[1])), k = JSON.stringify(o); if (!seen.includes(k)) { seen.push(k); list.push(o); } }
    const sig = [size, zone, ...here].join(), last = st.auto && st.auto.sig === sig ? st.auto : { i: -1 }, hd0 = last.now === sz[d] ? last.hd : sz[d];
    let m; const gap = k => typeof k === 'string' && (k === role.qr || (mine.find(i => i.id === k) || {}).kind === 'qr') ? 2 : 1;
    const box = n => { if (typeof n === 'string') return { w: m[n].g[2], h: m[n].g[3] }; const b = n.a.map(box), sum = (f, g) => b.reduce((s, x) => s + x[f], 0) + g, max = f => Math.max(...b.map(x => x[f])); return n.t === 'row' ? { w: sum('w', 2.5 * (b.length - 1)), h: max('h') } : { w: max('w'), h: sum('h', n.a.slice(1).reduce((s, x, i) => s + Math.max(gap(x), gap(n.a[i])), 0)) }; };
    // x حافة يمين العنصر من يسار النطاق
    const put = (n, x, y, al) => { const b = box(n); if (typeof n === 'string') { sz.pos[n] = [x - b.w - m[n].g[0], y - m[n].g[1]]; return; } n.a.forEach((c, i) => { const q = box(c); if (n.t === 'row') { put(c, x, y + (b.h - q.h) / 2, role.qr && JSON.stringify(c).includes(`"${role.qr}"`) ? 'center' : 'right'); x -= q.w + 2.5; } else { put(c, al === 'right' ? x : al === 'left' ? x - b.w + q.w : x - (b.w - q.w) / 2, y, al); y += q.h + (n.a[i + 1] ? Math.max(gap(c), gap(n.a[i + 1])) : 0); } }); };
    const keep = copy(sz), reset = () => { for (const k of here) if (keep.pos[k]) sz.pos[k] = keep.pos[k].slice(); else delete sz.pos[k]; sz[d] = keep[d]; };
    for (let step = 1; step <= list.length; step++) {
      const i = (last.i + step) % list.length, o = list[i]; let ok = false; sz[d] = hd0;
      // زيادة الارتفاع تغيّر أحجام العناصر، فيُعاد القياس
      for (let n = 0; n < 4; n++) {
        m = (await limits(size)).o; if (prefs !== was || st.size !== size) return; if (here.some(k => !m[k])) break;
        const b = Object.fromEntries(Object.entries(o).map(([c, x]) => [c, box(x)])), w = c => b[c] ? b[c].w : 0, need = Math.max(...Object.values(b).map(x => x.h)) + 1.2;
        const l = w('left') ? w('left') + 2 : 0, rt = w('right') ? W - w('right') - 2 : W; if (l + w('center') > rt) break;
        const hd = clamp(Math.ceil(need * 2) / 2, z.lim[d]); if (hd > sz[d]) { sz[d] = hd; continue; } if (need > sz[d] + .6) break;
        const mid = clamp((W + w('center')) / 2, [l + w('center'), rt]);
        for (const [c, x] of Object.entries(o)) put(x, c === 'right' ? W : c === 'left' ? b[c].w : mid, Math.max(0, (sz[d] - .7 - b[c].h) / 2), c);
        const msgs = (await limits(size)).msgs; ok = !msgs.some(t => here.some(k => t.includes(`«${nameOf(k)}»`))); if (prefs !== was || st.size !== size) return; break;
      }
      if (ok) { st.auto = { sig, i, hd: hd0, now: sz[d] }; return done(i, list.length); } reset();
    }
    msg(`لم أجد ترتيباً يتسع له ${name}. صغّر عنصراً أو أخفِه، ثم جرّب مرة أخرى`, 'err');
  }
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
  /* الشكل يبدأ في هذا المقاس وحده، وسط مكانه */
  function addShape(k) {
    if (prefs.items.length >= MAX_ITEMS) return msg(`الحد الأعلى ${MAX_ITEMS} عنصراً مضافاً`, 'err');
    st.addZone = ui.querySelector('[data-addz]').value; const z = SIZES[st.size], body = st.addZone === 'body', W = z.w - 2 * z.mx, w = Math.min({ line: 60, vline: 0, rect: 45, oval: 15 }[k], W);
    if (!z.th) prefs.sizes[st.size].pos[nextId()] = [-Math.round((W - w) / 2), body ? 10 : 1];
    addItem({ kind: 'shape', shape: k }, { ...(k !== 'vline' && { bw: w }), ...(k !== 'line' && { bh: 15 }) });
  }
  function addItem(o, y) {
    const id = nextId(), zone = ZONES[st.addZone] ? st.addZone : 'head';
    prefs.items.push({ id, zone, ...o, ...(o.kind !== 'image' && { color: '#111111', align: zone === 'body' && !isShape(o) ? 'right' : 'center' }), ...(zone === 'body' && { at: 'after', on: 'all' }) }); if (ZONES[zone][2]) prefs.sizes[st.size].show[ZONES[zone][2]] = true;
    if (y) Object.entries(prefs.sizes).forEach(([k, z]) => { z.sty[id] = k === st.size ? { ...y } : { off: true }; }); // النسخة تبدأ في هذا المقاس وحده
    select(id); changed(); const t = set.querySelector('[data-p$=".text"]'); if (t && o.kind === 'text' && !y) { t.focus(); t.select(); }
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
    const src = cv.toDataURL('image/png');
    if (k === 'item') { if (st.newImg) return addItem({ kind: 'image', src }); const i = item(); if (i) i.src = src; } else { org[k] = src; if (k === 'logo' && prefs.general.logoShape === 'square' && Math.abs(w / h - 1) > .15) { prefs.general.logoShape = 'auto'; st.q = w / h; } }
    draw(1); changed();
  }
  let tipEl; const hideTip = () => { if (tipEl) { tipEl.remove(); tipEl = null; } };
  ui.addEventListener('click', async e => {
    const b = e.target.closest('button'), had = tipEl; hideTip(); if (!e.target.closest('.ui-ex') && !(b && b.dataset.a === 'more')) $('.ui-ex').classList.remove('open'); if (!b) return; const d = b.dataset;
    if (d.tip) { e.preventDefault(); if (had && had.src === b) return; tipEl = D.createElement('div'); tipEl.src = b; tipEl.className = 'ui-tip'; tipEl.textContent = d.tip; ui.appendChild(tipEl); const r = b.getBoundingClientRect(), w = tipEl.offsetWidth; tipEl.style.top = Math.min(r.bottom + 6, W.innerHeight - tipEl.offsetHeight - 8) + 'px'; tipEl.style.left = clamp(r.right - w, [8, Math.max(8, W.innerWidth - w - 8)]) + 'px'; return; }
    if (d.pt) { if (d.pt === 'gen') st.tab = 'GN'; else { st.tab = tabOf(st.size); st.pt = d.pt; } st.al = false; st.more = []; st.add = false; if (d.pt !== 'el') st.sel = ''; draw(); return preview(1); }
    if (d.fold) { st.closed[d.fold] = !st.closed[d.fold]; return draw(1); }
    if (d.gsub) { st.gsub = d.gsub; return draw(); }
    if (d.step) { const sz = prefs.sizes[st.size], keys = layered(SIZES[st.size], sz, elOf(st.sel).zone).map(x => x.key), i = keys.indexOf(st.sel), j = i + +d.step; if (keys[j] === undefined) return; keys.splice(j, 0, keys.splice(i, 1)[0]); return reorder(keys); }
    if (d.pick !== undefined) return st.al && d.pick && !ZONES[d.pick] ? pick(d.pick) : select(d.pick);
    if (d.tab) { st.tab = d.tab; const t = tabs.find(x => x[0] === d.tab)[2]; if (t.length) { st.size = t[0]; st.doc = sampleFor(st.size); } draw(); b.scrollIntoView({ inline: 'nearest', block: 'nearest' }); return preview(1); }
    if (d.size) { st.size = d.size; st.doc = sampleFor(st.size); draw(); return preview(1); }
    if (d.a === 'additem') { st.add = !st.add; draw(1); return; }
    if (d.a === 'winx') { if (st.al) { st.sel = ''; st.more = []; } st.al = st.add = false; draw(1); return fit(); }
    if (d.a === 'addwm') {
      if (!org.logo) { select('logo'); return msg('ارفع الشعار أولاً، ثم أضف العلامة المائية', 'err'); }
      const y = prefs.sizes[st.size].sty; if (!(y.body || {}).wm) { y.body = { ...y.body, wm: true }; changed(); } return select('body');
    }
    if (d.add) {
      if (prefs.items.length >= MAX_ITEMS) return msg(`الحد الأعلى ${MAX_ITEMS} عنصراً مضافاً`, 'err');
      st.addZone = ui.querySelector('[data-addz]').value; if (d.add === 'image') { st.newImg = true; return set.querySelector('[data-file=item]').click(); }
      return addItem(d.add === 'text' ? { kind: 'text', text: 'نص جديد' } : { kind: 'date', cal: d.add, text: d.add === 'hijri' ? 'التاريخ الهجري' : 'التاريخ الميلادي' });
    }
    if (d.a === 'itemimg') { st.newImg = false; return set.querySelector('[data-file=item]').click(); }
    if (d.a === 'itemdel') { const id = st.sel; prefs.items = prefs.items.filter(i => i.id !== id); Object.values(prefs.sizes).forEach(z => { delete z.pos[id]; delete z.sty[id]; }); select(''); return changed(); }
    if (d.a === 'notc') { const y = prefs.sizes[st.size].sty[st.sel]; if (y) delete y.tc; draw(1); return changed(); }
    if (d.a === 'tcall') return colorAll();
    if (d.a === 'colsall' || d.a === 'colsoff') return colsAll(d.a === 'colsoff');
    if (d.a === 'nolc') { delete prefs.sizes[st.size].sty[st.sel].lc; draw(1); return changed(); }
    if (d.a === 'nobox') { const y = prefs.sizes[st.size].sty[st.sel]; if (y) { delete y.bw; delete y.bh; delete y.fit; } draw(1); return changed(); }
    if (d.a === 'nobg') { delete prefs.sizes[st.size].sty[st.sel].bg; draw(1); return changed(); }
    if (d.a === 'undo') return travel(hist.un, hist.re);
    if (d.a === 'redo') return travel(hist.re, hist.un);
    // يبدأ وينتهي بلا اختيار، فلا يدخل في المحاذاة عنصر كان مختاراً قبلها
    if (d.a === 'align') { st.al = !st.al; st.add = false; st.sel = ''; st.more = []; draw(1); return fit(); }
    if (d.al) return align(d.al);
    if (d.a === 'copypos') { $('.ui-ex').classList.remove('open'); b.disabled = true; try { await copyLayout(); } catch (x) { msg('تعذّر النسخ: ' + x.message, 'err'); } b.disabled = false; return; }
    if (d.head) return headLayout(d.head);
    if (d.auto) { if (st.busy) return; st.busy = true; try { await autoLayout(d.auto); } catch (x) { msg('تعذّر الترتيب: ' + x.message, 'err'); } st.busy = false; return; }
    if (d.mv) return nudge(...d.mv.split(',').map(Number));
    if (d.a === 'posone') { const p = prefs.sizes[st.size].pos, l = all().filter(k => p[k]); if (l.length) { l.forEach(k => { delete p[k]; }); draw(1); changed(); } return; }
    if (d.a === 'posall') { if (Object.keys(prefs.sizes[st.size].pos).length) { prefs.sizes[st.size].pos = {}; changed(); } return; }
    if (d.zoom) { st.zoom = d.zoom; return fit(); }
    if (d.preset) { prefs = applyPreset(prefs, d.preset); draw(1); changed(); return; }
    if (d.up) return ui.querySelector(`[data-file="${d.up}"]`).click();
    if (d.rm) { org[d.rm] = ''; draw(1); return changed(); }
    if (d.a === 'more') return $('.ui-ex').classList.toggle('open');
    if (d.a) $('.ui-ex').classList.remove('open');
    if (d.a === 'save') {
      try { let done; if (opts.onSave) done = await opts.onSave({ prefs: normalize(prefs), org: { ...org } }); else W.localStorage.setItem(key, JSON.stringify({ prefs, org })); unsaved(false); msg(typeof done === 'string' ? done : 'تم الحفظ'); } catch (x) { msg('تعذّر الحفظ: ' + x.message, 'err'); }
    }
    if (d.a === 'test') { b.disabled = true; try { await print({ vars: opts.vars, org, doc: docs[st.doc], prefs, size: st.size, target: st.target, test: true }); } catch (x) { msg('تعذّرت الطباعة: ' + x.message, 'err'); } b.disabled = false; }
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
  ui.addEventListener('keydown', e => { if (!(e.ctrlKey || e.metaKey) || e.altKey || /^(text|number)$/.test(e.target.type) || e.target.tagName === 'TEXTAREA') return; const k = e.code; if (k !== 'KeyZ' && k !== 'KeyY') return; e.preventDefault(); if (k === 'KeyY' || e.shiftKey) travel(hist.re, hist.un); else travel(hist.un, hist.re); });
  const ro = new ResizeObserver(() => { if (st.zoom === 'fit') fit(); }); ro.observe(stage);
  draw(); s.ready.then(() => preview(1)); Promise.all(prefs.fonts.filter(x => x.src === 'file').map(x => fileFont(x.name)));
  return { get: () => ({ prefs: normalize(prefs), org: { ...org } }), set: v => { if (v.prefs) prefs = normalize(v.prefs); if (v.org) org = { ...org, ...v.org }; hist.un = []; hist.re = []; hist.cur = snap(); unBtns(); draw(1); preview(); }, theme: t => { ui.dataset.theme = t; }, action: a => { const b = $(`.ui-foot [data-a="${a}"]`); if (!b) return; if (b.disabled) return msg('«نسخ الترتيب» من تبويبي «العناصر» و«الصفحة» في مقاسات الورق والحراري', 'err'); b.click(); }, message: msg, destroy: () => { ro.disconnect(); s.box.textContent = ''; } };
}

return { VERSION, CURRENCIES: CURS, COUNTRIES: CTRY, amountWords, SIZES, DOC_TYPES, PRESETS, defaults, normalize, compactPrefs, exportPrefs, importPrefs, applyPreset, render, build, print, pdf, addFont, removeFont, fontData: async n => await fileFont(n) ? { 400: files[n][400], 700: files[n][700] } : null, mountSettings, samples, sampleOrg, qrSvg, qrMatrix, code128Svg, duration, setCssUrl: u => { cssUrl = u; } };
});
