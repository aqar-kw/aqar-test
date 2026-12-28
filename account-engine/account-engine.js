/*
 * account-engine.js: محرك «حسابي» المعياري (الإصدار 1.7.4)
 * صفحة حساب واحدة لأي نظام. لا يعرف قاعدة البيانات: النظام يمرر بيانات المستخدم ودوال الحفظ (adapter)،
 * والقسم الذي لا دالة له لا يظهر. لا يحتاج إلا account-engine.css بجانبه. الشرح في README.md.
 *
 *   AccountEngine.mount(element, { user, adapter, ... })   الصفحة
 *   AccountEngine.supabase(client, { ... })                ربط جاهز لـ Supabase
 *   AccountEngine.webPush({ vapidKey, ... })               إشعارات الجهاز
 *   AccountEngine.idleWatch({ minutes, onTimeout })        الخروج عند الخمول
 *   AccountEngine.sessionWatch({ client, onEnded })       خروج الجهاز الذي أُخرج، وتنبيه الدخول من جهاز جديد
 *   AccountEngine.sound('ok' | 'err' | 'notify')           الأصوات حسب اختيار المستخدم
 *
 * الأقسام: 1) أدوات  2) تفضيلات الجهاز والأصوات  3) كلمة السر  4) الصور  5) تصدير السجل
 *          6) الخمول  7) إشعارات الجهاز  8) ربط Supabase  9) الصفحة
 */
(function (W, factory) {
  const api = factory(W);
  if (typeof module === 'object' && module.exports) module.exports = api;
  W.AccountEngine = api;
})(typeof window !== 'undefined' ? window : globalThis, function (W) {
'use strict';
const VERSION = '1.7.4';
const D = W.document;
const SELF = D && D.currentScript && D.currentScript.src || '';
const cssUrl = SELF ? SELF.replace(/account-engine\.js/, 'account-engine.css') : 'account-engine.css';

/* ===== 1) أدوات ===== */
const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const digits = s => String(s == null ? '' : s).replace(/[٠-٩]/g, c => '٠١٢٣٤٥٦٧٨٩'.indexOf(c)).replace(/[۰-۹]/g, c => '۰۱۲۳۴۵۶۷۸۹'.indexOf(c));
const emailOk = e => /^[^\s@]{1,64}@[^\s@]{1,190}\.[a-z]{2,24}$/i.test(e);
const isImg = s => /^data:image\/(png|jpeg|webp);base64,[A-Za-z0-9+/]+=*$/.test(String(s || '')) || /^(https:|blob:)/.test(String(s || ''));
const store = { get(k) { try { return W.localStorage.getItem(k); } catch (e) { return null; } }, set(k, v) { try { W.localStorage.setItem(k, v); } catch (e) { } } };
const two = n => String(n).padStart(2, '0');
// التاريخ يُقرأ من اليمين: اليوم ثم الشهر ثم السنة
const when = t => { const d = new Date(t); return isNaN(d) ? '' : `${two(d.getDate())}/${two(d.getMonth() + 1)}/${d.getFullYear()} ${two(d.getHours())}:${two(d.getMinutes())}`; };
// آخر نشاط: الآن، ثم دقائق، ثم ساعات، ثم التاريخ
const ago = t => { const m = Math.floor((Date.now() - new Date(t)) / 60000); return isNaN(m) ? '' : m < 3 ? 'الآن' : m < 60 ? 'قبل ' + minutesTxt(m) : m < 1440 ? 'قبل ' + (m < 120 ? 'ساعة' : m < 180 ? 'ساعتين' : Math.floor(m / 60) + (m < 660 ? ' ساعات' : ' ساعة')) : when(t); };
const devicesTxt = n => n === 1 ? 'جهاز واحد' : n === 2 ? 'جهازان' : n + (n <= 10 ? ' أجهزة' : ' جهازاً');
const minutesTxt = n => n + (n >= 3 && n <= 10 ? ' دقائق' : ' دقيقة');
function deviceName(ua) {
  ua = String(ua || '');
  const os = /iPhone/.test(ua) ? 'آيفون' : /iPad/.test(ua) ? 'آيباد' : /Android/.test(ua) ? 'أندرويد' : /Windows/.test(ua) ? 'ويندوز' : /Mac OS/.test(ua) ? 'ماك' : /Linux/.test(ua) ? 'لينكس' : 'جهاز';
  const br = /Edg/.test(ua) ? 'Edge' : /OPR\//.test(ua) ? 'Opera' : /SamsungBrowser/.test(ua) ? 'Samsung' : /Firefox|FxiOS/.test(ua) ? 'Firefox' : /CriOS|Chrome\//.test(ua) ? 'Chrome' : /Safari\//.test(ua) ? 'Safari' : '';
  const m = /Android[^;)]*; ([^;)]+?)(?: Build\/[^;)]*)?[;)]/.exec(ua), model = m && !/^(K|wv|Mobile|Tablet|rv:.*)$/.test(m[1]) ? ' ' + m[1].slice(0, 30) : '';
  return os + model + (br ? ' · ' + br : '');
}
// Chrome على أندرويد يخفي الطراز في userAgent (Android 10; K) ويعطيه عند السؤال. آيفون لا يعطيه لأي موقع
let fullUa = null;
const deviceUa = () => fullUa || (fullUa = (async () => {
  const n = W.navigator || {}, ua = n.userAgent || ''; if (!/Android/.test(ua) || !n.userAgentData || !n.userAgentData.getHighEntropyValues) return ua;
  try { const { model, platformVersion } = await n.userAgentData.getHighEntropyValues(['model', 'platformVersion']); return model ? ua.replace(/Android [^;)]*; K\b/, `Android ${parseInt(platformVersion, 10) || 10}; ${model.replace(/[^\w .+-]/g, '')}`) : ua; } catch (e) { return ua; }
})());
const ICON = {
  trash: '<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v5M14 11v5"/>', info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 8v.01"/>',
  eye: '<path d="M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>', pen: '<path d="M4 20l1-5L16 4l4 4L9 19z"/>',
  up: '<path d="M12 16V4M7 9l5-5 5 5M4 20h16"/>', play: '<path d="M7 5l12 7-12 7z"/>'
};
const ico = k => `<svg viewBox="0 0 24 24" aria-hidden="true">${ICON[k]}</svg>`;
const st = (c, t) => `<span class="st ${c}">${t}</span>`;

/* ===== 2) تفضيلات الجهاز والأصوات ===== */
const PREF0 = { notify: 3, ok: true, err: true, width: null, msg: 'n', font: 0, quiet: null };
let prefKey = 'account-engine';
function prefs(key) { try { return { ...PREF0, ...JSON.parse(store.get((key || prefKey) + '-prefs') || '{}') }; } catch (e) { return { ...PREF0 }; } }
function setPref(k, v) { const p = prefs(); p[k] = v; store.set(prefKey + '-prefs', JSON.stringify(p)); if (k === 'font') applyFont(); }
// حجم الخط: زيادة بالبكسل على كل المقاسات، يقرؤها النظام في CSS: calc(14px + var(--ae-fz, 0px))
const FONTS = [[0, 'عادي'], [2, 'كبير'], [4, 'أكبر']];
const applyFont = () => { if (D) D.documentElement.style.setProperty('--ae-fz', (+prefs().font || 0) + 'px'); };
// وقت الهدوء [من، إلى] بالدقائق من أول اليوم، وقد يمر بمنتصف الليل
const isQuiet = (t = new Date()) => { const q = prefs().quiet; if (!q) return false; const n = t.getHours() * 60 + t.getMinutes(); return q[0] < q[1] ? n >= q[0] && n < q[1] : n >= q[0] || n < q[1]; };
const hm = m => two(Math.floor(m / 60)) + ':' + two(m % 60);
const LEVELS = [[3, 'عالٍ', 1], [2, 'متوسط', .5], [1, 'منخفض', .16], [0, 'صامت', 0]];
// مدة ظهور الرسائل: [النجاح، الخطأ] بالمللي ثانية، و0 = حتى يغلقها المستخدم
const MSGS = { n: ['عادية: النجاح 6 ثوانٍ والخطأ 30', 6000, 30000], l: ['أطول: النجاح 12 ثانية والخطأ 60', 12000, 60000], x: ['حتى أغلقها بنفسي', 0, 0] };
const msgMs = err => (MSGS[prefs().msg] || MSGS.n)[err ? 2 : 1];
// يُخفي الرسالة بعد مدتها، ويتوقف العدّ ما دام المؤشر عليها
function holdMsg(el, err, hide) {
  const ms = msgMs(err), mouse = e => e.pointerType === 'mouse', run = t => { clearTimeout(el._ht); if (ms) el._ht = setTimeout(hide, t); };
  el.onpointerenter = e => { if (mouse(e)) clearTimeout(el._ht); }; el.onpointerleave = e => { if (mouse(e)) run(2500); };
  clearTimeout(el._ht); if (!(W.matchMedia && W.matchMedia('(hover:hover)').matches && el.matches(':hover'))) run(ms);
}
// مفتاح النظام على هذا الجهاز، لمن يستعمل الأصوات قبل فتح الصفحة
const use = key => { prefKey = key; applyFont(); };
let actx = null; const lastSnd = {};
function sound(kind, force) {
  const p = prefs(), g = (LEVELS.find(l => l[0] === +p.notify) || LEVELS[0])[2];
  if (kind === 'notify' && !force && isQuiet()) return false;
  if (kind === 'notify' ? !g : (!force && !p[kind])) return false;
  // قبل أول لمسة يمنع المتصفح الصوت، ولو طُلب لتأخر حتى اللمسة
  const ua = (W.navigator || {}).userActivation; if (ua && !ua.hasBeenActive) return false;
  const n = Date.now(); if (!force && n - (lastSnd[kind] || 0) < 400) return false; lastSnd[kind] = n;
  try {
    const C = W.AudioContext || W.webkitAudioContext; if (!C) return false;
    actx = actx || new C(); if (actx.state === 'suspended') actx.resume();
    const t = actx.currentTime;
    const notes = kind === 'err' ? [[440, 0, .13, 'triangle', .2], [294, .13, .2, 'triangle', .2]]
      : kind === 'ok' ? [[660, 0, .09, 'sine', .13], [990, .09, .14, 'sine', .13]]
        : [[880, 0, .11, 'sine', g], [1175, .11, .13, 'sine', g]];
    for (const [f, at, dur, wave, vol] of notes) {
      const o = actx.createOscillator(), a = actx.createGain(), s = t + at;
      o.type = wave; o.frequency.value = f;
      a.gain.setValueAtTime(.0001, s); a.gain.exponentialRampToValueAtTime(vol, s + .012); a.gain.exponentialRampToValueAtTime(.0001, s + dur);
      o.connect(a); a.connect(actx.destination); o.start(s); o.stop(s + dur + .02);
    }
    return true;
  } catch (e) { return false; }
}

/* ===== 3) كلمة السر ===== */
const COMMON = ['12345678', '123456789', '1234567890', '87654321', '12341234', '11223344', 'password', 'password1', 'password123', 'qwerty123', 'qwertyuiop', 'abc12345', 'abcd1234', 'aa123456', 'a1234567', 'q1w2e3r4', '1q2w3e4r', 'admin123', 'pass1234', 'asdf1234', 'zxcv1234', 'welcome1', 'iloveyou1'];
const easy = p => COMMON.includes(p.toLowerCase()) || /^(.)\1+$/.test(p);
function passProblem(p, o = {}) {
  p = String(p || ''); const min = o.min || 8;
  if (p.length < min) return `كلمة السر ${min} خانات على الأقل`;
  if (new TextEncoder().encode(p).length > 72) return 'كلمة السر طويلة جداً';
  if (o.strong) {
    if (!/[A-Za-z\u0600-\u065F\u066E-\u06EF]/.test(p) || !/[0-9٠-٩]/.test(p)) return 'كلمة السر تحتاج حروفاً وأرقاماً معاً';
    if (easy(p)) return 'كلمة السر سهلة التخمين، اختر غيرها';
  }
  return '';
}
// [الدرجة من 1 إلى 4، الاسم، اللون]
function passStrength(p, o = {}) {
  p = String(p || ''); if (!p) return [0, '', ''];
  if (p.length < (o.min || 8)) return [1, 'قصيرة', 'bad'];
  if (easy(p)) return [1, 'سهلة التخمين', 'bad'];
  let n = 0; if (p.length >= 12) n++; if (/[a-z]/.test(p) && /[A-Z]/.test(p)) n++; if (/\d/.test(digits(p)) && /\D/.test(digits(p))) n++; if (/[^A-Za-z0-9\u0600-\u06FF]/.test(p)) n++;
  return n <= 1 ? [2, 'ضعيفة', 'warn'] : n === 2 ? [3, 'مقبولة', 'info'] : [4, 'قوية', 'ok'];
}

/* ===== 4) الصور: تُصغَّر على الجهاز قبل الحفظ ===== */
function readImage(file) {
  return new Promise((ok, no) => {
    if (!file || !/^image\//.test(file.type) || /svg/.test(file.type)) return no(new Error('اختر ملف صورة'));
    if (file.size > 20e6) return no(new Error('الصورة أكبر من 20 ميغابايت'));
    const r = new FileReader(), bad = () => no(new Error('تعذّرت قراءة الصورة'));
    r.onerror = bad; r.onload = () => { const i = new Image(); i.onload = () => i.naturalWidth ? ok(i) : bad(); i.onerror = bad; i.src = r.result; };
    r.readAsDataURL(file);
  });
}
const canvas = (w, h) => { const c = D.createElement('canvas'); c.width = w; c.height = h; return c; };
async function squarePhoto(file, size = 256) {
  const i = await readImage(file), m = Math.min(i.naturalWidth, i.naturalHeight), c = canvas(size, size), g = c.getContext('2d');
  g.fillStyle = '#fff'; g.fillRect(0, 0, size, size);
  g.drawImage(i, (i.naturalWidth - m) / 2, (i.naturalHeight - m) / 2, m, m, 0, 0, size, size);
  return c.toDataURL('image/jpeg', .85);
}
// التوقيع والختم: PNG يحفظ الشفافية، ويُصغَّر أكثر إن بقي كبيراً
async function fitImage(file, w = 600, h = 300) {
  const i = await readImage(file);
  for (let k = Math.min(1, w / i.naturalWidth, h / i.naturalHeight); ; k *= .75) {
    const c = canvas(Math.max(1, Math.round(i.naturalWidth * k)), Math.max(1, Math.round(i.naturalHeight * k)));
    c.getContext('2d').drawImage(i, 0, 0, c.width, c.height);
    const u = c.toDataURL('image/png'); if (u.length < 390000 || c.width < 80) return u;
  }
}

/* التوقيع والختم بمقاسهما على الورق: [العرض، الارتفاع] بالمليمتر */
const SIGN_MM = { signature: [40, 12], stamp: [30, 30], stamp2: [40, 15] };
// المقاسات المشهورة: [العرض، الارتفاع، الشكل، الاسم]. الأختام بمقاسات أجهزة الأختام المتداولة
const SIGN_SIZES = [[30, 9, 'rect', 'صغير'], [40, 12, 'rect', 'متوسط'], [50, 15, 'rect', 'كبير'], [60, 18, 'rect', 'عريض']];
const STAMP_SIZES = [[38, 14, 'rect', 'صغير، 3 أسطر'], [47, 18, 'rect', 'متوسط، 4 أسطر'], [58, 22, 'rect', 'كبير، 5 أسطر'], [70, 25, 'rect', 'عريض، 6 أسطر'], [60, 40, 'rect', 'ختم عنوان كبير'],
  [30, 30, 'round', 'دائري صغير'], [40, 40, 'round', 'دائري متوسط'], [45, 45, 'round', 'دائري كبير'], [50, 50, 'round', 'دائري أكبر'], [30, 30, 'sq', 'مربع صغير'], [40, 40, 'sq', 'مربع كبير'], [45, 30, 'oval', 'بيضاوي متوسط'], [55, 35, 'oval', 'بيضاوي كبير']];
const FORMS = { rect: 'مستطيل', round: 'دائري', sq: 'مربع', oval: 'بيضاوي' };
const MM_LIM = { sign: [[15, 80], [8, 25]], stamp: [[10, 80], [10, 50]] };
const sizeOpts = (list, sel) => { const one = (x, i) => `<option value="${i}"${i === sel ? ' selected' : ''}>${esc(x[3])}: ${x[0]} × ${x[1]} مم</option>`, by = [...new Set(list.map(x => x[2]))]; return by.length < 2 ? list.map(one).join('') : by.map(f => `<optgroup label="${FORMS[f]}">${list.map((x, i) => x[2] === f ? one(x, i) : '').join('')}</optgroup>`).join(''); };
const mmOf = (opts, k) => { const v = (opts || {})[k]; return Array.isArray(v) && v[0] > 0 && v[1] > 0 ? [+v[0], +v[1]] : SIGN_MM[k]; };
const lum = (r, g, b) => r * .299 + g * .587 + b * .114;
// نوع الملف من محتواه لا من اسمه
async function fileKind(file) {
  const b = new Uint8Array(await file.slice(0, 16).arrayBuffer()), t = String.fromCharCode(...b);
  return b[0] === 0x89 && t.slice(1, 4) === 'PNG' ? 'PNG' : b[0] === 0xFF && b[1] === 0xD8 ? 'JPG' : t.startsWith('GIF8') ? 'GIF' : t.startsWith('RIFF') && t.slice(8, 12) === 'WEBP' ? 'WEBP'
    : t.startsWith('%PDF') ? 'PDF' : /^ftyp(hei|hev|mif|msf)/.test(t.slice(4)) ? 'HEIC' : t.startsWith('BM') ? 'BMP' : /svg/.test(file.type) ? 'SVG' : '';
}
function toCanvas(i, max = 1400) {
  const w = i.naturalWidth || i.width, h = i.naturalHeight || i.height, k = Math.min(1, max / Math.max(w, h)), c = canvas(Math.max(1, Math.round(w * k)), Math.max(1, Math.round(h * k)));
  c.getContext('2d', { willReadFrequently: true }).drawImage(i, 0, 0, c.width, c.height); return c;
}
const loadSrc = src => new Promise((ok, no) => { const i = new Image(); if (!/^data:/.test(src)) i.crossOrigin = 'anonymous'; i.onload = () => ok(toCanvas(i)); i.onerror = () => no(new Error('تعذّرت قراءة الصورة')); i.src = src; });
const pixels = c => c.getContext('2d', { willReadFrequently: true }).getImageData(0, 0, c.width, c.height);
/* هل للصورة خلفية تغطي ما تحتها؟ full: المرسوم كله مستطيل معتم (والهامش الشفاف حوله لا يُحسب). وإلا فبداخله مساحة فاتحة معتمة (قرص أبيض مثلاً) */
function backOf(c) {
  const { data: d, width: w, height: h } = pixels(c), on = i => d[i * 4 + 3] >= 200; let l = w, r = -1, t = h, b = -1, solid = 0, light = 0;
  for (let i = 0; i < w * h; i++) { if (!on(i)) continue; solid++; const p = i * 4, x = i % w, y = (i / w) | 0; if (Math.min(d[p], d[p + 1], d[p + 2]) > 205) light++; if (x < l) l = x; if (x > r) r = x; if (y < t) t = y; if (y > b) b = y; }
  if (r < 0) return { has: false, full: false, bg: [255, 255, 255], dark: false };
  const n = (r - l + 1) * (b - t + 1), full = solid > n * .97, edge = [[], [], []], mid = a => a.sort((x, y) => x - y)[a.length >> 1];
  if (full) for (let y = t; y <= b; y++) for (let x = l; x <= r; x++) { if (x > l + 2 && x < r - 2 && y > t + 2 && y < b - 2) continue; const p = (y * w + x) * 4; if (d[p + 3] >= 200) for (let k = 0; k < 3; k++) edge[k].push(d[p + k]); }
  const bg = full ? edge.map(mid) : [255, 255, 255]; return { has: full || light > Math.max(solid * .2, n * .02), full, bg, dark: lum(...bg) < 110 };
}
/* تفريغ الخلفية: لون الورقة يُقدَّر لكل منطقة (فالظل في صورة الهاتف لا يبقى)، وكل ما يشبهه يصير شفافاً، ويُزال أثره من حواف الحبر. deg من 0 إلى 100 */
function clearBack(c, deg = 40) {
  const im = pixels(c), d = im.data, w = c.width, h = c.height, g = backOf(c), B = Math.max(8, Math.round(Math.max(w, h) / 24)), gw = Math.ceil(w / B) + 1, gh = Math.ceil(h / B) + 1, grid = new Float32Array(gw * gh * 3), base = lum(...g.bg);
  for (let y = 0; y < gh; y++) for (let x = 0; x < gw; x++) {
    // أفتح ربع في المنطقة هو الورق، إلا إن كانت كلها حبراً فتأخذ لون الحافة
    const px = [], x0 = Math.max(0, x * B - B), x1 = Math.min(w, x * B + B), y0 = Math.max(0, y * B - B), y1 = Math.min(h, y * B + B);
    for (let j = y0; j < y1; j += 2) for (let i = x0; i < x1; i += 2) { const p = (j * w + i) * 4; if (d[p + 3] > 200) px.push(p); }
    px.sort((a, b) => lum(d[b], d[b + 1], d[b + 2]) - lum(d[a], d[a + 1], d[a + 2]));
    const m = px.slice(0, Math.max(1, px.length >> 2)), v = [0, 1, 2].map(k => m.reduce((s, p) => s + d[p + k], 0) / (m.length || 1));
    const good = px.length > 4 && !g.dark && Math.abs(lum(...v) - base) < 75 && Math.max(...v) - Math.min(...v) < Math.max(...g.bg) - Math.min(...g.bg) + 45; for (let k = 0; k < 3; k++) grid[(y * gw + x) * 3 + k] = good ? v[k] : g.bg[k];
  }
  const t0 = .04 + deg / 100 * .4, t1 = t0 + .22;
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const p = (y * w + x) * 4; if (!d[p + 3]) continue;
    const fx = x / B, fy = y / B, X = fx | 0, Y = fy | 0, u = fx - X, v = fy - Y, X1 = Math.min(gw - 1, X + 1), Y1 = Math.min(gh - 1, Y + 1), bg = [0, 0, 0]; let q = 0;
    for (let k = 0; k < 3; k++) {
      bg[k] = (grid[(Y * gw + X) * 3 + k] * (1 - u) + grid[(Y * gw + X1) * 3 + k] * u) * (1 - v) + (grid[(Y1 * gw + X) * 3 + k] * (1 - u) + grid[(Y1 * gw + X1) * 3 + k] * u) * v;
      q = Math.max(q, g.dark ? Math.abs(bg[k] - d[p + k]) / 255 : (bg[k] - d[p + k]) / Math.max(60, bg[k]));
    }
    const a = Math.max(0, Math.min(1, (q - t0) / (t1 - t0)));
    if (a > 0 && a < 1) for (let k = 0; k < 3; k++) d[p + k] = Math.max(0, Math.min(255, (d[p + k] - (1 - a) * bg[k]) / a));
    d[p + 3] = Math.round(d[p + 3] * a);
  }
  const o = canvas(w, h); o.getContext('2d', { willReadFrequently: true }).putImageData(im, 0, 0); return o;
}
// حدود المرسوم فعلاً، وتُهمل النقاط المتناثرة
function inkBox(c) {
  const k = Math.min(1, 300 / Math.max(c.width, c.height)), s = canvas(Math.max(1, Math.round(c.width * k)), Math.max(1, Math.round(c.height * k))), g = s.getContext('2d', { willReadFrequently: true }); g.imageSmoothingQuality = 'high'; g.drawImage(c, 0, 0, s.width, s.height);
  const d = g.getImageData(0, 0, s.width, s.height).data, W0 = s.width, H0 = s.height, on = (x, y) => x >= 0 && y >= 0 && x < W0 && y < H0 && d[(y * W0 + x) * 4 + 3] > 40; let l = W0, r = -1, t = H0, b = -1;
  for (let y = 0; y < H0; y++) for (let x = 0; x < W0; x++) if (on(x, y)) { let n = 0; for (let j = -2; j <= 2; j++) for (let i = -2; i <= 2; i++) if (on(x + i, y + j)) n++; if (n < 4) continue; if (x < l) l = x; if (x > r) r = x; if (y < t) t = y; if (y > b) b = y; }
  if (r < 0) return null; l = Math.max(0, l - 1); t = Math.max(0, t - 1); r = Math.min(W0, r + 2); b = Math.min(H0, b + 2);
  const X = c.width / W0, Y = c.height / H0; return { x: l * X, y: t * Y, w: (r - l) * X, h: (b - t) * Y };
}
// الملء التلقائي: fit داخل المساحة كاملاً، w على العرض، h على الارتفاع. k: مليمتر لكل بكسل، وx وy مركز الصورة في المساحة
function placeIn(c, mm, how = 'fit') {
  const b = inkBox(c) || { x: 0, y: 0, w: c.width, h: c.height }, kw = mm[0] * .98 / b.w, kh = mm[1] * .98 / b.h, k = how === 'w' ? kw : how === 'h' ? kh : Math.min(kw, kh);
  return { kx: k, ky: k, x: mm[0] / 2 - (b.x + b.w / 2 - c.width / 2) * k, y: mm[1] / 2 - (b.y + b.h / 2 - c.height / 2) * k };
}
const paint = (g, c, p, s) => { g.imageSmoothingQuality = 'high'; g.drawImage(c, (p.x - c.width * p.kx / 2) * s, (p.y - c.height * p.ky / 2) * s, c.width * p.kx * s, c.height * p.ky * s); };
// الناتج: PNG شفاف بأبعاد المساحة نفسها، 300 نقطة في البوصة، ويُصغَّر إن تجاوز حد الحفظ
function bake(c, mm, p) {
  for (let s = 12; ; s *= .8) { const z = canvas(Math.round(mm[0] * s), Math.round(mm[1] * s)); paint(z.getContext('2d'), c, p || placeIn(c, mm), s); const u = z.toDataURL('image/png'); if (u.length < 390000 || s < 3) return u; }
}
// ختم جاهز لمن لا يملك صورة ختم: كلمة أو اسم يلتف على أسطر، وسطر ثانٍ أصغر. form: rect أو round أو sq أو oval
function wordStamp(text, color, mm, form = 'rect', sub = '') {
  const s = 16, w = mm[0] * s, h = mm[1] * s, c = canvas(w, h), g = c.getContext('2d', { willReadFrequently: true }), arc = form === 'round' || form === 'oval', u = Math.min(w, h);
  const ring = (o, lw) => { g.lineWidth = lw; g.beginPath(); if (arc) g.ellipse(w / 2, h / 2, w / 2 - o, h / 2 - o, 0, 0, 7); else if (g.roundRect) g.roundRect(o, o, w - 2 * o, h - 2 * o, 22 - o / 2); else g.rect(o, o, w - 2 * o, h - 2 * o); g.stroke(); };
  g.strokeStyle = g.fillStyle = color; ring(8, 10); ring(arc ? 8 + u * .05 : 24, 4); g.direction = 'rtl'; g.textAlign = 'center'; g.textBaseline = 'alphabetic';
  const W0 = arc ? w * .74 : w - 84, H0 = arc ? h * .56 : h - 76, words = String(text).trim().split(/\s+/), font = f => { g.font = `700 ${f}px "Times New Roman",serif`; };
  const wrap = f => { font(f); const out = ['']; for (const x of words) { const t = out[out.length - 1], n = t ? t + ' ' + x : x; if (t && g.measureText(n).width > W0) out.push(x); else out[out.length - 1] = n; } return out; };
  const size = (f, l) => l.length * f * 1.12 + (sub ? f * .78 : 0); let f = Math.round(H0 * (words.length > 1 || sub ? .6 : .92)), lines = wrap(f);
  while (f > 14 && (size(f, lines) > H0 || lines.some(l => g.measureText(l).width > W0) || lines.length > 4)) { f -= 2; lines = wrap(f); }
  let y = (h - size(f, lines)) / 2; for (const l of lines) { font(f); g.fillText(l, w / 2, y + f * .84); y += f * 1.12; }
  if (sub) { let q = f * .6; font(q); while (q > 10 && g.measureText(sub).width > W0 * (arc ? .8 : 1)) { q -= 1; font(q); } g.fillText(sub, w / 2, y + q * .95); }
  return c;
}

/* ===== 5) تصدير السجل: Excel وCSV وطباعة، من اليمين إلى اليسار ===== */
function save(name, blob) { const a = D.createElement('a'); a.href = URL.createObjectURL(blob); a.download = name; D.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 5000); }
// خلية تبدأ بعلامة معادلة تُحفظ كنص حتى لا ينفذها Excel
const csvCell = s => { s = String(s == null ? '' : s); if (/^[=+\-@\t\r]/.test(s)) s = "'" + s; return '"' + s.replace(/"/g, '""') + '"'; };
const toCsv = rows => '\ufeff' + rows.map(r => r.map(csvCell).join(',')).join('\r\n');
function zip(files) { // حاوية ZIP بلا ضغط، تكفي ملف Excel صغيراً
  const T = zip.t || (zip.t = Array.from({ length: 256 }, (_, n) => { for (let k = 0; k < 8; k++) n = n & 1 ? 0xEDB88320 ^ (n >>> 1) : n >>> 1; return n >>> 0; }));
  const crc = b => { let c = ~0; for (const x of b) c = T[(c ^ x) & 255] ^ (c >>> 8); return ~c >>> 0; };
  const en = new TextEncoder(), out = [], dir = []; let off = 0;
  const head = (sig, f) => { const v = new DataView(new ArrayBuffer(f.length * 4 + 4)); let p = 0; v.setUint32(p, sig, true); p += 4; for (const [n, s] of f) { s === 2 ? v.setUint16(p, n, true) : v.setUint32(p, n, true); p += s; } return new Uint8Array(v.buffer, 0, p); };
  for (const [name, text] of files) {
    const n = en.encode(name), b = en.encode(text), c = crc(b), base = [[20, 2], [2048, 2], [0, 2], [0, 2], [33, 2], [c, 4], [b.length, 4], [b.length, 4], [n.length, 2], [0, 2]];
    const h = head(0x04034b50, base);
    dir.push(head(0x02014b50, [[20, 2], ...base, [0, 2], [0, 2], [0, 2], [0, 4], [off, 4]]), n);
    out.push(h, n, b); off += h.length + n.length + b.length;
  }
  const size = dir.reduce((s, x) => s + x.length, 0);
  return new Blob([...out, ...dir, head(0x06054b50, [[0, 2], [0, 2], [files.length, 2], [files.length, 2], [size, 4], [off, 4], [0, 2]])], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
}
// heads: أرقام صفوف العناوين بعد الأول، لملف فيه أكثر من جدول
function toXlsx(rows, name = 'سجل الدخول', heads = []) {
  const x = s => esc(s).replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, ''), X = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>', M = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main', R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships', P = 'http://schemas.openxmlformats.org/package/2006/';
  const xf = (f, b) => `<xf numFmtId="0" fontId="${f}" fillId="${b}" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="right" vertical="center" readingOrder="2"/></xf>`;
  const fill = c => `<fill><patternFill patternType="solid"><fgColor rgb="FF${c}"/></patternFill></fill>`;
  return zip([
    ['[Content_Types].xml', `${X}<Types xmlns="${P}content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>`],
    ['_rels/.rels', `${X}<Relationships xmlns="${P}relationships"><Relationship Id="rId1" Type="${R}/officeDocument" Target="xl/workbook.xml"/></Relationships>`],
    ['xl/workbook.xml', `${X}<workbook xmlns="${M}" xmlns:r="${R}"><sheets><sheet name="${x(name)}" sheetId="1" r:id="rId1"/></sheets></workbook>`],
    ['xl/_rels/workbook.xml.rels', `${X}<Relationships xmlns="${P}relationships"><Relationship Id="rId1" Type="${R}/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="${R}/styles" Target="styles.xml"/></Relationships>`],
    ['xl/styles.xml', `${X}<styleSheet xmlns="${M}"><fonts count="2"><font><sz val="12"/><name val="Arial"/></font><font><b/><sz val="13"/><color rgb="FFFFFFFF"/><name val="Arial"/></font></fonts><fills count="4"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>${fill('1B2733')}${fill('EEF2F6')}</fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="3">${xf(0, 0)}${xf(1, 2)}${xf(0, 3)}</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>`],
    ['xl/worksheets/sheet1.xml', `${X}<worksheet xmlns="${M}"><sheetViews><sheetView rightToLeft="1" workbookViewId="0"/></sheetViews><cols><col min="1" max="${Math.max(...rows.map(r => r.length))}" width="24" customWidth="1"/></cols><sheetData>${rows.map((r, i) => `<row r="${i + 1}">${r.map((c, j) => `<c r="${String.fromCharCode(65 + j)}${i + 1}" s="${!i || heads.includes(i) ? 1 : i % 2 ? 0 : 2}" t="inlineStr"><is><t xml:space="preserve">${x(c)}</t></is></c>`).join('')}</row>`).join('')}</sheetData></worksheet>`]
  ]);
}
function printRows(title, rows) {
  const f = D.createElement('iframe'); f.style.cssText = 'position:fixed;width:0;height:0;border:0;left:0;bottom:0'; D.body.appendChild(f);
  const d = f.contentDocument; d.open();
  d.write(`<!doctype html><html lang="ar" dir="rtl"><head><title>${esc(title)}</title><style>@page{margin:12mm}body{font:12pt Arial,sans-serif;margin:0;text-align:right}h1{font-size:16pt;margin:0 0 4mm}table{width:100%;border-collapse:collapse}th,td{border:1px solid #999;padding:2mm;text-align:right}th{background:#1B2733;color:#fff;-webkit-print-color-adjust:exact;print-color-adjust:exact}tr{break-inside:avoid}</style></head><body><h1>${esc(title)}</h1><table><thead><tr>${rows[0].map(c => `<th>${esc(c)}</th>`).join('')}</tr></thead><tbody>${rows.slice(1).map(r => `<tr>${r.map(c => `<td>${esc(c)}</td>`).join('')}</tr>`).join('')}</tbody></table></body></html>`);
  d.close(); f.contentWindow.onafterprint = () => setTimeout(() => f.remove(), 500); setTimeout(() => { f.contentWindow.focus(); f.contentWindow.print(); }, 150);
}

/* نافذة داخل Shadow DOM: العنوان ثابت أعلى والأزرار ثابتة أسفل، وتكبر من الزر الذي فُتحت منه */
function dialog(root, { title, body, buttons, wide, from, onOpen, sticky }) {
  const ov = D.createElement('div'); ov.className = 'ov';
  ov.innerHTML = `<div class="dlg${wide ? ' wide' : ''}" role="dialog" aria-modal="true" aria-label="${esc(title)}"><div class="dh">${esc(title)}</div><div class="db">${body}</div><div class="df">${buttons.map((b, i) => `<button type="button" class="btn ${b.cls || ''}" data-b="${i}">${esc(b.text)}</button>`).join('')}</div></div>`;
  const back = root.activeElement, box = ov.firstChild; root.appendChild(ov);
  if (from) { const a = from.getBoundingClientRect(), b = box.getBoundingClientRect(); box.style.transformOrigin = `${a.left + a.width / 2 - b.left}px ${a.top + a.height / 2 - b.top}px`; }
  const h = { el: ov, $: s => ov.querySelector(s), closed: false, close(v) { if (h.closed) return; h.closed = true; ov.remove(); if (back && back.isConnected) back.focus(); if (h.onClose) h.onClose(v); },
    // الحقل الناقص أو الخاطئ: المؤشر فيه وإطاره أحمر ورسالته تحته، وتزول عند الكتابة فيه (1.7.4)
    need(id, msg) { h.clear0(); const i = ov.querySelector('#' + id), m = D.createElement('div'); m.className = 'msg need'; m.id = 'need'; m.setAttribute('role', 'alert'); m.textContent = msg; (i.closest('.row') || i).after(m); i.classList.add('bad'); i.setAttribute('aria-invalid', 'true'); i.setAttribute('aria-describedby', 'need'); i.focus({ preventScroll: true }); i.scrollIntoView({ block: 'center' }); setTimeout(() => { if (m.isConnected) m.scrollIntoView({ block: 'nearest' }); }, 400); },
    clear0() { const m = ov.querySelector('.need'); if (m) m.remove(); ov.querySelectorAll('.in.bad').forEach(i => { i.classList.remove('bad'); i.removeAttribute('aria-invalid'); i.removeAttribute('aria-describedby'); }); },
    busy(on) { h.isBusy = on; ov.querySelectorAll('.df .btn').forEach(b => { b.disabled = on; }); } };
  let typed = false; ov.addEventListener('input', e => { typed = true; if (e.target.classList.contains('bad')) h.clear0(); });
  ov.addEventListener('click', e => {
    const b = e.target.closest('[data-b]'); if (b) { const x = buttons[+b.dataset.b]; return x.act ? x.act(h) : h.close(); }
    if (e.target === ov && !typed && !sticky && !h.isBusy) h.close();
  });
  ov.addEventListener('keydown', e => {
    if (e.key === 'Escape' && !sticky && !h.isBusy) { e.stopPropagation(); h.close(); }
    if (e.key === 'Enter' && e.target.matches('input') && !h.isBusy) { e.preventDefault(); ov.querySelector('.df .btn').click(); }
    if (e.key === 'Tab') { const f = [...ov.querySelectorAll('button,input,select')].filter(x => !x.disabled), i = f.indexOf(root.activeElement); if (e.shiftKey ? i <= 0 : i === f.length - 1) { e.preventDefault(); f[e.shiftKey ? f.length - 1 : 0].focus(); } }
  });
  if (onOpen) onOpen(h);
  const first = ov.querySelector('.db input:not([type=color])') || ov.querySelector('.df .btn'); if (first) first.focus();
  return h;
}
function shadow(host) {
  const r = host.shadowRoot || host.attachShadow({ mode: 'open' }); r.innerHTML = '';
  const l = D.createElement('link'); l.rel = 'stylesheet'; l.href = cssUrl; r.appendChild(l);
  return r;
}

// نافذة فوق صفحات النظام كلها، خارج صفحة «حسابي»
function floating(theme) {
  const host = D.createElement('div'); D.body.appendChild(host); const r = shadow(host), w = D.createElement('div');
  w.className = 'ae' + ((typeof theme === 'function' ? theme() : theme) === 'dark' ? ' dark' : ''); r.appendChild(w); w.activeElement = null;
  return { host, w };
}

/* ===== 6) الخمول: آخر نشاط مشترك بين كل نوافذ المتصفح، وتنبيه قبل الخروج بدقيقة ===== */
function idleWatch({ minutes, onTimeout, warnMs = 60000, key = prefKey, theme, every = 5000 }) {
  const K = key + '-act', now = () => Date.now(), lim = () => (+(typeof minutes === 'function' ? minutes() : minutes) || 0) * 60000;
  let last = 0, warn = null, host = null, done = false, tick = null;
  const seen = () => Math.max(last, +store.get(K) || 0), left = () => seen() + lim() - now();
  const hide = () => { if (warn) { warn = null; host.remove(); host = null; clearInterval(tick); } };
  const mark = () => { last = now(); store.set(K, String(last)); };
  const stop = () => { done = true; hide(); clearInterval(t); EV.forEach(e => W.removeEventListener(e, touch, true)); D.removeEventListener('visibilitychange', check); };
  const fire = () => { if (done) return; stop(); onTimeout(); };
  // الفحص قبل التسجيل: لمسة بعد انتهاء المدة (جهاز كان نائماً) لا تعيد الجلسة
  function touch(e) { if (done || !lim() || (host && e && e.composedPath && e.composedPath().includes(host))) return; if (left() <= 0) return fire(); if (warn) { mark(); hide(); } else if (now() - last > 5000) mark(); }
  function check() {
    if (done || !lim()) return hide();
    const l = left(); if (l <= 0) return fire(); if (l > warnMs) return hide(); if (warn) return;
    let w; ({ host, w } = floating(theme));
    warn = dialog(w, { title: 'هل ما زلت هنا؟', sticky: true, body: '<p>سيخرج حسابك تلقائياً لعدم النشاط بعد <b class="left"></b>.</p>', buttons: [{ text: 'ابقَ متصلاً', cls: 'm', act: () => { mark(); hide(); } }, { text: 'خروج الآن', cls: 'alt', act: fire }] });
    const show = () => { const s = Math.ceil(left() / 1000); if (s <= 0) return fire(); if (left() > warnMs) return hide(); warn.$('.left').textContent = s + ' ثانية'; };
    tick = setInterval(show, 1000); show();
  }
  const EV = ['pointerdown', 'keydown', 'wheel', 'touchmove'];
  mark(); EV.forEach(e => W.addEventListener(e, touch, { capture: true, passive: true })); D.addEventListener('visibilitychange', check);
  const t = setInterval(check, every);
  return { stop, check, stay: mark };
}

/* ===== 6ب) جلسة هذا الجهاز: تعمل مع sql/002_devices_activity.sql =====
 * نبضة كل دقيقة وعند الرجوع إلى الصفحة: تسجل الجهاز وآخر نشاطه، وتستدعي onEnded إن أُخرج من جهاز آخر أو من المدير،
 * وتنبّه إلى دخول من جهاز جديد: «أنا من دخل» أو «لست أنا» (يُخرجه ثم onReject لفتح تغيير كلمة السر). */
function sessionWatch({ client, deviceId, onEnded, onReject, theme, toast = () => { }, every = 30000 }) {
  let done = false, busy = null, last = 0, box = null; const later = new Set();
  const close = () => { if (box) { const b = box; box = null; b.h.close(); b.host.remove(); } };
  const stop = () => { done = true; close(); clearInterval(t); D.removeEventListener('visibilitychange', seen); };
  const end = () => { if (done) return; stop(); onEnded(); };
  function check() {
    if (done) return Promise.resolve(false); if (busy) return busy; last = Date.now();
    busy = (async () => {
      let r; try { r = await client.rpc('acc_beat', { p_device: deviceId, p_ua: await deviceUa() }); } catch (e) { r = { error: e || {} }; }
      busy = null; if (done) return false;
      if (r.error) { if (r.error.code === 'SESSION_ENDED') { end(); return false; } if (/PGRST202|42883/.test(r.error.code || '')) stop(); return null; }
      fresh((r.data || {}).fresh || []); return true;
    })();
    return busy;
  }
  function fresh(list) {
    if (box && !list.some(d => d.device === box.device)) close();
    const d = list.find(x => !later.has(x.device)); if (!d || box) return;
    const f = floating(theme), rpc = async fn => { const { data, error } = await client.rpc(fn, { p_device: d.device }); if (error) throw error; return data; };
    const go = async (x, fn, then) => { x.busy(true); try { await rpc(fn); close(); then(); check(); } catch (e) { x.busy(false); x.$('.err').textContent = /[\u0600-\u06FF]/.test(e.message || '') ? e.message : 'تعذّر الاتصال، حاول مرة أخرى'; } };
    box = { device: d.device, host: f.host, h: dialog(f.w, {
      title: 'دخول إلى حسابك من جهاز جديد',
      body: `<p><b>${esc(deviceName(d.ua))}</b><br>الوقت: <span class="ltr">${when(d.at)}</span>${d.ip ? `<br>العنوان: <span class="ltr">${esc(d.ip)}</span>` : ''}</p><p>إن لم تكن أنت، يُخرج النظام هذا الجهاز فوراً ثم تغيّر كلمة السر.</p><div class="msg err" role="alert"></div>`,
      buttons: [{ text: 'أنا من دخل', act: x => go(x, 'acc_device_known', () => { }) }, { text: 'لست أنا', cls: 'del', act: x => go(x, 'acc_device_reject', () => { toast('أُخرج الجهاز. غيّر كلمة السر الآن'); if (onReject) onReject(); }) }] }) };
    // الإغلاق بلا جواب يؤجل السؤال حتى فتح النظام مرة أخرى
    box.h.onClose = () => { if (box) { later.add(d.device); box = null; f.host.remove(); } };
    sound('notify');
  }
  const seen = () => { if (D.visibilityState === 'visible' && Date.now() - last > 5000) check(); };
  D.addEventListener('visibilitychange', seen);
  const t = setInterval(() => { if (D.visibilityState === 'visible') check(); }, every);
  check();
  return { stop, check };
}

/* ===== 7) إشعارات الجهاز (Web Push) =====
 * register(sub, ua) وremove(endpoint) يحفظان الاشتراك في الخادم. events أنواع اختيارية [[مفتاح، اسم]].
 * vapidKey نص أو دالة تجلبه من الخادم. getEvents ترجع null إن كان الاشتراك لغير هذا المستخدم. */
function webPush({ vapidKey, register, remove, events, getEvents, setEvents, ready }) {
  const N = W.navigator || {}, can = () => 'serviceWorker' in N && 'PushManager' in W && 'Notification' in W;
  const reg = () => Promise.race([ready ? ready() : N.serviceWorker.ready, new Promise((_, no) => setTimeout(() => no(new Error('عامل الخدمة غير مشغّل في هذا الموقع')), 5000))]);
  const cur = async () => (await reg()).pushManager.getSubscription();
  const bytes = s => Uint8Array.from(atob((s + '='.repeat((4 - s.length % 4) % 4)).replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0));
  return {
    events: events || [],
    async status() {
      const ios = /iphone|ipad|ipod/i.test(N.userAgent) || (N.platform === 'MacIntel' && N.maxTouchPoints > 1);
      if (ios && !(W.matchMedia('(display-mode: standalone)').matches || N.standalone)) return 'ios';
      if (!can()) return 'unsupported';
      if (W.Notification.permission === 'denied') return 'denied';
      let s; try { s = await cur(); } catch (e) { return 'fail'; }
      // الاشتراك يبقى في المتصفح بعد دخول شخص آخر منه، والخادم هو من يعرف صاحبه
      if (s && getEvents) try { if (await getEvents(s.endpoint) == null) return 'off'; } catch (e) { }
      return s ? 'on' : 'off';
    },
    async enable() {
      if (await W.Notification.requestPermission() !== 'granted') throw new Error('لم يُسمح بالإشعارات');
      const pm = (await reg()).pushManager, key = bytes(typeof vapidKey === 'function' ? await vapidKey() : vapidKey);
      let old = await pm.getSubscription(); const k0 = old && old.options && old.options.applicationServerKey;
      // اشتراك بمفتاح خادم سابق لا يصله شيء، فيُستبدل
      if (k0 && String(new Uint8Array(k0)) !== String(key)) { await old.unsubscribe(); old = null; }
      const s = old || await pm.subscribe({ userVisibleOnly: true, applicationServerKey: key });
      // إن رفض الخادم الحفظ يُلغى الاشتراك الجديد، فلا يظهر «مفعّلة» وهي لا تصل
      try { await register(s.toJSON(), N.userAgent); } catch (e) { if (!old) await s.unsubscribe(); throw e; }
    },
    // بعد دخول جديد: يربط اشتراك هذا الجهاز بالجلسة الجديدة، إن كان مفعّلاً لهذا المستخدم من قبل
    async resume() {
      if (!can() || W.Notification.permission !== 'granted' || !getEvents) return;
      const s = await cur(); if (s && await getEvents(s.endpoint) != null) await register(s.toJSON(), N.userAgent);
    },
    async disable() { const s = await cur(); if (!s) return; await remove(s.endpoint); await s.unsubscribe(); },
    async getEvents() { const s = await cur(); return s && getEvents ? (await getEvents(s.endpoint)) || [] : []; },
    async setEvents(l) { const s = await cur(); if (!s) throw new Error('فعّل الإشعارات على هذا الجهاز أولاً'); await setEvents(s.endpoint, l); }
  };
}

/* ===== 8) ربط Supabase: يعمل مع sql/001_account_engine.sql =====
 * أي دالة يمكن استبدالها: { ...AccountEngine.supabase(client, o), changePassword: دالة النظام } */
function supabase(c, o = {}) {
  // رسائل القاعدة العربية تظهر كما هي، وغيرها رسالة عامة
  const fail = (e, msg) => { throw new Error(/[\u0600-\u06FF]/.test(e.message || '') ? e.message : /rate|seconds|many/i.test(e.message || '') ? 'محاولات كثيرة. انتظر قليلاً ثم حاول' : msg); };
  const rpc = async (f, a, msg) => { const { data, error } = await c.rpc(f, a); if (error) fail(error, msg || 'تعذّر الاتصال بالخادم، حاول مرة أخرى'); return data; };
  const auth = async (p, msg) => { const { data, error } = await p; if (error) fail(error, msg); return data; };
  const row = r => ({ at: r.at, ok: r.ok, ua: r.ua, device: r.device, ip: r.ip, name: r.full_name || r.name });
  const a = {
    load: async () => { const r = await rpc('acc_me'); return { photo: r.photo, idleMin: r.idle_min, idleCap: r.idle_cap, nameEn: r.name_en, quiet: r.quiet, pwAt: r.pw_at, closeAt: r.close_at, signed: r.signed }; },
    save: p => rpc('acc_save', { p }, 'تعذّر الحفظ، ولم يتغير شيء'),
    getSign: () => rpc('acc_sign_get'),
    getLogins: async () => (await rpc('acc_logins', { p_limit: 200 }) || []).map(row),
    sendEmailCode: async email => { const { error } = await c.auth.updateUser({ email }); if (error) fail(/registered|exists|already/i.test(error.message) ? { message: 'هذا البريد مستعمل في حساب آخر' } : error, 'تعذّر إرسال الرمز'); },
    verifyEmailCode: async (email, token) => { await auth(c.auth.verifyOtp({ email, token, type: 'email_change' }), 'الرمز غير صحيح أو انتهت صلاحيته'); if (o.devices) c.rpc('acc_activity_tag').then(() => { }, () => { }); if (o.afterEmail) await o.afterEmail(email); },
    signOutOthers: () => auth(c.auth.signOut({ scope: 'others' }), 'تعذّر الخروج من الأجهزة الأخرى'),
    signOutAll: () => auth(c.auth.signOut({ scope: 'global' }), 'تعذّر الخروج من كل الأجهزة')
  };
  // التحقق من كلمة السر الحالية بجلسة مؤقتة تُغلق فوراً. وللمنع من الخادم فعّل «Require current password» في إعدادات Supabase
  if (o.url && o.key) a.changePassword = async (old, password) => {
    const u = (await auth(c.auth.getUser(), 'سجّل الدخول أولاً')).user;
    const id = u.email ? { email: u.email } : { phone: u.phone }, H = { apikey: o.key, 'Content-Type': 'application/json' };
    const r = await fetch(o.url + '/auth/v1/token?grant_type=password', { method: 'POST', headers: H, body: JSON.stringify({ ...id, password: old }) });
    if (r.status === 429 || r.status >= 500) throw new Error('الخادم مشغول الآن، حاول بعد دقيقة');
    if (!r.ok) throw new Error('كلمة السر الحالية غير صحيحة');
    const t = (await r.json()).access_token; fetch(o.url + '/auth/v1/logout?scope=local', { method: 'POST', headers: { ...H, Authorization: 'Bearer ' + t } }).catch(() => { });
    const { error } = await c.auth.updateUser({ password, current_password: old });
    if (error) fail(/different|same/i.test(error.message) ? { message: 'اختر كلمة سر مختلفة عن الحالية' } : error, 'تعذّر تغيير كلمة السر');
    if (o.devices) c.rpc('acc_activity_tag').then(() => { }, () => { });
  };
  // تحتاج sql/002_devices_activity.sql، ومعها AccountEngine.sessionWatch
  if (o.devices) Object.assign(a, {
    getDevices: async () => (await rpc('acc_devices') || []).map(d => ({ ...d, createdAt: d.created_at, seenAt: d.seen_at })),
    endDevices: ids => rpc('acc_devices_end', { p_ids: ids }, 'تعذّر الخروج من الأجهزة'),
    nameDevice: (device, name) => rpc('acc_device_name', { p_device: device, p_name: name }, 'تعذّر حفظ الاسم'),
    getActivity: async () => (await rpc('acc_activity', { p_limit: 300 }) || []).map(x => ({ ...x, device_name: x.name })),
    closeAccount: (on, note) => rpc('acc_close_request', { p_on: on, p_note: note || null }, 'تعذّر إرسال الطلب')
  });
  if (o.google) a.linkGoogle = () => auth(c.auth.linkIdentity({ provider: 'google', options: { redirectTo: W.location.origin + W.location.pathname } }), 'ربط Google غير مفعّل بعد في إعدادات الخادم');
  if (o.orgLogins) a.getOrgLogins = async () => (await rpc(o.orgLogins.fn, o.orgLogins.args) || []).map(row);
  if (o.vapidKey) a.push = webPush({
    vapidKey: o.vapidKey, events: o.pushEvents,
    register: (s, ua) => rpc('acc_push_subscribe', { p_endpoint: s.endpoint, p_p256dh: s.keys.p256dh, p_auth: s.keys.auth, p_ua: ua }),
    remove: e => rpc('acc_push_unsubscribe', { p_endpoint: e }), getEvents: e => rpc('acc_push_events', { p_endpoint: e }), setEvents: (e, l) => rpc('acc_push_set_events', { p_endpoint: e, p_events: l })
  });
  return a;
}

/* ===== 9) الصفحة ===== */
const TITLES = { me: 'بياناتي', security: 'الأمان', alerts: 'الإشعارات والأصوات', view: 'العرض', sign: 'التوقيع والختم' };
// ترتيب التبويبات الثابتة واحد في كل نظام، وتبويبات النظام الخاصة بعدها
const FIXED = ['me', 'sign', 'alerts', 'view', 'security'];
// أنواع «سجل نشاطي»، والأول مجموعته في التصفية
const KIND = {
  password: ['sec', () => 'تغيير كلمة السر'], email: ['sec', () => 'تغيير البريد'], phone: ['sec', () => 'تغيير رقم الهاتف'],
  new_device: ['dev', () => 'دخول من جهاز جديد'], devices_out: ['dev', d => 'إخراج أجهزة أخرى' + (+d > 1 ? ` (${d})` : '')], reject_device: ['dev', () => 'إخراج جهاز لا تعرفه'],
  admin_out: ['dev', () => 'أخرجك المدير من أجهزتك'], user_out: ['dev', d => 'إخراج مستخدم من أجهزته' + (d ? ': ' + d : '')],
  name: ['info', () => 'تعديل الاسم'], photo: ['info', () => 'تغيير الصورة'], sign: ['info', () => 'تغيير التوقيع'], stamp: ['info', () => 'تغيير الختم'], idle: ['info', () => 'تغيير مدة الخروج التلقائي'],
  close_on: ['info', () => 'طلب إغلاق الحساب'], close_off: ['info', () => 'إلغاء طلب إغلاق الحساب']
};
const kindTxt = r => KIND[r.kind] ? KIND[r.kind][1](r.detail) : r.kind;
function mount(host, o) {
  const A = o.adapter || {}, user = { ...(o.user || {}) }, custom = o.custom || [], pwo = o.password || {};
  prefKey = o.storageKey || prefKey; applyFont();
  const root = shadow(host), ae = D.createElement('div'); root.appendChild(ae); ae.style.visibility = 'hidden';
  const link = root.querySelector('link'), shown = () => { ae.style.visibility = ''; }; link.onload = link.onerror = shown; setTimeout(shown, 3000);
  if (o.font) host.style.setProperty('--ae-font', o.font);
  let dead = false, tab = '', saving = false, theme = o.theme, idleCap = (o.idle || {}).cap || 60, signState = '', push = { s: '', ev: [] }, waiting = !!A.load;
  const logs = { mine: { get: A.getLogins, title: 'آخر عمليات دخولك' }, org: { get: A.getOrgLogins, title: o.orgLogTitle || 'سجل دخول المستخدمين' }, act: { get: A.getActivity, title: 'سجل نشاطي' } };
  Object.values(logs).forEach(l => Object.assign(l, { rows: null, f: '', q: '', asc: false, page: 0, size: 5 }));

  // base ما في الخادم، وdraft ما غيّره المستخدم ولم يُحفظ. المفاتيح: name، photo، f:حقل، c:قسم:حقل
  const base = {}, draft = {}, errs = {};
  const val = k => k in draft ? draft[k] : base[k];
  const same = (a, b) => (a == null || a === '' ? '' : a) === (b == null || b === '' ? '' : b) || (typeof a === 'object' && JSON.stringify(a) === JSON.stringify(b));
  const dirty = () => Object.keys(draft).length > 0;
  function set(k, v) { if (same(v, base[k])) delete draft[k]; else draft[k] = v; if (errs[k]) { delete errs[k]; const m = ae.querySelector(`[data-msg="${CSS.escape(k)}"]`); if (m) { m.textContent = ''; m.parentNode.querySelectorAll('.bad').forEach(x => x.classList.remove('bad')); } } foot(); }
  function setBase() {
    base.name = user.name || ''; base.nameEn = user.nameEn || ''; base.photo = user.photo || null; base.idleMin = user.idleMin || null;
    for (const f of o.fields || []) base['f:' + f.k] = (user.fields || {})[f.k];
    for (const c of custom) for (const [k, v] of Object.entries(c.values || {})) base[`c:${c.id}:${k}`] = v;
  }
  setBase();

  const has = {
    me: () => true, sign: () => !!(o.sign && A.save && A.getSign), alerts: () => !!A.push || o.sounds !== false, view: () => true,
    security: () => !!(A.changePassword || A.getDevices || A.signOutOthers || A.signOutAll || A.getLogins || A.getOrgLogins || A.getActivity || A.closeAccount || (o.idle && A.save))
  };
  const names = { ...TITLES, ...(o.titles || {}) };
  const own = custom.filter(c => !c.into);
  const order = [...FIXED.filter(t => has[t]() && (!o.tabs || o.tabs.includes(t))), ...(o.tabs ? o.tabs.filter(t => own.some(c => c.id === t)) : own.map(c => c.id))];
  const ownHead = `<h3 class="own">${esc('خاص بـ' + (o.systemName ? `«${o.systemName}»` : 'هذا النظام'))}</h3>`;
  own.forEach(c => { names[c.id] = c.title; });
  tab = order.includes(o.tab) ? o.tab : order[0];

  /* ----- رسائل ----- */
  function toast(msg, bad) {
    sound(bad ? 'err' : 'ok'); if (o.toast) return o.toast(msg, bad ? 'error' : 'success');
    const old = ae.querySelector('.toast'); if (old) { clearTimeout(old._ht); old.remove(); }
    const t = D.createElement('div'); t.className = 'toast' + (bad ? ' bad' : ''); t.setAttribute('role', bad ? 'alert' : 'status'); t.innerHTML = `<span>${esc(msg)}</span><button type="button" title="إغلاق" aria-label="إغلاق الرسالة">×</button>`;
    ae.appendChild(t); t.querySelector('button').onclick = () => { clearTimeout(t._ht); t.remove(); }; holdMsg(t, bad, () => t.remove());
  }
  const dlg = x => dialog(proxy, x);
  // focus داخل Shadow DOM يُقرأ من الجذر لا من الصندوق
  const proxy = { appendChild: n => ae.appendChild(n), get activeElement() { return root.activeElement; } };
  const ask = (title, text, okText, cls, from) => new Promise(res => { const h = dlg({ title, from, body: `<p>${esc(text)}</p>`, buttons: [{ text: okText, cls: 'm ' + (cls || ''), act: x => x.close(true) }, { text: 'إلغاء', cls: 'alt', act: x => x.close(false) }] }); h.onClose = v => res(!!v); });
  const errText = e => (e && e.message) || 'حدث خطأ، حاول مرة أخرى';
  const tip = t => t ? `<button type="button" class="tip" data-tip="${esc(t)}" aria-label="شرح">${ico('info')}</button>` : '';
  const head = (t, help, extra) => `<div class="chead"><h2>${esc(t)}</h2>${tip(help)}<span class="sp"></span>${extra || ''}</div>`;

  /* ----- الحقول ----- */
  const all = sec => { const v = {}; for (const s of [base, draft]) for (const k in s) if (k.startsWith(sec)) v[k.slice(sec.length)] = s[k]; return v; };
  function field(d, pre) {
    const k = pre + d.k, vals = all(pre); if (d.show && !d.show(vals)) return '';
    const v = val(k), off = !A.save || (d.off && d.off(vals)), id = 'i-' + k, at = `id="${esc(id)}" data-k="${esc(k)}" data-t="${esc(d.type || 'text')}"${off ? ' disabled' : ''}`, bad = errs[k] ? ' bad' : '';
    const cls = `f${d.half ? ' half' : ''}`, msg = `<div class="msg" data-msg="${esc(k)}" role="alert">${esc(errs[k] || '')}</div>`;
    if (d.type === 'info') return `<div class="${cls} fact"><div class="lab">${esc(d.label)}${tip(d.help)}</div><b${d.dir ? ` class="${d.dir}"` : ''}>${esc(v == null || v === '' ? '—' : v)}</b></div>`;
    if (d.type === 'check') return `<div class="${cls}"><div class="row"><label class="chk"><input type="checkbox" ${at}${v ? ' checked' : ''}>${esc(d.label)}</label>${tip(d.help)}</div>${msg}</div>`;
    const lab = `<div class="lab"><label for="${esc(id)}">${esc(d.label)}</label>${tip(d.help)}</div>`;
    const inp = d.type === 'select' ? `<select class="in${bad}" ${at}>${(typeof d.opts === 'function' ? d.opts(vals) : d.opts || []).map(([a, b]) => `<option value="${esc(a)}"${String(a) === String(v == null ? '' : v) ? ' selected' : ''}>${esc(b)}</option>`).join('')}</select>`
      : d.type === 'textarea' ? `<textarea class="in${bad}" ${at} maxlength="${d.max || 1000}">${esc(v)}</textarea>`
        : `<input class="in${bad}" ${at} type="${d.type === 'tel' || d.type === 'email' ? d.type : 'text'}"${d.type === 'number' ? ' inputmode="numeric"' : ''}${d.dir === 'ltr' || /number|tel|email/.test(d.type) ? ' dir="ltr"' : ''} maxlength="${d.max || 200}" placeholder="${esc(d.ph || '')}" value="${esc(v)}">`;
    return `<div class="${cls}">${lab}${inp}${msg}</div>`;
  }
  const grid = (defs, pre) => `<div class="grid">${defs.map(d => field(d, pre)).join('')}</div>`;

  // ما ينقص الحساب: كل زر يفتح ما ينقص، ويختفي السطر عند اكتماله
  function missHtml() {
    if (waiting) return ''; const b = (a, id, t) => `<button type="button" class="btn alt s" data-a="${a}" data-id="${id}">${t}</button>`;
    const m = [A.sendEmailCode && !user.email && b('email', '', 'البريد'),
      A.save && o.photo !== false && !val('photo') && '<label class="btn alt s pick">الصورة<input type="file" accept="image/*" data-pic="photo" aria-label="إضافة صورة"></label>',
      has.sign() && user.signed === false && !draft.signature && b('go', 'sign', 'التوقيع')].filter(Boolean);
    return m.length ? `<div class="miss">${st('warn', 'ينقص حسابك')}${m.join('')}</div>` : '';
  }

  /* ----- التبويبات ----- */
  const V = {
    me() {
      const ph = val('photo'), noPhoto = o.photo === false;
      const pic = noPhoto ? '' : `<div class="who">${isImg(ph) ? `<img class="av" src="${esc(ph)}" alt="صورتك">` : `<span class="av" aria-hidden="true">${esc((val('name') || '؟').trim().charAt(0))}</span>`}
        ${A.save ? `<div class="row"><label class="btn alt pick">${ico('up')}${ph ? 'تغيير الصورة' : 'إضافة صورة'}<input type="file" accept="image/*" data-pic="photo"></label>${ph ? `<button type="button" class="btn del sq" data-a="clear" data-id="photo" title="حذف الصورة" aria-label="حذف الصورة">${ico('trash')}</button>` : ''}${tip('تُقص الصورة مربعة من وسطها وتُصغَّر تلقائياً.')}</div>` : ''}</div>`;
      const info = o.info || [], orgs = o.orgs && o.orgs.length > 1 && o.onSwitchOrg, row = (t, help, v, btn) => `<div class="line"><div class="kv"><div class="lab">${esc(t)}${tip(help)}</div>${v}</div>${btn}</div>`;
      const mail = A.sendEmailCode || user.email, phoneBtn = !A.changePhone ? '' : user.email ? '<button type="button" class="btn alt" data-a="phone">تغيير الرقم</button>' : '';
      const own = info.length || orgs || (o.fields || []).length;
      return `${missHtml()}<section class="card">${pic}<div class="grid">${field({ k: 'name', label: o.nameLabel || 'الاسم', max: 120, off: () => o.nameLocked }, '')}
        ${o.nameEn ? field({ k: 'nameEn', label: 'الاسم بالإنجليزية (اختياري)', max: 120, dir: 'ltr', ph: 'Name in English' }, '') : ''}</div></section>
      ${user.phone || mail ? `<section class="card">${user.phone ? row('رقم الهاتف', A.changePhone ? user.email ? 'رقم الهاتف هو اسم دخولك. تغييره يحتاج كلمة السر ورمزاً يصل إلى بريدك.' : 'رقم الهاتف هو اسم دخولك. لتغييره بنفسك أضف بريداً أولاً، أو اطلب ذلك من المدير.' : '', `<b class="ltr note">${esc(user.phone)}</b>`, phoneBtn) : ''}
        ${mail ? row('البريد الإلكتروني', o.emailHelp || 'يُؤكَّد برمز من 6 أرقام يصلك على البريد. ويصلك عليه رمز استعادة كلمة السر.', user.email ? `<b class="ltr note">${esc(user.email)}</b>` : st('warn', 'لم تُضف بريداً بعد'), A.sendEmailCode ? `<button type="button" class="btn alt" data-a="email">${user.email ? 'تغيير البريد' : 'إضافة بريد'}</button>` : '') : ''}
        ${mail && A.linkGoogle ? `<div class="line"><div class="kv"><div class="lab">حساب Google</div>${user.google ? st('ok', 'مربوط') : 'الدخول بضغطة بدل كلمة السر'}</div>${user.google ? '' : '<button type="button" class="btn alt" data-a="google">ربط</button>'}</div>` : ''}</section>` : ''}
      ${own ? `${ownHead}<section class="card"><div class="grid">${info.map(([l, v, dir]) => `<div class="f half fact"><div class="lab">${esc(l)}</div><b${dir ? ' class="ltr"' : ''}>${esc(v || '—')}</b></div>`).join('')}
        ${orgs ? `<div class="f"><div class="lab"><label for="org">المنشأة</label></div><select class="in" id="org">${o.orgs.map(x => `<option value="${esc(x.id)}"${x.current ? ' selected' : ''}>${esc(x.name)}</option>`).join('')}</select></div>` : ''}
        ${(o.fields || []).map(d => field(d, 'f:')).join('')}</div></section>` : ''}`;
    },
    sign() {
      if (!signState) loadSign();
      if (signState !== 'ok') return `<section class="card">${head(names.sign)}${signState === 'bad' ? `<p>${st('bad', 'تعذّر تحميل التوقيع')}</p><button type="button" class="btn alt" data-a="resign" style="margin-top:8px">إعادة المحاولة</button>` : '<p role="status">جارٍ التحميل…</p>'}</section>`;
      const s = o.sign === true ? { stamp: true } : o.sign, opts = val('signOpts'), on = s.stamp2On, ks = [['signature', 'التوقيع'], s.stamp && ['stamp', s.stampLabel || 'الختم'], s.stamp2 && (opts || !on) && ['stamp2', s.stamp2Label || 'الختم الثاني']].filter(Boolean), zoom = m => Math.min(2, 130 / m[0], 60 / m[1]), wide = Math.max(...ks.map(([k]) => { const m = mmOf(opts, k); return m[0] * zoom(m); }));
      const box = ([k, t]) => {
        const v = val(k), m = mmOf(opts, k), bk = v && backSeen(v), b = (a, x, i) => `<button type="button" class="btn alt s" data-a="${a}" data-id="${k}">${i ? ico(i) : ''}${x}</button>`;
        return `<div class="sg"><div class="sgw" style="width:${wide}mm"><div class="sbox" style="width:${m[0] * zoom(m)}mm;aspect-ratio:${m[0]}/${m[1]}">${isImg(v) ? `<img src="${esc(v)}" alt="${esc(t)}">` : 'لا يوجد'}</div></div>
          <div class="sgi"><div class="row wrap"><b>${esc(t)}</b><span>${opts ? 'على الورق ' : ''}<bdi dir="ltr">${m[0]} × ${m[1]}</bdi> مم</span>${bk ? st('bad', 'له خلفية تغطي ما تحتها') : ''}</div>
          <div class="row wrap">${k === 'signature' ? b('draw', 'رسم', 'pen') : ''}${k === 'stamp' || k === 'stamp2' && s.stamp2Words ? b('ready', 'ختم جاهز', 'pen') : ''}<label class="btn alt s pick">${ico('up')}رفع<input type="file" accept="image/*" data-pic="${k}" title="رفع صورة ${esc(t)}" aria-label="رفع صورة ${esc(t)}"></label>${v ? `${b('fit', bk ? 'تفريغ الخلفية' : 'ضبط')}<button type="button" class="btn del sq" data-a="clear" data-id="${k}" title="حذف ${esc(t)}" aria-label="حذف ${esc(t)}">${ico('trash')}</button>` : ''}
          ${k === 'stamp2' && on && v ? `<label class="row">يظهر على<select class="in" data-son>${on.opts.map(([a, x]) => `<option value="${a}"${a === ((opts || {}).stamp2On || on.def) ? ' selected' : ''}>${esc(x)}</option>`).join('')}</select></label>` : ''}</div></div></div>`;
      };
      return `<section class="card">${head(names.sign, s.help || 'محفوظ لك وحدك، ولا يُرسل إلى أجهزة بقية المستخدمين. المقاس بالمليمتر هو مقاس الورق، والصورة هنا مكبّرة للوضوح، وتُحفظ الصورة بخلفية شفافة.')}
        <div class="signs">${ks.map(box).join('')}</div>
        ${s.mode ? `<div class="grid" style="margin-top:10px">${field({ k: 'signMode', label: 'طريقة التوقيع عند الاعتماد', type: 'select', opts: [['fixed', 'التوقيع المحفوظ تلقائياً'], ['manual', 'توقيع يدوي كل مرة']] }, '')}</div>` : ''}</section>`;
    },
    alerts() {
      const p = prefs(); let h = '';
      if (A.push) {
        if (!push.s) loadPush();
        // الزر ظاهر في كل حالة، ومعطّل مع السبب حين لا يفيد الضغط عليه
        const T = { wait: 'جارٍ الفحص…', na: A.push.why || 'لم تُجهَّز إشعارات الجهاز في هذا النظام بعد.', fail: 'تعذّر فحص الإشعارات. تأكد من الاتصال ثم أعد المحاولة.', ios: 'على الآيفون: افتح النظام في Safari، ثم «مشاركة» ثم «إضافة إلى الشاشة الرئيسية». افتحه من الأيقونة، ثم فعّل الإشعارات من هنا.', unsupported: 'إشعارات الجهاز غير متاحة في هذا المتصفح. جرّب Chrome أو Edge أو Safari حديثاً.', denied: 'الإشعارات محظورة لهذا الموقع. غيّرها إلى «سماح» من إعدادات المتصفح للموقع، ثم اضغط «تفعيل الإشعارات».' };
        const on = push.s === 'on', ev = A.push.events || [], off = /^(wait|na|ios|unsupported)$/.test(push.s);
        const [act, txt] = on ? ['pushOff', 'إيقاف الإشعارات'] : push.s === 'fail' ? ['pushChk', 'إعادة المحاولة'] : ['pushOn', 'تفعيل الإشعارات'];
        h += `<section class="card">${head('إشعارات الجهاز', 'تصلك على هذا الجهاز حتى والنظام مغلق. تُفعَّل لكل جهاز وحده.')}
          <div class="row"><div style="flex:1">${on ? st('ok', 'مفعّلة هنا') : push.s === 'wait' ? T.wait : st('warn', 'غير مفعّلة هنا')}</div><button type="button" class="btn ${on ? 'alt' : ''} m" data-a="${act}"${off ? ' disabled' : ''}>${txt}</button></div>
          ${T[push.s] && push.s !== 'wait' ? `<p style="margin-top:6px">${T[push.s]}</p>` : ''}
          ${on && ev.length ? `<div class="grid" style="margin-top:6px"><label class="chk f"><input type="checkbox" data-ev="*"${ev.every(e => push.ev.includes(e[0])) ? ' checked' : ''}>كل الأنواع</label>${ev.map(([k, t]) => `<label class="chk f half"><input type="checkbox" data-ev="${esc(k)}"${push.ev.includes(k) ? ' checked' : ''}>${esc(t)}</label>`).join('')}</div>` : ''}</section>`;
      }
      if (o.sounds !== false) h += `<section class="card">${head('الأصوات', 'تُحفظ فوراً على هذا الجهاز.')}
        <div class="line"><div class="t"><label for="lv">الإشعارات</label></div><select class="in" id="lv">${LEVELS.map(l => `<option value="${l[0]}"${l[0] === +p.notify ? ' selected' : ''}>${l[1]}</option>`).join('')}</select><button type="button" class="btn alt s" data-a="play" data-id="notify">${ico('play')}تجربة</button></div>
        ${[['ok', 'نجاح الحفظ'], ['err', 'رسائل الخطأ']].map(([k, t]) => `<div class="line"><label class="chk" style="flex:1"><input type="checkbox" data-snd="${k}"${p[k] ? ' checked' : ''}>${t}</label><button type="button" class="btn alt s" data-a="play" data-id="${k}">${ico('play')}تجربة</button></div>`).join('')}</section>`;
      if (o.sounds !== false || A.push) h += `<section class="card">${head('وقت الهدوء', 'بين الوقتين لا يصدر صوت للإشعارات' + (A.push && !A.push.why ? ' ولا تصلك إشعارات الجهاز' : '') + '. تجدها في القائمة كالعادة.' + (o.quiet ? ' يسري على كل أجهزتك.' : ' يُحفظ على هذا الجهاز.'))}
        <div class="row" style="flex-wrap:wrap;gap:0 14px"><label class="chk"><input type="checkbox" id="qon"${p.quiet ? ' checked' : ''}>تفعيل</label>${p.quiet ? `<div class="row qt"><label for="q0">من</label><input class="in" type="time" id="q0" value="${hm(p.quiet[0])}"><label for="q1">إلى</label><input class="in" type="time" id="q1" value="${hm(p.quiet[1])}"></div>` : ''}</div></section>`;
      h += `<section class="card">${head('مدة الرسائل', 'المدة التي تبقى فيها رسائل مثل «تم الحفظ» ورسائل الخطأ ظاهرة. على كل رسالة × لإغلاقها، ولا تختفي والمؤشر عليها. تُحفظ فوراً على هذا الجهاز.')}
        <div class="line"><select class="in" id="ms" aria-label="مدة الرسائل" style="flex:1 1 auto;width:auto;min-width:0">${Object.entries(MSGS).map(([k, m]) => `<option value="${k}"${k === p.msg ? ' selected' : ''}>${m[0]}</option>`).join('')}</select><button type="button" class="btn alt s" data-a="msgTry">تجربة</button></div></section>`;
      return h;
    },
    view() {
      const w = o.widths && { presets: [1000, 1200, 1400, 1600], min: 820, max: 2400, ...o.widths }, cur = +(prefs().width ?? (w && w.def)) || 0;
      return `${o.themes ? `<section class="card">${head('الثيم')}<div class="ths">${o.themes.list.map(([k, t, c]) => `<button type="button" class="${k === o.themes.value ? 'on' : ''}" aria-pressed="${k === o.themes.value}" data-a="theme" data-id="${esc(k)}"><i style="background:${esc(c)}"></i>${esc(t)}</button>`).join('')}</div></section>` : ''}
      <section class="card">${head('حجم الخط', 'يكبر الكلام في كل صفحات النظام على هذا الجهاز وحده.')}<div class="seg">${FONTS.map(([v, t]) => `<button type="button" class="${+prefs().font === v ? 'on' : ''}" aria-pressed="${+prefs().font === v}" data-a="font" data-id="${v}">${t}</button>`).join('')}</div></section>
      ${w ? `<section class="card">${head('عرض الصفحات على الكمبيوتر', 'يُحفظ على هذا الجهاز وحده، ولا يغيّر شيئاً على الهاتف.')}<div class="seg">${[...w.presets, 0].map(v => `<button type="button" class="${cur === v ? 'on' : ''}" aria-pressed="${cur === v}" data-a="width" data-id="${v}">${v ? v + ' بكسل' : 'كامل الشاشة'}</button>`).join('')}</div>
        <div class="row" style="margin-top:8px;max-width:340px"><label for="wd"><b>عرض آخر</b></label><input class="in" id="wd" dir="ltr" inputmode="numeric" placeholder="${w.min} - ${w.max}" value="${cur && !w.presets.includes(cur) ? cur : ''}"><button type="button" class="btn alt s" data-a="widthIn">تطبيق</button></div></section>` : ''}
      ${o.install ? `<section class="card">${head('التطبيق', 'أيقونة على شاشة الجهاز تفتح النظام مباشرة.')}<button type="button" class="btn alt m" data-a="install">تثبيت التطبيق</button></section>` : ''}`;
    },
    security() {
      const cap = idleCap, idle = o.idle && A.save, min = (o.idle || {}).min || 5, def = Math.min((o.idle || {}).def ?? 30, cap);
      return `${A.changePassword || idle ? `<section class="card"><div class="grid pair">${A.changePassword ? '<div class="f half"><div class="lab">كلمة السر</div><button type="button" class="btn alt" data-a="pass">تغيير كلمة السر</button>' + (user.pwAt ? `<div class="note" style="margin-top:3px">آخر تغيير: <span class="ltr">${when(user.pwAt).slice(0, 10)}</span></div>` : '') + '</div>' : ''}
        ${idle ? field({ k: 'idleMin', label: 'الخروج بعد (دقيقة)', half: 1, type: 'number', max: 4, ph: def ? String(def) : 'بلا خروج', help: `يخرج حسابك بعد هذه المدة بلا نشاط. من ${min} إلى ${cap}، وإن تركتها فارغة ${def ? `فهي ${def}` : 'فلا خروج تلقائي'}.` }, '') : ''}</div></section>` : ''}
      ${A.getDevices ? `<section class="card" data-devs>${devHtml()}</section>` : A.signOutOthers || A.signOutAll ? `<section class="card">${head('الأجهزة', 'إن فقدت جهازاً أو شككت أن أحداً يعرف كلمة سرك: غيّرها، ثم اخرج من الأجهزة الأخرى. قد يحتاج الخروج حتى ساعة ليكتمل على جهاز مفتوح.')}<div class="acts">${A.signOutOthers ? '<button type="button" class="btn alt" data-a="others">خروج الأجهزة الأخرى</button>' : ''}${A.signOutAll ? '<button type="button" class="btn del" data-a="allOut">خروج من الكل</button>' : ''}</div></section>` : ''}
      ${['act', 'mine', 'org'].filter(k => logs[k].get).map(k => `<section class="card" data-log="${k}">${logHtml(k)}</section>`).join('')}
      <section class="card">${head('بياناتي', 'ملف Excel فيه بياناتك وأجهزتك وسجل دخولك ونشاطك.' + (A.closeAccount ? ' وطلب الإغلاق يصل إلى المدير ولا يحذف شيئاً، وتستطيع إلغاءه.' : ''))}${user.closeAt ? `<p style="margin-bottom:8px">${st('warn', 'طلبت إغلاق الحساب')} <span class="ltr">${when(user.closeAt)}</span></p>` : ''}
        <div class="acts"><button type="button" class="btn alt" data-a="mine">تنزيل بياناتي</button>${A.closeAccount ? user.closeAt ? '<button type="button" class="btn alt" data-a="closeOff">إلغاء طلب الإغلاق</button>' : '<button type="button" class="btn del" data-a="closeOn">طلب إغلاق الحساب</button>' : ''}</div></section>`;
    }
  };

  /* ----- الأجهزة المسجلة: كل جهاز سطر واحد ولو كانت له أكثر من جلسة ----- */
  const devs = { rows: null, bad: false, busy: false, pick: new Set(), all: false };
  function loadDevs() {
    if (devs.busy) return devs.busy; devs.bad = false;
    return devs.busy = Promise.resolve().then(A.getDevices).then(l => {
      const m = new Map();
      for (const d of l || []) {
        const k = d.device || d.id, g = m.get(k) || { ...d, key: k, ids: [] }; g.ids.push(d.id);
        g.current = g.current || d.current; g.known = g.known && d.known !== false;
        if (d.current || (!g.current && new Date(d.seenAt) > new Date(g.seenAt))) Object.assign(g, { ua: d.ua, ip: d.ip, seenAt: d.seenAt, createdAt: d.createdAt });
        m.set(k, g);
      }
      devs.rows = [...m.values()].sort((a, b) => (b.current - a.current) || new Date(b.seenAt) - new Date(a.seenAt));
      const keys = new Set(devs.rows.map(d => d.key)); devs.pick.forEach(k => { if (!keys.has(k)) devs.pick.delete(k); });
    }, () => { devs.bad = true; }).then(() => { devs.busy = false; if (!dead) drawDevs(); });
  }
  const devTitle = d => d.name || deviceName(d.ua);
  function devHtml() {
    const h = head('الأجهزة المسجلة', 'كل جهاز دخل إلى حسابك وما زال داخلاً. اختر ما تريد ثم اضغط «خروج المحدد»: يتوقف الجهاز فوراً، ويعود إلى صفحة الدخول خلال دقيقة إن كان مفتوحاً. إن شككت أن أحداً يعرف كلمة سرك فغيّرها أيضاً.');
    if (devs.bad && !devs.rows) return `${h}<p>${st('bad', 'تعذّر تحميل الأجهزة')}</p><button type="button" class="btn alt" data-a="devRe" style="margin-top:8px">إعادة المحاولة</button>`;
    if (!devs.rows) { loadDevs(); return `${h}<p role="status">جارٍ التحميل…</p>`; }
    const n = devs.rows.length, rows = devs.all ? devs.rows : devs.rows.slice(0, 6), others = devs.rows.some(d => !d.current || d.ids.length > 1);
    return `${h}<div class="devs">${rows.map(d => `<div class="dev"><label><input type="checkbox" data-dev="${esc(d.key)}"${d.current ? ' disabled' : ''}${devs.pick.has(d.key) ? ' checked' : ''} aria-label="${esc(devTitle(d))}"><span><b>${esc(devTitle(d))}</b> ${d.current ? st('ok', 'هذا الجهاز') : d.known ? '' : st('warn', 'جديد')}
      <small>${d.name ? `<i>${esc(deviceName(d.ua))}</i>` : ''}<i>نشاط: ${d.current ? 'الآن' : /^\d/.test(ago(d.seenAt)) ? `<span class="ltr">${ago(d.seenAt)}</span>` : ago(d.seenAt)}</i><i>دخول: <span class="ltr">${when(d.createdAt)}</span></i>${d.ip ? `<i>الشبكة: <span class="ltr">${esc(d.ip)}</span></i>` : ''}</small></span></label>${A.nameDevice && d.device ? `<button type="button" class="btn alt sq" data-a="devName" data-id="${esc(d.key)}" title="تسمية الجهاز" aria-label="تسمية ${esc(devTitle(d))}">${ico('pen')}</button>` : ''}</div>`).join('')}</div>
      ${n > rows.length ? `<button type="button" class="btn alt" data-a="devAll" style="margin-top:8px">عرض الكل (${n})</button>` : ''}
      <div class="acts" style="margin-top:8px"><button type="button" class="btn" data-a="devOut"${devs.pick.size ? '' : ' disabled'}>خروج المحدد${devs.pick.size ? ` (${devs.pick.size})` : ''}</button><button type="button" class="btn alt" data-a="others"${others ? '' : ' disabled'}>كل الأجهزة الأخرى</button>${A.signOutAll ? '<button type="button" class="btn del" data-a="allOut">خروج من الكل</button>' : ''}</div>`;
  }
  const drawDevs = () => { const e = ae.querySelector('[data-devs]'), h = e && devHtml(); if (e && e._h !== h) { e._h = h; const f = root.activeElement, k = f && f.dataset && f.dataset.dev; e.innerHTML = h; if (k) { const n = e.querySelector(`[data-dev="${CSS.escape(k)}"]`); if (n) n.focus({ preventScroll: true }); } } };
  // القائمة المفتوحة تتحدث وحدها كل 10 ثوانٍ، فيظهر الجهاز الجديد ويختفي المُخرَج بلا إعادة تحميل
  const devT = A.getDevices ? setInterval(() => { if (!D.hidden && tab === 'security' && devs.rows && !ae.querySelector('.ov') && ae.querySelector('[data-devs]')) loadDevs(); }, 10000) : 0;
  async function endDevs(ids, count) {
    try { const n = await A.endDevices(ids); toast(n === 0 ? 'لا توجد أجهزة أخرى داخلة' : `خرج ${devicesTxt(count)} من حسابك`); devs.pick.clear(); } catch (e) { toast(errText(e), true); }
    if (logs.act.rows) { logs.act.rows = null; drawLog('act'); } return loadDevs();
  }
  function devNameDlg(key, from) {
    const d = devs.rows.find(x => x.key === key); if (!d) return;
    dlg({ title: 'تسمية الجهاز', from, body: `<div><div class="lab"><label for="dn">الاسم (${esc(deviceName(d.ua))})</label></div><input class="in" id="dn" maxlength="40" placeholder="مثال: هاتف المكتب" value="${esc(d.name || '')}"></div>${ERR}`,
      buttons: [{ text: 'حفظ', cls: 'm', act: async h => { if (await run(h, () => A.nameDevice(d.device, h.$('#dn').value.trim()))) { h.close(); toast('تم الحفظ'); loadDevs(); } } }, { text: 'إلغاء', cls: 'alt' }] });
  }

  /* ----- سجل الدخول ----- */
  const thisDev = r => !!(o.deviceId && r.device === o.deviceId);
  function logRows(k) {
    const l = logs[k], q = l.q.trim();
    return (l.rows || []).filter(r => (!l.f || (k === 'act' ? (KIND[r.kind] || [])[0] === l.f : (l.f === 'ok') === !!r.ok)) && (!q || [r.name, r.ip, deviceName(r.ua)].some(x => String(x || '').includes(q)))).sort((a, b) => (new Date(a.at) - new Date(b.at)) * (l.asc ? 1 : -1));
  }
  function logHtml(k) {
    const l = logs[k], org = k === 'org', act = k === 'act', F = act ? [['', 'كل النشاط'], ['sec', 'الدخول وكلمة السر'], ['dev', 'الأجهزة'], ['info', 'البيانات']] : [['', 'كل النتائج'], ['ok', 'ناجح'], ['no', 'خاطئ']];
    if (l.bad) return `${head(l.title)}<p>${st('bad', 'تعذّر تحميل السجل')}</p><button type="button" class="btn alt" data-a="logRe" data-id="${k}" style="margin-top:8px">إعادة المحاولة</button>`;
    if (!l.rows) { loadLog(k); return `${head(l.title)}<p role="status">جارٍ التحميل…</p>`; }
    const rows = logRows(k), pages = Math.max(1, Math.ceil(rows.length / l.size)); l.page = Math.min(l.page, pages - 1);
    const part = rows.slice(l.page * l.size, (l.page + 1) * l.size), at = l.page * l.size;
    return `${head(l.title)}<div class="tools"><select class="in" data-lf="${k}" aria-label="تصفية">${F.map(([v, t]) => `<option value="${v}"${v === l.f ? ' selected' : ''}>${t}</option>`).join('')}</select>${org ? `<input class="in" data-lq="${k}" placeholder="بحث بالاسم" aria-label="بحث" value="${esc(l.q)}">` : ''}
      <select class="in" data-lx="${k}" aria-label="تصدير"><option value="">تصدير</option><option value="xlsx">Excel</option><option value="csv">CSV</option><option value="pdf">طباعة أو PDF</option></select></div>
      ${part.length ? `<table class="log${org ? ' org' : act ? ' act' : ''}"><thead><tr><th><button type="button" data-a="logSort" data-id="${k}" title="ترتيب">الوقت ${l.asc ? '▲' : '▼'}</button></th>${org ? '<th>المستخدم</th>' : ''}<th>${act ? 'ما حدث' : 'النتيجة'}</th><th>الجهاز</th><th>العنوان</th></tr></thead><tbody>${part.map(r => `<tr><td class="ltr" style="text-align:right">${when(r.at)}</td>${org ? `<td><b>${esc(r.name || '')}</b></td>` : ''}<td>${act ? `<b>${esc(kindTxt(r))}</b>` : r.ok ? st('ok', 'ناجح') : st('bad', 'خاطئ')}</td><td>${esc(r.device_name || (act && !r.ua ? '' : deviceName(r.ua)))}${thisDev(r) ? ' <b>(هذا الجهاز)</b>' : ''}</td><td><span class="ltr">${esc(r.ip || '')}</span></td></tr>`).join('')}</tbody></table>
      <div class="pager"><button type="button" class="btn alt s" data-a="logPrev" data-id="${k}"${l.page ? '' : ' disabled'}>السابق</button><button type="button" class="btn alt s" data-a="logNext" data-id="${k}"${l.page < pages - 1 ? '' : ' disabled'}>التالي</button><span>${at + 1} إلى ${at + part.length} من ${rows.length}</span><span class="sp"></span><select class="in" data-ls="${k}" aria-label="عدد الصفوف">${[5, 10, 20, 50, 100].map(n => `<option${n === l.size ? ' selected' : ''}>${n}</option>`).join('')}</select></div>` : `<p class="empty">${act ? 'لا يوجد نشاط مسجل هنا.' : 'لا توجد عمليات دخول هنا.'}</p>`}`;
  }
  const drawLog = k => { const e = ae.querySelector(`[data-log="${k}"]`); if (e) e.innerHTML = logHtml(k); };
  function loadLog(k) { const l = logs[k]; if (l.busy) return; l.busy = true; l.bad = false; Promise.resolve().then(l.get).then(r => { l.rows = r || []; }, () => { l.bad = true; }).then(() => { l.busy = false; if (!dead) drawLog(k); }); }
  const logTable = k => [['الوقت', ...(k === 'org' ? ['المستخدم'] : []), k === 'act' ? 'ما حدث' : 'النتيجة', 'الجهاز', 'العنوان'], ...logRows(k).map(r => [when(r.at), ...(k === 'org' ? [r.name] : []), k === 'act' ? kindTxt(r) : r.ok ? 'ناجح' : 'خاطئ', r.device_name || (k === 'act' && !r.ua ? '' : deviceName(r.ua)), r.ip || ''])];
  function exportLog(k, type) {
    const l = logs[k], rows = logTable(k), file = k === 'act' ? 'سجل-نشاطي' : 'سجل-الدخول';
    if (type === 'pdf') return printRows(l.title, rows);
    save(`${file}.${type}`, type === 'csv' ? new Blob([toCsv(rows)], { type: 'text/csv;charset=utf-8' }) : toXlsx(rows, l.title));
  }
  // كل ما في الحساب في ملف واحد: البيانات ثم الأجهزة ثم السجلات. بلا الصور والتوقيع
  async function myData() {
    const get = async f => f ? (await f()) || [] : [], [dv, lg, ac] = await Promise.all([get(A.getDevices), get(A.getLogins), get(A.getActivity)]);
    logs.mine.rows = lg; if (A.getActivity) logs.act.rows = ac;
    const keep = ['mine', 'act'].map(k => [k, logs[k].f, logs[k].q]); keep.forEach(([k]) => { logs[k].f = logs[k].q = ''; });
    const rows = [['البيان', 'القيمة'], ['الاسم', user.name], ...(o.nameEn ? [['الاسم بالإنجليزية', user.nameEn]] : []), ['رقم الهاتف', user.phone], ['البريد الإلكتروني', user.email],
      ...(o.info || []).map(([k, v]) => [k, v]), ...(o.fields || []).map(d => [d.label, typeof base['f:' + d.k] === 'boolean' ? (base['f:' + d.k] ? 'نعم' : 'لا') : base['f:' + d.k]]),
      ...(o.idle ? [['الخروج بعد (دقيقة)', user.idleMin || 'حسب النظام']] : []), ...(user.pwAt ? [['آخر تغيير لكلمة السر', when(user.pwAt)]] : []), ['تاريخ الملف', when(new Date())]], heads = [];
    const add = (title, t) => { rows.push([]); heads.push(rows.length); rows.push([title]); heads.push(rows.length); rows.push(...t); };
    if (A.getDevices) add('الأجهزة المسجلة', [['الجهاز', 'النوع', 'وقت الدخول', 'آخر نشاط', 'العنوان'], ...dv.map(d => [d.name || deviceName(d.ua), deviceName(d.ua), when(d.createdAt), when(d.seenAt), d.ip || ''])]);
    if (A.getActivity) add(logs.act.title, logTable('act'));
    if (A.getLogins) add(logs.mine.title, logTable('mine'));
    keep.forEach(([k, f, q]) => { logs[k].f = f; logs[k].q = q; });
    save(`بيانات-حسابي-${new Date().toISOString().slice(0, 10)}.xlsx`, toXlsx(rows.map(r => r.map(c => c == null ? '' : c)), 'بيانات حسابي', heads));
  }

  /* ----- تحميل عند الحاجة ----- */
  // فحص الصورة المحفوظة مرة واحدة: هل لها خلفية؟
  const backs = new Map();
  function backSeen(v) { if (!backs.has(v)) { backs.set(v, false); loadSrc(v).then(c => { if (backOf(c).has) { backs.set(v, true); if (!dead && tab === 'sign') panel(); } }).catch(() => { }); } return backs.get(v); }
  function setSign(k, url, mm, more) { set(k, url); if (base.signOpts) set('signOpts', { ...val('signOpts'), [k]: mm, ...more }); panel(); }
  function loadSign() { signState = 'wait'; Promise.resolve().then(A.getSign).then(r => { r = r || {}; base.signature = r.signature || null; base.stamp = r.stamp || null; base.stamp2 = r.stamp2 || null; base.signMode = r.mode || 'fixed'; base.signOpts = r.opts || null; signState = 'ok'; }, () => { signState = 'bad'; }).then(() => { if (!dead && tab === 'sign') panel(); }); }
  async function loadPush() { push.s = push.s || 'wait'; let s = 'fail', ev = []; try { s = A.push.why ? 'na' : await A.push.status(); if (s === 'on' && (A.push.events || []).length) ev = await A.push.getEvents(); } catch (e) { } push = { s, ev }; if (!dead && tab === 'alerts') panel(); }

  /* ----- الرسم ----- */
  function cards(t) {
    const c = custom.filter(x => x.id === t || x.into === t);
    return (V[t] ? V[t]() : '') + (c.length && !(t === 'me' && ((o.info || []).length || (o.fields || []).length)) ? ownHead : '') + c.map(x => `<section class="card">${head(x.title, x.help)}${x.note ? `<p class="note" style="margin-bottom:8px">${esc(x.note)}</p>` : ''}${x.fields ? grid(x.fields, `c:${x.id}:`) : ''}${x.render ? `<slot name="c-${esc(x.id)}"></slot>` : ''}</section>`).join('');
  }
  function panel() {
    const p = ae.querySelector('.panel'), f = root.activeElement, k = f && f.dataset && f.dataset.k, pos = k && f.selectionStart;
    p.dataset.pg = tab;
    p.innerHTML = waiting && tab === 'me' && !user.name ? '<p role="status">جارٍ التحميل…</p>' : cards(tab);
    // محتوى القسم الخاص يبقى في صفحة النظام نفسها، فيأخذ شكل النظام
    for (const c of custom) if (c.render && (c.id === tab || c.into === tab) && !c._el) { c._el = D.createElement('div'); c._el.slot = 'c-' + c.id; host.appendChild(c._el); c.render(c._el, { user, toast, ask, get: x => val(`c:${c.id}:${x}`), set: (x, v) => set(`c:${c.id}:${x}`, v), save: doSave }); }
    if (k) { const n = p.querySelector(`[data-k="${CSS.escape(k)}"]`); if (n) { n.focus({ preventScroll: true }); try { n.setSelectionRange(pos, pos); } catch (e) { } } }
  }
  function foot() {
    const d = dirty(), t = saving ? 'جارٍ الحفظ…' : d ? 'تغييرات لم تُحفظ' : '';
    ae.querySelectorAll('.foot .btn').forEach(b => { b.disabled = !d || saving; b.title = d ? '' : 'لم تغيّر شيئاً بعد'; });
    const s = ae.querySelector('.foot .say'); if (s) s.textContent = t;
    if (o.onDirty) o.onDirty(d, saving);
  }
  function tabsHtml() { return order.map(t => `<button type="button" role="tab" aria-selected="${t === tab}" class="${t === tab ? 'on' : ''}${Object.keys(errs).some(k => tabOf(k) === t) ? ' err' : ''}" data-tab="${esc(t)}">${esc(names[t])}</button>`).join(''); }
  function tabOf(k) { if (k.startsWith('c:')) { const c = custom.find(x => k.startsWith(`c:${x.id}:`)); return c ? c.into || c.id : 'me'; } return k === 'idleMin' ? 'security' : /^(sign|stamp)/.test(k) ? 'sign' : 'me'; }
  function draw() {
    const dk = (typeof theme === 'function' ? theme() : theme) === 'dark';
    ae.className = 'ae' + (dk ? ' dark' : '');
    ae.innerHTML = `<div class="tabs" role="tablist"${o.noTabs ? ' hidden' : ''}>${tabsHtml()}</div><div class="panel"></div>${o.noFoot || !A.save ? '' : '<div class="foot"><button type="button" class="btn main" data-a="save">حفظ</button><button type="button" class="btn alt" data-a="undo">تراجع</button><span class="say" role="status"></span></div>'}`;
    panel(); foot();
  }
  function open(t) { if (!order.includes(t)) return false; tab = t; ae.querySelector('.tabs').innerHTML = tabsHtml(); panel(); const b = ae.querySelector('.tabs .on'); if (b.scrollIntoView) b.scrollIntoView({ block: 'nearest', inline: 'center' }); if (o.onTab) o.onTab(t); return true; }

  /* ----- الحفظ: تُفحص كل الخانات أولاً، ثم طلب واحد. إن فشل لا يتغير شيء ويبقى ما كتبته ----- */
  function validate() {
    for (const k in errs) delete errs[k];
    if ('name' in draft && String(draft.name).trim().length < 2) errs.name = 'اكتب الاسم';
    if (draft.nameEn && !/^[A-Za-z][A-Za-z .'-]{1,119}$/.test(String(draft.nameEn).trim())) errs.nameEn = 'اكتب الاسم بحروف إنجليزية';
    if ('idleMin' in draft && draft.idleMin != null && draft.idleMin !== '') { const n = +draft.idleMin, min = (o.idle || {}).min || 5; if (!Number.isInteger(n) || n < min || n > idleCap) errs.idleMin = `المدة من ${min} إلى ${idleCap} دقيقة`; }
    const run = (defs, pre) => {
      const v = all(pre); if (!Object.keys(draft).some(k => k.startsWith(pre))) return;
      for (const d of defs || []) {
        if (d.type === 'info' || (d.show && !d.show(v)) || (d.off && d.off(v))) continue;
        const x = v[d.k], none = x == null || x === '' || x === false;
        const e = d.req && none ? 'هذا الحقل مطلوب' : !none && d.type === 'email' && !emailOk(x) ? 'اكتب البريد صحيحاً' : d.check ? d.check(x, v) : ''; if (e) errs[pre + d.k] = e;
      }
    };
    run(o.fields, 'f:');
    for (const c of custom) { const pre = `c:${c.id}:`; run(c.fields, pre); if (c.validate && Object.keys(draft).some(k => k.startsWith(pre))) { const e = c.validate(all(pre)); if (e) errs[pre + (e.k || '_')] = e.msg || e; } }
    return Object.keys(errs);
  }
  async function doSave() {
    if (saving || !dirty() || !A.save) return false;
    const bad = validate();
    if (bad.length) { const t = tabOf(bad[0]); open(order.includes(t) ? t : tab); const f = ae.querySelector(`[data-k="${CSS.escape(bad[0])}"]`); if (f) { f.focus({ preventScroll: true }); if (f.scrollIntoView) f.scrollIntoView({ block: 'center' }); sound('err'); } else toast(errs[bad[0]], true); return false; }
    const sent = { ...draft }, ch = {};
    for (const k in sent) {
      let v = sent[k]; if (typeof v === 'string') v = v.trim();
      const m = /^c:([^:]+):(.+)$/.exec(k);
      if (m) ((ch.custom = ch.custom || {})[m[1]] = ch.custom[m[1]] || {})[m[2]] = v; else if (k.startsWith('f:')) (ch.fields = ch.fields || {})[k.slice(2)] = v;
      else ch[k] = k === 'idleMin' ? (v ? +v : null) : v;
    }
    // القسم الخاص يصل كاملاً، فلا يحتاج النظام إلى دمجه مع القديم
    for (const id in ch.custom || {}) ch.custom[id] = { ...all(`c:${id}:`), ...ch.custom[id] };
    for (const c of custom) if (c.confirm && ch.custom && ch.custom[c.id]) { const q = c.confirm(ch.custom[c.id]); if (q && !(await ask(c.title, q, 'متابعة'))) return false; }
    saving = true; foot();
    try { await A.save(ch); } catch (e) { saving = false; if (!dead) { foot(); toast(errText(e), true); } return false; }
    saving = false;
    // ما كُتب أثناء الحفظ يبقى تغييراً لم يُحفظ
    for (const k in sent) { base[k] = k === 'idleMin' ? ch.idleMin : typeof sent[k] === 'string' ? sent[k].trim() : sent[k]; if (k in draft && same(draft[k], sent[k])) delete draft[k]; }
    user.name = base.name; user.nameEn = base.nameEn; if ('signature' in ch) user.signed = !!ch.signature; user.photo = base.photo; user.idleMin = base.idleMin;
    if (dead) return true;
    open(tab); foot(); toast('تم الحفظ'); if (o.onSaved) o.onSaved(ch); return true;
  }
  async function undo() { if (!dirty() || saving || !(await ask('تراجع عن التغييرات', 'يرجع كل ما غيّرته ولم تحفظه إلى ما كان.', 'تراجع', 'del'))) return; for (const k in draft) delete draft[k]; for (const k in errs) delete errs[k]; for (const c of custom) if (c._el) { c._el.remove(); c._el = null; } open(tab); foot(); }

  /* ----- النوافذ ----- */
  const run = async (h, f) => { h.busy(true); h.$('.err').textContent = ''; try { await f(); return true; } catch (e) { if (!h.closed) { h.busy(false); h.$('.err').textContent = errText(e); } sound('err'); return false; } };
  const ERR = '<div class="msg err" role="alert"></div>';
  function passDlg(from) {
    const inp = (id, t, ac) => `<div><div class="lab"><label for="${id}">${t}</label></div><div class="row"><input class="in" id="${id}" type="password" dir="ltr" autocomplete="${ac}" maxlength="72"><button type="button" class="btn alt sq" data-eye="${id}" title="إظهار أو إخفاء" aria-label="إظهار أو إخفاء">${ico('eye')}</button></div></div>`;
    dlg({ title: 'تغيير كلمة السر', from, body: `${inp('p0', 'كلمة السر الحالية', 'current-password')}${inp('p1', `الجديدة (${pwo.min || 8} خانات على الأقل${pwo.strong ? '، حروف وأرقام' : ''})`, 'new-password')}<div id="pm" hidden></div>${inp('p2', 'تأكيد الجديدة', 'new-password')}${ERR}`,
      buttons: [{ text: 'تغيير', cls: 'm', act: async h => {
        const [a, b, c] = ['p0', 'p1', 'p2'].map(i => h.$('#' + i).value), pp = passProblem(b, pwo), e = !a ? ['p0', 'اكتب كلمة السر الحالية'] : pp ? ['p1', pp] : b !== c ? ['p2', 'كلمتا السر غير متطابقتين'] : a === b ? ['p1', 'اختر كلمة سر مختلفة عن الحالية'] : null;
        h.$('.err').textContent = ''; if (e) { h.need(...e); return sound('err'); }
        if (await run(h, () => A.changePassword(a, b))) { h.close(); user.pwAt = new Date().toISOString(); logs.act.rows = null; if (!dead) panel(); toast('تغيّرت كلمة السر'); await afterPass(from); }
      } }, { text: 'إلغاء', cls: 'alt' }],
      onOpen: h => {
        h.el.addEventListener('click', e => { const b = e.target.closest('[data-eye]'); if (b) { const i = h.$('#' + b.dataset.eye); i.type = i.type === 'password' ? 'text' : 'password'; } });
        h.$('#p1').addEventListener('input', e => { const [n, t, c] = passStrength(e.target.value, pwo), m = h.$('#pm'); m.hidden = !n; m.innerHTML = n ? `<div class="meter c-${c}">${[1, 2, 3, 4].map(i => `<i class="${i <= n ? 'on' : ''}"></i>`).join('')}</div>${st(c, t)}` : ''; });
      } });
  }
  // بعد تغيير كلمة السر: الأجهزة الداخلة تبقى داخلة، فنسأل
  async function afterPass(from) {
    if (A.getDevices) { await loadDevs(); const n = (devs.rows || []).filter(d => !d.current).length; if (!n || dead) return; if (await ask('الأجهزة الأخرى', `ما زال حسابك مفتوحاً على ${devicesTxt(n)}. هل تُخرجها ليُطلب الدخول بكلمة السر الجديدة؟`, 'خروج منها', 'del', from)) await endDevs(null, n); return; }
    if (A.signOutOthers && !dead) act.others('', from);
  }
  function phoneDlg(from) {
    const code = (pw, ph) => codeBox({ title: 'تأكيد الرقم الجديد', from, text: `<p>أرسلنا رمزاً من 6 أرقام إلى بريدك <b class="ltr">${esc(user.email)}</b>. قد يكون عنوان الرسالة «استعادة كلمة السر». افحص البريد المزعج أيضاً.</p>`,
      check: async c => { const n = await A.changePhone(pw, ph, c); user.phone = n || ph; }, resend: () => A.sendPhoneCode(pw, ph), done: () => { if (!dead) panel(); toast('تغيّر رقم الهاتف. ادخل به من الآن'); if (o.onPhone) o.onPhone(user.phone); } });
    dlg({ title: 'تغيير رقم الهاتف', from, body: `<div><div class="lab"><label for="ph">الرقم الجديد</label></div><input class="in" id="ph" type="tel" dir="ltr" inputmode="tel" autocomplete="tel" maxlength="20" placeholder="${esc(o.phonePh || '')}"></div><div><div class="lab"><label for="p0">كلمة السر الحالية</label></div><input class="in" id="p0" type="password" dir="ltr" autocomplete="current-password" maxlength="72"></div>${ERR}`,
      buttons: [{ text: 'إرسال الرمز', cls: 'm', act: async h => {
        const ph = digits(h.$('#ph').value).trim(), pw = h.$('#p0').value, e = ph.replace(/\D/g, '').length < 7 ? ['ph', 'اكتب الرقم صحيحاً'] : !pw ? ['p0', 'اكتب كلمة السر الحالية'] : null;
        h.$('.err').textContent = ''; if (e) { h.need(...e); return sound('err'); }
        if (await run(h, () => A.sendPhoneCode(pw, ph))) { h.close(); code(pw, ph); }
      } }, { text: 'إلغاء', cls: 'alt' }] });
  }
  function closeDlg(from) {
    dlg({ title: 'طلب إغلاق الحساب', from, body: `<p>يصل الطلب إلى المدير ليغلق حسابك. لا يُحذف شيء، ويبقى حسابك يعمل حتى يغلقه.</p><div><div class="lab"><label for="cn">السبب (اختياري)</label></div><input class="in" id="cn" maxlength="300"></div>${ERR}`,
      buttons: [{ text: 'إرسال الطلب', cls: 'del m', act: async h => { if (await run(h, () => A.closeAccount(true, h.$('#cn').value.trim()))) { h.close(); user.closeAt = new Date().toISOString(); logs.act.rows = null; panel(); toast('أُرسل الطلب إلى المدير'); } } }, { text: 'إلغاء', cls: 'alt' }] });
  }
  function emailDlg(from) {
    dlg({ title: user.email ? 'تغيير البريد' : 'إضافة بريد', from, body: `<div><div class="lab"><label for="em">البريد الجديد</label></div><input class="in" id="em" type="email" dir="ltr" autocomplete="email" maxlength="200" placeholder="name@example.com"></div>${ERR}`,
      buttons: [{ text: 'إرسال الرمز', cls: 'm', act: async h => {
        const em = h.$('#em').value.trim().toLowerCase(), e = !emailOk(em) ? 'اكتب البريد صحيحاً' : em === String(user.email || '').toLowerCase() ? 'هذا بريدك الحالي' : '';
        h.$('.err').textContent = ''; if (e) { h.need('em', e); return sound('err'); }
        if (await run(h, () => A.sendEmailCode(em))) { h.close(); codeDlg(em, from); }
      } }, { text: 'إلغاء', cls: 'alt' }] });
  }
  function codeDlg(em, from) {
    codeBox({ title: 'تأكيد البريد', from, text: `<p>أرسلنا رمزاً من 6 أرقام إلى <b class="ltr">${esc(em)}</b>. افحص البريد المزعج أيضاً.</p>`, check: c => A.verifyEmailCode(em, c), resend: () => A.sendEmailCode(em),
      done: () => { user.email = em; logs.act.rows = null; if (!dead) panel(); toast('تم تأكيد البريد'); if (o.onEmail) o.onEmail(em); } });
  }
  function codeBox({ title, text, from, check, resend, done }) {
    let t = null, n = 60;
    const h = dlg({ title, from, body: `${text}<input class="in" id="cd" dir="ltr" inputmode="numeric" autocomplete="one-time-code" maxlength="10" aria-label="الرمز" placeholder="000000">${ERR}`,
      buttons: [{ text: 'تأكيد', act: async x => {
        const c = digits(x.$('#cd').value).replace(/\D/g, ''); if (c.length !== 6) { x.$('.err').textContent = ''; x.need('cd', 'الرمز 6 أرقام'); return sound('err'); }
        if (await run(x, () => check(c))) { x.close(); done(); }
      } }, { text: 'إعادة الإرسال', cls: 'alt', act: async x => { if (n > 0) { x.$('.err').textContent = `أعد الإرسال بعد ${n} ثانية`; return; } if (await run(x, resend)) { x.busy(false); n = 60; } } }, { text: 'إلغاء', cls: 'alt s' }], sticky: true });
    t = setInterval(() => { n--; }, 1000); h.onClose = () => clearInterval(t);
  }
  function drawDlg(k, from) {
    dlg({ title: 'رسم التوقيع', from, wide: true, sticky: true, body: `<canvas class="pad" aria-label="مساحة الرسم"></canvas><div class="row"><label for="pc"><b>اللون</b></label><input type="color" class="colr" id="pc" value="#1B2733"><label for="pw"><b>السماكة</b></label><select class="in" id="pw"><option value="2">رفيع</option><option value="3.2" selected>متوسط</option><option value="5">غامق</option></select></div>${ERR}`,
      buttons: [{ text: 'اعتماد', act: h => { const c = h.out(); if (!c) { h.$('.err').textContent = 'ارسم توقيعك أولاً'; return; } const mm = mmOf(val('signOpts'), k); h.close(); setSign(k, bake(c, mm), mm); } }, { text: 'مسح', cls: 'alt s', act: h => h.clear() }, { text: 'إلغاء', cls: 'alt s' }],
      onOpen: h => {
        const c = h.$('.pad'), g = c.getContext('2d', { willReadFrequently: true }); c.width = Math.max(300, c.clientWidth * 2 || 1000); c.height = 400;
        let on = false, x = 0, y = 0, ink = false; g.lineCap = g.lineJoin = 'round';
        const at = e => { const r = c.getBoundingClientRect(); return [(e.clientX - r.left) * c.width / r.width, (e.clientY - r.top) * c.height / r.height]; };
        const to = e => { const [a, b] = at(e); g.strokeStyle = h.$('#pc').value; g.lineWidth = +h.$('#pw').value * 2; g.beginPath(); g.moveTo(x, y); g.lineTo(a, b); g.stroke(); [x, y] = [a, b]; ink = true; };
        c.addEventListener('pointerdown', e => { e.preventDefault(); try { c.setPointerCapture(e.pointerId); } catch (_) { } on = true; [x, y] = at(e); to(e); });
        c.addEventListener('pointermove', e => { if (on) (e.getCoalescedEvents && e.getCoalescedEvents().length ? e.getCoalescedEvents() : [e]).forEach(to); });
        ['pointerup', 'pointercancel'].forEach(v => c.addEventListener(v, () => { on = false; }));
        h.clear = () => { g.clearRect(0, 0, c.width, c.height); ink = false; };
        h.out = () => ink ? c : null; // القص والمقاس في bake
      } });
  }

  /* ضبط صورة التوقيع أو الختم: الشكل والمقاس والملء والتفريغ، فوق نص سند كما ستظهر على الورق */
  async function fitDlg(k, file, from) {
    const t0 = { signature: 'التوقيع', stamp: (o.sign || {}).stampLabel || 'الختم', stamp2: (o.sign || {}).stamp2Label || 'الختم الثاني' }[k], sg = k === 'signature', lim = MM_LIM[sg ? 'sign' : 'stamp'];
    const kind = file ? await fileKind(file) : 'PNG';
    if (/PDF|SVG|HEIC/.test(kind)) throw new Error(`ملف ${kind} لا يُقبل هنا. احفظه صورة PNG أو JPG ثم ارفعه`);
    const src = file ? toCanvas(await readImage(file)) : await loadSrc(val(k)), bk = backOf(src); if (!inkBox(src)) throw new Error('الصورة فارغة');
    let mm = [...mmOf(val('signOpts'), k)], clean = bk.has && !bk.dark, deg = 40, work = src, lock = true, sure = false, p = null, k0 = 1;
    const list = sg ? SIGN_SIZES : STAMP_SIZES, at0 = () => list.findIndex(x => x[0] === mm[0] && x[1] === mm[1]); let pick = at0(), form = pick < 0 ? 'rect' : list[pick][2];
    const redo = () => { work = clean ? clearBack(src, deg) : src; };
    const auto = how => { p = placeIn(work, mm, how); k0 = placeIn(work, mm).kx; };
    redo();
    // أول صورة ولم يُختر لها مكان بعد: يُختار أقرب مقاس مشهور لشكلها
    if (file && !sg && !(val('signOpts') || {})[k]) { const b = inkBox(work), q = b ? b.w / b.h : 1, d = x => Math.abs(Math.log(x[0] / x[1] / q)); pick = q < 1.25 ? 5 : list.reduce((m, x, i) => x[2] !== 'oval' && d(x) < d(list[m]) ? i : m, 1); mm = list[pick].slice(0, 2); form = list[pick][2]; }
    auto(); if (!file && !clean && Math.abs(src.width / src.height - mm[0] / mm[1]) < .03) p = { kx: mm[0] / src.width, ky: mm[1] / src.height, x: mm[0] / 2, y: mm[1] / 2 };
    const rng = (id, t, a, b, u) => `<label class="rng"><b>${t}</b><input type="range" id="${id}" min="${a}" max="${b}"><output id="${id}o" data-u="${u}"></output></label>`;
    dlg({ title: 'ضبط ' + t0, from, wide: true, sticky: true, body: `<div class="stage"><p aria-hidden="true"></p><canvas aria-label="معاينة ${esc(t0)} فوق سند. اسحب لتحريكه" tabindex="0"></canvas></div><div class="says" role="status"></div>
      <h3>1. ${sg ? 'مكان التوقيع' : 'مكان الختم'} على الورق</h3>
      <div class="row wrap"><select class="in" id="fs" aria-label="مقاس مشهور" style="flex:1 1 210px"></select><label class="row num"><b>العرض</b><input class="in" id="mw" inputmode="decimal" dir="ltr" maxlength="4"></label><label class="row num"><b>الارتفاع</b><input class="in" id="mh" inputmode="decimal" dir="ltr" maxlength="4"></label><span>مم</span></div>
      <h3>2. ${sg ? 'التوقيع' : 'الختم'} داخل المكان: اسحبه في المعاينة، وغيّر حجمه</h3>
      <div class="two">${rng('sx', 'الحجم', 30, 300, '%')}${rng('sy', 'الارتفاع', 30, 300, '%')}<label class="chk"><input type="checkbox" id="lk" checked>العرض والارتفاع معاً</label></div>
      <div class="row wrap"><button type="button" class="btn alt s" data-f="fit">ملء تلقائي</button><button type="button" class="btn alt s" data-f="w">ملء العرض</button><button type="button" class="btn alt s" data-f="h">ملء الارتفاع</button></div>
      <div class="two"><label class="chk"><input type="checkbox" id="cl">تفريغ الخلفية</label>${rng('dg', 'درجة التفريغ', 0, 100, '%')}</div>${ERR}`,
      buttons: [{ text: 'اعتماد', cls: 'm', act: h => {
        const out = bake(work, mm, p); if (h.bad && !sure) { sure = true; h.$('.err').textContent = 'للصورة خلفية ستغطي ما تحتها على المستند. اضغط «اعتماد» مرة ثانية لاستعمالها كما هي.'; return sound('err'); }
        backs.set(out, h.bad); h.close(); setSign(k, out, mm);
      } }, { text: 'إلغاء', cls: 'alt' }],
      onOpen: h => {
        const c = h.$('.stage canvas'), g = c.getContext('2d'), tx = h.$('.stage p'), stage = h.$('.stage'); let s = 1, ox = 0, oy = 0;
        tx.textContent = 'استلمنا من السيد / محمد أحمد مبلغاً وقدره مئة وخمسون ديناراً كويتياً فقط لا غير، وذلك عن إيجار الشقة رقم 12 لشهر ديسمبر 2026، نقداً بموجب هذا السند. '.repeat(12);
        const setN = (id, v) => { const e = h.$('#' + id); if (root.activeElement !== e) e.value = v; };
        const setR = (id, v) => { h.$('#' + id).value = v; const q = h.$(`#${id}o`); q.textContent = `${Math.round(v)} ${q.dataset.u}`; };
        function draw() {
          const w = stage.clientWidth, H = stage.clientHeight; s = Math.min(w / (mm[0] * 1.2), H / (mm[1] * 1.25), 9); ox = (w - mm[0] * s) / 2; oy = (H - mm[1] * s) / 2; tx.style.fontSize = 3.6 * s + 'px';
          const R = Math.min(3, W.devicePixelRatio || 1); c.width = w * R; c.height = H * R; g.setTransform(R, 0, 0, R, 0, 0); g.clearRect(0, 0, w, H);
          g.save(); g.beginPath(); g.rect(ox, oy, mm[0] * s, mm[1] * s); g.clip(); g.translate(ox, oy); paint(g, work, p, s); g.restore();
          g.save(); g.globalAlpha = .18; g.beginPath(); g.rect(0, 0, w, H); g.rect(ox, oy, mm[0] * s, mm[1] * s); g.clip('evenodd'); g.translate(ox, oy); paint(g, work, p, s); g.restore();
          g.strokeStyle = '#2E5F8A'; g.lineWidth = 1.5; g.setLineDash([6, 4]); g.strokeRect(ox, oy, mm[0] * s, mm[1] * s); if (/round|oval/.test(form)) { g.globalAlpha = .5; g.beginPath(); g.ellipse(ox + mm[0] * s / 2, oy + mm[1] * s / 2, mm[0] * s / 2, mm[1] * s / 2, 0, 0, 7); g.stroke(); g.globalAlpha = 1; } g.setLineDash([]);
        }
        function say() {
          h.bad = clean ? backOf(work).has : bk.has; const b = inkBox(work), ppm = 1 / Math.max(p.kx, p.ky), out = b && (p.x + (b.x - work.width / 2) * p.kx < -.3 || p.y + (b.y - work.height / 2) * p.ky < -.3 || p.x + (b.x + b.w - work.width / 2) * p.kx > mm[0] + .3 || p.y + (b.y + b.h - work.height / 2) * p.ky > mm[1] + .3);
          h.$('.says').innerHTML = [file && st('info', `نوع الملف: ${kind || 'صورة'}${/JPG|BMP/.test(kind) ? '، لا يحفظ الشفافية' : bk.has ? '، بخلفية' : '، بخلفية شفافة'}`), !b && st('bad', 'اختفت الصورة. قلّل درجة التفريغ'), h.bad ? st('bad', 'لها خلفية تغطي ما تحتها على المستند') : b && bk.has && st('ok', 'فُرّغت الخلفية، ويظهر ما تحتها'), out && st('warn', 'جزء من الصورة خارج المساحة ولن يُطبع'), b && ppm < 5 && st('warn', 'الصورة صغيرة، وقد تُطبع مشوشة بهذا المقاس')].filter(Boolean).join('');
        }
        function ui() {
          h.$('#fs').innerHTML = sizeOpts(list, pick) + `<option value=""${pick < 0 ? ' selected' : ''}>مقاس حر: ${mm[0]} × ${mm[1]} مم</option>`; setN('mw', mm[0]); setN('mh', mm[1]);
          h.$('#sy').closest('label').hidden = lock; h.$('#sx').previousElementSibling.textContent = lock ? 'الحجم' : 'العرض';
          setR('sx', p.kx / k0 * 100); setR('sy', p.ky / k0 * 100); h.$('#cl').checked = clean; setR('dg', deg); h.$('#dg').closest('label').hidden = !clean; draw(); say(); sure = false; h.$('.err').textContent = '';
        }
        const resize = n => { mm = n; auto(); ui(); };
        h.el.addEventListener('click', e => {
          const b = e.target.closest('[data-f]'); if (b) { auto(b.dataset.f); ui(); }
        });
        h.$('#fs').addEventListener('change', e => { if (e.target.value === '') { h.$('#mw').focus(); return; } pick = +e.target.value; form = list[pick][2]; resize(list[pick].slice(0, 2)); });
        // العرض والارتفاع يُكتبان بحرية. ما خرج عن الحد يُصحَّح عند ترك الخانة
        ['mw', 'mh'].forEach((id, i) => {
          const num = () => +digits(h.$('#' + id).value).replace(/[٫,]/, '.');
          h.$('#' + id).addEventListener('input', () => { const v = Math.round(num() * 2) / 2; if (!(v >= lim[i][0] && v <= lim[i][1]) || v === mm[i]) return; const n = [...mm]; n[i] = v; mm = n; pick = at0(); if (pick >= 0) form = list[pick][2]; else if (mm[0] !== mm[1] && (form === 'round' || form === 'sq')) form = 'rect'; resize(mm); });
          h.$('#' + id).addEventListener('change', () => { const v = num(), n = Math.min(lim[i][1], Math.max(lim[i][0], v || mm[i])); if (n !== v) toast(`${i ? 'الارتفاع' : 'العرض'} من ${lim[i][0]} إلى ${lim[i][1]} مم`, true); const m = [...mm]; m[i] = Math.round(n * 2) / 2; h.$('#' + id).value = m[i]; if (m[i] !== mm[i]) { mm = m; pick = at0(); resize(mm); } });
        });
        stage.addEventListener('wheel', e => { e.preventDefault(); const f = e.deltaY < 0 ? 1.04 : 1 / 1.04, r = p.kx * f / k0; if (r < .3 || r > 3) return; p.kx *= f; p.ky *= f; ui(); }, { passive: false });
        let tm = null; h.el.addEventListener('input', e => {
          const id = e.target.id, v = +e.target.value;
          if (id === 'sx' || id === 'sy') { const r = v / 100 * k0; if (lock) p.kx = p.ky = r; else p[id === 'sx' ? 'kx' : 'ky'] = r; ui(); }
          else if (id === 'dg') { deg = v; setR('dg', v); clearTimeout(tm); tm = setTimeout(() => { if (h.closed) return; redo(); ui(); }, 120); }
        });
        h.$('#lk').addEventListener('change', e => { lock = e.target.checked; if (lock) p.ky = p.kx; ui(); });
        h.$('#cl').addEventListener('change', e => { clean = e.target.checked; redo(); auto(); ui(); });
        let at = null; c.addEventListener('pointerdown', e => { e.preventDefault(); c.focus({ preventScroll: true }); try { c.setPointerCapture(e.pointerId); } catch (_) { } at = [e.clientX, e.clientY, p.x, p.y]; });
        c.addEventListener('pointermove', e => { if (!at) return; p.x = at[2] + (e.clientX - at[0]) / s; p.y = at[3] + (e.clientY - at[1]) / s; draw(); });
        ['pointerup', 'pointercancel'].forEach(v => c.addEventListener(v, () => { if (at) { at = null; ui(); } }));
        c.addEventListener('keydown', e => { const m = { ArrowLeft: [-.5, 0], ArrowRight: [.5, 0], ArrowUp: [0, -.5], ArrowDown: [0, .5] }[e.key]; if (!m) return; e.preventDefault(); p.x += m[0]; p.y += m[1]; ui(); });
        const ro = W.ResizeObserver && new ResizeObserver(() => { if (stage.clientWidth) draw(); }); if (ro) ro.observe(stage); ui();
      } });
  }
  function readyDlg(k, from) {
    const s = o.sign === true ? {} : o.sign, two = k === 'stamp2', w = two ? s.stamp2Words : [], cur = val(k) && mmOf(val('signOpts'), k), i0 = STAMP_SIZES.findIndex(x => cur ? x[0] === cur[0] && x[1] === cur[1] : x[0] === (two ? 47 : 40) && x[2] === (two ? 'rect' : 'round'));
    dlg({ title: 'ختم جاهز: ' + (two ? s.stamp2Label || 'الختم الثاني' : s.stampLabel || 'الختم'), from, body: `${two ? `<select class="in" id="rw" aria-label="الكلمة">${w.map((x, i) => `<option value="${i}">${esc(x[0])}</option>`).join('')}<option value="">كلمة أخرى</option></select>` : ''}
      <input class="in" id="rt" maxlength="60" placeholder="${two ? 'اكتب الكلمة' : 'اسم الشركة أو الاسم'}" aria-label="${two ? 'كلمة الختم' : 'الاسم على الختم'}" value="${two ? '' : esc(s.stampText || '')}"><input class="in" id="r2" maxlength="40" placeholder="سطر ثانٍ (اختياري): المسمى أو المدينة" aria-label="السطر الثاني"${two ? ' hidden' : ''}>
      <div class="row"><select class="in" id="rs" aria-label="الشكل والمقاس">${sizeOpts(STAMP_SIZES, Math.max(0, i0))}</select><input type="color" class="colr" id="rc" value="${two ? '#B23A2E' : '#1B3F9C'}" aria-label="لون الختم"></div><div class="sbox rprev"><img alt="معاينة الختم"></div>${ERR}`,
      buttons: [{ text: 'اعتماد', cls: 'm', act: h => { const r = h.get(); if (!r.t) { h.need('rt', two ? 'اكتب كلمة الختم' : 'اكتب الاسم على الختم'); return sound('err'); } h.close(); setSign(k, bake(r.c(), r.mm), r.mm, r.on ? { stamp2On: r.on } : null); } }, { text: 'إلغاء', cls: 'alt' }],
      onOpen: h => {
        h.get = () => { const i = two ? h.$('#rw').value : '', z = STAMP_SIZES[+h.$('#rs').value], mm = z.slice(0, 2), t = i ? w[i][0] : h.$('#rt').value.trim(), sub = two ? '' : h.$('#r2').value.trim(); return { t, mm, on: i && w[i][1], c: () => wordStamp(t || '…', h.$('#rc').value, mm, z[2], sub) }; };
        const show = () => { const r = h.get(), b = h.$('.rprev'), q = Math.min(2, 75 / r.mm[0], 45 / r.mm[1]); if (two) h.$('#rt').hidden = !!h.$('#rw').value; b.style.width = r.mm[0] * q + 'mm'; b.style.aspectRatio = r.mm.join('/'); b.querySelector('img').src = r.c().toDataURL(); };
        ['input', 'change'].forEach(v => h.el.addEventListener(v, show)); show();
      } });
  }

  /* ----- الأحداث ----- */
  const act = {
    save: doSave, undo, email: (id, b) => emailDlg(b), pass: (id, b) => passDlg(b), phone: (id, b) => phoneDlg(b), go: id => open(id),
    font: id => { setPref('font', +id); panel(); },
    mine: async (id, b) => { b.disabled = true; try { await myData(); toast('نُزّل ملف بياناتك'); } catch (e) { toast(errText(e), true); } b.disabled = false; },
    closeOn: (id, b) => closeDlg(b), closeOff: async (id, b) => { b.disabled = true; try { await A.closeAccount(false); user.closeAt = null; logs.act.rows = null; toast('أُلغي طلب الإغلاق'); } catch (e) { toast(errText(e), true); } panel(); }, draw: (id, b) => drawDlg(id, b), ready: (id, b) => readyDlg(id, b), fit: async (id, b) => { try { await fitDlg(id, null, b); } catch (e) { toast(errText(e), true); } }, resign: () => { signState = ''; panel(); },
    clear: id => { set(id, null); panel(); },
    google: async () => { try { await A.linkGoogle(); } catch (e) { toast(errText(e), true); } },
    devRe: () => { devs.rows = null; loadDevs(); drawDevs(); }, devAll: () => { devs.all = true; drawDevs(); }, devName: (id, b) => devNameDlg(id, b),
    devOut: async (id, b) => { const l = devs.rows.filter(d => devs.pick.has(d.key)); if (l.length && await ask('خروج المحدد', `يخرج من حسابك: ${l.map(devTitle).join('، ')}. ويُطلب الدخول من جديد هناك.`, 'خروج', 'del', b)) await endDevs(l.flatMap(d => d.ids), l.length); },
    others: async (id, b) => { if (A.getDevices) { const n = devs.rows.filter(d => !d.current).length; if (await ask('خروج من الأجهزة الأخرى', 'يبقى دخولك على هذا الجهاز، ويُطلب الدخول من جديد على كل جهاز آخر.', 'خروج منها', 'del', b)) await endDevs(null, n || 1); return; } if (await ask('خروج من الأجهزة الأخرى', 'يبقى دخولك على هذا الجهاز، ويُطلب الدخول من جديد على كل جهاز آخر.', 'خروج منها', 'del', b)) try { await A.signOutOthers(); toast('خرجت من الأجهزة الأخرى'); } catch (e) { toast(errText(e), true); } },
    allOut: async (id, b) => { if (await ask('خروج من كل الأجهزة', `يُغلق دخولك على كل الأجهزة ومنها هذا الجهاز${dirty() ? '، وتضيع التغييرات التي لم تحفظها' : ''}.`, 'خروج من الكل', 'del', b)) try { await A.signOutAll(); for (const k in draft) delete draft[k]; if (o.onSignedOut) o.onSignedOut(); } catch (e) { toast(errText(e), true); } },
    pushOn: async (id, b) => { b.disabled = true; try { await A.push.enable(); toast('فُعّلت الإشعارات على هذا الجهاز'); } catch (e) { toast(errText(e), true); } loadPush(); },
    pushChk: (id, b) => { b.disabled = true; loadPush(); },
    pushOff: async (id, b) => { b.disabled = true; try { await A.push.disable(); toast('أُوقفت الإشعارات على هذا الجهاز'); } catch (e) { toast(errText(e), true); } loadPush(); },
    play: id => { if (!sound(id, true) && id === 'notify' && !+prefs().notify) toast('صوت الإشعارات صامت', true); },
    theme: id => { o.themes.value = id; o.themes.set(id); if (typeof theme !== 'function') theme = id === 'dark' ? 'dark' : 'light'; draw(); },
    msgTry: () => toast('رسالة خطأ للتجربة: هكذا تظهر، وتغلقها من ×', true),
    width: id => { setPref('width', +id); if (o.widths.set) o.widths.set(+id); panel(); },
    widthIn: () => { const w = { min: 820, max: 2400, ...o.widths }, n = +digits(ae.querySelector('#wd').value); if (!(n >= w.min && n <= w.max)) return toast(`العرض من ${w.min} إلى ${w.max} بكسل`, true); act.width(n); },
    install: () => o.install(),
    logRe: id => { logs[id].bad = false; drawLog(id); }, logSort: id => { logs[id].asc = !logs[id].asc; drawLog(id); }, logPrev: id => { logs[id].page--; drawLog(id); }, logNext: id => { logs[id].page++; drawLog(id); }
  };
  const hideTip = () => { const t = ae.querySelector('.tipbox'); if (t) t.remove(); return t; };
  ae.addEventListener('click', e => {
    const tp = e.target.closest('[data-tip]'), old = hideTip();
    if (tp) { if (old && old._b === tp) return; const b = D.createElement('div'); b.className = 'tipbox'; b.setAttribute('role', 'status'); b._b = tp; b.textContent = tp.dataset.tip; ae.appendChild(b); const r = tp.getBoundingClientRect(), z = b.getBoundingClientRect(); b.style.left = Math.max(12, Math.min(r.right - z.width, W.innerWidth - z.width - 12)) + 'px'; b.style.top = (r.bottom + z.height + 8 > W.innerHeight ? Math.max(8, r.top - z.height - 4) : r.bottom + 4) + 'px'; return; }
    const tb = e.target.closest('[data-tab]'); if (tb) return open(tb.dataset.tab);
    const b = e.target.closest('[data-a]'); if (b && !b.disabled) act[b.dataset.a](b.dataset.id, b);
  });
  const read = t => t.dataset.t === 'check' ? t.checked : t.dataset.t === 'number' || t.dataset.t === 'tel' ? digits(t.value).trim() : t.value;
  ae.addEventListener('input', e => { const t = e.target; if (t.dataset.k) set(t.dataset.k, read(t)); if (t.dataset.lq) { const l = logs[t.dataset.lq], p = t.selectionStart; l.q = t.value; l.page = 0; drawLog(t.dataset.lq); const n = ae.querySelector(`[data-lq="${t.dataset.lq}"]`); n.focus(); n.setSelectionRange(p, p); } });
  ae.addEventListener('change', async e => {
    const t = e.target, d = t.dataset;
    if (d.pic) { const f = t.files[0]; t.value = ''; if (!f) return; try { if (d.pic !== 'photo') { await fitDlg(d.pic, f, t); return; } set(d.pic, await squarePhoto(f)); panel(); } catch (x) { toast(errText(x), true); } return; }
    if ('son' in d) { set('signOpts', { ...val('signOpts'), stamp2On: t.value }); return; }
    if (d.k) { set(d.k, read(t)); if (/check|select/.test(d.t)) panel(); return; }
    if (d.dev) { devs.pick[t.checked ? 'add' : 'delete'](d.dev); drawDevs(); return; }
    if (d.snd) { setPref(d.snd, t.checked); if (t.checked) sound(d.snd, true); return; }
    if (/^q(on|0|1)$/.test(t.id)) {
      const old = prefs().quiet, m = id => { const x = /^(\d\d):(\d\d)/.exec((ae.querySelector(id) || {}).value || ''); return x ? x[1] * 60 + +x[2] : null; };
      const q = t.id === 'qon' ? (t.checked ? [1320, 420] : null) : [m('#q0'), m('#q1')];
      if (q && (q[0] == null || q[1] == null)) return; if (q && q[0] === q[1]) { panel(); return toast('اختر وقتين مختلفين', true); }
      setPref('quiet', q); panel(); if (o.quiet && A.save) try { await A.save({ quiet: q }); } catch (x) { setPref('quiet', old); if (!dead) panel(); toast(errText(x), true); } return;
    }
    if (t.id === 'ms') { setPref('msg', t.value); return; }
    if (t.id === 'lv') { setPref('notify', +t.value); sound('notify'); return; }
    if (t.id === 'org') { if (dirty() && !(await ask('تبديل المنشأة', 'عندك تغييرات لم تُحفظ. تضيع إن بدّلت الآن.', 'تبديل', 'del'))) return panel(); for (const k in draft) delete draft[k]; foot(); return o.onSwitchOrg(t.value); }
    if (d.ev) { const ks = A.push.events.map(x => x[0]), old = push.ev; push.ev = d.ev === '*' ? (t.checked ? ks : []) : ks.filter(k => k === d.ev ? t.checked : old.includes(k)); panel(); try { await A.push.setEvents(push.ev); } catch (x) { push.ev = old; panel(); toast(errText(x), true); } return; }
    if (d.lf) { logs[d.lf].f = t.value; logs[d.lf].page = 0; drawLog(d.lf); } if (d.ls) { logs[d.ls].size = +t.value; logs[d.ls].page = 0; drawLog(d.ls); }
    if (d.lx && t.value) { const v = t.value; t.value = ''; exportLog(d.lx, v); }
  });
  const leave = e => { if (dirty()) { e.preventDefault(); e.returnValue = ''; } }; W.addEventListener('beforeunload', leave);
  W.addEventListener('scroll', hideTip, { passive: true, capture: true });

  draw();
  if (A.load) Promise.resolve().then(A.load).then(r => { r = r || {}; if (r.idleCap) idleCap = r.idleCap; delete r.idleCap; if ('quiet' in r) { setPref('quiet', r.quiet || null); delete r.quiet; } Object.assign(user, r); setBase(); }, () => { if (!dead) toast('تعذّر تحميل بعض بيانات حسابك', true); }).then(() => { waiting = false; if (!dead) { panel(); foot(); } });

  return {
    open, save: doSave, undo, changePassword: () => { if (A.changePassword && open('security')) passDlg(); }, reloadDevices: () => { if (A.getDevices && devs.rows) loadDevs(); }, isDirty: dirty, get tab() { return tab; }, tabs: order.map(t => [t, names[t]]),
    // قبل الانتقال إلى صفحة أخرى داخل النظام: if (await page.canLeave()) ...
    canLeave: async () => !dirty() || ask('تغييرات لم تُحفظ', 'إن خرجت الآن يضيع ما غيّرته.', 'خروج بلا حفظ', 'del'),
    setTheme(t, name) { theme = t; if (o.themes) o.themes.value = name || t; draw(); }, update(u) { Object.assign(user, u); setBase(); for (const k in draft) if (same(draft[k], base[k])) delete draft[k]; panel(); foot(); },
    destroy() { dead = true; clearInterval(devT); W.removeEventListener('beforeunload', leave); W.removeEventListener('scroll', hideTip, true); custom.forEach(c => { if (c._el) { c._el.remove(); c._el = null; } }); root.innerHTML = ''; }
  };
}

return { VERSION, use, mount, supabase, webPush, idleWatch, sessionWatch, sound, deviceUa, prefs, setPref, holdMsg, isQuiet, LEVELS, passProblem, passStrength, deviceName, _: { toXlsx, toCsv, squarePhoto, fitImage, fileKind, toCanvas, loadSrc, backOf, clearBack, inkBox, placeIn, bake, wordStamp, SIGN_MM } };
});
