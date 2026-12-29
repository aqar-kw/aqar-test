/* كراء تك (Kiraatech): نظام إدارة العقارات - موقع التجربة
 * كل الإعدادات القابلة للتغيير (الاسم، الشعار، الألوان، قاعدة البيانات) في config.js
 */
(function () {
'use strict';
const CFG = window.APP_CONFIG || {};
/* ---------- الدولة والعملة (0.23.0) ----------
   اختيار كل منشأة في print_cfg.loc: { c: الدولة، cur: العملة، sy: شكل الرمز }، ومن لم تختر فلها الافتراضي في config.js.
   العملة: [الاسم المعرّف، الرمز العربي، خانات الكسر، مؤنث؟، صيغ الوحدة، مؤنث الكسر؟، صيغ الكسر، رمز دولي إن وُجد]
   الصيغ: مفرد | مفرد مع «واحد» | مثنى | جمع (3 إلى 10). الخانات حسب الاستعمال الفعلي (الليرة اللبنانية والدينار العراقي بلا كسور) */
// جدولا العملات والدول والتفقيط في محرك الطباعة (مصدر واحد)، ويُقرآن هنا منه
const { CURRENCIES: CURS, COUNTRIES: CTRY, amountWords } = window.PrintEngine;
const LOC_DEF = (() => { const c = CTRY[CFG.country] ? CFG.country : 'KW'; return { c, cur: CURS[CFG.currency] ? CFG.currency : CTRY[c][1], sy: 'ar' }; })();
const curSym = (cur, sy) => sy === 'code' ? cur : sy === 'sign' && CURS[cur][7] || CURS[cur][1];
const locOf = v => { const x = v && typeof v === 'object' ? v : {}, c = CTRY[x.c] ? x.c : LOC_DEF.c, cur = CURS[x.cur] ? x.cur : LOC_DEF.cur; return { c, cur, sy: ['code', 'sign'].includes(x.sy) ? x.sy : 'ar' }; };
// العملة المستعملة الآن: LOC والرمز CUR وخانات الكسر DEC، وEPS أصغر من نصف أصغر كسر (ما دونه يُعد صفراً)
let LOC, CUR, DEC, EPS;
const locUse = l => { LOC = l; CUR = curSym(l.cur, l.sy); DEC = CURS[l.cur][2]; EPS = 0.5 / 10 ** DEC; };
locUse(LOC_DEF);
const locSync = () => locUse(locOf(((office() || {}).pr || {}).loc));
// المستند الموقّع يبقى بعملته يوم اعتماده وإن تغيّرت عملة المنشأة بعده (ما وُقّع قبل 0.23.0 بلا علامة = عملة الموقع الافتراضية)
const docLoc = id => { const d = S.docs[id]; if (!d || !d.signed) return null; const x = (d.snap || {}).loc || d.loc; return x ? locOf(x) : LOC_DEF; };
function inLoc(l, fn) { if (!l || (l.cur === LOC.cur && l.c === LOC.c)) return fn(); const was = LOC; locUse(l); try { return fn(); } finally { locUse(was); } }
let mainLoc = ''; // عملة المستند المعروض إن خالفت عملة المنشأة، وتُكتب على #main ليقرأها filsify
const docHtml = (id, fn) => { const l = docLoc(id); mainLoc = l && l.cur !== LOC.cur ? l.cur : ''; return inLoc(l, fn); };
const COLS = ['props', 'units', 'tenants', 'leases', 'txns', 'maint', 'docs'];
const S = { props: {}, units: {}, tenants: {}, leases: {}, txns: {}, maint: {}, docs: {} };
const LS0 = CFG.storageKey || 'aqar-test-v1';
let LS = LS0;
// الوضع السحابي: الدخول الحقيقي بالجوال وكلمة السر عند وجود قاعدة البيانات في config.js
const CLOUD = !!(CFG.supabase && CFG.supabase.url && CFG.supabase.anonKey && window.supabase);
// الشريط الذهبي المتحرك أعلى الصفحة أثناء الاتصال بقاعدة البيانات، كما في نظام الصرف وبنصف ارتفاعه (لا يظهر للفحص الخلفي الصامت)
let netN = 0, netT = null, netH = null, netAt = 0, netSilent = false;
if (CLOUD) {
  const of = window.fetch.bind(window), base = CFG.supabase.url;
  window.fetch = (u, o) => {
    const mine = !netSilent && String(u && u.url || u).startsWith(base);
    if (!mine) return of(u, o);
    netN++; if (netN === 1) { clearTimeout(netT); clearTimeout(netH); netT = setTimeout(() => { const b = document.getElementById('netBar'); if (b) { b.classList.add('on'); netAt = Date.now(); } }, 120); }
    const end = () => { netN = Math.max(0, netN - 1); if (netN) return; clearTimeout(netT); const b = document.getElementById('netBar'); if (!b || !b.classList.contains('on')) return; netH = setTimeout(() => { if (!netN) b.classList.remove('on'); }, Math.max(0, 600 - (Date.now() - netAt))); };
    return of(u, o).then(r => { end(); return r; }, e => { end(); throw e; });
  };
}

/* ---------- أدوات ---------- */
const $ = s => document.querySelector(s);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
// سطر «عنوان: قيمة» في قوائم التفاصيل (dl.facts): factH للقيمة الجاهزة بـHTML، وfactT للنص الخام (يُهرَّب)
const factH = (k, v, c) => v === '' || v == null ? '' : `<div><dt>${k}</dt><dd${c ? ` class="st c-${c}"` : ''}>${v}</dd></div>`;
const factT = (k, v, c) => factH(k, v === '' || v == null ? v : esc(v), c);
// خانة «عدد الأيام» تظهر فقط عند اختيار «مدة أخرى» في القائمة sel
const daysTgl = (sel, on) => { const l = $('#f_days') && $('#f_days').closest('label'), x = $(sel).value === on; if (l) l.style.visibility = x ? '' : 'hidden'; if (x) $('#f_days').focus(); };
const num = v => Math.round((+v || 0) * 1000) / 1000;
// تقريب المبلغ المكتوب أو المحسوب إلى خانات العملة (المخزَّن قبل ذلك لا يُمس)
const mny = v => Math.round((+v || 0) * 10 ** DEC) / 10 ** DEC;
const STEP = () => DEC ? (1 / 10 ** DEC).toFixed(DEC) : '1';
// منسّق واحد لكل عدد خانات: إنشاؤه مع كل رقم كان نصف زمن رسم القوائم الطويلة
const KDF = {}, kd = v => (KDF[DEC] || (KDF[DEC] = new Intl.NumberFormat('en-US', { minimumFractionDigits: DEC, maximumFractionDigits: DEC }))).format(num(v));
const kd0 = v => Math.round(num(v)).toLocaleString('en-US');
const kdc = v => kd(v) + ' ' + CUR;
const pad = n => String(n).padStart(2, '0');
const ds = d => d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate());
const pd = s => { const [y, m, d] = String(s).split('-').map(Number); return new Date(y, (m || 1) - 1, d || 1); };
const today = () => ds(new Date());
const addM = (s, k) => { const d = pd(s), day = d.getDate(), r = new Date(d.getFullYear(), d.getMonth() + k, 1), last = new Date(r.getFullYear(), r.getMonth() + 1, 0).getDate(); r.setDate(Math.min(day, last)); return ds(r); };
const addD = (s, k) => { const d = pd(s); d.setDate(d.getDate() + k); return ds(d); };
const uid = () => CLOUD && window.crypto && crypto.randomUUID ? crypto.randomUUID() : Date.now().toString(36) + Math.random().toString(36).slice(2, 7);
// السندات الملغاة تبقى في السجل ولا تدخل في أي حساب
// عقار منقول (0.16.0): p.moved = { date, to, reason, arr, dep, note, by, at }. من تاريخ التسليم يختفي هو ووحداته وصيانته من القوائم والأرقام، ويبقى سجله كاملاً
const isMv = pid => { const m = (S.props[pid] || {}).moved; return !!m && m.date <= today(); };
const L = c => Object.values(S[c]).filter(x => !x.void && !(c === 'props' ? x.moved && isMv(x.id) : c === 'units' || c === 'maint' ? isMv(x.propId) : false));
const allTx = () => Object.values(S.txns);
// ترقيم المستندات بالسنة كالدفاتر الورقية: ق 52/2026 للقبض، ص 14/2026 للصرف، ع 7/2026 للعقود (للجديد فقط)
// 0.19.0: حروف أرقام المستندات يختارها كل عميل (print_cfg.no). التسلسل لكل نوع يكمل مهما تغير الحرف
const LET_DEF = { in: 'ق', out: 'ص', lease: 'ع', book: 'ح', maint: 'ط', doc: 'م' }, LET_RE = /^(?=.{1,10}$)([\p{L}\p{N}]+|[\u0621-\u064A]+( [\u0621-\u064A]+)+)$/u, NO_RE = /^[\p{L}\p{N}]+( [\p{L}\p{N}]+)* \d+\/\d{4}$/u;
// اسم الورقة مع رقمها دون تكرار الكلمة: «سند قبض» + «سند قبض 3/2026» = «سند قبض 3/2026»
function withNo(label, no) {
  const m = /^(.+) (\S+)$/.exec(String(no || '')); if (!m) return label + ' ' + (no || '');
  const bare = w => w.replace(/^ال/, ''), lw = String(label).split(' ').map(bare), pw = m[1].split(' ').map(bare);
  if (pw.every(w => lw.includes(w))) return label + ' ' + m[2];
  return pw.length > 1 && pw[0] === lw[0] ? String(no) : label + ' ' + no;
}
const letter = k => { const v = (((office() || {}).pr || {}).no || {})[k]; return typeof v === 'string' && LET_RE.test(v) ? v : LET_DEF[k]; };
const docNo = (p, list, extra = 0) => { const y = today().slice(0, 4), re = new RegExp('^[\\p{L}\\p{N}]+(?: [\\p{L}\\p{N}]+)* (\\d+)/' + y + '$', 'u');
  const m = list.reduce((a, x) => { const r = re.exec(String(x.no || '')); return r ? Math.max(a, +r[1]) : a; }, 0); return p + ' ' + (m + 1 + extra) + '/' + y; };
const maintNo = (extra = 0) => docNo(letter('maint'), Object.values(S.maint), extra);
// حروف الباركود الإنجليزية (الباركود لا يحمل العربية): print_cfg.no.bc
const BC_DEF = { receipt: 'RC', payment: 'PV', lease: 'LS', booking: 'BK' }, BC_RE = /^[A-Za-z]{1,6}$/;
const bcLetter = k => { const v = ((((office() || {}).pr || {}).no || {}).bc || {})[k]; return typeof v === 'string' && BC_RE.test(v) ? v : BC_DEF[k]; };
const nextNo = kind => docNo(letter(kind === 'in' ? 'in' : 'out'), allTx().filter(t => t.kind === kind));
// 0.66.0: رقم العقد والسند يعطيه الخادم لحظة الحفظ (046). ما يحسبه الجهاز رقم مبدئي (noTmp) يُستبدل برد الخادم، ولا يُرسل إليه.
// noS للعرض: أثناء الإصدار، أو «رقم مؤقت» عند انقطاع الاتصال. وnoW اسم الورقة مع رقمها
const noAuto = (o, no) => { o.no = no; if (CLOUD && SY.on) o.noTmp = 1; else delete o.noTmp; return o; };
const noOff = () => !DB_OK || SY.netMsg;
const noS = o => !o || !o.no ? '' : !o.noTmp ? String(o.no) : noOff() ? o.no + ' (رقم مؤقت)' : 'يصدر الآن…';
const noW = (label, o) => !o.noTmp ? withNo(label, o.no) : noOff() ? withNo(label, o.no) + ' (رقم مؤقت)' : label;
// يُنتظر رقم السجل قبل طباعته (حتى 8 ثوانٍ)، ثم يُطبع بعبارة «رقم مؤقت» إن لم يصل
async function noReady(c, id) { const end = Date.now() + 8000; while (SY.on && S[c][id] && S[c][id].noTmp && !noOff() && Date.now() < end) { if (!SY.busy) syKick(10); await new Promise(z => setTimeout(z, 150)); } }
// هل رقم العقد المكتوب مستعمل؟ الرسالة إن كان كذلك. المقارنة كما في القاعدة (private.no_key)
const noKey = v => String(v || '').replace(/[٠-٩]/g, x => '٠١٢٣٤٥٦٧٨٩'.indexOf(x)).replace(/[\u200E\u200F\u202A-\u202E\u2066-\u2069]/g, '').replace(/[\u00A0\s]+/g, ' ').trim().toLowerCase();
const noMsg = (no, k) => 'رقم العقد «' + no + '» ' + (k === 'void' ? 'لعقد ملغي، والرقم الملغي لا يُعاد استخدامه' : 'مستعمل لعقد آخر') + '. اكتب رقماً غيره أو اترك الخانة فارغة ليأخذ الرقم التالي';
const noUsed = (no, id) => { const k = noKey(no), o = k && Object.values(S.leases).find(l => l.id !== id && !l.noTmp && noKey(l.no) === k); return o ? noMsg(no, o.void ? 'void' : 'used') : ''; };
// قبل حفظ العقد برقم مكتوب يُسأل الخادم أيضاً (قد يكون لجهاز آخر أو خارج نطاق الموظف)، والنموذج مفتوح بما كُتب
async function noGate(no, id, go) {
  if (!no || !CLOUD || !SY.on || noOff()) { go(); return; }
  const fs = formState, b = $('#frm [type=submit]'); if (b) b.disabled = true;
  let k = ''; try { k = await Promise.race([SB.rpc('lease_no_used', { p_org: SY.org, p_no: no, p_id: id || '' }).then(x => x.error ? '' : x.data || ''), new Promise(z => setTimeout(() => z(''), 5000))]); } catch (e) {}
  if (b) b.disabled = false; if (formState !== fs) return;
  if (k) { fieldErr('no', noMsg(no, k)); return; }
  go();
}
const leaseNo = (extra = 0) => docNo(letter('lease'), Object.values(S.leases).filter(l => !l.bk), extra);
const sum = (a, f) => a.reduce((s, x) => s + num(f(x)), 0);
const MONTHS = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
const monthKey = d => String(d).slice(0, 7);
// التاريخ الهجري (0.48.0) بتقويم أم القرى بجانب الميلادي للسعودية. hjS نص يُلحق بالتاريخ، وفارغ في غيرها
const HJ = () => LOC.c === 'SA';
let hjF = null;
const hj = d => { const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(d || '')); if (!m) return ''; hjF = hjF || new Intl.DateTimeFormat('ar-SA-u-ca-islamic-umalqura-nu-latn', { timeZone: 'UTC', day: 'numeric', month: 'long', year: 'numeric' });
  return hjF.format(new Date(Date.UTC(+m[1], m[2] - 1, +m[3]))).replace(/ ?هـ$/, '') + ' هـ'; };
const hjS = (d, sep = ' · ') => { const t = HJ() ? hj(d) : ''; return t && sep + t; };
const monthName = k => { const [y, m] = k.split('-'); return MONTHS[+m - 1] + ' ' + y; };
const st = (k, t) => `<span class="st c-${k}"><i></i>${esc(t)}</span>`;
// طبيعة ملكية الشاليه (البند 183)
const LANDS = ['ملك خاص', 'أملاك دولة'], LAND_S = LANDS[1];
const UTYPES = ['شقة', 'استديو', 'دوبلكس', 'بنتهاوس', 'مكتب', 'محل', 'معرض', 'دور', 'شاليه', 'مزرعة', 'جاخور', 'مخزن', 'ورشة', 'موقف', 'ملحق', 'غرفة حارس', 'سرداب'];
// أنواع العقار: نوع الوحدة الافتراضي، لون رأس البطاقة، ورسمها
const PI = {
  house: 'M3 11l9-7 9 7M5 10v10h5v-6h4v6h5V10',
  flats: 'M5 21V4h14v17M9 8h2M13 8h2M9 12h2M13 12h2M9 16h2M13 16h2M3 21h18',
  tower: 'M4 21V3h11v18M15 8h5v13M8 7h3M8 11h3M8 15h3M3 21h18',
  mix: 'M4 21V6l8-3 8 3v15M4 15h16M8 18v3M16 18v3M8 9h2M14 9h2M8 12h2M14 12h2',
  chalet: 'M3 20c2-1 4-1 6 0s4 1 6 0 4-1 6 0M6 16V9l6-5 6 5v7M10 16v-4h4v4',
  farm: 'M12 21v-6M12 15c-4 0-6-3-6-6a6 6 0 0 1 12 0c0 3-2 6-6 6M3 21h18',
  ind: 'M3 21V10l6 3V10l6 3V6h6v15zM7 17h2M12 17h2M17 17h2',
  craft: 'M14 7a4 4 0 0 0 5 5l-8 8-3-3 8-8a4 4 0 0 0-2-2zM4 20l3-3M3 21h8',
  cmp: 'M2 21V10h6v11M8 21V4h8v17M16 21V12h6v9M4 13h2M4 16h2M10 7h4M10 10h4M10 13h4M10 16h4M18 15h2M18 18h2M1 21h22'
};
const PTYPES = {
  res: { t: 'سكني', sub: 'بيت', unit: 'دور', units: 'أدوار', color: '#1F5C3F', icon: 'house' },
  inv: { t: 'استثماري', sub: 'عمارة شقق', unit: 'شقة', units: 'شقق', color: '#2E5F8A', icon: 'flats' },
  com: { t: 'تجاري', sub: 'برج مكاتب أو مجمع تجاري', unit: 'مكتب', units: 'مكاتب', color: '#1B2733', icon: 'tower' },
  mix: { t: 'سكني تجاري', sub: 'محلات أرضي وشقق فوقها', unit: 'شقة', units: 'وحدات', ground: true, color: '#7A5418', icon: 'mix' },
  chalet: { t: 'شاليه', sub: 'شاليهات', unit: 'شاليه', units: 'شاليهات', color: '#00656B', icon: 'chalet' },
  farm: { t: 'مزرعة / جاخور', sub: 'مزارع وجواخير', unit: 'جاخور', units: 'وحدات', color: '#4F6B1E', icon: 'farm' },
  ind: { t: 'صناعي / مخازن', sub: 'مخازن ومستودعات', unit: 'مخزن', units: 'مخازن', color: '#3A4652', icon: 'ind' },
  craft: { t: 'حرفي', sub: 'ورش حرفية', unit: 'ورشة', units: 'ورش', color: '#6B1F2A', icon: 'craft' },
  cmp: { t: 'مجمع', sub: 'عدة عمارات', unit: 'شقة', units: 'وحدات', color: '#8A3B12', icon: 'cmp', blds: true }
};
const ptypeKey = p => p && PTYPES[p.ptype] ? p.ptype : (p && p.cat === 'تجاري' ? 'com' : 'inv');
const ptype = p => PTYPES[ptypeKey(p)];
/* ---------- المجمع (0.8.5): عقار فيه عدة عمارات p.blds = [{ id, name }]، وكل وحدة تحمل u.bld ---------- */
// تسمية العمارات: حروف إنجليزية A B C (الافتراضي) أو أرقام 1 2 3؛ بعد Z تصبح AA، AB …
const bldAuto = (i, mode) => { if (mode === 'num') return String(i + 1); let s = '', n = i; do { s = String.fromCharCode(65 + n % 26) + s; n = Math.floor(n / 26) - 1; } while (n >= 0); return s; };
// اسم العرض: «عمارة A»، وإن كتب المستخدم «برج» أو «عمارة» أو «مبنى» أو «بلوك» في الاسم يُعرض كما هو
const bldTitle = n => { const s = String(n ?? '').trim(); return !s ? 'بدون عمارة' : /^(عمارة|العمارة|برج|البرج|مبنى|المبنى|بلوك|بناية|block|tower)/i.test(s) ? s : 'عمارة ' + s; };
const isCmp = p => !!(p && Array.isArray(p.blds) && p.blds.length);
const bldOf = u => { const p = u && S.props[u.propId]; return isCmp(p) ? p.blds.find(b => b.id === u.bld) || null : null; };
const bldSel = {};
// العمارة المختارة في صفحة المجمع ('' = كل العمارات)
const curBld = pid => { const p = S.props[pid]; if (!isCmp(p)) return ''; const v = bldSel[pid]; return v === '' ? '' : p.blds.some(b => b.id === v) ? v : p.blds[0].id; };
// فروق الدول (0.25.0) في assets/countries.js: ctry() فروق دولة المنشأة
const CXS = window.CX, ctry = () => CXS[LOC.c] || CXS.XX;
const METH = () => ctry().pay, M1 = () => METH()[1];
// طرق الدفع مع الطريقة المسجلة على السند إن لم تكن من طرق الدولة الحالية (حتى لا تتغير عند فتحه للتعديل)
const methOpts = cur => cur && !METH().includes(cur) ? [cur, ...METH()] : METH();
// رقم الهوية: بلا مسافات ولا شرطات وبأرقام 0-9. ما فيه حرف إنجليزي جواز سفر ويُقبل في كل الدول
const idFix = v => arNum(v).replace(/[\s-]/g, '').toUpperCase(), isPass = v => /[A-Z]/.test(v || '');
const idL = v => { const [l, re] = ctry().id; return isPass(v) && !(re && re.test(v)) ? 'رقم الجواز' : l; };
// 0.64.0: من لم يُمنح رقم الهوية يصله مخفياً (••••2345). العلامتان تثبتان ترتيبه من اليسار
const idHid = v => String(v || '').includes('•'), idT = v => idHid(v) ? '\u2066' + v + '\u2069' : v || '';
// old: المحفوظ من قبل، يُقبل كما هو (مستأجر سُجّل قبل تغيير الدولة)
function idErr(v, old) { if (!v || v === old) return ''; const [l, re, h] = ctry().id;
  if (isPass(v)) return /^[A-Z0-9]{5,20}$/.test(v) ? '' : 'رقم الجواز حروف إنجليزية وأرقام فقط';
  return (re || /^\d{4,20}$/).test(v) ? '' : l + ' ' + (h || 'أرقام فقط') + '. ورقم الجواز يُكتب بحرفه الإنجليزي'; }
// دولة العقار: دولة المنشأة، إلا إن كانت محافظته من دولة أخرى (سُجّل قبل تغيير الدولة) فتبقى خاناته بأسمائها
const propCx = p => { if (!p || !p.gov || p.gov in ctry().gov) return ctry(); return Object.values(CXS).find(x => p.gov in x.gov) || ctry(); };
const allAreas = x => [...new Set(Object.values(x.gov).flat())];
const addrLine = p => { const a = propCx(p).ad; return [p.gov, p.area, ...['block', 'street', 'avenue', 'plot'].map(k => p[k] && [(a[k] || CXS.KW.ad[k])[1], p[k]].filter(Boolean).join(' '))].filter(Boolean).join(' · '); };
const paciL = (p, i) => (propCx(p).ad.paci || CXS.KW.ad.paci)[i];
const onePaci = p => propCx(p) === CXS.KW ? 'رقم آلي وعداد واحد' : 'عداد واحد';
const optL = l => l + ' (اختياري)';
// خانات العنوان في نموذج العقار حسب الدولة: ما له قائمة يُختار منها، والمنطقة خارج الكويت مقترحات ويُكتب غيرها
function addrFields(o) { const x = ctry(), a = x.ad, gs = Object.keys(x.gov), kw = LOC.c === 'KW', ar = kw ? allAreas(x) : o.gov in x.gov ? x.gov[o.gov] : allAreas(x);
  return [gs.length ? { k: 'gov', label: a.gov, type: 'select', opts: o.gov && !gs.includes(o.gov) ? [o.gov, ...gs] : gs, blank: '- اختر -' } : { k: 'gov', label: a.gov },
    kw ? { k: 'area', label: a.area, type: 'select', opts: o.area && !ar.includes(o.area) ? [o.area, ...ar] : ar, blank: '- اختر -' } : { k: 'area', label: a.area, list: ar },
    ...['block', 'street', 'avenue', 'plot'].filter(k => a[k] || o[k]).map(k => ({ k, label: k === 'avenue' ? optL((a[k] || CXS.KW.ad[k])[0]) : (a[k] || CXS.KW.ad[k])[0] })), ...(a.paci || o.paci ? [{ k: 'paci', label: (a.paci || CXS.KW.ad.paci)[0] }] : [])]; }
const INCATS = ['إيجار', 'عربون حجز', 'باقي الحجز', 'مستحقات إضافية', 'تأمين', 'رسوم خدمات', 'أخرى'];
// ما يُخصم من رصيد المستأجر: الإيجار، ومبالغ الحجوزات، والمستحقات الإضافية (كهرباء وماء موزعة، صيانة على المستأجر، مشتركات)
// تعريفها وتعريف التأمين في assets/ledger.js
const LED = window.AqarLedger, PAYC = LED.PAYC;
// ما يُحسب «إيجاراً» في أرقام التحصيل: الإيجار ومبالغ الحجوزات
const RENTC = ['إيجار', 'عربون حجز', 'باقي الحجز'];
const OUTCATS = ['صيانة', 'كهرباء وماء', 'رواتب عمال', 'نظافة', 'عمولة', 'رد تأمين', 'رد عربون', 'مصروفات إدارية', 'أخرى'];
/* ---------- أنواع الإيجار (0.13.0): نظام الدفع في كل عقد، وطريقة التأجير في كل وحدة ----------
 * l.per: m شهري (الافتراضي) · q ربع سنوي · h نصف سنوي · y سنوي، والإيجار l.rent مبلغ الفترة كاملة ويُستحق مقدماً في أولها.
 * الحجز القصير عقد خفيف عليه l.bk = { inT, outT, cancel? }: الدخول l.start، وآخر ليلة l.end (الخروج صباح اليوم التالي)،
 * ومبلغ الحجز كله l.rent يُستحق يوم الدخول، و l.bk.per = d يومي أو w أسبوعي.
 * قرار المستخدم (20-12): قائمة واحدة «نوع الإيجار» لكل الوحدات: يومي، أسبوعي، شهري، ربع سنوي، نصف سنوي، سنوي.
 * اليومي والأسبوعي يفتحان نموذج الحجز القصير، والباقي عقد بدفعات دورية. الشاليه افتراضيه «يومي». */
const PER = { m: { n: 1, t: 'شهري', l: 'الإيجار الشهري', u: 'شهر' }, q: { n: 3, t: 'ربع سنوي', l: 'إيجار الربع (3 أشهر)', u: 'ربع' }, h: { n: 6, t: 'نصف سنوي', l: 'إيجار نصف السنة', u: 'نصف سنة' }, y: { n: 12, t: 'سنوي', l: 'الإيجار السنوي', u: 'سنة' } };
const SHORT = { d: 'يومي', w: 'أسبوعي' };
const PER_OPTS = [...Object.entries(SHORT).map(([v, t]) => ({ v, t })), ...Object.entries(PER).map(([v, x]) => ({ v, t: x.t }))];
const defPer = u => u && u.type === 'شاليه' ? 'd' : 'm';
const perOf = l => PER[l && l.per] ? l.per : 'm';
const isBk = l => !!(l && l.bk);
const bkOff = l => !!(l && l.bk && l.bk.cancel);
const rentLbl = l => isBk(l) ? 'مبلغ الحجز' : PER[perOf(l)].l;
const perName = l => isBk(l) ? SHORT[l.bk.per] || SHORT.d : PER[perOf(l)].t;
// ما يعادل الإيجار شهرياً، للمقارنة في البطاقات والملخصات
const mRent = l => isBk(l) ? 0 : num(rentNow(l) / PER[perOf(l)].n);
// كل وحدة تُؤجَّر بكل الأنواع. «وحدة حجوزات» للعرض فقط: الشاليه، أو وحدة عليها حجز قصير
const canBookU = u => rentable(u);
const bkUnit = u => !!u && (u.type === 'شاليه' || L('leases').some(l => l.unitId === u.id && isBk(l)));
// إعدادات الحجز لكل عقار: أيام نهاية الأسبوع (0 الأحد … 6 السبت) وساعة الدخول والخروج
const BK0 = { we: [4, 5, 6], inT: '16:00', outT: '12:00' };
const bkCfg = p => ({ ...BK0, ...((p || {}).bkc || {}) });
const DAYN = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
const nights = (a, b) => Math.max(0, Math.round((pd(b) - pd(a)) / 864e5));
// سعر الحجز: أسابيع كاملة بسعر الأسبوع (إن وُجد)، والباقي ليلة ليلة بسعر اليوم العادي أو نهاية الأسبوع
function bkPrice(u, a, b, per = 'd') {
  const n = nights(a, b); if (!u || !n) return { n, amt: 0, wk: 0, wd: 0, we: 0 };
  const we = bkCfg(prop(u.propId)).we, pW = num(u.pwk), pD = num(u.pwd), pE = num(u.pwe) || pD;
  const wk = per === 'w' && pW ? Math.floor(n / 7) : 0; let d = addD(a, wk * 7), cWd = 0, cWe = 0;
  while (d < b) { if (we.includes(pd(d).getDay())) cWe++; else cWd++; d = addD(d, 1); }
  return { n, wk, wd: cWd, we: cWe, amt: (pD || pE || wk) && (pD || pE || !(cWd + cWe)) ? num(wk * pW + cWd * pD + cWe * pE) : 0 };
}
const MCATS = ['تكييف', 'كهرباء', 'سباكة', 'دهان', 'نجارة', 'مصاعد', 'نظافة', 'حريق وسلامة', 'أخرى'];
// عدد العمارات أو الأدوار في وصف العقار؛ يُخفى للعقار ذي الصف الواحد (الشاليهات والجواخير والمخازن والورش)
const flTxt = (p, s) => isCmp(p) ? s.blds + ' عمارات' : s.floors > 1 ? s.floors + ' أدوار' : '';
const isCom = p => p && ['com', 'ind', 'craft'].includes(ptypeKey(p));
const defUType = p => ptype(p).unit;

const toastK = t => /^(تعذ|لا يمكن|خطأ|نوع الملف غير)/.test(t) ? 'err' : /^(تم|حُفظ|سُجل|سُجّل|انتهى|أُرشف|أُلغي|أُضيف|أُعيد|أُنشئ|أُزيل|أُخرج|اعتُمد|وُزّع|قُسّم|عُدّل|نُسخ|رجع|فُتح|استُبعد|حُذف|وصل)/.test(t) ? 'ok' : 'info';
// t: نص، أو دالة ترجع النص وقت عرضه (رقم السند يصدر من الخادم). x.now: يُعرض فوراً. x.act: زر داخل الرسالة { t, fn }، ومعه تبقى الرسالة حتى تُغلق
function toast(t, kind, x = {}) {
  const s = typeof t === 'function' ? t() : t, k = kind || toastK(s);
  // رسالة قيلت مع حفظ سجل لا تظهر حتى يصل إلى القاعدة (0.77.0)
  if (SV.tick && !x.now && k !== 'err' && (SV.bad || svHold(t, k))) return;
  const e = $('#toast'), E = window.AccountEngine, hide = () => { e.style.display = 'none'; try { e.hidePopover(); } catch (z) {} };
  e.innerHTML = `<span>${esc(s)}</span>${x.act ? `<button type="button" class="tst-act">${esc(x.act.t)}</button>` : ''}<button type="button" title="إغلاق" aria-label="إغلاق الرسالة">×</button>`; e.className = 'tst-' + k;
  e.lastChild.onclick = ev => { ev.stopPropagation(); clearTimeout(e._ht); hide(); };
  if (x.act) { e.querySelector('.tst-act').onclick = ev => { ev.stopPropagation(); if (x.act.fn() !== false) hide(); }; }
  if (E && k !== 'info') E.sound(k); toastTop(e);
  clearTimeout(e._ht); if (x.act) { e.onmouseenter = e.onmouseleave = null; return; }
  // المدة من «حسابي ← الإشعارات والأصوات»: النجاح 6 ثوانٍ والخطأ 30، ولا تختفي والمؤشر عليها
  if (E) E.holdMsg(e, k === 'err', hide); else e._ht = setTimeout(hide, k === 'err' ? 30000 : 6000); }
// فوق النافذة المفتوحة لا خلفها، وترجع إلى الصفحة حين تُغلق النافذة
function toastTop(e) { const d = [...document.querySelectorAll('dialog[open]')].pop() || document.body; if (e.parentNode !== d) d.appendChild(e); e.style.display = 'flex'; if (!e.showPopover) return; try { e.popover = 'manual'; if (e.matches(':popover-open')) e.hidePopover(); e.showPopover(); } catch (z) {} }
document.addEventListener('close', ev => { const e = $('#toast'); if (!e || e.parentNode !== ev.target) return; if (e.style.display === 'none') document.body.appendChild(e); else toastTop(e); }, true);

/* ---------- تأكيد وصول الحفظ (0.77.0، قرار المستخدم: «تم» بعد رد الخادم) ----------
 * أي toast يُقال مع persist في اللحظة نفسها ينتظر هنا حتى تصل سجلاته إلى القاعدة، فلا حاجة لكود خاص في كل شاشة:
 * وصلت: تظهر الرسالة. لا اتصال: «محفوظ على جهازك»، ثم «وصل إلى القاعدة» عند عودته. رُفضت أو تعارضت: لا تظهر، ورسالة السبب مكانها.
 * ks: سجلات الرسالة. stuck: ما كان ينتظر قبلها. form: النموذج الذي كُتبت فيه، يُعاد فتحه بما كُتب إن رفض الخادم الحفظ. */
const SV = { tick: 0, bad: 0, q: [], stuck: {}, form: null, t: 0 };
const svTick = () => { SV.tick = 1; setTimeout(() => { SV.tick = 0; SV.bad = 0; }, 0); };
const svClear = () => { SV.q = []; SV.form = null; SV.stuck = {}; clearTimeout(SV.t); };
const svTxt = m => typeof m.t === 'function' ? m.t() : m.t;
function svHold(t, k) {
  if (!SY.on) return false; const all = syDiff(), key = o => o.c + '|' + o.id; let ks = all.filter(o => SV.stuck[key(o)] !== o.h); if (!ks.length && k === 'ok' && SY.netMsg) ks = all; if (!ks.length) return false;
  SV.q.push({ t, k, org: SY.org, ks: new Set(ks.map(key)), form: SV.form }); SV.form = null;
  clearTimeout(SV.t); SV.t = setTimeout(() => { if (SV.q.some(m => !m.dev)) { toast('جارٍ الحفظ في قاعدة البيانات…', 'info', { now: 1 }); SV.t = setTimeout(svDev, 9000); } }, 1500);
  return true;
}
const svLand = k => { const i = k.indexOf('|'), c = k.slice(0, i), id = k.slice(i + 1), o = S[c][id], h = SY.snap[c][id]; return o ? h === hsh(JSON.stringify(o)) : !(id in SY.snap[c]); };
// بعد كل إرسال: يرجع نص ما اكتمل وصوله. bad: ما رُفض أو تعارض أو ينتظر اختيار المستخدم. ren: أرقام تغيّرت عند الإرسال
function svEnd(bad, ren) {
  const done = [], out = m => { let t = svTxt(m); ren.forEach(([a, b]) => { if (a !== b && !t.includes(b)) t = t.split(a).join(b); }); return t; };
  SV.q = SV.q.filter(m => { if (m.org !== SY.org) return false; const ks = [...m.ks]; if (ks.some(k => bad.has(k))) return false; if (!ks.every(svLand)) return true; done.push(m); return false; });
  if (!SV.q.length) clearTimeout(SV.t); if (!done.length) return null;
  const late = done.filter(m => m.dev), t = [...new Set(done.map(out))], cut = x => x.replace(/^تمت? /, '');
  return { k: done.some(m => m.k === 'ok') ? 'ok' : 'info', t: !late.length ? t.join('. ') : t.length > 2 ? 'عاد الاتصال، ووصل إلى القاعدة كل ما حُفظ على جهازك (' + t.length + ')' : 'وصل إلى القاعدة: ' + t.map(cut).join('. ') };
}
// لم يصل بعد: لا يُقال «تم»
function svDev() {
  const a = SV.q.filter(m => !m.dev && m.org === SY.org); if (!a.length) return; a.forEach(m => { m.dev = 1; }); clearTimeout(SV.t);
  const t = [...new Set(a.map(m => svTxt(m).replace(/^تمت? /, '')))].join('. ');
  if (SY.lost) toast('لم يصل إلى القاعدة ولا تتسع له مساحة هذا الجهاز، فلا تغلق الصفحة: ' + t, 'err', { now: 1 });
  else toast('محفوظ على جهازك، ويُرسل إلى القاعدة تلقائياً عند عودة الاتصال: ' + t, 'info', { now: 1 });
}
// زر «فتح ما كتبته» في رسالة الرفض
const svBack = f => ({ t: 'فتح ما كتبته', fn: () => { if ($('#dlg').open) { $('#ferr').textContent = 'أغلق هذه النافذة أولاً، ثم اضغط «فتح ما كتبته» في الرسالة'; return false; } closeDrawer(); f.open(); } });

/* ---------- التخزين: قاعدة البيانات مع نسخة على هذا الجهاز (0.10.0) ---------- */
function persist() { svTick(); dupLater.clear(); if (SY.on) { locKeep(); syKick(); return; } try { localStorage.setItem(LS, JSON.stringify(S)); } catch (e) { SV.bad = 1; toast('تعذّر الحفظ: مساحة المتصفح ممتلئة'); } }
function loadLocal() { try { const d = JSON.parse(localStorage.getItem(LS) || 'null'); if (d) COLS.forEach(c => S[c] = d[c] || {}); } catch (e) {} }
function save(col, obj) { S[col][obj.id] = obj; C = null; persist(); render(); }
// اسم السجل في رسائل الحفظ والحذف
const svNm = (c, o) => c === 'maint' ? withNo('طلب الصيانة', o.no) + (o.title ? ': ' + o.title : '') : c === 'units' ? 'الوحدة: ' + unitLabel(o) : (c === 'props' ? 'العقار: ' : 'المستأجر: ') + o.name;
function saveMany(col, arr) { arr.forEach(o => S[col][o.id] = o); C = null; persist(); render(); }
// لا حذف نهائياً (0.14.0): السجل يُؤرشف (يختفي من القوائم ويبقى محفوظاً برقمه)، والقاعدة ترفض الحذف (012)
const archived = (o, reason) => { const x = stamp(); return { ...o, void: { reason: reason || 'أرشفة', arch: 1, by: x.by, byId: x.byId, at: x.at } }; };
function remove(col, id) { const o = S[col][id]; if (o) save(col, archived(o)); }
// إلغاء معاملة (عقد، حجز، طلب صيانة) بسبب إلزامي، ويُسجَّل من ألغى ومتى
function cancelRec(col, id, title, after, rows = []) {
  const o = S[col][id]; if (!o) return;
  openForm({ title, saveText: 'تأكيد الإلغاء', closeText: 'رجوع', fields: [...(rows.length ? [{ k: '_r', type: 'info', rows }] : []), { k: 'reason', label: 'سبب الإلغاء', type: 'textarea', req: 1 }],
    onSave: v => { if (!v.reason) return bad('reason', 'اكتب سبب الإلغاء'); const x = stamp(); save(col, { ...o, void: { reason: v.reason, by: x.by, byId: x.byId, at: x.at } }); toast('تم ' + title + '. يبقى محفوظاً برقمه'); if (after) after(); } });
}

/* ---------- الأرشفة القسرية (0.68.0، ملف 048): سجل أُدخل خطأً وعليه عقود أو حركات ----------
 * المدير وحده يؤرشفه بسبب مكتوب، والخادم يؤرشف معه عقوده وسنداته وصيانته في عملية واحدة (void.root = السجل الأصل)،
 * ويسجّلها في سجل التدقيق، ويعيدها كلها عند الاسترجاع. لا يُحذف شيء. ودمج المكرر (النقطة 12) يستعمل الدالة نفسها في الخادم. */
const ARCH_AT = 'الإعدادات ← العقارات ← المؤرشفات';
const inArch = o => !!(o && o.void && o.void.root), vdT = v => v.arch ? 'مؤرشف' : 'ملغى';
const canForce = () => CLOUD && SY.on && !SY.ro && !AU.sup && isMgr();
// عدد العقود والسندات القائمة المرتبطة بالسجل، كما يحسبها الخادم (private.arch_set)
function archLinks(c, id) {
  const us = new Set(Object.values(S.units).filter(u => !u.void && (c === 'props' ? u.propId === id : c === 'units' && (u.id === id || u.parentId === id))).map(u => u.id));
  const ls = new Set(Object.values(S.leases).filter(l => !l.void && (us.has(l.unitId) || c === 'tenants' && l.tenantId === id)).map(l => l.id));
  return ls.size + Object.values(S.txns).filter(x => !x.void && (ls.has(x.leaseId) || us.has(x.unitId) || c === 'props' && x.propId === id || c === 'tenants' && x.tenantId === id)).length;
}
const archMaint = f => { if (can('maint.void')) Object.values(S.maint).filter(m => !m.void && f(m)).forEach(m => S.maint[m.id] = archived(m)); };
// زر الأرشفة في نموذج السجل: عادية إن لم يكن عليه شيء، وقسرية للمدير، وسبب المنع وبديله لغيره. كله قبل طلب التأكيد
function archBtn(c, id) {
  if (!id) return {}; const force = canForce() && archLinks(c, id) > 0;
  return { deleteText: force ? 'أرشفة قسرية' : 'أرشفة', delChk: () => {
    if (c === 'units' && S.units[id].split) return 'الوحدة مقسمة إلى وحدات فرعية. ألغِ التقسيم من بطاقتها أولاً، أو أرشف الوحدة الفرعية الخاطئة وحدها';
    if (!archLinks(c, id)) return '';
    if (canForce()) { archForce(c, id); return 'wait'; }
    return 'عليه عقود أو حركات مالية، فلا يُؤرشف من هنا. ' + (isMgr() ? 'أرشفته القسرية تحتاج دخول مدير المنشأة والاتصال بقاعدة البيانات' : 'إن كان مُدخلاً بالخطأ فاطلب من المدير أرشفته، أو صحّح بياناته بالتعديل');
  }, delAsk: () => { const o = S[c][id], us = c === 'props' ? Object.values(S.units).filter(u => u.propId === id && !u.void) : [], ms = c === 'tenants' || !can('maint.void') ? [] : L('maint').filter(m => (c === 'props' ? m.propId : m.unitId) === id);
    return { title: 'أرشفة ' + archNm(c, o), rows: [['يُؤرشف معه', [us.length && cntT(us.length, 'وحدة واحدة', 'وحدتان', 'وحدات', 'وحدة'), ms.length && cntT(ms.length, 'طلب صيانة واحد', 'طلبا صيانة', 'طلبات صيانة', 'طلب صيانة')].filter(Boolean).join(' و')], ['النتيجة', 'يختفي من القوائم والأعداد، ولا يُحذف نهائياً'], ['الاسترجاع', ARCH_AT]] }; } };
}
const archErr = e => /^(P0001|22023|42501|KT41[01])$/.test((e && e.code) || '') && /[\u0600-\u06FF]/.test(e.message || '') ? e.message : e && e.code === 'PGRST202' ? /merge/.test(e.message || '') ? 'الدمج يحتاج تحديث قاعدة البيانات (ملف 049)' : 'الأرشفة القسرية تحتاج تحديث قاعدة البيانات (ملف 048)' : 'تعذّر الاتصال بقاعدة البيانات، ولم يتغير شيء. حاول مرة أخرى';
const archRpc = async (fn, c, id, x) => { const { data, error } = await SB.rpc(fn, { p_org: SY.org, p_col: c, p_id: id, ...x }); if (error) throw error; return data; };
// ما كُتب على هذا الجهاز ولم يصل بعد يصل أولاً، فلا يبقى سند قائم على سجل مؤرشف
async function archSync() { for (let i = 0; i < 40 && SY.busy; i++) await new Promise(r => setTimeout(r, 250)); if (syDiff().length) await syFlush(); return !SY.busy && !syDiff().length; }
const cntT = (n, one, two, few, many) => n === 1 ? one : n === 2 ? two : n + ' ' + (n % 100 >= 3 && n % 100 <= 10 ? few : n % 100 < 3 ? many.replace(/اً$/, '') : many);
// ما سيختفي أو سيرجع، بالأعداد والمبالغ من الخادم
const archRows = n => [
  ['الوحدات', n.units ? cntT(n.units, 'وحدة واحدة', 'وحدتان', 'وحدات', 'وحدة') : ''],
  ['العقود', n.leases ? cntT(n.leases, 'عقد واحد', 'عقدان', 'عقود', 'عقداً') + (n.live ? '، الساري منها ' + n.live : '') : ''],
  ['الحجوزات القصيرة', n.books ? cntT(n.books, 'حجز واحد', 'حجزان', 'حجوزات', 'حجزاً') : ''],
  ['المقبوضات', n.ins ? cntT(n.ins, 'سند واحد', 'سندان', 'سندات', 'سنداً') + ' بمبلغ ' + kd(n.inSum) : ''],
  ['المصروفات', n.outs ? cntT(n.outs, 'سند واحد', 'سندان', 'سندات', 'سنداً') + ' بمبلغ ' + kd(n.outSum) : ''],
  ['طلبات الصيانة', n.maint ? cntT(n.maint, 'طلب واحد', 'طلبان', 'طلبات', 'طلباً') : '']].filter(r => r[1]);
const ARCH_C = { props: 'عقار', units: 'وحدة', tenants: 'مستأجر' };
const archNm = (c, o) => c === 'units' ? 'الوحدة ' + unitLabel(o) : (c === 'props' ? 'العقار ' : 'المستأجر ') + o.name;
let arBusy = false;
async function archForce(c, id) {
  if (arBusy) return; arBusy = true;
  const fs = formState, b = $('#frm [data-fact=del]'), say = t => { if (formState === fs) $('#ferr').textContent = t; };
  if (b) { b.disabled = true; b.textContent = 'جارٍ الفحص…'; }
  try {
    if (!await archSync()) return say('على هذا الجهاز تعديلات لم تصل إلى القاعدة بعد. تأكد من الاتصال ثم أعد المحاولة');
    const p = await archRpc('archive_plan', c, id); if (formState !== fs) return;
    if (p.block) return say(p.block);
    closeForm(); archDlg(c, id, p);
  } catch (e) { say(archErr(e)); } finally { arBusy = false; if (b) { b.disabled = false; b.textContent = b.dataset.t0; } }
}
function archDlg(c, id, p) {
  const o = S[c][id], n = p.n, ls = L('leases').filter(l => c === 'tenants' ? l.tenantId === id : c === 'units' ? l.unitId === id || (unit(l.unitId) || {}).parentId === id : (unit(l.unitId) || {}).propId === id), ar = num(sum(ls, l => Math.max(0, arrears(l))));
  openForm({ title: 'أرشفة قسرية: ' + archNm(c, o), saveText: 'أرشفة قسرية', fields: [
    { k: '_s', type: 'sep', label: 'يختفي من القوائم ومن أرقام لوحة التحكم والتقارير' },
    { k: '_r', type: 'info', rows: [...archRows(n), ...(ar > EPS ? [['المتأخرات', kd(ar) + ' تخرج من إجمالي المتأخرات']] : [])] },
    { k: '_k', type: 'sep', label: 'ولا يُحذف شيء' },
    { k: '_n', type: 'info', rows: [['العقود والسندات', 'تبقى محفوظة بأرقامها ومؤرشفة معه'], ...(p.signed ? [['المستندات الموقّعة', cntT(p.signed, 'مستند واحد', 'مستندان', 'مستندات', 'مستنداً') + '، يبقى الأصل محفوظاً كما هو']] : []),
      c === 'tenants' ? ['الوحدات', 'تبقى، وتصير شاغرة'] : ['المستأجرون', 'تبقى بياناتهم في صفحة المستأجرين'], ['الاسترجاع', ARCH_AT + '، ويرجع كل شيء كما كان']] },
    { k: 'reason', label: 'سبب الأرشفة (يُحفظ باسمك ووقتك)', type: 'textarea', req: 1 }],
    onSave: v => { if (v.reason.length < 3) return bad('reason', 'اكتب سبباً واضحاً للأرشفة'); archRun(c, id, v.reason); return 'wait'; } });
}
async function archRun(c, id, reason) {
  if (arBusy) return; arBusy = true;
  const fs = formState, nm = archNm(c, S[c][id]), b = $('#frm [type=submit]'); b.disabled = true; b.textContent = 'جارٍ الأرشفة…';
  try {
    if (!await archSync()) throw { code: 'P0001', message: 'على هذا الجهاز تعديلات لم تصل إلى القاعدة بعد. تأكد من الاتصال ثم أعد المحاولة' };
    await archRpc('force_archive', c, id, { p_reason: reason });
    FLOG = null; await syPull(false, true).catch(() => {});
    if (formState === fs) closeForm(); closeDrawer(); toast('تمت أرشفة ' + nm + ' مع كل ما ارتبط به. يُسترجع من ' + ARCH_AT);
    if (location.hash === '#p-' + id) go('home'); else if (location.hash === '#t-' + id) go('tenants'); else render();
  } catch (e) { const t = archErr(e); if (formState === fs) $('#ferr').textContent = t; else toast(t, 'err'); } finally { arBusy = false; b.disabled = false; b.textContent = 'أرشفة قسرية'; }
}
// الاسترجاع: المانع إن وُجد يظهر قبل نافذة التأكيد
async function archBack(c, id) {
  if (arBusy || !canForce()) return; arBusy = true; const o = S[c][id], nm = archNm(c, o);
  try {
    if (!await archSync()) return toast('على هذا الجهاز تعديلات لم تصل إلى القاعدة بعد. تأكد من الاتصال ثم أعد المحاولة', 'err');
    const p = await archRpc('archive_plan', c, id, { p_back: true }); if (p.block) return toast('لا يمكن الاسترجاع الآن: ' + p.block, 'err');
    confirmOp({ op: 'unarch', title: 'استرجاع ' + nm, rows: [['سبب الأرشفة', o.void.reason], ['أرشفه', [o.void.by, whenTxt(o.void.at)].filter(Boolean).join(' · ')], ...archRows(p.n), ['بعد الاسترجاع', 'يرجع مع كل ما سبق إلى القوائم والإجماليات كما كان']], okText: 'استرجاع',
      onOk: async () => { try { await archRpc('force_restore', c, id); FLOG = null; await syPull(false, true).catch(() => {}); render(); toast('تم استرجاع ' + nm + ' مع كل ما ارتبط به كما كان'); } catch (e) { toast(archErr(e), 'err'); } } });
  } catch (e) { toast(archErr(e), 'err'); } finally { arBusy = false; }
}

/* ---------- منع التكرار عند الإدخال (0.69.0، ملف 049) ----------
 * القاعدة نفسها في assets/match.js. dupGate يُستدعى قبل حفظ مستأجر أو عقار جديد أو معدَّل: إن وُجد مشابه (درجة 2 أو 3) تُفتح نافذة
 * فوق النموذج دون أن يضيع ما كُتب، وترجع: {} أكمل، أو { dupOk } أكمل بقرار مكتوب، أو { use: معرّف } استخدم الموجود، أو null ألغِ. */
const AM = window.AqarMatch, DUP_K = { tenants: ['name', 'phone', 'civil'], props: ['name', 'area', 'block', 'plot', 'paci'] };
const dupRec = (c, o) => Object.fromEntries(DUP_K[c].filter(k => o[k]).map(k => [k, String(o[k])]));
// المشابهون: من الخادم (يرى كل المنشأة) ومن هذا الجهاز. بلا اتصال: من الجهاز وحده، والخادم يفحص عند وصول السجل
async function dupFind(c, rec, id) {
  const loc = AM.find(c, L(c), { ...rec, id: id || '' }).map(({ id, lvl, why }) => ({ id, lvl, why })); if (!CLOUD || !SY.on || noOff()) return loc;
  let srv = null; try { srv = await Promise.race([SB.rpc('find_similar', { p_org: SY.org, p_col: c, p_rec: dupRec(c, rec), p_id: id || null }).then(x => x.error ? null : x.data), new Promise(z => setTimeout(() => z(null), 5000))]); } catch (e) {}
  if (!srv) return loc;
  if (srv.some(x => x.id && !S[c][x.id])) await syPull(false, true).catch(() => {});
  // ما على هذا الجهاز ولم يصل بعد لا يعرفه الخادم
  return [...srv.filter(x => x.lvl > 1), ...loc.filter(x => !(x.id in SY.snap[c]) && !srv.some(y => y.id === x.id))].sort((a, b) => b.lvl - a.lvl);
}
async function dupGate(c, rec, id, x = {}) {
  const o = id && S[c][id]; if (o && DUP_K[c].every(k => String(o[k] || '') === String(rec[k] || ''))) return {};
  const fs = formState, b = fs && $('#frm [type=submit]'), t0 = b && b.textContent; if (b) { b.disabled = true; b.textContent = 'جارٍ الفحص…'; }
  let ms; try { ms = await dupFind(c, rec, id); } finally { if (b) { b.disabled = false; b.textContent = t0; } }
  if (formState !== fs) return null;
  const old = ((o && o.dupOk) || {}).of || []; ms = ms.filter(m => !old.includes(m.id || '?')); if (!ms.length) return {};
  return dupAsk(c, rec, ms, { ...x, edit: !!o, old });
}
const dupTxt = o => o.dupOk ? [o.dupOk.reason, o.dupOk.by, dmy(String(o.dupOk.at || '').slice(0, 10))].filter(Boolean).join(' · ') : '', dupFact = o => o.dupOk ? factH('سُجّل رغم التشابه', esc(dupTxt(o))) : '';
let DU = null;
function dupAsk(c, rec, ms, x) { return new Promise(done => { DU = { c, rec, ms, ...x, sel: Math.max(0, ms.findIndex(m => m.id && S[c][m.id])), done }; dupDraw(); $('#ddlg').showModal(); const b = $('#dbox .cf-acts .btn:not([disabled])'); if (b) b.focus(); }); }
const dupSeen = m => !!(m.id && S[DU.c][m.id]);
function dupFacts(m) {
  const o = S[DU.c][m.id], p = DU.c === 'props', us = p ? L('units').filter(u => u.propId === o.id) : [], ls = p ? [] : tenantLeases(o.id).filter(l => leaseOn(l) || l.start > today());
  return [[p ? 'العقار' : 'المستأجر', o.name], ...(p ? [['العنوان', addrLine(o)], [paciL(o, 1), o.paci], ['الوحدات', us.length || '']] : [['الهاتف', o.phone], [idL(o.civil), idT(o.civil)], ['الوحدة', ls.map(l => unitLabel(unit(l.unitId))).join('، ') || 'بلا عقد ساري']])];
}
function dupDraw() {
  const { c, ms, sel, edit, sync, why, noNew } = DU, p = c === 'props', m = ms[sel], sure = ms[0].lvl > 2, one = p ? 'العقار' : 'المستأجر', rows = r => `<dl class="cf-rows">${r.filter(y => y[1] !== '' && y[1] != null).map(([k, v]) => `<div><dt>${esc(k)}</dt><dd>${/الهاتف|الهوية|المدني|الجواز/.test(k) ? `<bdi dir="ltr">${esc(v)}</bdi>` : esc(v)}</dd></div>`).join('')}</dl>`;
  const out = y => !y.id ? 'مسجَّل خارج نطاق عقاراتك' : 'سُجّل من جهاز آخر الآن', nm = y => y.id && S[c][y.id] ? S[c][y.id].name : out(y), st0 = y => st(y.lvl > 2 ? 'late' : 'vac', (y.lvl > 2 ? 'تطابق مؤكد: ' : 'تشابه محتمل: ') + AM.whyT(y.why));
  const use = edit || p && sync ? 'فتح الموجود' : 'استخدام الموجود', no = !dupSeen(m) ? (m.id ? 'حدّث الصفحة لتراه' : 'خارج نطاق عقاراتك، فاطلب من المدير') : DU.noUse || '';
  $('#dbox').innerHTML = `<div class="cf-h c-${sure ? 'late' : 'vac'}"><b>${sure ? one + ' مسجَّل من قبل' : 'يوجد ' + (p ? 'عقار مشابه' : 'مستأجر مشابه')}</b><span>${edit ? 'ما كتبته في «' : 'لم يُحفظ بعد: «'}${esc(DU.rec.name)}${edit ? '» يطابق سجلاً آخر.' : '».'}</span></div>
  <div class="xb">${ms.length > 1 ? `<div class="du-ls" role="radiogroup" aria-label="السجلات المشابهة">${ms.map((y, i) => `<label class="chk"><input type="radio" name="dup" value="${i}"${i === sel ? ' checked' : ''}><span><b>${esc(nm(y))}</b>${st0(y)}</span></label>`).join('')}</div>` : `<p class="du-w">${st0(m)}</p>`}
  ${dupSeen(m) ? rows(dupFacts(m)) : `<p class="du-w">${one} ${out(m)}، فلا تظهر بياناته لك.</p>`}
  ${!p && !edit && !why && dupSeen(m) && !no ? '<p class="du-w">وحدة ثانية للمستأجر نفسه؟ اختر «استخدام الموجود»، ويكمل العقد باسمه وبياناته كما هي.</p>' : ''}
  ${why ? `<label class="du-r">سبب ${edit ? 'الحفظ' : 'الإنشاء'} رغم التشابه (يُحفظ باسمك ووقتك)<textarea id="duR" rows="2" maxlength="300"></textarea></label>` : ''}</div>
  <div class="err f-err" id="duE" role="alert">${esc(why ? '' : [no && '«' + use + '» غير متاح: ' + no, noNew && '«إنشاء رغم التشابه» غير متاح: ' + noNew].filter(Boolean).join('. '))}</div>
  <div class="cf-acts">${why ? `<button type="button" class="btn" data-dact="ok">${edit ? 'حفظ' : 'إنشاء'} مع السبب</button><button type="button" class="btn alt" data-dact="back">رجوع</button>`
    : `<button type="button" class="btn du-1" data-dact="use"${no ? ' disabled' : ''}>${use}</button><button type="button" class="btn alt" data-dact="new"${noNew ? ' disabled' : ''}>${edit ? 'حفظ' : 'إنشاء'} رغم التشابه</button><button type="button" class="btn alt" data-dact="no">${sync ? edit ? 'إلغاء تعديلي' : 'لاحقاً' : 'إلغاء'}</button>`}</div>`;
}
function dupEnd(r) { const d = DU; DU = null; if ($('#ddlg').open) $('#ddlg').close(); if (d) d.done(r); }
$('#ddlg').addEventListener('cancel', e => { e.preventDefault(); if (DU && DU.why) { DU.why = 0; dupDraw(); } else if (!(DU && DU.sync)) dupEnd(null); });
$('#ddlg').addEventListener('change', e => { if (DU && e.target.name === 'dup') { DU.sel = +e.target.value; dupDraw(); } });
$('#ddlg').addEventListener('click', e => { const a = e.target.closest('[data-dact]'); if (!a || !DU) return; const k = a.dataset.dact;
  if (k === 'no') dupEnd(null); else if (k === 'use') dupEnd({ use: DU.ms[DU.sel].id }); else if (k === 'new' || k === 'back') { DU.why = k === 'new' ? 1 : 0; dupDraw(); if (DU.why) $('#duR').focus(); }
  else { const r = $('#duR').value.trim(); if (r.length < 3) { $('#duE').textContent = 'اكتب سبباً واضحاً'; $('#duR').focus(); return; } dupEnd({ dupOk: { of: [...new Set([...(DU.old || []), ...DU.ms.map(m => m.id || '?')])], reason: r, ...stamp() } }); } });
// الاسم وحده لا يوقف الحفظ: سطر تحت الخانة بمن يحمل الاسم نفسه
function nameHint(frm, e, k, id) {
  if (e && e.target.name !== k) return; const i = frm.querySelector(`[name=${k}]`), lb = i && i.closest('label'); if (!lb) return; const h = lb.querySelector('.f-same'); if (h) h.remove(); if (!i.value.trim()) return;
  const r = AM.find('tenants', L('tenants'), { id: id || '', name: i.value }, 1); if (!r.length) return;
  lb.insertAdjacentHTML('beforeend', `<small class="f-same">${st('vac', 'الاسم مسجَّل من قبل: ' + r.slice(0, 2).map(({ o }) => { const l = tenantLeases(o.id).find(leaseOn); return [o.phone || 'بلا هاتف', l && unitLabel(unit(l.unitId))].filter(Boolean).join(' · '); }).join('، ') + (r.length > 2 ? ' و' + (r.length - 2) + ' غيرهما' : ''))}</small>`);
}
// انتهى النموذج بالحفظ: تُمسح مسودته حتى لا يعود ما حُفظ في النموذج التالي فيُسجَّل مرتين
function formDone() { if (formState && formState.draft) try { localStorage.removeItem(DRK(formState.draft)); } catch (e) {} closeForm(); }
/* سجل رفضه الخادم لأنه مطابق لموجود (KT410): سجّله جهاز آخر في اللحظة نفسها، أو كُتب هنا دون اتصال. يبقى على هذا الجهاز مع ما ارتبط به حتى يختار المستخدم */
let DUQ = [], duBusy = false; const dupLater = new Set(); // ما أجّله المستخدم لا يُسأل عنه حتى حفظه التالي
async function dupSync() {
  if (!DUQ.length || duBusy || !SY.on || !me() || view === 'login' || formState || ['dlg', 'cdlg', 'xdlg', 'ddlg', 'idlg', 'ldlg'].some(d => $('#' + d).open)) return;
  duBusy = true; const { c, id } = DUQ.shift(), o = S[c][id];
  try {
    if (!o || o.void) return; const edit = id in SY.snap[c], ms = await dupFind(c, o, id); if (!ms.some(m => m.lvl > 2)) { syKick(); return; }
    const kids = c === 'props' && !edit ? Object.values(S.units).filter(u => u.propId === id).map(u => u.id) : [], busy = kids.length && [...Object.values(S.leases), ...Object.values(S.txns), ...Object.values(S.maint), ...Object.values(S.docs)].some(x => kids.includes(x.unitId) || x.propId === id);
    if (formState || $('#cdlg').open || $('#xdlg').open) { DUQ.push({ c, id }); return; }
    const r = await dupAsk(c, o, ms, { sync: 1, edit, old: (o.dupOk || {}).of || [], noUse: busy ? 'سُجّلت عليه عقود أو حركات. أنشئه بسبب مكتوب ثم ادمجه' : '' });
    DUQ = DUQ.filter(x => x.id !== id); // أُعيد إرساله والنافذة مفتوحة
    if (S[c][id] !== o) return;
    if (r && r.dupOk) { S[c][id] = { ...o, dupOk: r.dupOk }; C = null; persist(); render(); toast('تم الحفظ بقرارك المسجَّل: ' + o.name); return; }
    if (edit) { const b = (SY.rv[c] || {})[id]; if (b && b.d) { srvPut(c, id, b.d, b.rev); C = null; locKeep(); render(); } if (r) go((c === 'props' ? 'p-' : 't-') + r.use); toast('أُلغي تعديلك وبقي السجل كما كان', 'info'); return; }
    if (!r) { dupLater.add(id); toast((c === 'props' ? 'العقار' : 'المستأجر') + ' محفوظ على هذا الجهاز فقط مع ما ارتبط به، ولم يصل إلى القاعدة. يعود السؤال مع الحفظ التالي', 'info'); return; }
    if (c === 'tenants') ['leases', 'txns', 'docs', 'maint'].forEach(k => Object.values(S[k]).forEach(x => { if (x.tenantId === id) S[k][x.id] = { ...x, tenantId: r.use }; }));
    kids.forEach(k => delete S.units[k]); delete S[c][id]; C = null; persist();
    if (c === 'props' || location.hash === '#t-' + id) go((c === 'props' ? 'p-' : 't-') + r.use); else render(); toast(c === 'props' ? 'لم تُنشأ نسخة ثانية. هذا العقار الموجود' : 'لم تُنشأ نسخة ثانية، وانتقل ما سجّلته إلى المستأجر الموجود');
  } finally { duBusy = false; if (DUQ.length) setTimeout(dupSync, 500); }
}

/* ---------- دمج المكرر (0.69.0): للمدير وحده ----------
 * يختار الأصل والزائد، ويرى من الخادم ما سينتقل قبل أن يؤكد. الخادم ينقل العقود والسندات والمستندات والصيانة بأرقامها في عملية واحدة،
 * ويؤرشف الزائد بسبب «دُمج في …»، ويسجّل كل خانة تغيّرت حتى يمكن التراجع. */
const mergeBtn = (c, id) => canForce() ? `<button class="btn alt" data-act="mergeRec" data-c="${c}" data-id="${esc(id)}">دمج مكرر</button>` : '';
const mgNm = (c, id) => { const o = S[c][id] || {}; return [o.name, c === 'props' ? o.area : o.phone].filter(Boolean).join(' · '); };
function mergeStart(c, id) {
  const o = S[c][id]; if (!o || o.void || !canForce()) return; const nm = c === 'props' ? 'العقار' : 'المستأجر', like = AM.find(c, L(c), o, 1), sim = new Set(like.map(x => x.id));
  const rest = L(c).filter(x => x.id !== id && !sim.has(x.id)).sort((a, b) => a.name.localeCompare(b.name, 'ar')); let own = 0;
  if (!like.length && !rest.length) { toast('لا يوجد سجل آخر للدمج معه'); return; }
  openForm({ title: 'دمج مكرر: ' + archNm(c, o), saveText: 'معاينة الدمج', values: { other: like[0] ? like[0].id : '', keep: 'this' }, fields: [
    { k: '_s', type: 'info', rows: [['السجل المفتوح', mgNm(c, id)], ['المشابه له', like.length ? cntT(like.length, 'سجل واحد', 'سجلان', 'سجلات', 'سجلاً') + ' في أول القائمة' : 'لا يوجد']] },
    { k: 'other', label: nm + ' المكرر معه', type: 'select', blank: '- اختر -', req: 1, full: 1, opts: [...like.map(x => ({ v: x.id, t: '● ' + mgNm(c, x.id) + ' (' + AM.whyT(x.why) + ')' })), ...rest.map(x => ({ v: x.id, t: mgNm(c, x.id) }))] },
    { k: 'keep', label: 'الأصل الذي يبقى', type: 'select', full: 1, opts: [{ v: 'this', t: 'السجل المفتوح: ' + o.name }, { v: 'other', t: 'السجل الذي اخترته أعلاه' }] },
    { k: '_n', type: 'info', rows: [['الخطوة التالية', 'معاينة ما سينتقل. لا يتغير شيء قبل تأكيدك']] }],
    // يُقترح الأصل: الأكثر عقوداً وحركات
    live: (frm, e) => { const k = frm.querySelector('[name=keep]'), v = frm.querySelector('[name=other]').value; if (e && e.target === k) own = 1; if (!own && v) k.value = archLinks(c, v) > archLinks(c, id) ? 'other' : 'this'; },
    onSave: v => { mergeSee(c, ...(v.keep === 'this' ? [id, v.other] : [v.other, id])); return 'wait'; } });
}
async function mergeSee(c, keep, drop) {
  if (arBusy) return; arBusy = true; const fs = formState, b = fs && $('#frm [type=submit]'), t0 = b && b.textContent, say = t => { if (fs && formState === fs) $('#ferr').textContent = t; else toast(t, 'err'); }; if (b) { b.disabled = true; b.textContent = 'جارٍ الفحص…'; }
  try {
    if (!await archSync()) return say('على هذا الجهاز تعديلات لم تصل إلى القاعدة بعد. تأكد من الاتصال ثم أعد المحاولة');
    const p = await mgRpc('merge_plan', { p_col: c, p_keep: keep, p_drop: drop }); if (formState !== fs) return;
    if (p.block) return say(p.block);
    closeForm(); mergeDlg(c, keep, drop, p);
  } catch (e) { say(archErr(e)); } finally { arBusy = false; if (b) { b.disabled = false; b.textContent = t0; } }
}
const mgRpc = async (fn, x) => { const { data, error } = await SB.rpc(fn, { p_org: SY.org, ...x }); if (error) throw error; return data; };
const mgVal = v => v == null || typeof v === 'object' ? 'من المكرر' : String(v);
// ما ينتقل: الوحدات في دمج العقار نوعان، بالرقم نفسه تُجمع في وحدة الأصل، وغيرها تنتقل كما هي
const mergeRows = (n, u) => [...(u ? [['وحدات بالرقم نفسه', u.same ? cntT(u.same, 'وحدة واحدة', 'وحدتان', 'وحدات', 'وحدة') + '، تنتقل عقودها إلى وحدة الأصل' : ''], ['وحدات أخرى', u.moved ? cntT(u.moved, 'وحدة واحدة', 'وحدتان', 'وحدات', 'وحدة') + ' تُضاف إلى الأصل' : '']] : []), ...archRows({ ...n, units: 0 }),
  ['المستندات', n.docs ? cntT(n.docs, 'مستند واحد', 'مستندان', 'مستندات', 'مستنداً') : ''], ['عقود وسندات ملغاة', n.voided ? n.voided + '، تنتقل وتبقى ملغاة' : '']].filter(r => r[1]);
function mergeDlg(c, keep, drop, p) {
  const mv = mergeRows(p.n, p.units), fill = p.fill.map(f => [f.t, mgVal(f.v)]), diff = p.diff.map(f => [f.t, mgVal(f.a) + ' (وفي المكرر: ' + mgVal(f.b) + ')']), sep = (k, t) => ({ k, type: 'sep', label: t }), inf = (k, r) => ({ k, type: 'info', rows: r });
  openForm({ title: 'معاينة الدمج', still: 1, saveText: 'تأكيد الدمج', values: {}, extra: { text: 'تبديل الأصل', fn: () => mergeSee(c, drop, keep) }, fields: [
    inf('_a', [['الأصل الذي يبقى', mgNm(c, keep)], ['المكرر الذي يُؤرشف', mgNm(c, drop)]]),
    ...(p.warn.length ? [inf('_w', p.warn.map(w => ['تنبيه', w]))] : []),
    sep('_1', 'ينتقل إلى الأصل بأرقامه كما هي'), inf('_b', mv.length ? mv : [['لا شيء', 'ليس على المكرر عقود أو حركات']]),
    ...(fill.length ? [sep('_2', 'خانات فارغة في الأصل تُكمَل من المكرر'), inf('_c', fill)] : []), ...(diff.length ? [sep('_3', 'مختلف بينهما، ويبقى ما في الأصل'), inf('_d', diff)] : []),
    sep('_4', 'لا يُحذف شيء'), inf('_e', [['الإجماليات', 'لا تزيد ولا تنقص'], ...(p.signed ? [['المستندات الموقّعة', 'يبقى نصها كما وُقّع']] : []), ...(p.staff ? [['الموظفون المحددون بالمكرر', 'يصيرون محددين بالأصل']] : []), ['التراجع', ARCH_AT]]),
    { k: 'note', label: 'ملاحظة على الدمج (اختياري)', full: 1 }],
    onSave: v => { mergeRun(c, keep, drop, p.sig, v.note); return 'wait'; } });
}
async function mergeRun(c, keep, drop, sig, note) {
  if (arBusy) return; arBusy = true; const fs = formState, b = $('#frm [type=submit]'); b.disabled = true; b.textContent = 'جارٍ الدمج…'; let again = false;
  try {
    if (!await archSync()) throw { code: 'P0001', message: 'على هذا الجهاز تعديلات لم تصل إلى القاعدة بعد. تأكد من الاتصال ثم أعد المحاولة' };
    const r = await mgRpc('merge_records', { p_col: c, p_keep: keep, p_drop: drop, p_sig: sig, p_note: note || '' });
    FLOG = null; await syPull(false, true).catch(() => {});
    if (formState === fs) closeForm(); closeDrawer(); toast('تم دمج «' + r.name + '» في «' + r.into + '». للتراجع: ' + ARCH_AT);
    const h = (c === 'props' ? 'p-' : 't-') + keep; if (location.hash === '#' + h) render(); else go(h);
  } catch (e) { const t = archErr(e); again = e && e.code === 'KT411'; if (formState === fs) $('#ferr').textContent = t; else toast(t, 'err'); } finally { arBusy = false; b.disabled = false; b.textContent = 'تأكيد الدمج'; }
  if (again && formState === fs) { closeForm(); toast('تغيّرت السجلات بعد المعاينة، وهذه معاينة جديدة', 'info'); mergeSee(c, keep, drop); }
}
async function mergeBack(c, id) {
  if (arBusy || !canForce()) return; arBusy = true; const o = S[c][id], nm = archNm(c, o);
  try {
    if (!await archSync()) return toast('على هذا الجهاز تعديلات لم تصل إلى القاعدة بعد. تأكد من الاتصال ثم أعد المحاولة', 'err');
    const p = await mgRpc('merge_undo', { p_col: c, p_drop: id }); if (p.block) return toast('لا يمكن التراجع الآن: ' + p.block, 'err');
    confirmOp({ op: 'unarch', title: 'تراجع عن دمج ' + nm, rows: [['دُمج في', p.into], ['وقت الدمج', [o.void.by, whenTxt(p.at)].filter(Boolean).join(' · ')], ...mergeRows(p.n), ['يرجع إلى ' + ARCH_C[c] + ' «' + o.name + '»', 'ما انتقل منه وقت الدمج فقط'], ['ما سُجّل على الأصل بعد الدمج', p.later ? p.later + '، يبقى على الأصل' : '']], okText: 'تراجع عن الدمج',
      onOk: async () => { try { const r = await mgRpc('merge_undo', { p_col: c, p_drop: id, p_run: true }); FLOG = null; await syPull(false, true).catch(() => {}); render(); toast('رجع ' + nm + ' سجلاً مستقلاً بعقوده وسنداته' + (r.skip ? '. و' + cntT(r.skip, 'خانة واحدة تغيّرت', 'خانتان تغيّرتا', 'خانات تغيّرت', 'خانة تغيّرت') + ' بعد الدمج فبقيت كما هي' : '')); } catch (e) { toast(archErr(e), 'err'); } } });
  } catch (e) { toast(archErr(e), 'err'); } finally { arBusy = false; }
}

/* المزامنة مع القاعدة: بيانات المنشأة في جدول records (منشأة + نوع السجل + رقمه + بياناته كما هي)، ونسخة منها في
 * هذا الجهاز للعرض الفوري وللعمل عند انقطاع الإنترنت. كل حفظ يقارن البيانات ببصمة آخر نسخة مؤكدة من القاعدة
 * (SY.snap) ويرسل الفرق وحده، فلا تحتاج أي شاشة تعديلاً: كل ما يمر عبر persist() يصل للقاعدة تلقائياً. */
const SY0 = () => ({ on: false, org: '', snap: null, busy: false, ro: false, sup: false, at: 0, t: 0, rt: 0, rn: 0, pt: 0, netMsg: false, nofit: false, dirty: false, wg: 0, pulling: false, again: false, hw: '', full: 0, miss: 0, rv: {}, own: {}, sent: {} });
let SY = SY0();
const SNK = () => LS + '-snap', SMK = () => LS + '-meta', PREK = () => LS + '-pre', RVK = () => LS + '-rev', CFK = () => LS + '-conf';
const hsh = str => { let h1 = 0xdeadbeef, h2 = 0x41c6ce57; for (let i = 0; i < str.length; i++) { const c = str.charCodeAt(i); h1 = Math.imul(h1 ^ c, 2654435761); h2 = Math.imul(h2 ^ c, 1597334677); } h1 = Math.imul(h1 ^ (h1 >>> 16), 2246822507) ^ Math.imul(h2 ^ (h2 >>> 13), 3266489909); h2 = Math.imul(h2 ^ (h2 >>> 16), 2246822507) ^ Math.imul(h1 ^ (h1 >>> 13), 3266489909); return (h2 >>> 0).toString(36) + (h1 >>> 0).toString(36) + ':' + str.length; };
/* حماية التعديل المتزامن (0.67.0، ملف القاعدة 047): كل سجل يحمل الإصدار الذي أُخذ منه تحت مفتاح مخفي BS = { c, id, rev, d }.
 * d السجل كما كان في القاعدة. النسخ بـ {...o} ينقل المفتاح إلى السجل المعدَّل، فكل نموذج يرسل إصدار اللحظة التي فُتح فيها دون أن
 * تعرف الشاشة شيئاً عنه. لا يدخل في JSON، فلا يصل إلى القاعدة ولا يغيّر البصمة. */
const BS = Symbol('base'), isDoc = c => c === 'docs';
const bsOf = (c, id, o) => { const b = o && o[BS]; return b && b.c === c && b.id === id ? b : null; };
// سجل وصل من القاعدة بإصداره
// سجل كُتب من خارج الشاشات بلا خانات اختيارية (طلب صيانة بلا تاريخ، مستند بلا مرفقات) يقبله الخادم، وكان يوقف فتح الصفحة كلها.
// تُكمَّل الخانة فارغة قبل حساب البصمة، فلا يُحسب ذلك تعديلاً ولا يُرسل
function recFix(c, d) {
  if (!d) return d;
  if (c === 'maint' && !d.date) d.date = '';
  if (c === 'docs') { ['files', 'log'].forEach(k => { if (!Array.isArray(d[k])) d[k] = []; }); if (!d.created) d.created = ''; }
  return d;
}
function srvPut(c, id, d, rev) { recFix(c, d); S[c][id] = d; SY.snap[c][id] = hsh(JSON.stringify(d)); bsMark(c, id, d, rev); }
function bsMark(c, id, d, rev) { const b = { c, id, rev: rev || 1, d }; d[BS] = b; (SY.rv[c] = SY.rv[c] || {})[id] = b; }
const srvDel = (c, id) => { delete S[c][id]; delete SY.snap[c][id]; if (SY.rv[c]) delete SY.rv[c][id]; delete SY.own[c + '|' + id]; delete SY.sent[c + '|' + id]; };
// الإصدار الذي عُدّل عليه السجل: 0 لسجل جديد، و-1 لتعديل محفوظ من إصدار أقدم للتطبيق لا يُعرف أصله.
// SY.own ما كتبه هذا الجهاز نفسه على التوالي: تعديلان متتابعان من الشاشة نفسها ليسا تعارضاً
function bsRev(o) {
  const b = bsOf(o.c, o.id, o.d) || (SY.rv[o.c] || {})[o.id], w = SY.own[o.c + '|' + o.id], r = b ? b.rev : o.id in SY.snap[o.c] ? -1 : 0;
  return w && r >= w.from && r < w.to ? w.to : r;
}
// قُبل الحفظ: السجل صار بالإصدار التالي، ومعه ما عُدّل عليه أثناء الإرسال
function bsDone(o) {
  const k = o.c + '|' + o.id, r = o.br, w = SY.own[k], cur = S[o.c][o.id], same = cur && bsRev({ c: o.c, id: o.id, d: cur }) === r, b = { c: o.c, id: o.id, rev: r + 1, d: o.d };
  if (w && w.to === r) w.to = r + 1; else SY.own[k] = { from: r, to: r + 1 };
  o.d[BS] = b; if (same) cur[BS] = b; (SY.rv[o.c] = SY.rv[o.c] || {})[o.id] = b; delete SY.sent[k];
  if (CN && CN.c === o.c && CN.id === o.id) cnDrop();
}
// الإصدارات في نسخة الجهاز: ما زاد على 1 فقط، ومع كل تعديل لم يُرسل أصله كاملاً للمقارنة
function rvSave(P) {
  const r = {}, p = {};
  COLS.forEach(c => { const src = (P || S)[c]; for (const id in src) { const b = bsOf(c, id, src[id]); if (!b) continue; if (b.d !== src[id]) p[c + '|' + id] = { rev: b.rev, d: b.d }; else if (b.rev !== 1) (r[c] = r[c] || {})[id] = b.rev; } });
  localStorage.setItem(RVK(), JSON.stringify({ r, p, s: SY.sent }));
}
function rvLoad() {
  let v = null; try { v = JSON.parse(localStorage.getItem(RVK()) || 'null'); } catch (e) {} if (!v) return;
  SY.sent = v.s || {};
  COLS.forEach(c => { for (const id in S[c]) { const o = S[c][id], p = v.p[c + '|' + id]; if (p) o[BS] = { c, id, rev: p.rev, d: p.d }; else if (SY.snap[c][id]) bsMark(c, id, o, (v.r[c] || {})[id]); } });
}
// عقار السجل: يحصر الحارس في عقاراته المخصصة على مستوى القاعدة
const recProp = (c, o) => c === 'props' ? o.id : c === 'tenants' ? null : (o.propId || (o.unitId && S.units[o.unitId] ? S.units[o.unitId].propId : null) || null);
// 0.61.0: خانات الأرقام تُحفظ أرقاماً: الفارغ لا يُكتب، والرقم المكتوب نصاً يصير رقماً. تمر على ما تغيّر وحده، فلا يُعدَّل سجل قديم من نفسه
const NUMK = { units: ['rent', 'pwd', 'pwe', 'pwk', 'area', 'rooms', 'master', 'halls', 'baths', 'front', 'height', 'levels'], leases: ['rent', 'deposit', 'prevDue', 'prevPaid'], maint: ['cost'] };
function numClean(c, o) {
  let r = o; const w = () => r === o ? (r = { ...o }) : r;
  (NUMK[c] || []).forEach(k => { const v = o[k]; if (v === '' || v === null) delete w()[k]; else if (typeof v === 'string') { const t = arNum(v).replace(/,/g, '').trim(); if (/^\d+(\.\d+)?$/.test(t)) w()[k] = +t; } });
  return r;
}
function syDiff() {
  const ops = [];
  COLS.forEach(c => { const sn = SY.snap[c] || (SY.snap[c] = {}), cur = S[c];
    for (const id in cur) { let h = hsh(JSON.stringify(cur[id])); if (sn[id] === h) continue; const d = numClean(c, cur[id]); if (d !== cur[id]) { cur[id] = d; h = hsh(JSON.stringify(d)); } if (sn[id] !== h) ops.push({ c, id, h, d }); }
    for (const id in sn) if (!(id in cur)) ops.push({ c, id, del: 1 }); });
  return ops;
}
// نسخة الجهاز (0.14.5): البيانات والبصمة وعلامة «يُكمَل من هنا» تُكتب معاً دائماً. كانت البصمة تُحفظ وحدها حين تمتلئ مساحة
// المتصفح، فيظن النظام عند الفتح أن البيانات القديمة تعديل جديد ويرسلها فوق القاعدة. إن لم تتسع المساحة لا تبقى نسخة
// كاملة، بل التعديلات التي لم تُرسل وحدها (ببصمة فارغة)، فتُنزَّل البيانات من القاعدة عند الفتح ثم تُرسل التعديلات فوقها.
function locKeep(retry) {
  if (!SY.on || !SY.snap) return;
  if (!SY.nofit || retry) try {
    localStorage.setItem(LS, JSON.stringify(S)); localStorage.setItem(SNK(), JSON.stringify(SY.snap));
    if (SY.hw) localStorage.setItem(SMK(), JSON.stringify({ hw: SY.hw, full: SY.full, v: CFG.version, ax: AX.sig })); else localStorage.removeItem(SMK());
    rvSave(); SY.nofit = false; SY.lost = false; return;
  } catch (e) {}
  const pend = syDiff().filter(o => !o.del), P = {}; COLS.forEach(c => P[c] = {}); pend.forEach(o => P[o.c][o.id] = o.d);
  try {
    [LS, SNK(), SMK(), RVK()].forEach(k => localStorage.removeItem(k));
    localStorage.setItem(SNK(), '{}'); localStorage.setItem(LS, JSON.stringify(P)); rvSave(P); SY.lost = false;
    if (!SY.nofit) toast('مساحة المتصفح ممتلئة: بياناتك محفوظة في القاعدة، لكن لا تبقى نسخة كاملة منها على هذا الجهاز عند انقطاع الإنترنت', 'info');
  } catch (e) { SY.lost = true; if (pend.length) toast('تعذّر الحفظ على هذا الجهاز: لا تغلق الصفحة حتى يصل التعديل إلى القاعدة', 'err'); }
  SY.nofit = true;
}
// 0.14.5: الرفض النهائي من القاعدة (صلاحية أو بيانات غير مقبولة) وحده يُلغي التعديل، وأي خطأ آخر مؤقت يُعاد معه الإرسال
const syPerm = e => /^(22|23|42501|P0001)/.test(String((e && e.code) || ''));
function syKick(ms) { clearTimeout(SY.t); SY.t = setTimeout(syFlush, ms || 350); }
const formOpen = () => view === 'setup' || !!formState || !!($('#drawer') && !$('#drawer').hidden) || !!($('#dlg') && $('#dlg').open);
let CF = [], CN = null; // تعارضات تنتظر اختيار المستخدم، وما كتبه يبقى ظاهراً للمقارنة
async function syFlush() {
  if (!SY.on || SY.busy) return;
  const ops = syDiff(); if (!ops.length) return true;
  if (SY.ro) { svClear(); toast(SY.sup ? 'إذن الدعم «اطلاع فقط»: لا يُحفظ أي تعديل' : SY.exp ? 'انتهت التجربة ومهلتها: الحساب للاطلاع فقط. تواصل مع الدعم للتفعيل' : 'صلاحيتك «مشاهد»: لا يُحفظ أي تعديل', 'err'); await syPull(true).catch(() => {}); return false; }
  SY.busy = true; SY.wg++; const org = SY.org, was = SY.netMsg; let ok = false, dup = [], renum = [], rej = [], later = [], last = false, nums = [], swaps = [], conf = [], held = [], park = [];
  // تعديل محفوظ من إصدار أقدم للتطبيق: تُعرف نسخته من القاعدة أولاً
  if (!SY.at && ops.some(o => !o.del && !isDoc(o.c) && bsRev(o) < 0)) { SY.busy = false; syPull(false).catch(() => { clearTimeout(SY.rt); SY.rt = setTimeout(syFlush, 15000); }); return false; }
  const row = o => ({ org_id: org, col: o.c, id: o.id, prop_id: recProp(o.c, o.d), data: o.d.noTmp ? noSend(o.d) : o.d, base_rev: o.br, wid: o.h });
  const noSend = ({ noTmp, ...d }) => ({ ...d, no: String(d.no).replace(/ \d+\/(\d{4})$/, ' ?/$1') });
  // كتابة الدفعة. السجل الذي ينتظر رقمه يأخذه من رد الخادم
  const put = async part => {
    part.forEach(o => { o.br = bsRev(o); const k = o.c + '|' + o.id; SY.sent[k] = [...(SY.sent[k] || []).filter(x => x !== o.h).slice(-4), o.h]; });
    const au = part.some(o => o.d.noTmp), q = SB.from('records').upsert(part.map(row), { onConflict: 'org_id,col,id' });
    const { data, error } = await (au ? q.select('col,id,no:data->>no') : q);
    if (SY.org === org && !error) { part.forEach(o => { if (o.d.noTmp) { const x = (data || []).find(y => y.col === o.c && y.id === o.id); if (x && x.no) { syNum(o, x.no, ops); nums.push(o); } } SY.snap[o.c][o.id] = o.h; bsDone(o); }); locKeep(); }
    return error;
  };
  // الرقم التلقائي سبقه رقم مكتوب في اللحظة نفسها: يُطلب غيره. ورقم العقد المكتوب المستعمل: يُحفظ العقد برقم تلقائي (والقائم يبقى برقمه) فلا يضيع ما كُتب
  const noDup = (o, e, k) => { if (e.code !== '23505' || k >= 5 || !/records_doc_no|رقم العقد «/.test(e.message || '')) return false; if (o.d.noTmp) return true; if (o.c !== 'leases' || o.d.bk) return false;
    swaps.push({ o, old: o.d.no, up: o.id in SY.snap.leases }); o.d = { ...o.d, no: leaseNo(), noTmp: 1 }; S.leases[o.id] = o.d; return true; };
  // 0.67.0: رفضت القاعدة لأن السجل تغيّر بعد فتحه (KT409). إن كان التغيير حفظاً من هذا الجهاز ضاع رده يُعاد الإرسال فوقه، وإلا فهو تعارض
  const mine = (o, x) => { const k = o.c + '|' + o.id; if (!x || !x.me || !x.wid || !(SY.sent[k] || []).includes(x.wid) || o.br !== x.rev - 1) return false; SY.own[k] = { from: o.br, to: x.rev }; return true; };
  const clash = (o, e) => { let x = {}; try { x = JSON.parse(e.details || '{}'); } catch (z) {} if (!mine(o, x)) { conf.push(o); return false; } return true; };
  const isConf = o => conf.includes(o) || held.includes(o) || park.includes(o);
  // 0.69.0: مطابق لسجل موجود (KT410): يبقى على هذا الجهاز مع ما ارتبط به حتى يختار المستخدم، ويُحفظ ما عداه
  const twin = o => { if (!dupLater.has(o.id)) DUQ = [...DUQ.filter(x => x.id !== o.id), { c: o.c, id: o.id }]; park.push(o); if (o.id in SY.snap[o.c]) return;
    for (let n = 0; n !== park.length;) { n = park.length; const ids = new Set(park.map(x => x.id)); ops.forEach(y => { if (!y.del && !park.includes(y) && ['tenantId', 'propId', 'unitId', 'leaseId', 'ref', 'parent', 'parentId', 'from'].some(k => ids.has(y.d[k]))) park.push(y); }); } };
  // إرسال دفعة. إن رفضت القاعدة سجلاً فيها تُقسم حتى يُعرف المرفوض وحده، ويُحفظ الباقي. يعيد false إن تغيّرت المنشأة أثناءه
  const send = async part => {
    part = part.filter(o => !isConf(o)); if (!part.length) return true;
    if (rej.length >= 30) { part.forEach(o => rej.push({ ...o, e: rej[0].e })); return true; }
    let error; for (let k = 0; ; k++) { error = await put(part); if (SY.org !== org) return false; if (!error) return true; if (part.length > 1) break; if (error.code === 'KT409') { if (k < 5 && clash(part[0], error)) continue; if (!conf.includes(part[0])) conf.push(part[0]); hold(); return true; } if (error.code === 'KT410') { twin(part[0]); return true; } if (!noDup(part[0], error, k)) break; }
    if (!/^KT4(09|10)$/.test(error.code) && !syPerm(error)) throw error;
    if (part.length === 1) { if (error.code === '23503' && !last) later.push(part[0]); else rej.push({ ...part[0], e: error }); return true; }
    const m = part.length >> 1; return await send(part.slice(0, m)) && await send(part.slice(m));
  };
  const sendAll = async a => { for (let i = 0; i < a.length; i += 150) if (!await send(a.slice(i, i + 150).filter(o => !isConf(o)))) return false; return true; };
  // عملية واحدة قد تعدّل أكثر من سجل (إلغاء حجز وسند رد، توزيع فاتورة على عقود). إن تعارض أحدها لا يُحفظ الباقي وحده
  let ties = null; const hold = () => { if (!ties) return; for (let n = -1; n !== held.length;) { n = held.length; ops.forEach(o => { if (!o.del && !isConf(o) && SY.snap[o.c][o.id] !== o.h && [...conf, ...held].some(x => ties(x, o))) held.push(o); }); } };
  // العقد الجديد المرفوض لا تُرسل سنداته الجديدة، حتى لا يبقى سند بلا عقد
  const orphan = o => !isConf(o) && o.c === 'txns' && !(o.id in SY.snap.txns) && o.d && rej.some(x => x.c === 'leases' && x.id === o.d.leaseId && !(x.id in SY.snap.leases));
  const dropOrphans = a => a.filter(o => { if (!orphan(o)) return true; if (!rej.some(x => x.c === 'txns' && x.id === o.id)) rej.push({ ...o, e: null }); return false; });
  try {
    let ups = ops.filter(o => !o.del); const dels = ops.filter(o => o.del);
    // والتعارض في عملية من عدة سجلات يُعرف قبل إرسال أي منها
    const lead = ups.filter(o => !isDoc(o.c) && bsRev(o) > 0); ties = lead.length ? tiesOf(ups) : null;
    if (ties) { const chk = lead.filter(o => ups.some(x => x !== o && ties(o, x)));
      for (const c of COLS) { const g = chk.filter(o => o.c === c); for (let i = 0; i < g.length; i += 150) { const part = g.slice(i, i + 150);
        const { data, error } = await SB.from('records').select('id,rev,wid,updated_by').eq('org_id', org).eq('col', c).in('id', part.map(o => o.id)); if (error) throw error; if (SY.org !== org) return false;
        part.forEach(o => { const r = (data || []).find(x => x.id === o.id); o.br = bsRev(o); if (r && r.rev !== o.br && !(r.rev === o.br + 1 && r.wid === o.h) && !mine(o, { rev: r.rev, wid: r.wid, me: r.updated_by === U.cur })) conf.push(o); }); } }
      hold(); }
    // 0.13.11: السند الجديد ذو المفتاح ck يُرسل وحده أولاً، فإن رفضته القاعدة (سُجّل السند نفسه من جهاز آخر) لا يُفسد بقية الحفظ.
    // 0.13.12: وكذلك السند والحجز الجديدان برقم تلقائي (ق/ص/ح رقم/سنة): القاعدة تمنع تكرار الرقم (records_doc_no)،
    // فإن سبق جهاز آخر إلى الرقم يأخذ السجل الرقم التالي ويُعاد إرساله، ويُبلَّغ المستخدم بالرقم الجديد.
    const solo = ups.filter(o => !(o.id in SY.snap[o.c]) && o.d && ((o.c === 'txns' && (o.d.ck || NO_RE.test(o.d.no || ''))) || ((o.c === 'maint' || (o.c === 'leases' && o.d.bk)) && NO_RE.test(o.d.no || ''))))
      .sort((x, y) => (x.c === 'leases' ? 0 : 1) - (y.c === 'leases' ? 0 : 1));
    // العقارات والوحدات والمستأجرون والعقود أولاً، فلا يُسجَّل سند قبل قبول عقده
    // 0.61.0: ملحق العقد الموقّع ونسخته المحدّثة يفتحان بنوده، فيُرسلان قبله
    const ls0 = new Set(ups.filter(o => o.c === 'leases' && o.id in SY.snap.leases).map(o => o.id)), open = ups.filter(o => o.c === 'docs' && ls0.has(o.d.ref) && !o.d.signed && (o.d.type === 'addendum' || o.d.prev) || o.c === 'docs' && ls0.has(o.d.ref) && o.d.next);
    if (!await sendAll(open)) return false;
    ups = ups.filter(o => !open.includes(o));
    const first = ups.filter(o => ['props', 'units', 'tenants', 'leases'].includes(o.c) && !solo.includes(o));
    // العقد الملغى قبل غيره: قد يعود عقد سابق إلى مدته في الحفظ نفسه، والقاعدة ترفض التداخل
    const lk = o => o.c !== 'leases' ? 0 : o.d.void ? 1 : 2; first.sort((a, b) => lk(a) - lk(b));
    if (!await sendAll(first)) return false;
    ups = ups.filter(o => !first.includes(o));
    for (const o of solo) for (let k = 0; ; k++) {
      if (isConf(o)) break;
      if (orphan(o)) { rej.push({ ...o, e: null }); break; }
      const error = await put([o]);
      if (SY.org !== org) return false;
      if (!error) break;
      if (error.code === 'KT409') { if (k < 5 && clash(o, error)) continue; if (!conf.includes(o)) conf.push(o); hold(); break; }
      if (noDup(o, error, k)) continue;
      if (error.code === '23503') { later.push(o); break; }
      if (error.code !== '23505') { if (!syPerm(error)) throw error; rej.push({ ...o, e: error }); break; }
      if (/records_doc_no/.test(error.message || '') && k < 2000) { syRenum(o, ups, await syNextNo(org, o)); if (SY.org !== org) return false; renum.push(o); continue; }
      dup.push(o); break;
    }
    if (dup.length) ups = await syDropDup(org, dup, ups);
    ups = dropOrphans(ups.filter(o => !(solo.includes(o) && (SY.snap[o.c][o.id] === o.h || isConf(o) || later.includes(o) || rej.some(x => x.c === o.c && x.id === o.id)))));
    // 0.61.0: القاعدة لا تقبل مستنداً «موقّعاً» من أول حفظ، فيُرسل أولاً بلا اعتماد ثم يُعتمد
    const nd = ups.filter(o => !isConf(o) && o.c === 'docs' && !(o.id in SY.snap.docs)), two = o => o.d.signed && !(o.d.demo && !(o.d.created || {}).byId);
    if (nd.some(two) && !await sendAll(nd.map(o => { if (!two(o)) return o; const { signed, snap, ...d } = o.d; return { ...o, d, h: '' }; }))) return false;
    if (!await sendAll(ups.filter(o => !isConf(o) && SY.snap[o.c][o.id] !== o.h && ![...later, ...rej].some(x => x.c === o.c && x.id === o.id)))) return false;
    // ما رُفض لأن سجلاً يرتبط به لم يصل بعد (رمز 23503) يُعاد مرة واحدة بعد وصول الباقي
    if (later.length) { last = true; const ls = later.filter(o => !isConf(o)).map(o => o.h ? o : ops.find(x => x.c === o.c && x.id === o.id) || o); if (!await sendAll(dropOrphans(ls))) return false; }
    if (conf.length && !await syConf(org, conf, held)) return false;
    if (rej.length && !await syReject(org, rej)) return false;
    for (const c of COLS) { const ids = dels.filter(o => o.c === c).map(o => o.id);
      for (let i = 0; i < ids.length; i += 150) { const part = ids.slice(i, i + 150);
        const { data, error } = await SB.from('records').delete().eq('org_id', org).eq('col', c).in('id', part).select('id');
        if (error) throw error; if (SY.org !== org) return false;
        // الحذف المرفوض لا يعطي خطأ بل لا يحذف شيئاً، فيُعد صفاً صفاً
        const got = new Set((data || []).map(r => r.id)); part.forEach(id => { if (got.has(id)) srvDel(c, id); }); locKeep();
        if (got.size < part.length) { const e = new Error('perm'); e.code = '42501'; throw e; } } }
    ok = true; SY.netMsg = false; SY.rn = 0; if (!DB_OK) { DB_OK = true; if (me()) renderBars(); }
  } catch (e) {
    if (SY.org !== org) return false;
    if (!syPerm(e)) {
      const net = !e || !e.code || /fetch|network|load failed/i.test(String(e.message || ''));
      if (net && DB_OK) { DB_OK = false; if (me()) renderBars(); }
      if (!SY.netMsg) { SY.netMsg = true; toast(net ? 'انقطع الاتصال بقاعدة البيانات: التعديلات محفوظة في هذا الجهاز وتُرسل تلقائياً عند عودة الإنترنت' : 'الخادم مشغول الآن: تعديلك محفوظ في هذا الجهاز ويُعاد إرساله تلقائياً', 'info'); }
      // مهلة الإعادة تتضاعف حتى دقيقتين وتختلف بين جهاز وآخر، حتى لا ترجع كل الأجهزة معاً على خادم مزدحم فلا يتعافى
      SY.rn = Math.min((SY.rn || 0) + 1, 4); clearTimeout(SY.rt); SY.rt = setTimeout(syFlush, Math.min(15000 * 2 ** (SY.rn - 1), 120000) * (.8 + Math.random() * .4));
      if (rej.length) await syReject(org, rej).catch(() => {});
      svDev(); locKeep(); // بصمة ما أُرسل (SY.sent) تبقى بعد إغلاق الصفحة: إن كان الحفظ وصل وضاع رده لا يُعدّ تعارضاً
    }
    else { svClear(); toast(e.code === '42501' ? 'لم يُحفظ التعديل: ليست لديك صلاحية له، أو الحساب في وضع القراءة فقط. أُعيدت البيانات كما في القاعدة' : 'تعذّر الحفظ في قاعدة البيانات، أُعيدت البيانات كما في القاعدة', 'err'); SY.busy = false; await syPull(true).catch(() => {}); cfShow(); return false; }
  } finally { SY.busy = false; }
  // ما وصل يُعلَن الآن، وما رُفض أو تعارض أو ينتظر اختياراً له رسالته
  const key = o => o.c + '|' + o.id, cf = conf.filter(o => held.length || CF.some(x => x.c === o.c && x.id === o.id));
  let say = svEnd(new Set([...rej, ...dup, ...cf, ...held, ...park].map(key)), [...nums, ...renum].filter(o => o.no0).map(o => [o.no0, o.d.no]));
  if (!say && ok && was && !SY.netMsg && !SV.q.length && !rej.length && !dup.length && !conf.length && !park.length) say = { k: 'ok', t: 'عاد الاتصال، ووصلت تعديلاتك إلى القاعدة' };
  SV.stuck = {}; if (!ok || park.length) syDiff().forEach(o => { SV.stuck[key(o)] = o.h; });
  // لا يُعلَن إلا رقم العقد، والسند يظهر رقمه في صفحته. والرقم المؤقت الذي طُبع أو عُرض دون اتصال يُعلَن إن تغيّر
  if (nums.length || swaps.length) { C = null; locKeep(); const ls = nums.filter(o => o.c === 'leases' && !swaps.some(x => x.o === o)), ch = nums.filter(o => o.off && o.off !== o.d.no);
    if (swaps.length) { say = null; toast(swaps.map(x => 'رقم العقد «' + x.old + '» مستعمل لعقد آخر، ' + (x.up ? 'فبقي العقد برقمه ' : 'فحُفظ العقد كاملاً برقم ') + x.o.d.no).join('. ') + (swaps.some(x => !x.up) ? '. يمكنك تغييره من «تعديل العقد»' : ''), 'info'); }
    else if (ch.length) { say = null; toast('عاد الاتصال، والرقم المؤقت صار نهائياً: ' + ch.slice(0, 5).map(o => o.off + ' ← ' + o.d.no).join('، ') + (ch.length > 5 ? ' وغيرها' : ''), 'info'); }
    else if (ls.length === 1) say = !say ? { k: 'ok', t: withNo('تم حفظ العقد', ls[0].d.no) } : say.t.includes(ls[0].d.no) ? say : { ...say, t: say.t + '. ' + withNo('رقم العقد', ls[0].d.no) };
    if (!formOpen()) render(); else SY.dirty = true; }
  if (renum.length) { const nn = [...new Set(renum.map(o => o.d.no.replace(' ', '\u00a0')))]; C = null; locKeep();
    if (!dup.length) { toast((say ? say.t + '. ' : '') + 'سبقك جهاز آخر إلى الرقم، فصار ' + nn.join('، ') + '. الأرقام لا تتكرر', 'info'); say = null; } if (!formOpen()) render(); }
  if (say && !rej.length && !dup.length) toast(say.t, say.k, { now: 1 });
  if (ok && isMaint() && ops.some(o => o.c === 'maint')) loadContacts();
  if (rej.length) axCheck(true);
  if (conf.length) { if (!formOpen()) render(); else SY.dirty = true; cfShow(); }
  if (rej.length && ok) setTimeout(() => syPull(false, true).catch(() => {}), 50);
  if (dup.length) { toast(dup.length > 1 ? 'لم تُسجَّل ' + dup.length + ' سندات: سُجّلت نفسها من جهاز آخر قبل قليل. حُدّثت الشاشة' : 'لم يُسجَّل السند ' + (dup[0].d.no || '') + ': هذه الدفعة سُجّلت من جهاز آخر قبل قليل، فلم يُنشأ سند ثانٍ. حُدّثت الشاشة', 'err'); await syPull(false, true).catch(() => {}); if (!formOpen()) render(); }
  else if (ok && syDiff().some(o => !park.some(x => x.c === o.c && x.id === o.id))) syKick();
  if (park.length) setTimeout(dupSync, 300);
  return ok && !rej.length && !conf.length && !park.length;
}
// أرقام المستندات التلقائية التي تمنع القاعدة تكرارها: السندات ق/ص والحجوزات ح (رقم/سنة). أرقام العقود ع تُكتب يدوياً أحياناً فلا تشملها
// الرقم التالي لسجل سبقه جهاز آخر إلى رقمه، ويُصحَّح بيان سندات الحجز الذي يذكر رقمه القديم
// 0.13.13: من لا يرى كل سندات المنشأة (الحارس) أو جهاز تأخر كثيراً يأخذ الرقم التالي من القاعدة (next_doc_no، ملف 011)،
// وإن لم تكن الدالة مطبقة بعد يتقدم الرقم واحداً واحداً كما كان
async function syNextNo(org, o) {
  if (SY.noNext) return 0; const m = /^(.+) \d+\/(\d{4})$/.exec(o.d.no);
  const { data, error } = await SB.rpc('next_doc_no', { p_org: org, p_prefix: m[1], p_year: m[2] });
  if (error) { SY.noNext = true; return 0; } return +data || 0;
}
// رقم الخادم مكان الرقم المبدئي، في السجل وفي بيان سنداته الذي يذكره. وما عُدّل أثناء الإرسال يبقى معدَّلاً
function syNum(o, no, ops) {
  o.no0 = o.no0 || o.d.no; const old = o.d.no, was = o.h, cur = S[o.c][o.id], { noTmp, ...d } = o.d; d.no = no; if (noOff()) o.off = old; o.d = d; o.h = hsh(JSON.stringify(d));
  if (cur && hsh(JSON.stringify(cur)) === was) S[o.c][o.id] = d; else if (cur && cur.noTmp) { const { noTmp: _t, ...c2 } = cur; S[o.c][o.id] = { ...c2, no }; }
  if (o.c === 'leases' && old !== no) ops.forEach(t => { if (t.c === 'txns' && t.d && t.d.leaseId === o.id && String(t.d.note || '').includes(old)) { const n = t.d.note.split(old).join(no); t.d = { ...t.d, note: n }; if (S.txns[t.id]) S.txns[t.id] = { ...S.txns[t.id], note: n }; t.h = hsh(JSON.stringify(t.d)); } });
}
function syRenum(o, ups, min = 0) {
  o.no0 = o.no0 || o.d.no;
  const m = /^(.+) (\d+)\/(\d{4})$/.exec(o.d.no), old = o.d.no, local = docNo(m[1], Object.values(S[o.c]).filter(x => x.id !== o.id && (o.c !== 'txns' || x.kind === o.d.kind) && (o.c !== 'leases' || !!x.bk === !!o.d.bk)));
  const lm = / (\d+)\/\d{4}$/.exec(local), n = Math.max(+m[2] + 1, min, lm && local.endsWith('/' + m[3]) ? +lm[1] : 0);
  o.d = { ...o.d, no: m[1] + ' ' + n + '/' + m[3] }; S[o.c][o.id] = o.d; o.h = hsh(JSON.stringify(o.d));
  if (o.c === 'leases') ups.forEach(t => { if (t.c === 'txns' && t.d && t.d.leaseId === o.id && String(t.d.note || '').includes(old)) { t.d = { ...t.d, note: t.d.note.split(old).join(o.d.no) }; S.txns[t.id] = t.d; t.h = hsh(JSON.stringify(t.d)); } });
}
// 0.64.0: رقم الهوية محفوظ في جدول محمي، وفي سجل المستأجر آخره فقط. لمن يحق له يُجلب الكامل ويوضع مكان المخفي قبل حساب البصمة
async function civFill(org, rows) {
  const t = rows.filter(r => r.data && idHid(r.data.civil)); if (!t.length || !(SY.sup || AU.org && AU.org.role === 'manager' || AX.ids)) return;
  const { data, error } = await SB.rpc('tenant_ids', { p_org: org, p_ids: t.length > 200 ? null : t.map(r => r.id) }); if (error) throw error;
  t.forEach(r => { if (data && data[r.id]) r.data.civil = data[r.id]; });
}
// ما رفضته القاعدة نهائياً يرجع وحده كما فيها (والجديد يُحذف من هذا الجهاز)، وبقية التعديلات محفوظة
const COL1 = { props: 'العقار', units: 'الوحدة', tenants: 'المستأجر', leases: 'العقد', txns: 'السند', maint: 'طلب الصيانة', docs: 'المستند' };
async function syReject(org, rej) {
  const chg = new Set();
  for (const c of COLS) { const ids = rej.filter(o => o.c === c).map(o => o.id);
    for (let i = 0; i < ids.length; i += 150) { const part = ids.slice(i, i + 150);
      const { data, error } = await SB.from('records').select('id,data,rev').eq('org_id', org).eq('col', c).in('id', part);
      if (error) throw error; if (c === 'tenants') await civFill(org, data || []); if (SY.org !== org) return false;
      const got = {}; (data || []).forEach(r => got[r.id] = r); rej.forEach(o => { if (o.c === c && got[o.id] && o.br !== got[o.id].rev) chg.add(c + '|' + o.id); });
      part.forEach(id => { if (got[id]) srvPut(c, id, got[id].data, got[id].rev); else { srvDel(c, id); if (qc.rcpt === id) { qc.rcpt = ''; qc.fresh = false; } } }); } }
  C = null; rej.forEach(o => { if (o.c === 'leases' && o.d && o.d.from && !S.leases[o.id]) swBack(o.d.from, o.id); }); locKeep();
  const o = rej.find(x => x.e) || rej[0], e = o.e || {}, nm = (COL1[o.c] + ' ' + ((o.d && ((!o.d.noTmp && o.d.no) || o.d.name || o.d.title)) || '')).trim(), fm = SV.q.find(m => m.form && m.org === org && rej.some(x => m.ks.has(x.c + '|' + x.id)) && ![...m.ks].some(k => chg.has(k))), more = rej.length > 1 ? ' (ومعه ' + (rej.length - 1) + ' سجل مرتبط أو مرفوض)' : '';
  toast('لم يُحفظ ' + nm + more + ': ' + (/[\u0600-\u06FF]/.test(e.message || '') ? e.message : e.code === '23P01' ? 'الوحدة عليها عقد أو حجز آخر في هذه المدة سُجّل من جهاز آخر' : /receipt/.test(e.message || '') ? 'السند بعد يوم تسجيله لا يعدّله أو يلغيه إلا المدير' : e.code === '42501' ? 'ليست لديك صلاحية له، أو الحساب في وضع القراءة فقط' : 'رفضته قاعدة البيانات'), 'err', fm ? { act: svBack(fm.form) } : {});
  if (!formOpen()) render(); else SY.dirty = true;
  return true;
}
/* تعارض التعديل (0.67.0): السجل تغيّر في القاعدة بعد أن فُتح هنا. ترجع أحدث نسخة، وما كتبه المستخدم يُحفظ في CF حتى يختار، ولو أُغلقت الصفحة */
const cfCanon = v => Array.isArray(v) ? v.map(cfCanon) : v && typeof v === 'object' ? Object.fromEntries(Object.keys(v).sort().filter(k => !cfNil(v[k])).map(k => [k, cfCanon(v[k])])) : typeof v === 'number' ? String(v) : v;
const cfNil = v => v == null || v === '' || v === false || (typeof v === 'object' && !Object.keys(v).length);
const cfSame = (a, b) => cfNil(a) ? cfNil(b) : !cfNil(b) && JSON.stringify(cfCanon(a)) === JSON.stringify(cfCanon(b));
const CF_SKIP = ['id', 'created', 'oddOk', 'landOk', 'noTmp', 'by', 'byId', 'at', 'ck', 'demo'], CF_AUTO = ['printed', 'for', 'vat', 'photo', 'photoPath'];
const cfKeys = e => [...new Set([...Object.keys(e.mine), ...Object.keys(e.srv || {}), ...Object.keys(e.base || {})])].filter(k => !CF_SKIP.includes(k));
// ما غيّره المستخدم: مقابل النسخة التي فتحها، أو مقابل الحالية إن لم تُعرف
const cfMine = e => cfKeys(e).filter(k => !cfSame(e.mine[k], (e.base || e.srv || {})[k]) && !cfSame(e.mine[k], (e.srv || {})[k]));
const cfName = (c, d) => { const w = { leases: () => [d.noTmp ? '' : d.no, (S.tenants[d.tenantId] || {}).name], units: () => [d.no, (S.props[d.propId] || {}).name], maint: () => [d.no, d.title], txns: () => [d.noTmp ? '' : d.no] }[c]; return (w ? w() : [d.name || d.title || d.no]).filter(Boolean).join(' · '); };
// سجلات العملية الواحدة: يجمعها معرّف جديد أو وقت تسجيل جديد لم يكن في أي منها، وملحق العقد الموقّع مع عقده
function tiesOf(ups) {
  if (ups.length < 2 || ups.length > 200) return null;
  const re = /"([0-9a-f]{8}-[0-9a-f-]{27}|\d{4}-\d\d-\d\dT[\d:.]+Z)"/g, all = d => new Set([...JSON.stringify(d || {}).matchAll(re)].map(m => m[1])), tk = new Map();
  ups.forEach(o => { const b = bsOf(o.c, o.id, o.d), old = all(b && b.d), t = all(o.d); if (!(o.id in SY.snap[o.c])) t.add(o.id); tk.set(o, [...t].filter(x => !old.has(x) && x !== U.cur && !COLS.some(c => x in SY.snap[c]))); });
  const add = (a, b) => a.c === 'leases' && b.c === 'docs' && b.d.type === 'addendum' && b.d.ref === a.id && !(b.id in SY.snap.docs);
  return (a, b) => add(a, b) || add(b, a) || (tk.get(a) || []).some(x => (tk.get(b) || []).includes(x));
}
async function syConf(org, conf, held) {
  const out = [], srv = {}, all = [...conf, ...held];
  for (const c of COLS) { const ids = all.filter(o => o.c === c).map(o => o.id);
    for (let i = 0; i < ids.length; i += 150) { const part = ids.slice(i, i + 150), ask = conf.some(o => o.c === c && part.includes(o.id));
      const [a, b] = await Promise.all([SB.from('records').select('id,data,rev').eq('org_id', org).eq('col', c).in('id', part), ask ? SB.rpc('rec_conflict_info', { p_org: org, p_col: c, p_ids: part }) : { data: null }]);
      if (a.error) throw a.error; if (c === 'tenants') await civFill(org, a.data || []); if (SY.org !== org) return false;
      const inf = b.data || {}; (a.data || []).forEach(r => srv[c + '|' + r.id] = { ...r, ...((inf.rows || {})[r.id] || {}), ti: inf.titles || {} }); if (ask) srv[c] = inf.titles || {}; } }
  const lab = o => (COL1[o.c] + ' ' + cfName(o.c, o.d)).trim(), also = held.slice(0, 6).map(lab), more = held.length - also.length; if (more > 0) also.push('و' + more + ' غيرها');
  conf.forEach(o => { const r = srv[o.c + '|' + o.id], b = bsOf(o.c, o.id, o.d), { noTmp, ...m } = o.d;
    const e = { c: o.c, id: o.id, by: r ? r.by || '' : '', me: r ? !!r.me : false, at: r ? r.at || '' : '', gone: !r, base: b && b.d ? { ...b.d } : null, mine: m, srv: r ? r.data : null, ti: srv[o.c] || {}, also };
    // لا يُسأل المستخدم حين لا يختلف ما كتبه عن الموجود، أو كان التعديل من النظام نفسه (تسجيل الطباعة)
    if (!e.gone && !held.length) { const k = cfMine(e); if (!k.length || k.every(x => CF_AUTO.includes(x))) return; }
    out.push(e); });
  all.forEach(o => { const r = srv[o.c + '|' + o.id]; if (r) srvPut(o.c, o.id, r.data, r.rev); else { srvDel(o.c, o.id); if (qc.rcpt === o.id) { qc.rcpt = ''; qc.fresh = false; } } });
  CF = [...CF.filter(x => !out.some(y => y.c === x.c && y.id === x.id)), ...out]; C = null; locKeep(); cfSave();
  return true;
}
function cfSave() { try { if (CF.length) localStorage.setItem(CFK(), JSON.stringify(CF)); else localStorage.removeItem(CFK()); } catch (e) {} }
// قيمة الخانة كما يفهمها المستخدم
function cfVal(e, k, v, path = k) {
  if (cfNil(v)) return 'فارغ'; const t = e.ti || {};
  if (Array.isArray(v)) return v.map(x => x && typeof x === 'object' ? [x.name || x.desc || x.loc || x.stage || '', x.amount ?? x.a ?? x.n ?? '', x.date || x.from ? dmy(x.date || x.from) : '', x.void ? 'ملغي' : ''].filter(y => y !== '').join(' ') : String(x)).join('، ') || v.length + ' سطر';
  if (typeof v === 'object') { if (k === 'void') return (v.arch ? 'مؤرشف' : 'ملغي') + (v.reason && v.reason !== 'أرشفة' ? ': ' + v.reason : '');
    return Object.keys(v).filter(x => !['by', 'byId', 'at', 'id', 'log', 'ref', 'sw'].includes(x) && !cfNil(v[x])).map(x => { const w = t[path + '.' + x]; return (w ? w + ': ' : '') + cfVal(e, x, v[x], path + '.' + x); }).join('، ') || 'مسجّل'; }
  if (v === true || (v === 1 && !/^(rent|cost|amount|deposit|n|floor)$/.test(k))) return 'نعم'; const s = String(v);
  const ref = { propId: x => (S.props[x] || {}).name, unitId: x => S.units[x] && unitLabel(S.units[x]), parentId: x => S.units[x] && unitLabel(S.units[x]), link: x => S.units[x] && unitLabel(S.units[x]), tenantId: x => (S.tenants[x] || {}).name, leaseId: x => (S.leases[x] || {}).no, txnId: x => (S.txns[x] || {}).no,
    bld: x => (((S.props[(e.mine || {}).propId] || {}).blds || []).find(b => b.id === x) || {}).name, per: x => (PER[x] || SHORT[x] && { t: x === 'd' ? 'يومي' : 'أسبوعي' } || {}).t, ptype: x => (PTYPES[x] || {}).t, status: x => (MST[x] || [])[1] }[k]; if (ref) return ref(s) || 'سجل آخر';
  const en = { in: 'قبض', out: 'صرف', owner: 'المالك', tenant: 'المستأجر', office: 'المكتب', prev: 'الإدارة السابقة', assigned: 'مخصص', rent: 'للإيجار', equal: 'بالتساوي', pct: 'بالنسب' }; if (en[s] && k !== 'name') return en[s];
  if (/^\d{4}-\d\d-\d\dT/.test(s)) return dtTxt(s); if (/^\d{4}-\d\d-\d\d$/.test(s)) return dmy(s);
  return typeof v === 'number' && /^(rent|pwd|pwe|pwk|deposit|prevDue|prevPaid|cost|amount)$/.test(k) ? kdc(v) : s;
}
// قائمة فيها أسطر لها معرّف (مستحقات، خصم): يُعرض ما اختلف منها فقط
function cfCell(e, k, v) { const b = (e.base || {})[k]; if (Array.isArray(v) && Array.isArray(b) && b.length && v.some(x => x && x.id)) { const n = v.filter(x => !b.some(y => y.id === x.id && cfSame(x, y))); return n.length ? 'أُضيف أو عُدّل: ' + cfVal(e, k, n) : v.length + ' سطر بلا تغيير'; } return cfVal(e, k, v); }
const cfRows = e => { const mk = cfMine(e), sk = e.srv && e.base ? cfKeys(e).filter(k => !cfSame(e.srv[k], e.base[k])) : [];
  // ما يضيفه النموذج من قيم أصلية عند أول حفظ لا يُعرض للمقارنة
  return cfKeys(e).filter(k => mk.includes(k) || sk.includes(k) && !(cfNil(e.base[k]) && ['costs', 'bkc', 'cat', 'num', 'sharedParking'].includes(k))).sort((a, b) => mk.includes(b) - mk.includes(a)).map(k => ({ t: (e.ti || {})[k] || (k === 'void' ? 'الأرشفة أو الإلغاء' : 'خانة أخرى'), k, m: mk.includes(k), s: sk.includes(k), cur: e.srv ? cfCell(e, k, e.srv[k]) : '-', me: cfCell(e, k, e.mine[k]) })); };
const cfWho = e => e.me ? 'حسابك من جهاز أو صفحة أخرى' : e.by || 'موظف آخر';
function cfShow() {
  if (!CF.length || !SY.on || !me() || view === 'login' || formState || $('#xdlg').open || $('#cdlg').open || $('#ddlg').open || $('#idlg').open || $('#ldlg').open || $('#dlg').open) return;
  const e = CF[0], nm = COL1[e.c], rows = cfRows(e), v = !e.gone && e.srv.void && !(e.base && e.base.void);
  $('#toast').style.display = 'none';
  $('#xbox').innerHTML = `<div class="cf-h c-vac"><b>${e.gone ? 'لم يعد السجل موجوداً' : v ? 'أُلغي السجل أو أُرشف قبل أن تحفظ' : 'سبقك تعديل آخر على ' + nm}${CF.length > 1 ? ' (1 من ' + CF.length + ')' : ''}</b><span>لم يُحفظ تعديلك حتى لا يُمسح ${e.gone ? 'شيء' : 'التعديل الآخر'}.</span></div>
  <div class="xb"><dl class="cf-rows"><div><dt>السجل</dt><dd>${esc((nm + ' ' + cfName(e.c, e.srv || e.mine)).trim())}</dd></div>${e.gone ? '' : `<div><dt>آخر تعديل من</dt><dd>${esc(cfWho(e))}</dd></div><div><dt>الوقت</dt><dd>${esc(dtTxt(e.at))}</dd></div>`}${e.also.length ? `<div><dt>لم يُحفظ معه</dt><dd>${esc(e.also.join('، '))}</dd></div>` : ''}</dl>
  ${rows.length ? `<table class="xt"><thead><tr><th>الخانة</th><th>النسخة الحالية</th><th>ما كتبته أنت</th></tr></thead><tbody>${rows.map(r => `<tr><td>${esc(r.t)}</td><td class="${r.s ? 'x-s' : ''}">${esc(r.cur)}</td><td class="${r.m ? 'x-m' : ''}">${r.m ? esc(r.me) : 'لم تغيّره'}</td></tr>`).join('')}</tbody></table>` : ''}</div>
  <div class="cf-acts">${e.gone ? '' : '<button type="button" class="btn" data-xact="load">تحميل أحدث نسخة</button>'}<button type="button" class="btn alt" data-xact="drop">${e.gone ? 'إغلاق' : 'إلغاء تعديلي'}</button></div>`;
  $('#xdlg').showModal(); const b = $('#xbox [data-xact]'); if (b) b.focus();
}
$('#xdlg').addEventListener('cancel', e => e.preventDefault()); // لا تُغلق إلا باختيار
$('#xdlg').addEventListener('click', ev => { const a = ev.target.closest('[data-xact]'); if (!a) return; const e = CF.shift(); cfSave(); $('#xdlg').close(); if (!e) return;
  if (a.dataset.xact === 'load') cfOpen(e); else { toast('أُلغي تعديلك، والسجل على أحدث نسخة', 'info'); SY.dirty = false; render(); setTimeout(cfShow, 400); } });
// أحدث نسخة مفتوحة للتعديل، وفوقها ما كتبه المستخدم. وما لا نموذج له (مستحق، إخلاء، إلغاء) تُفتح بطاقة سجله
const CF_VIEW = ['void', 'extras', 'ho', 'fin', 'finLog', 'adj', 'evicted', 'moved', 'movedLog', 'got', 'split', 'unsplit', 'retired', 'dispute', 'disputes', 'util', 'blds', 'sharedParking', 'num', 'charge', 'printed', 'nodet', 'lift', 'photo', 'photoPath', 'photoAt'];
function cfOpen(e) {
  const o = S[e.c][e.id]; if (!o) { render(); return; } closeDrawer(); SY.dirty = false;
  CN = { c: e.c, id: e.id, nm: (COL1[e.c] + ' ' + cfName(e.c, o)).trim(), rows: cfRows(e).filter(r => r.m), also: e.also };
  const form = !o.void && !cfMine(e).some(k => CF_VIEW.includes(k)) && !(e.c === 'leases' && (e.mine.bk || {}).cancel), show = { props: () => go('p-' + e.id), units: () => { render(); unitDrawer(e.id); }, tenants: () => go('t-' + e.id), txns: () => { render(); showReceipt(e.id); }, maint: () => render(), leases: () => { render(); if (isBk(o)) bookingDrawer(e.id); else unitDrawer(o.unitId); } }[e.c];
  if (form) { render(); CN.open = 1; ({ props: editProp, units: editUnit, tenants: editTenant, leases: editLease, txns: txnInfo, maint: editMaint })[e.c](e.id); CN.open = 0; }
  if (!formState) { show(); CN.at = 1; setTimeout(cnPut, 60); setTimeout(cnPut, 500); }
}
const cnHtml = () => `<div class="cn-box f-full" role="note"><b>ما كتبته ولم يُحفظ${CN.also.length ? '، ومعه: ' + esc(CN.also.join('، ')) : ''}</b>${CN.rows.map(r => `<span>${esc(r.t)}: <b>${esc(r.me)}</b> <i>(الآن: ${esc(r.cur)})</i></span>`).join('')}<button type="button" class="btn alt sm" data-act="cnHide" data-fact="cnhide">إخفاء</button></div>`;
// في غير النماذج: أعلى البطاقة المفتوحة أو الصفحة، حتى يُخفى أو يُحفظ السجل
function cnPut() { document.querySelectorAll('#main>.cn-box,#drawer>.cn-box').forEach(x => x.remove()); if (!CN || !CN.at || formState) return; if (CN.hash == null) setTimeout(() => { if (CN) CN.hash = location.hash; }, 400); else if (CN.hash !== location.hash) return;
  const d = $('#drawer'), t = d && !d.hidden ? d : $('#main'), h = t === d && d.querySelector('.dh'); if (h) h.insertAdjacentHTML('afterend', cnHtml()); else t.insertAdjacentHTML('afterbegin', cnHtml()); }
const cnDrop = () => { CN = null; document.querySelectorAll('.cn-box').forEach(x => x.remove()); };
// السند المرفوض لتكراره: يُحذف من هذا الجهاز، وما عُدّل معه ويشير إليه (مثل طلب الصيانة) يرجع كما في القاعدة
async function syDropDup(org, dup, ups) {
  const ids = dup.map(o => o.id), rel = ups.filter(o => !ids.includes(o.id) && ids.some(i => JSON.stringify(o.d).includes(i)));
  dup.forEach(o => { srvDel('txns', o.id); if (qc.rcpt === o.id) { qc.rcpt = ''; qc.fresh = false; if (o.d.leaseId && S.leases[o.d.leaseId] && !o.d.ck.startsWith('out:')) qc.sel = o.d.leaseId; } });
  for (const c of COLS) { const ri = rel.filter(o => o.c === c).map(o => o.id); if (!ri.length) continue;
    const { data, error } = await SB.from('records').select('id,data,rev').eq('org_id', org).eq('col', c).in('id', ri); if (error) throw error; if (c === 'tenants') await civFill(org, data || []);
    const got = {}; (data || []).forEach(r => got[r.id] = r);
    ri.forEach(id => { if (got[id]) srvPut(c, id, got[id].data, got[id].rev); else srvDel(c, id); }); }
  C = null; locKeep();
  return ups.filter(o => !ids.includes(o.id) && !rel.includes(o));
}
// تحميل بيانات المنشأة من القاعدة. التعديلات التي لم تُرسل بعد تبقى فوقها وتُرسل (إلا مع discard).
// 0.12.1: إذا أُرسل حفظ إلى القاعدة أثناء التحميل فالنسخة المحمَّلة قد تكون أقدم منه، فلا تُطبَّق ويُعاد التحميل
// (كان العقار الجديد يختفي من الشاشة حتى التحديث التالي). والتحديث الدوري يجلب ما تغيّر فقط (inc)،
// 0.14.3: الفتح من النسخة المحفوظة يجلب ما تغيّر فقط أيضاً. لا يوجد حذف نهائي للبيانات الحقيقية (012)، فلا
// تنزيل كامل دوري: بعد كل تحديث تُقارن أعداد السجلات (syCount)، ولا يُعاد التنزيل كاملاً إلا عند الاختلاف أو مرة في اليوم.
const SY_FULL = 864e5, SY_LAG = 60000, tms = v => Date.parse(String(v).replace(/(\.\d{3})\d+/, '$1')) || 0;
// 0.13.15: الدفعة الأولى وحدها ثم 4 دفعات معاً، لكل دفعة مهلة وإعادتان (كان المتصفح البطيء يقف على «جارٍ التحميل»)
const PG = 1000, PG_PAR = 4, PG_WAIT = 45000;
async function syPage(make, from) {
  for (let k = 0; ; k++) {
    const ac = new AbortController(), t = setTimeout(() => ac.abort(), PG_WAIT);
    try { const { data, error } = await make().range(from, from + PG - 1).abortSignal(ac.signal); if (error) throw error; return data; }
    catch (e) { if (k >= 2) throw e; await new Promise(r => setTimeout(r, 1000 * (k + 1))); }
    finally { clearTimeout(t); }
  }
}
const syProgTxt = () => SY.got ? 'تم تحميل ' + SY.got + ' سجل…' : 'جارٍ الاتصال بقاعدة البيانات…';
const syShow = () => { if (!SY.at && me() && view !== 'login' && !formOpen()) render(); };
async function syPull(discard, inc, tries = 0) {
  if (!SY.on) return false;
  if (SY.pulling) { SY.again = discard ? 'd' : SY.again || true; return false; }
  if (inc && (!SY.hw || Date.now() - SY.full > SY_FULL)) inc = false;
  const org = SY.org, g0 = SY.wg, rows = [];
  SY.pulling = true; SY.again = false; SY.got = 0;
  if (SY.fail) { SY.fail = false; syShow(); }
  try {
    const since = inc ? new Date(tms(SY.hw) - SY_LAG).toISOString() : '';
    const make = () => { const q = SB.from('records').select('col,id,data,rev,updated_at').eq('org_id', org); return inc ? q.gte('updated_at', since).order('updated_at').order('col').order('id') : q.order('col').order('id'); };
    const page = from => syPage(make, from).then(d => { if (SY.org === org) { SY.got += d.length; const e = $('#syProg'); if (e) e.textContent = syProgTxt(); } return d; });
    const first = await page(0); rows.push(...first);
    if (first.length === PG) for (let from = PG; ; from += PG * PG_PAR) {
      const parts = await Promise.all(Array.from({ length: PG_PAR }, (_, i) => page(from + i * PG)));
      parts.forEach(d => rows.push(...d));
      if (parts.some(d => d.length < PG)) break;
    }
    await civFill(org, rows.filter(r => r.col === 'tenants'));
    rows.forEach(r => recFix(r.col, r.data));
  } catch (e) {
    if (SY.org === org && !SY.at) { SY.fail = true; syShow(); }
    throw e;
  } finally { SY.pulling = false; }
  if (SY.org !== org || !SY.on) return false;
  // حفظ أُرسل أثناء التحميل (أو ما زال يُرسل): النسخة المحمَّلة لا تُطبَّق، ويُعاد التحميل بعد انتهائه
  if (SY.wg !== g0 || SY.busy) {
    if (tries < 3) { clearTimeout(SY.pt); SY.pt = setTimeout(() => syPull(discard, inc, tries + 1).catch(() => {}), SY.busy ? 800 : 50); }
    return false;
  }
  const pend = discard ? [] : syDiff(), pk = new Set(pend.map(o => o.c + '|' + o.id));
  let hw = SY.hw || '';
  rows.forEach(r => { if (r.updated_at && (!hw || tms(r.updated_at) > tms(hw))) hw = r.updated_at; });
  // تعديل محفوظ من إصدار أقدم للتطبيق: إن بقي السجل في القاعدة كما كان حين عُدّل فأصله هو الحالي، وإلا يُعرض تعارضاً
  if (pend.length) { const rm = new Map(rows.map(r => [r.col + '|' + r.id, r])); pend.forEach(o => { if (o.del || isDoc(o.c) || bsOf(o.c, o.id, o.d) || (SY.rv[o.c] || {})[o.id] || !(o.id in SY.snap[o.c])) return; const r = rm.get(o.c + '|' + o.id), same = r && SY.snap[o.c][o.id] === hsh(JSON.stringify(r.data)); o.d[BS] = { c: o.c, id: o.id, rev: same ? r.rev : -1, d: same ? r.data : null }; }); }
  const before = SY.at ? JSON.stringify(S) : '';
  if (inc) {
    // ما تغيّر فقط: يُدمج فوق البيانات الحالية، والسجل المعدَّل هنا ولم يُرسل بعد يبقى كما هو
    rows.forEach(r => { if (!S[r.col] || pk.has(r.col + '|' + r.id)) return; srvPut(r.col, r.id, r.data, r.rev); });
  } else {
    const N = {}, sn = {}; SY.rv = {};
    COLS.forEach(c => { N[c] = {}; sn[c] = {}; });
    rows.forEach(r => { if (N[r.col]) { N[r.col][r.id] = r.data; sn[r.col][r.id] = hsh(JSON.stringify(r.data)); bsMark(r.col, r.id, r.data, r.rev); } });
    pend.forEach(o => { if (o.del) delete N[o.c][o.id]; else N[o.c][o.id] = o.d; });
    COLS.forEach(c => S[c] = N[c]); SY.snap = sn; SY.full = Date.now();
  }
  SY.hw = hw; SY.at = Date.now(); C = null; locKeep(true);
  if (inc) { syCount().catch(() => {}); axCheck(); }
  if (!DB_OK) { DB_OK = true; if (me()) renderBars(); }
  if (JSON.stringify(S) !== before) { if (formOpen()) SY.dirty = true; else if (me() && view !== 'login') render(); }
  if (pend.length) syKick();
  if (SY.again) { const d = SY.again === 'd'; SY.again = false; setTimeout(() => syPull(d, !d).catch(() => {}), 50); }
  return true;
}
// هل سقط سجل أو فات؟ عدد القاعدة مقابل عدد النسخة. النقص (حُذف من جهاز آخر) يعيد التنزيل فوراً،
// والزيادة قد تكون سجلاً أُضيف الآن فيجلبه التحديث التالي، ولا يعاد التنزيل إلا إن تكررت مرتين.
async function syCount() {
  const org = SY.org, g0 = SY.wg;
  const { count, error } = await SB.from('records').select('id', { count: 'exact', head: true }).eq('org_id', org);
  if (error || count == null || SY.org !== org || !SY.on || SY.wg !== g0 || SY.busy) return;
  const n = COLS.reduce((a, c) => a + Object.keys(SY.snap[c] || {}).length, 0);
  SY.miss = count > n ? SY.miss + 1 : 0;
  if (count < n || SY.miss >= 2) { SY.miss = 0; SY.full = 0; setTimeout(() => syPull(false, true).catch(() => {}), 50); }
}
// بدء المزامنة لمنشأة: البيانات المحفوظة في المتصفح قبل النقل لا تختلط بالقاعدة، بل تُحفظ جانباً حتى يرفعها المدير بزر
async function syStart(o, opt = {}) {
  clearTimeout(SY.t); clearTimeout(SY.rt); clearTimeout(SY.pt);
  SY = { ...SY0(), org: o.id, ro: !!opt.ro, sup: !!opt.sup, exp: !!opt.exp };
  try { SY.snap = JSON.parse(localStorage.getItem(SNK()) || 'null'); } catch (e) {}
  if (!SY.snap) {
    if (!opt.sup && COLS.some(c => Object.keys(S[c]).length)) { try { if (!localStorage.getItem(PREK())) localStorage.setItem(PREK(), JSON.stringify(S)); } catch (e) {} }
    COLS.forEach(c => S[c] = {}); SY.snap = {}; C = null;
  }
  COLS.forEach(c => SY.snap[c] = SY.snap[c] || {});
  SY.on = true; rvLoad(); CF = []; CN = null; try { CF = JSON.parse(localStorage.getItem(CFK()) || '[]') || []; } catch (e) {}
  if (CF.length) setTimeout(cfShow, 1500);
  let m = null; try { m = JSON.parse(localStorage.getItem(SMK()) || 'null'); } catch (e) {}
  // 0.64.0: تغيّر الدور أو النطاق أو ما مُنح منذ آخر فتح: لا يبقى على الجهاز إلا ما لم يُرسل، ثم يُنزَّل ما يحق له الآن
  if (m && (m.ax || '') !== AX.sig) { const p = syDiff().filter(o => !o.del); COLS.forEach(c => { S[c] = {}; SY.snap[c] = {}; }); p.forEach(o => { S[o.c][o.id] = o.d; }); SY.rv = {}; C = null; m = null; }
  const inc = !!(m && m.v === CFG.version && m.hw && Object.keys(S.props).length) && opt.role !== 'maint';
  if (inc) { SY.hw = m.hw; SY.full = m.full || 0; }
  try { await syPull(false, inc); return true; } catch (e) { if (DB_OK) { DB_OK = false; if (me()) renderBars(); } toast(COLS.some(c => Object.keys(S[c]).length) ? 'تعذّر تحميل البيانات من القاعدة، تُعرض آخر نسخة على هذا الجهاز' : 'تعذّر تحميل البيانات من القاعدة', 'info'); return false; }
}
// 0.14.5: نسخة الجهاز لكل مستخدم وحده (المنشأة + المستخدم)، وتُحذف عند الخروج. لا يبقى منها إلا ما فيه تعديل لم يُرسل، ويُرسل عند دخول صاحبه
const UUIDS = '[0-9a-f]{8}-[0-9a-f-]{27}', locKeys = pre => Object.keys(localStorage).filter(k => k === pre || k.startsWith(pre + '-'));
function locPend(pre) {
  try { if (localStorage.getItem(pre + '-conf')) return true; const d = JSON.parse(localStorage.getItem(pre) || 'null'), sn = JSON.parse(localStorage.getItem(pre + '-snap') || 'null'); if (!d) return false; if (!sn) return COLS.some(c => Object.keys(d[c] || {}).length);
    return COLS.some(c => Object.entries(d[c] || {}).some(([id, o]) => (sn[c] || {})[id] !== hsh(JSON.stringify(o)))); } catch (e) { return false; }
}
function locWipe(uid) {
  let left = false;
  try { const pres = new Set(); Object.keys(localStorage).forEach(k => { const m = new RegExp('^' + LS0 + '-(' + UUIDS + ')-(' + UUIDS + ')(-|$)').exec(k); if (m && m[2] === uid) pres.add(LS0 + '-' + m[1] + '-' + m[2]); });
    pres.forEach(p => { if (locPend(p)) { left = true; return; } locKeys(p).forEach(k => { if (k !== p + '-pre') localStorage.removeItem(k); }); }); } catch (e) {}
  return left;
}
// النسخة المحفوظة قبل 0.14.5 (باسم المنشأة وحدها) تنتقل مرة واحدة إلى المستخدم الذي فتحها
function locAdopt(org, uid) {
  try { const old = LS0 + '-' + org, own = new RegExp('^' + old + '-' + UUIDS + '(-|$)');
    locKeys(old).filter(k => !own.test(k)).forEach(k => { const v = localStorage.getItem(k), n = old + '-' + uid + k.slice(old.length); localStorage.removeItem(k); if (localStorage.getItem(n) == null) try { localStorage.setItem(n, v); } catch (e) { try { localStorage.setItem(k, v); } catch (x) {} } }); } catch (e) {}
}
// قبل الخروج: يُنتظر إرسال ما لم يُرسل (حتى 6 ثوانٍ)
async function syDrain() {
  if (!SY.on || SY.ro) return; const end = Date.now() + 6000; clearTimeout(SY.t);
  while (SY.on && Date.now() < end && (SY.busy || syDiff().length)) {
    if (!SY.busy && await Promise.race([syFlush(), new Promise(r => setTimeout(() => r(null), Math.max(0, end - Date.now())))]) !== true && !SY.busy) break;
    await new Promise(r => setTimeout(r, 100));
  }
}
function syStop() { svClear(); clearTimeout(SY.t); clearTimeout(SY.rt); clearTimeout(SY.pt); SY = SY0(); CF = []; DUQ = []; if (DU) dupEnd(null); if (landDone) landEnd(false); cnDrop(); if ($('#xdlg').open) $('#xdlg').close(); }
// تحديث تلقائي عند الرجوع للصفحة وكل دقيقة: يرى كل جهاز ما سجله الآخرون
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible' && SY.on && !SY.busy && Date.now() - SY.at > 20000) syPull(false, true).catch(() => {}); });
setInterval(() => { if (SY.on && !SY.busy && document.visibilityState === 'visible' && !formOpen() && Date.now() - SY.at > 60000) { netSilent = true; syPull(false, true).catch(() => {}).finally(() => { netSilent = false; }); } if (SY.dirty && !formOpen()) { SY.dirty = false; render(); } }, 15000);
// بيانات المتصفح قبل النقل (الإصدارات حتى 0.9.x): عددها ورفعها
const preData = () => { if (!SY.on || SY.sup) return null; try { return JSON.parse(localStorage.getItem(PREK()) || 'null'); } catch (e) { return null; } };
const preCount = d => d ? COLS.reduce((n, c) => n + Object.keys(d[c] || {}).length, 0) : 0;
function dlJson(obj, name) { const blob = new Blob([JSON.stringify(obj, null, 1)], { type: 'application/json' }); const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = name; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 2000); }
function preBox() {
  const d = preData(), n = preCount(d); if (!n || !isOwner()) return '';
  const k = c => Object.keys(d[c] || {}).length;
  return `<section class="card pad pre-box"><div class="pre-row"><div><b>بيانات محفوظة في هذا المتصفح لم تُرفع إلى قاعدة البيانات</b><span class="itip" role="button" tabindex="0" aria-label="شرح" data-tip="قبل الإصدار 0.10.0 كانت البيانات تُحفظ في المتصفح وحده. ارفعها لتظهر من أي جهاز. ينزّل النظام نسخة احتياطية منها أولاً، ثم يضيف ما ليس في القاعدة دون أن يغيّر ما فيها.">ⓘ</span><small>العقارات ${k('props')} · الوحدات ${k('units')} · المستأجرون ${k('tenants')} · العقود ${k('leases')} · الحركات ${k('txns')} · الصيانة ${k('maint')}</small></div>
    <div class="acts"><button class="btn gold" data-act="preUp">رفع إلى القاعدة</button><button class="btn alt" data-act="preDl">تنزيل نسخة فقط</button></div></div></section>`;
}
async function preUpload(a) {
  const d = preData(); if (!d) return;
  if (!a.dataset.armed) { a.dataset.armed = '1'; a.textContent = 'تأكيد الرفع'; dlJson({ app: 'aqar', version: CFG.version, exported: new Date().toISOString(), data: d }, 'نسخة-المتصفح-قبل-الرفع-' + today() + '.json'); toast('نُزّلت نسخة احتياطية من بيانات المتصفح. اضغط «تأكيد الرفع»', 'info'); return; }
  a.disabled = true; a.textContent = 'لحظة…';
  let n = 0; COLS.forEach(c => Object.entries(d[c] || {}).forEach(([id, o]) => { if (!S[c][id]) { S[c][id] = o; n++; } }));
  C = null; locKeep();
  clearTimeout(SY.t); while (SY.busy) await new Promise(r => setTimeout(r, 200));
  const ok = await syFlush();
  if (ok && !syDiff().length) { try { localStorage.removeItem(PREK()); } catch (e) {} toast('تم رفع ' + n + ' سجل إلى قاعدة البيانات، وتظهر الآن من أي جهاز'); render(); }
  else if (ok !== false) toast('لم يكتمل الرفع، سيُعاد تلقائياً عند عودة الاتصال', 'info');
}

/* ---------- حسابات مشتقة ---------- */
const prop = id => S.props[id], unit = id => S.units[id], ten = id => S.tenants[id];
const unitLabel = u => { if (!u) return '-'; const b = bldOf(u); return (prop(u.propId)?.name || '-') + (b ? ' / ' + bldTitle(b.name) : '') + ' / ' + u.no; };
// تعريف موحّد في كل النظام: سطر أول المستأجر (أو المستفيد) عريض، وسطر ثانٍ «العقار / الوحدة»
const whoHtml = (name, u, pid) => { const l2 = u ? unitLabel(u) : (prop(pid)?.name || ''); return `<span class="who2" title="${esc((name || '') + (l2 ? ' · ' + l2 : ''))}"><b>${esc(name || '-')}</b><small>${esc(l2)}</small></span>`; };
// تاريخ تسليم عقار العقد لإدارة أخرى (فارغ = لم يُسلَّم)، وهل صار التسليم نافذاً
const mvDate = l => ((S.props[(S.units[l.unitId] || {}).propId] || {}).moved || {}).date || '';
const lMoved = l => { const d = mvDate(l); return !!d && d <= today(); };
/* ---------- العقد المنتهي والمستأجر باقٍ (0.80.0، البند 181) ----------
   الحالة مشتقة ولا تُخزَّن: عقد مضت نهايته بلا تسليم مسجل (l.evicted) ولا عقد لاحق. لا تجديد تلقائي ولا إخلاء تلقائي.
   ترجع stay(l) = { to } آخر يوم للبقاء، والفارغ = ما زال فيها. والتسليم بعد النهاية يُحفظ في evicted.date ويبقى l.end كما وُقّع.
   المستحق بعد النهاية شهري دائماً في يوم الدفع نفسه (انظر charges). ومثلها في القاعدة private.lease_end (ملف 052) */
function stay(l) {
  if (!l || isBk(l) || !l.end || l.void) return null;
  const c = idx(); if (c.st.has(l)) return c.st.get(l);
  const calc = () => {
    let to = '';
    if (l.evicted) { if (!(l.evicted.date > l.end)) return null; to = l.evicted.date; }
    else if (l.end >= c.t) return null;
    const u = S.units[l.unitId]; if (!l.evicted && (!u || u.retired)) return null;
    const cut = d => { if (!to || d < to) to = d; };
    if (l.moved) cut(addD(l.moved.date, -1));
    if (!l.evicted) for (const id of [u.id, u.parentId, ...(u.split ? subUnits(u).map(x => x.id) : [])]) for (const x of c.by[id] || []) if (x.id !== l.id && x.start > l.end) cut(addD(x.start, -1));
    return to && to <= l.end ? null : { to, last: l.evicted && to === l.evicted.date ? addD(to, -1) : to };
  };
  const v = calc(); c.st.set(l, v); return v;
}
// آخر يوم الوحدة فيه مشغولة: نهاية العقد، أو اليوم السابق للتسليم (يوم التسليم نفسه شاغرة، 0.80.1)، أو فارغ لمن ما زال في الوحدة
const lEnd = l => { const s = stay(l); return s ? s.last : l.end || ''; };
const lLive = (l, d = today()) => { const e = lEnd(l); return !e || e >= d; };
const HELD = 'منتهٍ والمستأجر باقٍ', HELD_S = 'منتهٍ وباقٍ';
const heldOn = (l, d = today()) => { if (!l || !l.end || d <= l.end) return false; const s = stay(l), m = s && mvDate(l); return !!s && (!s.last || d <= s.last) && !(m && d >= m); };
const heldDays = l => Math.round((pd(today()) - pd(l.end)) / 864e5);
const heldTxt = l => (n => 'باقٍ منذ ' + (n === 1 ? 'يوم' : n === 2 ? 'يومين' : n < 11 ? n + ' أيام' : n + ' يوماً'))(heldDays(l));
// يوم الإخلاء نفسه تصير الوحدة شاغرة (0.88.0)
const leaseOn = (l, d = today()) => { if (l.evicted && d >= l.evicted.date) return false; if (!(l.start <= d && (!l.end || l.end >= d || heldOn(l, d)) && !bkOff(l))) return false; const m = mvDate(l); return !m || d < m; };
/* ---------- ضريبة الإيجار التجاري (0.48.0) ----------
   اختيارية: print_cfg.tax = { on, r: النسبة }، وتبقى معطلة حتى يفعّلها المدير. النسبة المقترحة لكل دولة في countries.js.
   العقد يحمل نسبته وقت تسجيله: l.tax = { r, from }، فتغيير الإعداد لا يغيّر عقداً مسجلاً ولا مستحقاً سابقاً.
   l.rent قبل الضريبة، وتُضاف على كل دفعة إيجار تستحق من from. لا ضريبة على التأمين ولا المستحقات الإضافية ولا الحجوزات */
const taxCfg = () => { const t = peRaw().tax || {}, v = +t.r; return { on: !!t.on && v > 0 && v <= 100, r: v > 0 && v <= 100 ? v : 0 }; };
const taxNm = () => { const n = ((peRaw().pe || {}).org || {}).taxName; return typeof n === 'string' && n.trim() ? n.trim().slice(0, 40) : 'ضريبة القيمة المضافة'; };
const taxOf = (net, r) => mny(num(net) * r / 100 + 1e-9);
const taxR = (l, d) => !isBk(l) && l.tax && +l.tax.r > 0 && d >= (l.tax.from || l.start) ? +l.tax.r : 0;
const taxLbl = r => taxNm() + ' ' + r + '%';
// أول دفعة تستحق بعد اليوم، ومبلغ الدفعة المستحقة في d مع ضريبتها
const RENT = window.AqarRent;
const nextDue = l => { const t = today(); if (heldOn(l)) { const a = RENT.anchor(l); let i = 0; while (i < 1200 && addM(a, i) <= t) i++; return addM(a, i); } let k = 0; while (k < 600 && RENT.start(l, k) <= t) k++; return RENT.start(l, k); };
// آخر يوم يُكسر عنده الشهر (0.84.0): نهاية العقد المحددة، ما لم يكن المستأجر باقياً بعدها فالشهر الذي بدأ كامل
const cutEnd = l => l.pro && l.end && !stay(l) ? l.end : '';
// الإيجار الساري اليوم (الإيجار المتدرج)، ولعقد لم يبدأ إيجار أول فترة
const rentNow = l => isBk(l) ? num(l.rent) : num(RENT.rentOn(l, today() < l.start ? l.start : today()));
/* ---------- الخصم والمبلغ الإضافي (0.59.0) ----------
   l.rent يبقى إيجار العقد كما وُقّع. l.adj = [{ id, sign: -1 خصم | 1 إضافي, a, desc, from, n: عدد الدفعات (0 = دائماً), to?, by, byId, at, end?, void? }]
   المطلوب للدفعة = العقد − الخصم + ضريبة (بعد الخصم) + الإضافي. السطر المعدَّل بعد سريانه يُغلق بـ to ويُضاف غيره، فلا تتغير الدفعات السابقة */
const adjOn = l => !l || isBk(l) ? [] : (l.adj || []).filter(x => !x.void);
const dueNo = (l, from) => RENT.firstFrom(l, from);
function dueParts(l, d, k) {
  const full = num(RENT.rentOn(l, d)), on = adjOn(l).filter(x => d >= x.from && !(x.to && d >= x.to) && !(x.n && k - dueNo(l, x.from) >= x.n));
  const all = on.map(x => ({ sign: x.sign < 0 ? -1 : 1, a: num(x.a), desc: x.desc || '' })), side = (a, n) => num(sum(a.filter(x => x.sign === n), x => x.a));
  // كسر الشهر والأشهر المجانية (rent.js): الإيجار والخصم بنسبة الأيام المدفوعة، والإضافي بنسبة أيام المدة
  const q = RENT.part(l, k, cutEnd(l)), cutQ = x => RENT.share(x.a, x.sign < 0 ? q.rf : q.tf, mny), lines = all.map(x => ({ ...x, a: cutQ(x) })).filter(x => x.a > 0);
  const rent = RENT.share(full, q.rf, mny), disc = Math.min(RENT.share(Math.min(side(all, -1), full), q.rf, mny), rent), add = RENT.share(side(all, 1), q.tf, mny), base = num(rent - disc), tax = taxOf(base, taxR(l, d));
  return { rent, disc, add, tax, amount: num(base + tax + add), lines, free: q.free, days: q.days, of: q.of, till: q.till };
}
const dueK = (l, d) => RENT.indexOf(l, d);
// دفعة شهر بعد نهاية العقد: نصيب الشهر من دفعة العقد (السنوي على 12) بخصمها وإضافيها وضريبتها. وما أُضيف بعد النهاية شهري أصلاً
function heldParts(l, d) {
  const n = PER[perOf(l)].n, k = dueK(l, d); if (n === 1) return dueParts({ ...l, pro: 0, free: null }, d, k);
  return dueParts({ ...l, rent: mny(num(RENT.rentOn(l, d)) / n), steps: null, free: null, pro: 0, adj: (l.adj || []).map(x => x.from > l.end ? x : { ...x, a: mny(num(x.a) / n) }) }, d, k);
}
const rentG = (l, d) => (heldOn(l, d) ? heldParts(l, d) : dueParts(l, d, dueK(l, d))).amount;
const adjTxt = c => c.adj ? ' (العقد ' + kd(c.rent) + c.adj.map(x => (x.sign < 0 ? ' − خصم ' : ' + إضافي ') + kd(x.a) + (x.desc ? ' ' + x.desc : '')).join('') + ')' : '';
const COMU = ['مكتب', 'محل', 'معرض', 'مخزن', 'ورشة'], HOMU = ['شقة', 'استديو', 'دوبلكس', 'بنتهاوس', 'دور', 'ملحق', 'شاليه', 'غرفة حارس'];
const isComU = u => !!u && (COMU.includes(u.type) || (!HOMU.includes(u.type) && isCom(prop(u.propId))));
// أسطر الضريبة في العقد: للبطاقات ونافذة التأكيد
const taxInfo = l => { const x = l.tax; if (isBk(l) || !x || !(+x.r > 0)) return []; const t = taxOf(rentNow(l), +x.r), late = (x.from || l.start) > l.start; return [[taxLbl(+x.r), kdc(t)], ...(late ? [['الضريبة من تاريخ', dmy(x.from) + hjS(x.from)]] : []), ['الإجمالي مع الضريبة', kdc(num(l.rent) + t)]]; };
// خانات الضريبة في نموذج العقد: تظهر عند التفعيل، أو لعقد مسجل عليه ضريبة
function taxFields(o, edit) {
  const c = taxCfg(), was = edit && o.tax ? +o.tax.r : 0; if (!c.on && !was) return [];
  const rs = [...new Set([c.on && c.r, was].filter(Boolean))];
  return [{ k: 'taxR', label: 'ضريبة الإيجار', type: 'select', opts: [{ v: '0', t: 'بلا ضريبة' }, ...rs.map(r => ({ v: String(r), t: 'تُضاف ' + r + '%' }))] }, ...(edit ? [{ k: 'taxFrom', label: 'الضريبة من تاريخ', type: 'date' }] : [])];
}
const taxVals = (o, edit) => edit ? { taxR: String((o.tax || {}).r || 0), taxFrom: (o.tax || {}).from || (o.start > today() ? o.start : nextDue(o)) } : { taxR: String(isComU(unit(o.unitId)) ? taxCfg().r : 0) };
// ينقل ما اختير من الخانات إلى v.tax
function taxPick(v) { const r = +v.taxR || 0, from = v.taxFrom && v.taxFrom > v.start ? v.taxFrom : v.start; delete v.taxR; delete v.taxFrom; if (r > 0) v.tax = { r, from }; else delete v.tax; return v; }
let C = null;
function idx() {
  if (C) return C;
  const t = today(), lu = {}, paid = {}, arr = {}, lifts = {}, by = {};
  for (const l of L('leases')) if (!bkOff(l)) (by[l.unitId] = by[l.unitId] || []).push(l);
  // تُنشأ قبل الحساب لأن stay() تقرأ منها عقود الوحدة
  C = { t, lu, paid, arr, lifts, by, st: new Map(), lt: new Map() };
  for (const l of L('leases')) if (leaseOn(l, t)) lu[l.unitId] = l;
  // ردّ العربون (سند صرف مربوط بالحجز) يُطرح مما دفعه الضيف
  for (const x of L('txns')) if (x.leaseId && (x.kind === 'in' ? PAYC.includes(x.cat) : LED.BACK.includes(x.cat))) paid[x.leaseId] = (paid[x.leaseId] || 0) + (x.kind === 'in' ? 1 : -1) * num(x.amount);
  // رفع الخصم عند التحصيل (x.lift على السند): يُضاف مستحقاً بتاريخ الدفعة، ويزول مع إلغاء السند
  for (const x of L('txns')) if (x.kind === 'in' && x.leaseId && x.lift && num(x.lift.a) > 0) (lifts[x.leaseId] = lifts[x.leaseId] || []).push({ id: 'lift-' + x.id, date: x.lift.due, amount: num(x.lift.a), lift: 1, tip: x.lift.to === 'office' ? 1 : 0, desc: (x.lift.to === 'office' ? 'إكرامية للمكتب (رفع خصم)' : 'رفع خصم') + (x.lift.desc ? ': ' + x.lift.desc : '') });
  for (const l of L('leases')) arr[l.id] = num(leaseDue(l) - (paid[l.id] || 0));
  return C;
}
const unitLease = (uId, d) => (!d || d === today()) ? idx().lu[uId] : L('leases').find(l => l.unitId === uId && leaseOn(l, d));
// المستحقات: كل فترة (شهر، ربع، نصف سنة، سنة) مقدماً في أولها. والحجز دفعة واحدة يوم الدخول، والملغى ما احتُفظ به فقط
// l.mgFrom تاريخ استلامنا الإدارة: ما استحق قبله للإدارة السابقة. وما يستحق من يوم تسليم العقار لغيرنا ليس لنا
// المعتمدة قبل يوم الإخلاء (0.90.0): إيجارها حتى تاريخ الخروج مستحق من يوم اعتمادها
const exitUpto = (l, u) => l.fin && l.fin.exit > u && u >= today() ? l.fin.exit : u;
function charges(l, upto = today()) {
  upto = exitUpto(l, upto);
  const mv = mvDate(l); if (mv && isBk(l) && !bkOff(l) && l.start >= mv) return [];
  if (isBk(l)) { const c = l.bk.cancel; if (c) return num(c.keep) > 0 && c.date <= upto ? [{ date: c.date, amount: num(c.keep), k: 0, off: 1 }] : []; return l.start <= upto && !(l.mgFrom && l.start < l.mgFrom) ? [{ date: l.start, amount: num(l.rent), k: 0 }] : []; }
  const out = [], lim = l.end && l.end < upto ? l.end : upto, st = PER[perOf(l)].n; let k = 0;
  const xtra = q => ({ ...(q.tax ? { tax: q.tax } : {}), ...(q.lines.length ? { rent: q.rent, disc: q.disc, add: q.add, adj: q.lines } : {}), ...(q.free ? { free: q.free } : {}), ...(q.days ? { days: q.days, of: q.of, till: q.till } : {}) });
  while (k < 600) { const d = RENT.start(l, k); if (d > lim || (mv && d >= mv)) break; if (!l.mgFrom || d >= l.mgFrom) { const q = dueParts(l, d, k); out.push({ date: d, amount: q.amount, k, ...xtra(q) }); } k++; }
  // بعد نهاية العقد والمستأجر باقٍ (h): شهر كامل في يوم الدفع نفسه، من أول شهر لم تغطه آخر دفعة، حتى يوم التسليم أو ما قبل التجديد
  const s = l.end && upto > l.end ? stay(l) : null;
  const a0 = RENT.anchor(l);
  if (s) for (let j = Math.max(0, k - RENT.stubs(l)) * st; j < 1200; j++) { const d = addM(a0, j); if (d > upto || (s.to && d > s.to) || (mv && d >= mv)) break; if (d <= l.end || (l.mgFrom && d < l.mgFrom)) continue;
    const q = heldParts(l, d); out.push({ date: d, amount: q.amount, k: j, h: 1, ...xtra(q) }); }
  return out;
}
// نهاية فترة الدفع التي تبدأ في d، لسطر الكشف «من … إلى …»
const perEnd = (l, d, h, till) => till || (h ? addD(addM(d, 1), -1) : RENT.end(l, RENT.indexOf(l, d)));
// وسم الدفعة: شهر مجاني أو كسر شهر، حتى لا يُقرأ الصفر أو المبلغ الناقص خطأ
const daysTxt = n => n === 1 ? 'يوم واحد' : n === 2 ? 'يومان' : n < 11 ? n + ' أيام' : n + ' يوماً';
const rTxt = c => (c.free ? (c.amount > EPS || c.rent > EPS ? ' (منها ' + (c.free === 1 ? 'شهر مجاني' : c.free === 2 ? 'شهران مجانيان' : c.free + ' أشهر مجانية') + ')' : ' (شهر مجاني)') : '') + (c.days ? ' (كسر شهر: ' + daysTxt(c.days) + ' من ' + c.of + ')' : '');
// المتبقي على الحجز كله (قبل يوم الدخول أيضاً)، وحالة الحجز بلون ونص
const bkRem = l => num((bkOff(l) ? num(l.bk.cancel.keep) : (lMoved(l) && l.start >= mvDate(l)) || (l.mgFrom && l.start < l.mgFrom) ? 0 : num(l.rent)) + sum(extras(l, '9999'), x => x.amount) - (idx().paid[l.id] || 0));
function bkState(l) { const t = today(), r = bkRem(l);
  if (!bkOff(l) && lMoved(l) && (!l.end || l.end >= mvDate(l))) return ['ink', 'منقول'];
  if (bkOff(l)) return ['ink', 'ملغى'];
  if (r <= EPS) return l.end < t ? ['ok', 'منتهٍ مدفوع'] : l.start <= t ? ['ok', 'مقيم الآن · مدفوع'] : ['ok', 'مدفوع بالكامل'];
  if (l.end < t) return ['late', 'متأخر'];
  if (l.start <= t) return ['vac', 'مقيم الآن · عليه باقٍ'];
  return ['info', (idx().paid[l.id] || 0) > 0 ? 'مؤكد بعربون' : 'مؤكد بلا عربون']; }
/* ---------- يوم الاستحقاق ومهلة السماح (0.83.0) ----------
 * القاعدة في due.js. l.pay = { d, g } على العقد، وما لم يُكتب يتبع إعداد المكتب print_cfg.due. تاريخ الدفعة ومبلغها والرصيد لا تتغير بها.
 * كل «متأخر» في النظام من lateA، وكل «مستحق» لم يمضِ آخر موعد له من dueA. لا تُقرأ arrears وحدها للحكم بالتأخير */
const DUE = window.AqarDue, dueCfg = () => DUE.pay(peRaw().due), payOf = l => DUE.pay(l.pay, peRaw().due), lastDay = (l, d) => DUE.last(d, payOf(l));
// المتأخر الفعلي: ما مضى آخر موعد له. والحجز لا يُعد متأخراً حتى يخرج الضيف
function lateA(l) {
  if (isBk(l)) return !bkOff(l) && l.end >= today() ? 0 : arrears(l);
  const a = arrears(l); if (!(a > EPS)) return a;
  const m = idx().lt; let v = m.get(l); if (v === undefined) m.set(l, v = num(DUE.late(a, charges(l), payOf(l), today()))); return v;
}
// المستحق الذي لم يمضِ آخر موعد له
const dueA = l => { const a = arrears(l); return a > EPS ? num(a - lateA(l)) : 0; };
// الدفعة التي ينتظرها المستأجر: المستحقة في مهلتها إن كان عليه منها شيء، وإلا القادمة
const dueNext = l => (dueA(l) > EPS && charges(l).find(c => lastDay(l, c.date) >= today()) || {}).date || nextDue(l);
const gTxt = g => g ? 'ومهلة ' + (g === 1 ? 'يوم واحد' : g === 2 ? 'يومين' : g < 11 ? g + ' أيام' : g + ' يوماً') : 'بلا مهلة';
const payTxt = (p, start) => (p.d ? 'يوم ' + p.d : 'يوم بداية العقد' + (start ? ' (' + +start.slice(8) + ')' : '')) + '، ' + gTxt(p.g);
// للبطاقات ونوافذ التأكيد. nl: عقد لم يُحفظ بعد، فيُعرض موعد أول دفعة
const payInfo = (l, nl) => isBk(l) ? [] : [['يوم الاستحقاق', payTxt(payOf(l), l.start)], ...(d => d ? [[nl ? 'آخر موعد لأول دفعة' : 'آخر موعد للدفعة', dmy(lastDay(l, d))]] : [])(nl ? l.start : l.end && !heldOn(l) && !(dueA(l) > EPS) && nextDue(l) > l.end ? '' : dueNext(l))];
// خانتا الموعد في نموذج العقد. cur: عقد مسجل قد لا يحمل موعداً، فيبقى تابعاً لإعداد المكتب ما لم يُغيَّر
const DAY_OPTS = [{ v: '0', t: 'يوم بداية العقد' }, ...Array.from({ length: 31 }, (_, i) => ({ v: String(i + 1), t: 'يوم ' + (i + 1) }))];
const payFields = cur => [{ k: 'payD', label: 'يوم الاستحقاق', type: 'select', opts: [...(cur ? [{ v: '', t: 'حسب إعداد المكتب' }] : []), ...DAY_OPTS] }, { k: 'payG', label: 'مهلة السماح بالأيام', type: 'number', ...(cur ? { ph: 'حسب إعداد المكتب' } : {}) }];
const payVals = (l, cur) => { const p = cur ? l.pay || {} : payOf(l); return { payD: p.d == null ? '' : String(p.d), payG: p.g ?? '' }; };
// ينقل الخانتين إلى v.pay. الفارغة لا تُحفظ
function payPick(v) {
  const d = v.payD, g = v.payG; delete v.payD; delete v.payG; if (g !== '' && g != null && DUE.int(g, DUE.MAXG) == null) return bad('payG', 'المهلة رقم صحيح من 0 إلى ' + DUE.MAXG + ' يوماً');
  const p = { ...(d !== '' && d != null ? { d: +d } : {}), ...(g !== '' && g != null ? { g: +g } : {}) }; if (Object.keys(p).length) v.pay = p; else delete v.pay; return '';
}
/* ---------- حالات الإيجار الخاصة (0.84.0، النقطة 21): القاعدة في rent.js ----------
   l.pro كسر الشهر بالأيام عند النهاية · l.cal الدفعات من أول كل شهر · l.free = [{ id, from, n }] أشهر مجانية · l.steps = [{ id, from, rent }] إيجار متدرج
   l.depPlan = [{ id, d, a }] أقساط التأمين. الأشهر المجانية والتدرج للمدير وحده، والمحذوف يبقى بعلامة void */
const RENT_K = ['pro', 'cal', 'free', 'steps', 'depPlan', 'ntc'];
// آخر يوم للإبلاغ بالإخلاء (0.88.0): l.ntc يوم من الشهر، وافتراضي المكتب print_cfg.ntc. بلا يوم = لا شرط
const ntcCfg = () => { const n = Math.floor(+peRaw().ntc || 0); return n >= 1 && n <= 31 ? n : 0; };
const ntcOpts = () => [{ v: '0', t: 'لا يُشترط' }, ...Array.from({ length: 31 }, (_, i) => ({ v: String(i + 1), t: 'يوم ' + (i + 1) }))];
const freeCols = [{ k: 'id', type: 'hidden' }, { k: 'from', t: 'من تاريخ', type: 'date' }, { k: 'n', t: 'عدد الأشهر' }];
const stepCols = [{ k: 'id', type: 'hidden' }, { k: 'from', t: 'من تاريخ', type: 'date' }, { k: 'rent', t: 'الإيجار', dec: 1 }];
const depCols = [{ k: 'id', type: 'hidden' }, { k: 'd', t: 'تاريخ القسط', type: 'date' }, { k: 'a', t: 'مبلغ القسط', dec: 1 }];
const rentFields = () => [{ k: 'pro', label: 'كسر الشهر', type: 'select', opts: [{ v: '1', t: 'بالأيام الفعلية' }, { v: '0', t: 'الشهر كامل' }] }, { k: 'cal', label: 'بداية الدفعات', type: 'select', opts: [{ v: '0', t: 'من يوم بداية العقد' }, { v: '1', t: 'من أول كل شهر' }] },
  ...(isMgr() ? [{ k: 'free', label: 'أشهر مجانية', type: 'rows', cols: freeCols, add: '+ أشهر مجانية', lab: 1 }, { k: 'steps', label: 'إيجار متدرج (' + CUR + ')', type: 'rows', cols: stepCols, add: '+ إيجار من تاريخ', lab: 1 }] : []),
  { k: 'depPlan', label: 'أقساط التأمين (' + CUR + ')', type: 'rows', cols: depCols, add: '+ قسط', lab: 1 },
  { k: 'ntc', label: 'آخر يوم للإبلاغ بالإخلاء', type: 'select', opts: ntcOpts() }];
// fresh: عقد جديد، وكسر الشهر فيه بالأيام ما لم يُختر غيره
const rentVals = (o, fresh) => ({ pro: (fresh ? o.pro ?? 1 : o.pro) ? '1' : '0', cal: o.cal ? '1' : '0', ntc: String((fresh ? o.ntc ?? ntcCfg() : o.ntc) || 0), free: RENT.live(o.free).map(x => ({ id: x.id, from: x.from, n: x.n })), steps: RENT.live(o.steps).map(x => ({ id: x.id, from: x.from, rent: x.rent })), depPlan: (o.depPlan || []).map(x => ({ id: x.id, d: x.d, a: x.a })) });
// ينقل الخانات إلى v كما تُحفظ في العقد، ويرجع سبب الرفض عند خانته. o العقد قبل التعديل
function rentPick(v, o) {
  const inside = d => d >= v.start && (!v.end || d <= v.end), s = stamp();
  for (const k of ['pro', 'cal']) { if (+v[k]) v[k] = 1; else delete v[k]; }
  if (+v.ntc) v.ntc = +v.ntc; else delete v.ntc;
  // سطر بلا أي قيمة يُهمل
  const rows = (a, ks) => (a || []).filter(r => ks.some(k => r[k] !== '' && r[k] != null));
  // الأسطر المحذوفة أو المعدَّلة تبقى بعلامة void، فيبقى أثر من أضافها وغيّرها
  const keep = (k, list, same) => { const old = o[k] || [], out = old.filter(x => x.void);
    for (const r of list) { const x = old.find(q => !q.void && q.id === r.id); if (x && same(x, r)) { out.push(x); continue; } out.push({ ...r, id: uid(), ...s }); }
    for (const x of old) if (!x.void && !out.includes(x)) out.push({ ...x, void: s });
    if (out.length) v[k] = out; else delete v[k]; };
  if (v.free === undefined) { if (o.free) v.free = o.free; else delete v.free; }
  else { const a = rows(v.free, ['from', 'n']);
    for (const [i, r] of a.entries()) { r.from = r.from || v.start; r.n = r.n === '' ? 1 : r.n; if (!(r.n >= 1 && r.n <= 120 && Number.isInteger(+r.n))) return bad('free__n', 'عدد الأشهر المجانية رقم من 1 إلى 120', i); if (!inside(r.from)) return bad('free__from', 'التاريخ خارج مدة العقد', i); }
    keep('free', a.map(r => ({ id: r.id, from: r.from, n: +r.n })), (x, r) => x.from === r.from && +x.n === r.n); }
  if (v.steps === undefined) { if (o.steps) v.steps = o.steps; else delete v.steps; }
  else { const a = rows(v.steps, ['from', 'rent']), seen = new Set();
    for (const [i, r] of a.entries()) { if (!r.from) return bad('steps__from', 'حدّد: من تاريخ', i); if (!(num(r.rent) > 0)) return bad('steps__rent', 'اكتب الإيجار من هذا التاريخ', i); if (!inside(r.from)) return bad('steps__from', 'التاريخ من بداية العقد إلى نهايته', i); if (v.end && stepDay(v, r) > v.end) return bad('steps__from', 'لا تبدأ دفعة في هذا التاريخ أو بعده قبل نهاية العقد', i); if (seen.has(r.from)) return bad('steps__from', 'تاريخ مكرر', i); seen.add(r.from); }
    keep('steps', a.map(r => ({ id: r.id, from: r.from, rent: num(r.rent) })), (x, r) => x.from === r.from && num(x.rent) === r.rent); }
  const dp = rows(v.depPlan, ['d', 'a']);
  for (const [i, r] of dp.entries()) { if (!r.d) return bad('depPlan__d', 'حدّد تاريخ القسط', i); if (!(num(r.a) > 0)) return bad('depPlan__a', 'اكتب مبلغ القسط', i); }
  if (dp.length) { const t = num(sum(dp, r => r.a)); if (t !== num(v.deposit)) return bad(num(v.deposit) ? 'depPlan__a' : 'deposit', num(v.deposit) ? 'مجموع الأقساط ' + kdc(t) + ' لا يساوي التأمين ' + kdc(v.deposit) : 'اكتب مبلغ التأمين كاملاً، ثم قسّمه', 0); v.depPlan = dp.map(r => ({ id: r.id || uid(), d: r.d, a: num(r.a) })); } else delete v.depPlan;
  return '';
}
// التدرج والمجانية لا تغيّر مطلوب دفعة حلّت أو سُدد منها شيء. العقد المسجل اليوم وبلا سند يُصحَّح كيف شاء
function rentLocked(o, nl) {
  const sg = l => JSON.stringify([RENT.live(l.free).map(x => [x.from, +x.n]).sort(), RENT.live(l.steps).map(x => [x.from, num(x.rent)]).sort()]);
  if (!o.id || sg(o) === sg(nl)) return '';
  const paid = idx().paid[o.id] || 0; if (!paid && String((o.created || {}).at || '').slice(0, 10) === new Date().toISOString().slice(0, 10)) return '';
  let lock = today(), cum = 0; for (const c of charges(o, addM(today(), 240))) { if (cum < paid - EPS && c.date > lock) lock = c.date; cum += c.amount; }
  const due = l => charges(l, lock).map(c => c.date + ':' + num(c.amount)).join();
  if (due(o) === due(nl)) return '';
  return bad(['steps__from', 'free__from', 'rent'], 'لا يتغير مطلوب دفعة حلّت أو سُدد منها شيء. اختر تاريخاً بعد ' + dmy(lock));
}
// أول دفعة يسري عليها سطر التدرج: التي تبدأ في تاريخه أو بعده
const stepDay = (l, x) => RENT.start(l, RENT.firstFrom(l, x.from));
// الإيجار الساري على أول دفعة: يختلف عن l.rent إن بدأ التدرج من أول العقد
const rent0 = l => num(RENT.rentOn(l, l.start));
// آخر دفعة حلّت شهرها مجاني بلا مبلغ: تُكتب «شهر مجاني» لا «مسدد»
const freeNow = l => { if (isBk(l) || !RENT.live(l.free).length) return false; const c = charges(l, today()).slice(-1)[0]; return !!c && !!c.free && !(c.amount > 0); };
const freeTxt = x => (x.n === 1 ? 'شهر واحد' : x.n === 2 ? 'شهران' : x.n < 11 ? x.n + ' أشهر' : x.n + ' شهراً') + ' من ' + dmy(x.from);
// للبطاقة ونافذة التأكيد: ما يغيّر المبلغ عن «إيجار العقد»
function rentInfo(l) {
  if (isBk(l)) return []; const out = [];
  if (l.cal) out.push(['بداية الدفعات', 'من أول كل شهر']);
  RENT.live(l.free).forEach(x => out.push(['أشهر مجانية', freeTxt(x)]));
  RENT.live(l.steps).sort((a, b) => a.from.localeCompare(b.from)).forEach(x => out.push(['الإيجار من دفعة ' + dmy(stepDay(l, x)), kdc(x.rent)]));
  if (RENT.live(l.steps).length && RENT.live(l.steps).every(x => stepDay(l, x) > l.start)) out.unshift(['إيجار أول فترة', kdc(l.rent)]);
  const brk = (t, k) => { const d = RENT.start(l, k), q = dueParts(l, d, k); if (q.days) out.push([t, kdc(q.amount) + ' · ' + daysTxt(q.days) + ' من ' + q.of]); };
  brk('أول دفعة (كسر شهر)', 0); if (l.end && dueK(l, l.end) > 0) brk('آخر دفعة (كسر شهر)', dueK(l, l.end));
  if (l.ntc) out.push(['آخر يوم للإبلاغ بالإخلاء', 'يوم ' + l.ntc + ' من الشهر']);
  return out;
}
/* أقساط التأمين: حالتها من سندات «تأمين» على العقد، الأقدم أولاً. لا تدخل متأخرات الإيجار ولا الوارد */
const DEP_ST = { paid: ['ok', () => 'مدفوع'], part: ['vac', r => 'جزئي، باقي ' + kdc(r.rem)], late: ['late', r => 'متأخر ' + kdc(r.rem)], due: ['vac', () => 'مستحق الآن'], next: ['info', () => 'لم يحل'], off: ['ink', r => 'لا يُطالَب بعد الإخلاء، باقي ' + kdc(r.rem)] };
function depState(l) {
  if (!(l.depPlan || []).length) return [];
  const got = depOf([l], L('txns').filter(x => x.leaseId === l.id)).plus;
  return RENT.deposit(l.depPlan, got, today(), d => DUE.last(d, { d: 0, g: payOf(l).g }), !!l.evicted);
}
// المتأخر من أقساط التأمين: يُعرض بجانب متأخر الإيجار ولا يُجمع معه
const depLate = l => l.void ? 0 : num(sum(depState(l).filter(r => r.k === 'late'), r => r.rem));
/* تأمين العقد القائم الذي لم يُحصَّل كاملاً (0.87.1): للعلم فقط، لا يدخل في المتأخر. ذو الأقساط له «تأمين متأخر».
   المحصّل من سندات «تأمين» على العقد وتجديداته، أو المستلم مع عقد الإدارة السابقة بلا سند (كما في depOf) */
function depShort(l) {
  if (!l || l.void || isBk(l) || l.evicted || l.moved || lMoved(l) || (l.depPlan || []).length || depAt(l) !== 'us' || !(num(l.deposit) > 0) || !(l.start > today() || leaseOn(l) || heldOn(l))) return 0;
  const c = idx(); if (!c.dg) { c.dg = {}; for (const x of L('txns')) if (x.leaseId && x.kind === 'in' && LED.isDep(x)) c.dg[x.leaseId] = num((c.dg[x.leaseId] || 0) + num(x.amount)); }
  const got = num(sum(finChain(l), x => c.dg[x.id] || (x.mgFrom && depAt(x) === 'us' && !swOld(x) ? num(x.deposit) : 0)));
  return Math.max(0, num(num(l.deposit) - got));
}
const depStH = r => st(DEP_ST[r.k][0], DEP_ST[r.k][1](r));
const depFacts = (l, fact) => depState(l).map(r => fact('قسط التأمين ' + r.n, esc(kdc(r.a) + ' في ' + dmy(r.d)) + ' · ' + depStH(r))).join('');
const depPlanRows = l => (l.depPlan || []).map((x, i) => ['قسط التأمين ' + (i + 1), kdc(x.a) + ' في ' + dmy(x.d)]);
// قسم أقساط التأمين في الكشف: للشاشة والطباعة
function depSec(ls) {
  const rows = ls.filter(l => !l.void && !swNew(l)).flatMap(l => depState(l).map(r => ({ l, r }))); if (!rows.length) return { html: '', blocks: [] };
  return { html: `<div class="st-sec"><h2>أقساط التأمين</h2>${tableBox(['العقد', 'القسط', 'التاريخ', 'المبلغ', 'المدفوع', 'الحالة'], rows.map(({ l, r }) => `<tr><td>${esc(l.no || '')}</td><td>${r.n}</td><td class="n">${esc(dmy(r.d))}</td><td class="n">${kd(r.a)}</td><td class="n">${r.paid ? kd(r.paid) : ''}</td><td>${depStH(r)}</td></tr>`).join(''), '')}</div>`,
    blocks: [{ type: 'heading', text: 'أقساط التأمين' }, { type: 'table', columns: [{ key: 'n', label: 'العقد', kind: 'ref' }, { key: 'i', label: 'القسط' }, { key: 'd', label: 'التاريخ', kind: 'date' }, { key: 'a', label: 'المبلغ', kind: 'money' }, { key: 'b', label: 'المدفوع', kind: 'money' }, { key: 's', label: 'الحالة' }], rows: rows.map(({ l, r }) => ({ n: l.no || '', i: String(r.n), d: r.d, a: r.a, b: r.paid || '', s: DEP_ST[r.k][1](r) })) }] };
}
// المستحقات الإضافية على العقد (0.9.0): l.extras = [{ id, date, amount, desc, src: util|maint|common, ref }]
const rawExtras = (l, upto) => (l.extras || []).filter(x => !x.void && x.date <= upto);
const liftRows = (l, upto) => (idx().lifts[l.id] || []).filter(r => r.date <= upto);
// ما نُقل من الإدارة السابقة (0.16.0): l.prevDue متأخرات عليه، و l.prevPaid ما دفعه لها مقدماً، بسطر مستقل في الكشف
function prevRows(l, upto) { const d = l.mgFrom || l.start, o = swOld(l), c = o && o.moved.date <= upto && o.moved.date <= today() ? swCr(o) : 0, sw = c ? [{ id: 'sw', date: o.moved.date, amount: -c, desc: 'رصيد مقدّم من العقد السابق ' + (o.no || '') }] : [];
  return d > upto ? sw : [num(l.prevDue) > 0 && { id: 'prevDue', date: d, amount: num(l.prevDue), desc: 'متأخرات سابقة منقولة' }, num(l.prevPaid) > 0 && { id: 'prevPaid', date: d, amount: -num(l.prevPaid), desc: 'مدفوع مقدماً للإدارة السابقة' }, ...sw].filter(Boolean); }
/* عقد جديد بدل القديم (0.49.0): القديم ينتهي قبل بداية الجديد بيوم ويحمل moved = { sw, to, date, end نهايته الأصلية }، والجديد يحمل from.
 * المتأخر يبقى على القديم، والمدفوع مقدماً يُحسب للجديد من تاريخ بدايته (لا يُخزَّن، فيتبع السندات دائماً) */
const swNew = l => { const n = l.moved && l.moved.sw && S.leases[l.moved.to]; return n && !n.void ? n : null; };
const swOld = l => { const o = l.from && S.leases[l.from]; return o && !o.void && o.moved && o.moved.sw && o.moved.to === l.id ? o : null; };
const swBal = o => num(sum(charges(o, addD(o.moved.date, -1)), c => c.amount) + sum([...rawExtras(o, '9999'), ...liftRows(o, '9999'), ...prevRows(o, '9999')], x => x.amount) - (idx().paid[o.id] || 0));
const swCr = o => Math.max(0, -swBal(o));
function swRow(l, upto) { const n = swNew(l), d = n && l.moved.date; if (!n || d > upto || d > today()) return []; const c = swCr(l); return c > EPS ? [{ id: 'sw', date: d, amount: c, desc: 'رصيد مقدّم نُقل إلى العقد ' + (n.no || '') }] : []; }
// يُعرض للعقد الذي استلمناه قائماً من إدارة سابقة
const canSwap = l => !isBk(l) && !!l.mgFrom && !l.moved && !l.evicted && !lMoved(l) && (!l.end || l.end >= today());
// إلغاء العقد الجديد يعيد القديم إلى نهايته الأصلية
function swBack(oid, nid) { const o = S.leases[oid]; if (!o || !o.moved || !o.moved.sw || o.moved.to !== nid) return; const { moved, ...x } = o; save('leases', { ...x, end: moved.end }); }
// رصيد العقد عند التسليم للإدارة الجديدة: المستحق قبل يوم التسليم ناقص ما دُفع (حتى paidTo). الموجب متأخر والسالب مدفوع مقدماً
const mvLive = (l, d) => !bkOff(l) && lLive(l, d);
const mvBal = (l, d, paid) => num(sum(charges(l, addD(d, -1)), c => c.amount) + sum([...rawExtras(l, d), ...liftRows(l, d), ...prevRows(l, d)], x => x.amount) - paid);
// بعد التسليم يخرج من كشفنا ما انتقل: المدفوع مقدماً دائماً، والمتأخر إن اختير أن تحصّله الجهة المستلمة
function mvRow(l, upto) { const p = S.props[(S.units[l.unitId] || {}).propId], m = p && p.moved; if (!m || m.date > upto || m.date > today() || !mvLive(l, m.date)) return [];
  const b = mvBal(l, m.date, idx().paid[l.id] || 0); return b < -EPS || (b > EPS && m.arr === 'new') ? [{ id: 'mv', date: m.date, amount: -b, desc: (b > 0 ? 'متأخرات نُقلت إلى ' : 'مدفوع مقدماً نُقل إلى ') + m.to }] : []; }
const extras = (l, upto = exitUpto(l, today())) => [...rawExtras(l, upto), ...liftRows(l, upto), ...prevRows(l, upto), ...mvRow(l, upto), ...swRow(l, upto)];
const DEPAT = { us: 'لدينا', owner: 'المالك', prev: 'الإدارة السابقة' };
const depAt = l => DEPAT[l.depAt] ? l.depAt : 'us';
// خانات العقد القائم قبل استلامنا الإدارة، في نموذجي «عقد جديد» و«مستأجر جديد»
const mgFields = () => [{ k: '_mg', type: 'sep', label: 'عقد قائم قبل استلامنا الإدارة (اختياري)' }, { k: 'mgFrom', label: 'تاريخ استلام الإدارة', type: 'date' }, { k: 'prevDue', label: 'متأخرات سابقة (' + CUR + ')', type: 'number' },
  { k: 'prevPaid', label: 'مدفوع مقدماً (' + CUR + ')', type: 'number' }, { k: 'depAt', label: 'التأمين عند', type: 'select', opts: Object.entries(DEPAT).map(([v, t]) => ({ v, t })) }];
function mgErr(v, id) {
  if (v.mgFrom && v.mgFrom < v.start) return bad('mgFrom', 'تاريخ استلام الإدارة قبل بداية العقد. اتركه فارغاً إن كان العقد من بدايته معكم');
  if (v.mgFrom && v.end && v.mgFrom > v.end && v.end >= today()) return bad('mgFrom', 'تاريخ استلام الإدارة بعد نهاية العقد');
  if (num(v.prevDue) > 0 && num(v.prevPaid) > 0) return bad('prevPaid', 'اكتب متأخرات سابقة أو مدفوعاً مقدماً، لا الاثنين');
  if (id && v.mgFrom && L('txns').some(x => x.leaseId === id && x.kind === 'in' && PAYC.includes(x.cat) && x.date < v.mgFrom)) return bad('mgFrom', 'على العقد سندات قبض قبل تاريخ استلام الإدارة. صحّح التاريخ');
  return ''; }
// ما لم يُكتب من هذه الخانات لا يُحفظ في العقد
const mgClean = l => { ['mgFrom', 'prevDue', 'prevPaid'].forEach(k => { if (!l[k]) delete l[k]; }); if (!l.depAt || l.depAt === 'us') delete l.depAt; return l; };
const mgInfo = l => [['الرقم السابق', l.oldNo || ''], ['استلام الإدارة', l.mgFrom ? dmy(l.mgFrom) : ''], ['متأخرات سابقة', num(l.prevDue) > 0 ? kdc(l.prevDue) : ''], ['مدفوع مقدماً للإدارة السابقة', num(l.prevPaid) > 0 ? kdc(l.prevPaid) : ''], ['التأمين عند', num(l.deposit) > 0 && depAt(l) !== 'us' ? DEPAT[depAt(l)] : '']];
const leaseDue = l => charges(l).reduce((a, c) => a + c.amount, 0) + sum(extras(l), x => x.amount);
const arrears = l => { const a = idx().arr[l.id]; return a === undefined ? num(leaseDue(l) - (idx().paid[l.id] || 0)) : a; };
const tenantLeases = tid => L('leases').filter(l => l.tenantId === tid);
const tenantArrears = tid => num(tenantLeases(tid).reduce((a, l) => a + arrears(l), 0));
const tenantLate = tid => Math.min(Math.max(0, tenantArrears(tid)), num(sum(tenantLeases(tid), l => Math.max(0, lateA(l)))));
const propUnits = pid => Object.values(S.units).filter(u => u.propId === pid && !u.void);
const openMaint = uId => L('maint').filter(m => m.unitId === uId && m.status !== 'done');
const unitUsed = uId => L('leases').some(l => l.unitId === uId) || L('txns').some(t => t.unitId === uId);
// وحدة مستقلة = تُؤجَّر وتُحسب في الأرقام (غير غرف الحارس وغير المواقف المخصصة لوحدة)
// الشقة الأم المقسمة (تأسيس 0.8.2): u.split = true على الأم فلا تُحسب ولا تُؤجَّر، وكل وحدة فرعية تحمل parentId للأم
// retired = وحدة فرعية ألغي تقسيم أمها وعليها تاريخ (عقود أو سندات)، فتبقى للكشوف فقط
const indep = u => !u.svc && u.pk !== 'assigned' && !u.split && !u.retired;
const subUnits = u => u && u.split ? L('units').filter(x => x.parentId === u.id && !x.retired) : [];
const allSubs = u => u ? L('units').filter(x => x.parentId === u.id) : [];
const parentOf = u => u && u.parentId ? S.units[u.parentId] || null : null;
// تُؤجَّر: الوحدة المستقلة، والشقة الأم المقسمة كاملة لمستأجر واحد
const rentable = u => !!u && !u.retired && (indep(u) || !!u.split);
// العقود المتداخلة: نفس الوحدة، أو الأم مع فرعياتها (الأم المؤجرة كاملة تمنع تأجير الفرعيات والعكس)
const ovl = (l, s, e) => !bkOff(l) && l.start <= (e || '9999') && (lEnd(l) || '9999') >= s;
function leaseClash(unitId, s, e, except) {
  const u = unit(unitId), ls = L('leases').filter(l => l.id !== except && ovl(l, s, e));
  const hd = ls.find(l => heldOn(l) && l.end < s && (l.unitId === unitId || (parentOf(u) || {}).id === l.unitId || (u && u.split && (unit(l.unitId) || {}).parentId === u.id)));
  if (hd) return 'عقد ' + (ten(hd.tenantId)?.name || 'المستأجر') + (hd.unitId === unitId ? '' : ' على ' + (unit(hd.unitId)?.no || '')) + ' انتهى وما زال في الوحدة. سجّل «إنهاء وتسليم» أو «تجديد» من بطاقته أولاً';
  if (ls.some(l => l.unitId === unitId)) return 'يوجد عقد آخر على نفس الوحدة في هذه الفترة';
  const pa = parentOf(u); if (pa && ls.some(l => l.unitId === pa.id)) return 'الشقة الأم ' + pa.no + ' مؤجرة كاملة في هذه الفترة';
  if (u && u.split) { const sb = subUnits(u).find(x => ls.some(l => l.unitId === x.id)); if (sb) return 'الوحدة الفرعية ' + sb.no + ' مؤجرة في هذه الفترة، فلا تُؤجَّر الشقة كاملة'; }
  return '';
}
// على من التكاليف (تأسيس 0.8.2): العقد l.costs ثم افتراضي العقار p.costs ثم «شامل في الإيجار»
const COST_KEYS = [['elec', 'الكهرباء', 'فاتورة الكهرباء'], ['water', 'الماء', 'فاتورة الماء'], ['ac', 'صيانة المكيف', 'صيانة المكيف'], ['maint', 'الصيانة العامة داخل الوحدة', 'الصيانة العامة'], ['common', 'المشتركات (المصعد، إنارة المدخل، التنظيف)', 'المشتركات']];
const COST_WHO = { incl: 'شامل في الإيجار', tenant: 'على المستأجر', owner: 'على المالك' };
const costWho = (l, k) => (l && l.costs && COST_WHO[l.costs[k]] ? l.costs[k] : '') || ((S.props[l && (l.propId || (S.units[l.unitId] || {}).propId)] || {}).costs || {})[k] || 'incl';
const COST_OPTS = Object.entries(COST_WHO).map(([v, t]) => ({ v, t }));
// حقول «على من» في نموذج العقد (الفارغ = افتراضي العقار) وفي بيانات العقار (pre = 'p_' بلا خيار فارغ)
const costFields = (pre = 'c_', p = null) => [{ k: '_sc', type: 'sep', label: pre === 'p_' ? 'على من التكاليف (الافتراضي لعقود هذا العقار)' : 'على من التكاليف' }, ...COST_KEYS.map(([k, , sh]) => ({ k: pre + k, label: sh, type: 'select', opts: pre === 'p_' ? COST_OPTS : [{ v: '', t: 'افتراضي العقار' + (p ? ': ' + COST_WHO[(p.costs || {})[k] || 'incl'] : '') }, ...COST_OPTS] }))];
const costVals = (c, pre = 'c_') => Object.fromEntries(COST_KEYS.map(([k]) => [pre + k, (c || {})[k] || (pre === 'p_' ? 'incl' : '')]));
const costPick = (v, pre = 'c_') => { const c = {}; COST_KEYS.forEach(([k]) => { if (v[pre + k]) c[k] = v[pre + k]; delete v[pre + k]; }); return c; };
// ما على المستأجر من التكاليف في عقده، لسطر مختصر في بطاقته
const costTen = l => COST_KEYS.filter(([k]) => costWho(l, k) === 'tenant').map(c => c[2]);
// بند الصيانة ← بند «على من»: التكييف للمكيف، والمصاعد والنظافة والسلامة مشتركات، وغيرها صيانة عامة داخل الوحدة
const mKey = m => ({ 'تكييف': 'ac', 'مصاعد': 'common', 'نظافة': 'common', 'حريق وسلامة': 'common' })[m.cat] || (m.unitId ? 'maint' : 'common');
// العقد الذي يتحمّل تكاليف الوحدة الآن: عقدها، أو عقد الأم المؤجرة كاملة
const costLease = uId => { const u = unit(uId); if (!u) return null; return unitLease(u.id) || (u.parentId ? unitLease(u.parentId) : null) || null; };
// النزاع (0.7.13): علامة فوق حالة الوحدة، تُظهرها بنفسجية مع بقاء العقد والمتأخرات كما هي
const DSTG = ['إنذار', 'مطالبة ودية', 'دعوى مرفوعة', 'حكم', 'تنفيذ أو إخلاء'];
const inDsp = u => !!(u && u.dispute && !u.dispute.closed);
function uStatus(u) { const s = uStatus0(u); return inDsp(u) && indep(u) ? { ...s, k: 'dsp', t: 'نزاع', bk: s.k, bt: s.t } : s; }
function uStatus0(u) {
  if (u.svc) return { k: 'info', t: 'خدمات', l: null };
  if (u.pk === 'assigned') { const lu = L('units').find(x => x.id === u.link), ll = lu && unitLease(lu.id); return lu ? (ll ? { k: 'ok', t: 'مخصص لـ ' + lu.no, l: null, via: ll } : { k: 'vac', t: 'مخصص لـ ' + lu.no, l: null }) : { k: 'vac', t: 'موقف غير مربوط', l: null }; }
  const l = unitLease(u.id);
  if (u.maint === 'نعم' || openMaint(u.id).some(m => m.block === 'نعم')) return { k: 'mnt', t: 'صيانة', l };
  // الشقة الأم المقسمة: مؤجرة كاملة بعقدها، أو حالتها من فرعياتها
  if (u.split && !l) { const ss = subUnits(u).map(uStatus), n = ss.length, rt = ss.filter(x => x.l || x.via).length;
    return { k: ss.some(x => x.k === 'late') ? 'late' : ss.some(x => x.k === 'held') ? 'held' : n && rt === n ? 'ok' : ss.some(x => x.k === 'vac') ? 'vac' : 'mnt', t: 'مقسمة: ' + rt + ' من ' + n + ' مؤجرة', l: null, subs: n }; }
  // الوحدة الفرعية والأم مؤجرة كاملة: حالتها من عقد الأم
  if (!l && u.parentId) { const pl = unitLease(u.parentId); if (pl) return { k: lateA(pl) > EPS ? 'late' : 'ok', t: 'ضمن عقد الأم', l: null, via: pl }; }
  if (!l) return { k: 'vac', t: u.type === 'شاليه' ? 'شاغر اليوم' : 'شاغرة', l: null };
  if (isBk(l)) return { k: 'ok', t: 'محجوز اليوم', l };
  const a = lateA(l);
  if (heldOn(l)) return { k: 'held', t: HELD, l, ...(a > EPS ? { a } : {}) };
  if (a > EPS) return { k: 'late', t: 'متأخرة', l, a };
  return { k: 'ok', t: u.split ? 'مؤجرة كاملة' : 'مؤجرة', l };
}
function leaseState(l) { const t = today(); if (l.void) return st('late', vdT(l.void)); if (l.fin) return l.fin.exit > t ? st('vac', 'خالَص، سيُخلي في ' + dmy(l.fin.exit)) : st('ink', 'منتهٍ بمخالصة'); if (lMoved(l) && mvLive(l, mvDate(l))) return st('ink', 'منقول'); if (l.start > t) return st('info', 'لم يبدأ'); if (heldOn(l)) return st('held', HELD); if (l.evicted && l.evicted.date <= t) return st('late', 'منتهي'); if (l.evicted) return st('vac', 'سيُخلي في ' + dmy(l.evicted.date)); if (l.end && l.end < t) return swNew(l) ? st('ink', 'حلّ محله عقد جديد') : st('late', 'منتهي'); if (l.end && l.end <= addD(t, 60)) return st('vac', 'ينتهي قريباً'); return st('ok', 'ساري'); }
// حالة السداد: v الرصيد، وl منه المتأخر. والباقي مستحق لم يمضِ آخر موعد له
function arrState(v, l, free, dep, short) { return (x => (dep > EPS ? x + '<br>' + st('late', 'تأمين متأخر ' + kd(dep)) : x) + (short > EPS ? '<br>' + st('vac', 'تأمين غير محصّل ' + kd(short)) : ''))(l > EPS ? st('late', 'متأخر ' + kd(l)) + (v - l > EPS ? '<br>' + st('vac', 'مستحق ' + kd(num(v - l))) : '') : v > EPS ? st('vac', 'مستحق ' + kd(v)) : v < -EPS ? st('info', 'مقدّم ' + kd(-v)) : free ? st('info', 'شهر مجاني') : st('ok', 'مسدد')); }
const MST = { open: ['late', 'جديد'], prog: ['vac', 'قيد التنفيذ'], done: ['ok', 'منجز'] };
const mst = m => st(...(MST[m.status] || MST.open));
function monthRange() { const mk = monthKey(today()); return { mk, ms: mk + '-01', me: mk + '-31' }; }
function propStats(p) {
  const pu = propUnits(p.id).filter(indep), ss = pu.map(uStatus), { mk, ms, me } = monthRange();
  const ls = L('leases').filter(l => unit(l.unitId)?.propId === p.id);
  // المستحق هذا الشهر: ما يقع في الشهر من دفعات العقود (شهرية أو ربعية أو سنوية) ومبالغ الحجوزات
  const due = sum(ls.filter(l => l.start <= me && lLive(l, ms)), l => sum(charges(l, me).filter(c => c.date >= ms), c => num(c.amount - (c.add || 0))));
  const col = sum(L('txns').filter(x => x.kind === 'in' && RENTC.includes(x.cat) && x.propId === p.id && monthKey(x.date) === mk), rentIn);
  const c = k => ss.filter(s => s.k === k).length;
  // عقار الحجوزات: نسبة الليالي المحجوزة هذا الشهر من ليالي وحدات الحجز، ودخل الحجوزات
  const bu = pu.filter(bkUnit), bkP = bu.length > 0 && bu.length >= pu.length / 2;
  let occN = 0, bkInc = 0; if (bu.length) { const ids = new Set(bu.map(u => u.id)), dN = +new Date(+mk.slice(0, 4), +mk.slice(5, 7), 0).getDate(), me2 = mk + '-' + p2(dN);
    const bn = ls.filter(l => isBk(l) && !bkOff(l) && ids.has(l.unitId) && l.start <= me2 && l.end >= ms).reduce((a, l) => a + nights(l.start < ms ? ms : l.start, addD(l.end > me2 ? me2 : l.end, 1)), 0);
    occN = Math.round(bn / (bu.length * dN) * 100); bkInc = sum(L('txns').filter(x => x.kind === 'in' && (x.cat === 'عربون حجز' || x.cat === 'باقي الحجز') && x.propId === p.id && monthKey(x.date) === mk), x => x.amount); }
  return { bkP, occN, bkInc, n: pu.length, ok: c('ok'), late: c('late'), vac: c('vac'), mnt: c('mnt'), dsp: c('dsp'), held: c('held'), rt: ss.filter(x => x.l || x.via).length, arr: sum(ls, l => Math.max(lateA(l), 0)), floors: new Set(propUnits(p.id).map(u => (u.bld || '') + '|' + String(u.floor ?? ''))).size, blds: isCmp(p) ? p.blds.length : 0, due, col };
}

/* ---------- الأدوار ---------- */
// رموز الأدوار الخاصة: R السطح، M1/M2 ميزانين، الأرضي، B1-B3 سراديب، P مواقف خارج العقار
const FLN = { C: 0.1, R: 999, 'السطح': 999, M2: 0.6, M1: 0.5, 'الميزانين': 0.5, 'الأرضي': 0, 'أرضي': 0, B1: -1, 'سرداب': -1, 'السرداب': -1, B2: -2, B3: -3, P: -10 };
const FLNAME = { C: 'الشاليهات', R: 'السطح', M1: 'ميزانين 1', M2: 'ميزانين 2', B1: 'سرداب 1', B2: 'سرداب 2', B3: 'سرداب 3', P: 'مواقف خارج العقار' };
const floorRank = f => { const s = String(f ?? '').trim(); if (s in FLN) return FLN[s]; const n = parseFloat(s); return isNaN(n) ? 500 : n; };
// لون مميز للأدوار الخاصة في صفحة العقار (السطح، الأرضي، الميزانين، السراديب، المواقف)
const flCls = f => { const v = FLN[String(f ?? '').trim()]; return v === undefined ? '' : v === 999 ? ' fk-roof' : v === 0 ? ' fk-gnd' : v > 0 ? ' fk-mez' : v === -10 ? ' fk-pk' : ' fk-base'; };
const floorName = f => { const s = String(f ?? '').trim(); if (!s) return 'بدون دور'; if (/^\d+$/.test(s)) return 'الدور ' + s; if (s === 'أرضي' || s === 'الأرضي') return 'الدور الأرضي'; return FLNAME[s] || s; };
// في المجمع: وحدات العمارة المختارة فقط (أو العمارة b إن مُررت)
const scopeU = (pid, b = curBld(pid)) => isCmp(S.props[pid]) && b ? propUnits(pid).filter(u => u.bld === b) : propUnits(pid);
const floorUnits = (pid, f, b) => scopeU(pid, b).filter(u => String(u.floor ?? '') === String(f)).sort((a, b) => String(a.no).localeCompare(String(b.no), 'ar', { numeric: true }));

/* ---------- علامة ⓘ: شرح الحقول غير الواضحة (كالصرف) ---------- */
const TIPS = {
  'تاريخ استلام الإدارة': 'لعقد بدأ قبل أن تستلموا إدارة العقار. يُحسب الإيجار عليه من أول دفعة تستحق في هذا التاريخ أو بعده، وتبقى بداية العقد كما هي في الورق.',
  'التأمين عند': 'من يحتفظ بمبلغ التأمين الآن، حتى يُعرف من يرده عند الإخلاء.',
  'المتأخرات': 'ما على المستأجرين حتى يوم التسليم. إن بقيت لكم تحصّلونها من «تحصيل سريع». وإن انتقلت تخرج من كشوفكم وتظهر في ملف الجهة المستلمة.',
  'التأمينات': 'هل سُلّمت مبالغ التأمين للجهة المستلمة أم بقيت لديكم. تظهر في كشف التسليم وملف Excel.',
  'ميزانين داخلي': 'دور علوي صغير داخل المحل نفسه يُستخدم مخزناً أو مكتباً، وليس ميزانين العمارة.',
  'منها غرف ماستر': 'غرف النوم التي لها حمام خاص داخلها، وهي من ضمن عدد الغرف.',
  'عرض الواجهة م': 'طول واجهة المحل المطلة على الشارع بالمتر.',
  'الموقع': 'على الشارع: واجهته على الشارع العام. داخلي: داخل مجمع أو ممر.',
  'مطبخ صغير': 'ركن تحضير شاي وقهوة داخل المكتب.',
  'باب للشاحنات': 'باب واسع تدخل منه الشاحنات للتحميل والتنزيل.',
  'الكهرباء': 'صناعي: تيار ثلاثي الفاز للمعدات الثقيلة. عادي: كهرباء المنازل.',
  'سكن عمال': 'غرفة أو ملحق لسكن العمال داخل الجاخور أو المزرعة.',
  'الأدوار المتكررة': 'الأدوار العادية المتشابهة فوق الأرضي والميزانين، مثل الأول والثاني والثالث.',
  'الميزانين': 'دور بين الأرضي والأول، أقل ارتفاعاً من الأدوار العادية.',
  'السراديب': 'الأدوار تحت الأرض، وتكون مواقف سيارات أو مخازن أو محلات.',
  'نظام المواقف': 'مخصصة: لكل وحدة موقفها ضمن عقدها. مشتركة: لمن يصل أولاً. للإيجار: كل موقف بعقد منفصل.',
  'الوصف (اختياري)': 'يميّز نوعين من نفس الوحدة، مثل شقة كبيرة وشقة صغيرة، ولكل منهما إيجار.',
  'الرقم الآلي للعنوان (PACI)': 'رقم العنوان في الهيئة العامة للمعلومات المدنية، مكتوب على لوحة العقار وفي البطاقة المدنية.',
  'الجادة (اختياري)': 'الطريق الفرعي داخل القطعة، إن وُجد في العنوان.',
  'التأمين': 'مبلغ يدفعه المستأجر عند التعاقد ويُرد له عند الإخلاء بعد خصم ما عليه.',
  'يوم الاستحقاق': 'اليوم الذي تستحق فيه كل دفعة. الشهر الأقصر آخر يوم فيه: يوم 31 يصبح 28 أو 29 في فبراير. واليوم المحدد هو أول يوم بهذا الرقم في بداية الفترة أو بعدها.',
  'مهلة السماح بالأيام': 'أيام بعد الاستحقاق لا يُعد فيها المستأجر متأخراً. استحقاق يوم 5 ومهلة 5 أيام: آخر موعد يوم 10، والتأخير من يوم 11. المهلة لا تغيّر المبلغ ولا الرصيد.',
  'فاتورة الكهرباء': 'من يدفع فاتورة الكهرباء. «شامل في الإيجار» يعني أن المالك يدفعها ولا يُحمَّل المستأجر شيئاً.',
  'الصيانة العامة': 'أعطال داخل الوحدة: سباكة، كهرباء، نجارة، دهان. «على المستأجر» يجعل تكلفة طلب الصيانة مستحقة في كشفه بعد اعتمادها.',
  'المشتركات': 'المصعد وإنارة المدخل وتنظيف الأماكن المشتركة. تبقى مصروفاً على العقار، ولا تدخل كشف المستأجر إلا إن كانت عليه.',
  'منشأة تجريبية': 'تظهر لها «بيانات تجريبية» وحدها، وتُحذف هذه البيانات عند إلغاء العلامة.'
};
const lab = (label, extra = '') => { const t = tipL(label); return t ? `<span class="lt">${label}${extra}${t}</span>` : label + extra; };
// سطور الشرح تتحول إلى علامة ⓘ (قاعدة توفير المساحة): شرح أزرار الأقسام، وفقرة الشرح تحت عنوان القسم. الضغط عليها يُظهر الشرح (كمبيوتر وجوال)
const itip = t => { const i = document.createElement('span'); i.className = 'itip'; i.setAttribute('role', 'button'); i.tabIndex = 0; i.dataset.tip = t; i.title = t; i.setAttribute('aria-label', 'شرح'); i.textContent = 'ⓘ'; return i; };
function tipify(root) {
  root.querySelectorAll('.xl-acts>div').forEach(d => { const ss = [...d.querySelectorAll(':scope>small:not(.dz-h)')]; if (!ss.length) return; const b = d.querySelector(':scope>.btn'); if (!b) return;
    const w = document.createElement('div'); w.className = 'xl-b'; b.before(w); w.append(b, itip(ss.map(x => x.textContent.trim()).join(' '))); ss.forEach(x => x.remove()); });
  root.querySelectorAll('section.card h2').forEach(h => { const host = h.parentElement.matches('.bar') ? h.parentElement : h, p = host.nextElementSibling;
    if (!p || !p.matches('p.mute') || p.children.length || !p.textContent.trim()) return; h.appendChild(itip(p.textContent.trim())); p.remove(); });
}
const tipL = label => { const k = String(label || '').replace(/\s*\*$/, ''); return TIPS[k] ? `<span class="itip" role="button" tabindex="0" data-tip="${esc(TIPS[k])}" aria-label="شرح">ⓘ</span>` : ''; };
document.addEventListener('click', e => {
  const t = e.target.closest('.itip'), box = document.getElementById('tipBox');
  if (!t) { if (box && !e.target.closest('#tipBox')) box.remove(); return; }
  e.preventDefault(); e.stopPropagation();
  if (box && box.dataset.for === t.dataset.tip) { box.remove(); return; } if (box) box.remove();
  const b = document.createElement('div'); b.id = 'tipBox'; b.dataset.for = t.dataset.tip; b.textContent = t.dataset.tip;
  (t.closest('dialog') || document.body).appendChild(b);
  const r = t.getBoundingClientRect(), w = Math.min(280, innerWidth - 20); b.style.width = w + 'px';
  b.style.top = (r.bottom + 6) + 'px'; b.style.left = Math.max(10, Math.min(innerWidth - w - 10, r.left + r.width / 2 - w / 2)) + 'px';
}, true);
/* ---------- تلميح الأزرار عند الوقوف (كالصرف) ---------- */
const BTN_TIPS = { 'تحصيل سريع': 'ابحث عن المستأجر وسجّل ما دفعه واطبع الإيصال', 'تحصيل': 'سجّل سند قبض لهذا المستأجر', 'تجديد': 'جدّد العقد لمدة جديدة', '+ سند قبض': 'سجّل مبلغاً استلمته',
  '+ سند صرف': 'سجّل مبلغاً دفعته (صيانة، كهرباء، رواتب…)', '+ مستأجر جديد': 'بيانات المستأجر والوحدة والعقد والتحصيل في شاشة واحدة', 'رجوع': 'العودة للصفحة السابقة',
  'كشف العقار': 'كل ما دخل وخرج على هذا العقار لفترة تختارها', 'كشف حساب الوحدة': 'كل ما استُحق ودُفع على هذه الوحدة', 'طلب صيانة': 'سجّل عطلاً أو عملاً على الوحدة',
  'تعديل الوحدة': 'غيّر رقم الوحدة أو نوعها أو إيجارها أو تفاصيلها', 'إعدادات الأدوار والوحدات': 'نسخ دور وتعديله دفعة واحدة وحذفه ودمج الوحدات وتغيير طريقة الترقيم', 'طريقة الترقيم': 'أعد ترقيم وحدات العقار بطريقة أخرى (للعقار الذي لا عقود عليه)', 'Excel': 'نزّل الجدول كما يظهر الآن ملف Excel',
  'طباعة': 'اطبع الجدول كما يظهر الآن', 'نسخ': 'سند صرف جديد بنفس بيانات هذا السند وتاريخ اليوم', 'التفاصيل': 'افتح التفاصيل', 'حفظ نسخة احتياطية': 'نزّل ملفاً بكل بياناتك',
  'تنزيل نموذج الاستيراد': 'ملف Excel فارغ بقوائم منسدلة وتعليمات', 'استيراد من Excel': 'ارفع ملف النموذج بعد تعبئته', 'تصدير العقارات Excel': 'كل العقارات والوحدات والعقود السارية',
  '+ منح إذن': 'اسمح للدعم الفني بالاطلاع على بياناتك لمدة تختارها', 'إلغاء الإذن': 'أوقف إذن الدعم فوراً', '+ إضافة عقار': 'أضف عقاراً وتُنشأ وحداته تلقائياً' };
document.addEventListener('mouseover', e => { const b = e.target.closest && e.target.closest('button,.btn'); if (!b || b.title) return; const t = (b.textContent || '').replace(/\s+/g, ' ').trim(); const tip = BTN_TIPS[t]; if (tip) b.title = tip; }, true);
/* ---------- التفقيط باللمس على الجوال: لمس المبلغ يعرضه بالحروف ---------- */
document.addEventListener('click', e => { const k = e.target.closest && e.target.closest('.kdn[title]'); if (!k || e.target.closest('button,a,.btn,[data-act]')) return; toast(k.title); });

/* ---------- النماذج ---------- */
let formState = null;
function opts(list, sel, blank) { return (blank !== undefined ? `<option value="">${esc(blank)}</option>` : '') + list.map(o => { const v = typeof o === 'object' ? o.v : o, t = typeof o === 'object' ? o.t : o; if (o.items) return `<optgroup label="${esc(o.t)}">${opts(o.items, sel)}</optgroup>`; return `<option value="${esc(v)}"${o.cls ? ` class="${o.cls}"` : ''}${String(v) === String(sel ?? '') ? ' selected' : ''}>${esc(bidiD(t))}</option>`; }).join(''); }
function field(f, val) {
  const id = 'f_' + f.k, req = f.req ? ' required' : '';
  let inp;
  if (f.type === 'sep') return `<h4 class="fsep"${f.id ? ` id="${f.id}"` : ''}>${esc(f.label)}</h4>`;
  if (f.type === 'info') return `<dl class="cf-rows f-info">${f.rows.map(([k, v]) => `<div><dt>${esc(k)}</dt><dd>${esc(v)}</dd></div>`).join('')}</dl>`;
  // أسطر غير محدودة (0.10.8): كل سطر أعمدة f.cols {k,t,type,opts}، وزر «+» يضيف سطراً
  if (f.type === 'rows') { const cell = (c, r) => c.type === 'hidden' ? `<input type="hidden" name="${f.k}__${c.k}" value="${esc(r[c.k] ?? '')}">`
      : c.type === 'select' ? `<select name="${f.k}__${c.k}" aria-label="${esc(c.t)}">${opts(c.opts, r[c.k])}</select>`
      : `<input name="${f.k}__${c.k}" ${c.type === 'text' || c.type === 'date' ? `type="${c.type}"` : `type="number" ${c.dec ? `inputmode="decimal" step="${STEP()}"${bigStep(f.k + '__' + c.k)}` : 'inputmode="numeric" step="1"'} min="0"`}${f.lab ? '' : ` placeholder="${esc(c.t)}" aria-label="${esc(c.t)}"`} value="${esc(r[c.k] ?? '')}">`;
    const rw = r => `<div class="rw">${f.cols.map(c => f.lab && c.type !== 'hidden' ? `<label class="rw-c">${esc(c.t)}${cell(c, r)}</label>` : cell(c, r)).join('')}<button type="button" class="btn alt sm rw-x" data-fact="delrow" title="حذف السطر" aria-label="حذف السطر">×</button></div>`;
    const rs = Array.isArray(val) && val.length ? val : f.lab ? [] : [{}];
    return `<div class="field f-rows${f.lab ? ' f-lab' : ''}" data-rows="${f.k}"><span>${esc(f.label)}</span>${f.lab ? '' : `<div class="rw rw-h">${f.cols.map(c => `<b>${esc(c.t)}</b>`).join('')}<i></i></div>`}<div class="rws">${rs.map(rw).join('')}</div><template>${rw({})}</template><button type="button" class="btn alt rw-add" data-fact="addrow">${esc(f.add || '+ سطر آخر')}</button></div>`; }
  if (f.type === 'select') inp = `<select id="${id}" name="${f.k}"${req}>${opts(f.opts, val, f.blank)}</select>`;
  else if (f.type === 'ops') return `<div class="field" data-ops="1"><span>${esc(f.label)}</span><div class="opx"></div></div>`;
  else if (f.type === 'checks') return `<div class="field"><span>${esc(f.label)}</span><div class="checks">${f.all && f.opts.length > 1 ? `<label class="chk chk-all"><input type="checkbox" data-chkall="${f.k}">تحديد الكل</label>` : ''}${f.opts.length ? f.opts.map(o => `<label class="chk"><input type="checkbox" name="${f.k}" value="${esc(o.v)}"${(val || []).includes(o.v) ? ' checked' : ''}>${esc(o.t)}</label>`).join('') : '<span class="mute">لا توجد عقارات بعد.</span>'}</div></div>`;
  else if (f.type === 'tel') { const x = telSplit(val); inp = `<span class="ph-row" dir="ltr">${ccSel(`name="${f.k}__cc"`, x.cc)}<input id="${id}" name="${f.k}" type="tel" inputmode="tel" dir="ltr" value="${esc(x.loc)}"${req}></span>`; }
  else if (f.type === 'textarea') inp = `<textarea id="${id}" name="${f.k}" rows="2">${esc(val)}</textarea>`;
  // خانة نص لها مقترحات f.list ويُكتب فيها غيرها
  else if (f.list) inp = `<input id="${id}" name="${f.k}" list="${id}_l" autocomplete="off" value="${esc(val)}"${req}><datalist id="${id}_l">${f.list.map(x => `<option value="${esc(x)}"></option>`).join('')}</datalist>`;
  else inp = `<input id="${id}" name="${f.k}" type="${f.type || 'text'}"${f.ph ? ` placeholder="${esc(f.ph)}"` : ''}${f.type === 'number' ? (f.dec || isMoney(f) || /م²|مساحة|مبلغ|الإيجار|التكلفة|التأمين/.test(f.label || '') ? ` inputmode="decimal" step="${isMoney(f) ? STEP() : '0.001'}" min="0"${isMoney(f) ? bigStep(f.k) : ''}` : ' inputmode="numeric" step="1" min="0"') : ''} value="${esc(val)}"${f.ltr ? ' dir="ltr"' : ''}${req}>`;
  return `<label for="${id}">${f.type === 'date' && HJ() ? `<span>${lab(esc(f.label), f.req ? ' *' : '')}<small class="hj" data-hj>${esc(hj(val))}</small></span>` : lab(esc(f.label), f.req ? ' *' : '')}${inp}</label>`;
}
// draft: مفتاح المسودة؛ ما يُكتب ولم يُحفظ يعود عند فتح النموذج نفسه (كالصرف)
const DRK = k => LS + '-draft-' + k;
// live(frm, e): يُستدعى مع كل تغيير في الخانات (تغيير عنوان خانة الإيجار حسب نظام الدفع، وحساب مبلغ الحجز)
// خطوة أسهم خانة المبلغ: 5 للإيجار والتأمين وأقساطه، و1 لغيرها. خاصية step تبقى أصغر وحدة حتى تُقبل الكسور المكتوبة
const bigStep = name => ` data-big="${/^(rent|deposit|pw[dek])$|__rent$|^depPlan__a$/.test(name) ? 5 : 1}"`;
document.addEventListener('focusin', e => { const t = e.target; if (t.dataset && t.dataset.big) t.dataset.prev = t.value; });
// السهم (ولوحة المفاتيح وعجلة الفأرة) يطلق input عادياً لا InputEvent، ويغيّر بمقدار step: نضع مكانه الخطوة الكبيرة
document.addEventListener('input', e => {
  const t = e.target; if (!t.dataset || !t.dataset.big) return;
  if (e.isTrusted && !(e instanceof InputEvent)) { const p = +(t.dataset.prev || 0), v = +t.value, s = +t.step || 1; if (Math.abs(Math.abs(v - p) - s) < s / 2) t.value = num(Math.max(0, p + (v > p ? 1 : -1) * t.dataset.big)); }
  t.dataset.prev = t.value;
}, true);
const isMoney = f => String(f.label || '').includes('(' + CUR + ')');
// saveOp وdelOp: صلاحية الحفظ وصلاحية زر الأرشفة أو الإلغاء، ومن لا يملكها لا يرى الزر
// delChk: مانع الأرشفة أو الإلغاء، يُفحص عند أول ضغطة قبل طلب التأكيد (0.68.0). نص = سبب المنع وبديله، و'wait' = فُتحت نافذة أخرى
const noVal = f => f.type === 'sep' || f.type === 'info';
// delAsk: () => { title, rows }: نافذة تأكيد باسم السجل قبل الحذف أو الأرشفة (0.77.0). وبلا delAsk يفتح onDelete نافذته هو (سبب الإلغاء)
function openForm(opt) {
  let { title, fields, values = {}, still, onSave, onDelete, delChk, delAsk, saveText = 'حفظ', deleteText = 'أرشفة', closeText = 'إلغاء', draft, extra, live, typing, saveOp, delOp } = opt;
  if (delOp && !can(delOp)) onDelete = null; const noSave = saveOp && !can(saveOp);
  formState = { opt, fields, onSave, onDelete, delChk, delAsk, draft, extra, live, typing }; SV.form = null;
  let dr = null; if (draft) { try { dr = JSON.parse(localStorage.getItem(DRK(draft)) || 'null'); } catch (e) {} if (dr) values = { ...values, ...dr }; }
  const g = [], wide = fields.filter(f => !noVal(f) && f.k[0] !== '_').length > 6;
  for (let i = 0; i < fields.length; i++) {
    const f = fields[i];
    // النافذة العريضة (0.10.7): أكثر من 6 خانات تُعرض على ثلاثة أعمدة، والخانة الكاملة تأخذ السطر
    if (wide) { g.push(f.full || f.type === 'textarea' || noVal(f) || f.type === 'checks' || f.type === 'ops' || f.type === 'rows' ? `<div class="f-full">${field(f, values[f.k])}</div>` : field(f, values[f.k])); continue; }
    if (f.full || f.type === 'textarea' || noVal(f)) g.push(field(f, values[f.k]));
    else { const nx = fields[i + 1]; if (nx && !nx.full && nx.type !== 'textarea' && !noVal(nx)) { g.push(`<div class="two">${field(f, values[f.k])}${field(nx, values[nx.k])}</div>`); i++; } else g.push(field(f, values[f.k])); }
  }
  // العنوان ثابت أعلى النافذة والأزرار ثابتة أسفلها وظاهرة دائماً، والخانات وحدها تتحرك بينهما. ورسالة الخطأ ثابتة فوق الأزرار (0.65.2)
  $('#frm').innerHTML = `<h3>${esc(title)}</h3><div class="f-body${wide ? ' f-grid' : ''}">${dr ? '<div class="drft f-full">استُرجع ما كتبته سابقاً ولم تحفظه. <button type="button" class="btn sm alt" data-fact="nodraft">مسح المسودة</button></div>' : ''}${CN && (CN.id === values.id || CN.open) ? cnHtml() : ''}${g.join('')}</div><div class="err f-err" id="ferr" role="alert"></div><div class="ffoot"><div class="acts">${noSave ? '' : `<button type="submit" class="btn">${esc(saveText)}</button>`}<button type="button" class="btn alt" data-fact="close">${noSave ? 'إغلاق' : closeText}</button>${extra ? `<button type="button" class="btn alt" data-fact="extra">${esc(extra.text)}</button>` : ''}</div>${onDelete ? `<button type="button" class="btn del" data-fact="del" data-t0="${esc(deleteText)}">${esc(deleteText)}</button>` : ''}</div>`;
  $('#dlg').classList.toggle('f-wide', wide); $('#dlg').showModal(); kbFit();
  if (live) live($('#frm'), null);
  const first = $('#frm').querySelector('input,select,textarea'); if (still) { const h = $('#frm h3'); h.tabIndex = -1; h.style.outline = 'none'; h.focus(); } else if (first) first.focus(); // still: نافذة للقراءة أولاً، فلا تغطيها لوحة المفاتيح
}
// لوحة مفاتيح الجوال تغطي أسفل النافذة ولا تصغّرها (0.67.1): نقيس المساحة الظاهرة فوقها ونعطي النافذة ارتفاعها، فتبقى الأزرار ظاهرة
// وصفحات الكتابة (0.68.2): أزرارها في الشريط السفلي، فيصعد فوق اللوحة صفاً واحداً أثناء الكتابة ثم يعود
const KBF = 'textarea, input:not([type=search]):not([type=checkbox]):not([type=radio]):not([type=file]):not([type=date]):not([type=button]):not([type=submit])';
function kbPage() { const v = window.visualViewport, b = document.body, a = document.activeElement;
  const h = Math.round(window.innerHeight - v.height - v.offsetTop); // ما تغطيه اللوحة من أسفل الصفحة
  const on = !$('#dlg').open && !$('#ddlg').open && b.classList.contains('m-acts') && Math.abs(v.scale - 1) <= .01 && window.innerHeight - v.height > 150 && !!(a && a.matches(KBF) && a.closest('#main'));
  b.classList.toggle('kb', on); if (!on) return;
  b.style.setProperty('--kb', Math.max(0, h) + 'px');
  const d = a.getBoundingClientRect().bottom + 8 - $('#mActs').getBoundingClientRect().top; if (d > 0) window.scrollBy(0, d); }
function kbFit() { const v = window.visualViewport, s = document.documentElement.style; if (!v) return;
  kbPage(); if (!$('#dlg').open) needShow();
  if (!($('#dlg').open || $('#ddlg').open || $('#idlg').open) || Math.abs(v.scale - 1) > .01) { s.removeProperty('--vvh'); s.removeProperty('--vvt'); return; }
  s.setProperty('--vvh', Math.round(v.height) + 'px'); s.setProperty('--vvt', Math.round(v.offsetTop) + 'px');
  const a = document.activeElement; if (a && a.matches('#frm .f-body input, #frm .f-body textarea, #frm .f-body select')) a.scrollIntoView({ block: 'nearest' }); needShow(); }
if (window.visualViewport) { window.visualViewport.addEventListener('resize', kbFit); window.visualViewport.addEventListener('scroll', kbFit); $('#dlg').addEventListener('close', kbFit);
  document.addEventListener('focusin', () => kbPage()); document.addEventListener('focusout', () => setTimeout(kbPage, 100)); }
$('#frm').addEventListener('change', e => { if (formState && formState.live) formState.live($('#frm'), e); });
// typing: ما يظهر أثناء الكتابة. لو ظهر عند ترك الخانة لتحرك زر الحفظ من تحت الإصبع
$('#frm').addEventListener('input', e => { if (formState && formState.typing) formState.typing($('#frm'), e); });
$('#frm').addEventListener('input', e => { if (e.target.type !== 'date') return; const h = (e.target.closest('label') || $('#frm')).querySelector('[data-hj]'); if (h) h.textContent = hj(e.target.value); });
// عنوان خانة الإيجار يتبع «نظام الدفع» في نموذج العقد
// واختيار «يومي» أو «أسبوعي» ينقل ما كُتب إلى نموذج الحجز القصير، واختيار نوع دوري في نموذج الحجز ينقله إلى نموذج العقد
const formVals = frm => { const fd = new FormData(frm), g = k => String(fd.get(k) ?? '').trim(); return { unitId: g('unitId'), tenantId: g('tenantId'), name: g('name') || g('newName'), phone: g('phone') || g('newPhone'), civil: g('civil') || g('newCivil'), start: g('start'), per: g('per') }; };
function perSwitch(frm, e) { if (!e || !e.target || e.target.name !== 'per') return false; const v = formVals(frm), short = !!SHORT[v.per];
  if (short === !!frm.querySelector('[name=out]')) return false;
  closeForm(); const base = { unitId: v.unitId, start: v.start || today(), per: v.per };
  if (short) editBooking(null, { ...base, tenantId: v.tenantId, newName: v.name, newPhone: v.phone, newCivil: v.civil });
  else if (v.tenantId) editLease(null, { ...base, tenantId: v.tenantId }); else newTenant({ ...base, name: v.name, phone: v.phone, civil: v.civil });
  return true; }
const perLive = (frm, e) => { if (perSwitch(frm, e)) return;
  // الضريبة تتبع نوع الوحدة في العقد الجديد حتى يغيّرها المستخدم بنفسه
  const tx = frm.querySelector('[name=taxR]'); if (tx && e && e.target === tx) tx.dataset.own = 1;
  if (tx && !tx.dataset.own && !frm.querySelector('[name=taxFrom]') && e && e.target.name === 'unitId') tx.value = String(isComU(unit(e.target.value)) ? taxCfg().r : 0);
  const s = frm.querySelector('[name=per]'), r = frm.querySelector('[name=rent]'), lb = r && r.closest('label'); if (!s || !lb || !PER[s.value]) return;
  let n = lb.firstChild; if (n && n.nodeType === 1) n = n.firstChild; if (n && n.nodeType === 3) n.textContent = PER[s.value || 'm'].l + ' (' + CUR + ') *'; };
// رسالة خطأ داخل صفحة: تُكتب ثم تُجلب إلى وسط الشاشة، فتُرى دون نزول (0.65.2)
function pgErr(id, t) { const e = $('#' + id); if (!e) return; e.textContent = t; if (t) e.scrollIntoView({ block: 'center' }); }
// قاعدة ثابتة (0.69.1): الحقل الناقص أو الخاطئ في أي نموذج أو صفحة يُدل عليه من هنا وحده. تُجلب الشاشة إليه، والمؤشر فيه، وإطاره أحمر، ورسالته تحته، وتزول عند الكتابة فيه
// ترجع false إن لم يكن الحقل ظاهراً، فيعرض المستدعي رسالته في مكان آخر
function needClear() { document.querySelectorAll('.f-q').forEach(x => x.classList.remove('f-q')); document.querySelectorAll('.f-bad').forEach(x => { x.classList.remove('f-bad', 'f-ask'); x.querySelectorAll('[aria-describedby=needMsg]').forEach(i => { i.removeAttribute('aria-invalid'); i.removeAttribute('aria-describedby'); }); }); const m = $('#needMsg'); if (m) { m.remove(); needPad(0); } }
const needVis = el => !!el && el.getClientRects().length > 0 && getComputedStyle(el).visibility !== 'hidden';
// keep: المبلغ غريب لا خاطئ (0.71.0). تحت الحقل زران: «تعديل المبلغ»، و«الحفظ كما هو» يستدعي keep. والمؤشر على الزر فلا تفتح لوحة المفاتيح فوق السؤال
function needAt(el, msg, keep) {
  needClear(); if (!needVis(el)) return false;
  const rw = el.closest('.rw'), cell = el.closest('.rw-c'), pick = el.matches('[type=checkbox],[type=radio]') && el.closest('.checks'), box = rw ? cell || rw : (pick && pick.closest('.field')) || el.closest('.stepper,.qc-part,.cl-row,label,.field') || el.parentElement;
  // الصف الأفقي لا تُحشر فيه الرسالة: تنزل تحته. وقائمة الاختيارات قد تطول، فرسالتها فوقها
  const under = keep && (rw || el.closest('.fc')) ? rw || el.closest('.fc') : rw && !cell ? rw.parentElement : box.matches('.stepper,.qc-part,.cl-row') || box.closest('.bnames') === box.parentElement ? box : null;
  const h = keep ? `<div class="f-odd" id="needMsg" role="alert"><b>${esc(msg)}</b><div class="f-odd-a"><button type="button" class="btn" data-odd="edit">تعديل المبلغ</button><button type="button" class="btn alt" data-odd="keep">الحفظ كما هو</button></div></div>` : `<small class="f-msg" id="needMsg" role="alert">${esc(msg)}</small>`; if (pick) pick.insertAdjacentHTML('beforebegin', h); else if (under) under.insertAdjacentHTML('afterend', h); else box.insertAdjacentHTML('beforeend', h);
  box.classList.add('f-bad'); if (keep) { box.classList.add('f-ask'); el.classList.add('f-q'); } else el.setAttribute('aria-invalid', 'true'); el.setAttribute('aria-describedby', 'needMsg');
  if (keep) { const m = $('#needMsg'); m.addEventListener('click', e => { const b = e.target.closest('[data-odd]'); if (!b) return; e.preventDefault(); e.stopPropagation(); if (b.dataset.odd === 'keep') { needClear(); keep(); } else { needClear(); el.focus(); if (el.select) el.select(); } });
    box.scrollIntoView({ block: 'center' }); m.querySelector('button').focus({ preventScroll: true }); m.scrollIntoView({ block: 'nearest' }); return true; }
  el.focus({ preventScroll: true }); (pick ? el : box).scrollIntoView({ block: 'center' }); needShow(); return true;
}
// لوحة المفاتيح تفتح بعد وضع المؤشر، فيُعاد إظهار الحقل ورسالته فوقها
// صفحة قصيرة لا يكفي طولها للصعود فوق اللوحة: تُمد مؤقتاً
const needPad = n => { $('#main').style.marginBottom = n ? Math.ceil(n) + 'px' : ''; };
function needShow() {
  const m = $('#needMsg'), b = $('.f-bad'), v = window.visualViewport; needPad(0); if (!m || !b || !v || !b.contains(document.activeElement)) return;
  if (b.closest('dialog')) { m.scrollIntoView({ block: 'nearest' }); if (!b.contains(m) || !m.nextElementSibling) b.scrollIntoView({ block: 'nearest' }); return; }
  const kb = document.body.classList.contains('kb') ? $('#mActs').getBoundingClientRect().height : 0, gap = () => m.getBoundingClientRect().bottom + 8 + kb - (v.offsetTop + v.height);
  let d = gap(); if (d > 0) { window.scrollBy(0, d); d = gap(); if (d > 0) { needPad(d); window.scrollBy(0, d); } }
}
document.addEventListener('input', e => { if (e.target.closest && e.target.closest('.f-bad')) needClear(); });
document.addEventListener('change', e => { if (e.target.closest && e.target.closest('.f-bad')) needClear(); });
// حقل في صفحة بلا نموذج: إن لم يكن ظاهراً تظهر الرسالة وحدها
const need = (sel, msg, keep) => { if (!needAt($(sel), msg, keep)) toast(msg, 'err'); };
// حقل في نافذة الإدخال باسمه (أو أول ظاهر من عدة أسماء)، و i رقم السطر في الحقول ذات الأسطر. وما لا حقل له رسالته فوق الأزرار
function fieldErr(k, msg, i = 0, keep) { const el = [].concat(k).map(n => $('#frm').querySelectorAll(`[name="${n}"]`)[i]).find(needVis); $('#ferr').textContent = needAt(el, msg, keep) ? '' : msg; }
// رد onSave حين يخص الخطأ حقلاً: return bad('rent', 'اكتب الإيجار'). بلا رسالة يرجع فارغاً
const bad = (k, m, i) => m ? { bad: k, m, i } : '';
// رد الخادم على حقل بعينه يظهر عنده أيضاً
const needTxt = f => (f.type === 'select' ? 'اختر: ' : f.type === 'date' ? 'حدّد: ' : 'اكتب: ') + String(f.label).replace(/\s*\(.*$/, '');
const srvErr = m => fieldErr(/كلمة السر/.test(m) ? 'password' : /جوال|رقم الهاتف/.test(m) ? 'phone' : /الرمز/.test(m) ? 'code' : [], m);
const rowsVal = (fd, f) => { const cs = f.cols.map(c => fd.getAll(f.k + '__' + c.k)); return (cs[0] || []).map((_, i) => Object.fromEntries(f.cols.map((c, j) => [c.k, ['select', 'text', 'date', 'hidden'].includes(c.type) ? String(cs[j][i]).trim() : (String(cs[j][i]).trim() === '' ? '' : c.dec ? mny(cs[j][i]) : num(cs[j][i]))]))); };
['input', 'change'].forEach(t => $('#frm').addEventListener(t, () => { const x = $('#ferr'); if (x && x.textContent) x.textContent = ''; }));
$('#frm').addEventListener('submit', e => {
  e.preventDefault(); if (!formState) return; $('#ferr').textContent = ''; needClear();
  const fd = new FormData($('#frm')), v = {};
  for (const f of formState.fields) { if (noVal(f)) continue; if (f.type === 'checks' || f.type === 'ops') { v[f.k] = fd.getAll(f.k).map(String); continue; } if (f.type === 'rows') { v[f.k] = rowsVal(fd, f); continue; } let x = (fd.get(f.k) ?? '').toString().trim(); if (f.type === 'number') x = x === '' ? '' : isMoney(f) ? mny(x) : num(x);
    if (f.type === 'tel' && x !== '') { const cc = String(fd.get(f.k + '__cc') || orgCC()), ph = parsePhone(cc, x); if (!ph) { fieldErr(f.k, 'الرقم غير صحيح: ' + ccLen(cc) + ' بعد مفتاح الدولة'); return; } x = telStore(ph); try { localStorage.setItem(LS0 + '-cc', ph.cc); } catch (e) {} }
    v[f.k] = x; if (f.req && (x === '' || x === null)) { fieldErr(f.k, needTxt(f)); return; } }
  formState.odds = []; { const opt = formState.opt, v0 = structuredClone(v); SV.form = { open: () => openForm({ ...opt, values: { ...opt.values, ...v0 } }) }; } const msg = formState.onSave(v); if (msg === 'wait') return; if (msg && msg.bad) { const fs = formState; fieldErr(msg.bad, msg.m, msg.i, msg.odd && (() => { if (formState !== fs) return; fs.kept = [...(fs.kept || []), msg.odd]; $('#frm').requestSubmit($('#frm [type=submit]')); })); return; } if (typeof msg === 'string') { $('#ferr').textContent = msg; return; }
  if (formState && formState.draft) try { localStorage.removeItem(DRK(formState.draft)); } catch (x) {}
  $('#dlg').close(); formState = null;
});
$('#frm').addEventListener('input', () => { if (!formState || !formState.draft) return; const fd = new FormData($('#frm')), v = {};
  formState.fields.forEach(f => { if (noVal(f) || f.k[0] === '_') return; v[f.k] = f.type === 'checks' ? fd.getAll(f.k) : f.type === 'rows' ? rowsVal(fd, f) : fd.get(f.k); });
  try { localStorage.setItem(DRK(formState.draft), JSON.stringify(v)); } catch (x) {} });
$('#frm').addEventListener('click', e => {
  const a = e.target.closest('[data-fact]'); if (!a) return;
  if (a.dataset.fact === 'cnhide') { cnDrop(); return; }
  if (a.dataset.fact === 'close') { $('#dlg').close(); formState = null; SV.form = null; }
  if (a.dataset.fact === 'extra' && formState && formState.extra) { const fn = formState.extra.fn; $('#dlg').close(); formState = null; fn(); }
  if (a.dataset.fact === 'addrow') { const w = a.closest('.f-rows'), n = w.querySelector('template').content.cloneNode(true); w.querySelector('.rws').appendChild(n); const r = w.querySelector('.rws').lastElementChild; r.querySelector('input:not([type=hidden]),select')?.focus(); $('#frm').dispatchEvent(new Event('input')); }
  if (a.dataset.fact === 'delrow') { const ws = a.closest('.rws'); if (ws.children.length > 1 || a.closest('.f-lab')) a.closest('.rw').remove(); else a.closest('.rw').querySelectorAll('input').forEach(x => x.value = ''); $('#frm').dispatchEvent(new Event('input')); }
  if (a.dataset.fact === 'nodraft') { const d = formState && formState.draft; if (d) try { localStorage.removeItem(DRK(d)); } catch (x) {} a.closest('.drft').textContent = 'مُسحت المسودة، وتبقى الخانات كما هي حتى تغلق النموذج.'; }
  if (a.dataset.fact === 'del') { const fs = formState, no = fs.delChk && fs.delChk(); $('#ferr').textContent = no && no !== 'wait' ? no : ''; if (no) return;
    const run = () => { if (formState !== fs) return; const r = fs.onDelete(); if (r === 'wait') return; if (typeof r === 'string') { $('#ferr').textContent = r; return; } if (formState !== fs) return; $('#dlg').close(); formState = null; };
    if (fs.delAsk) confirmOp({ op: 'del', okText: a.dataset.t0, ...fs.delAsk(), onOk: run }); else run(); }
});
function closeForm() { if ($('#dlg').open) $('#dlg').close(); formState = null; }

/* ---------- نافذة التأكيد: لا يُسجَّل قبض أو صرف أو عقد أو إخلاء إلا بعد «تأكيد» ---------- */
const OPS = { book: ['info', 'حجز قصير'], in: ['ok', 'سند قبض'], out: ['late', 'سند صرف'], lease: ['info', 'تأجير وحدة'], renew: ['info', 'تجديد عقد'], swap: ['info', 'عقد جديد بدل القديم'], edit: ['info', 'تعديل عقد'], evict: ['vac', 'إخلاء وحدة'], void: ['late', 'إلغاء سند'], sec: ['late', 'الأمان'], renum: ['info', 'إعادة ترقيم الوحدات'], split: ['info', 'تقسيم الوحدة'], dist: ['vac', 'مستحقات على المستأجرين'], move: ['vac', 'إنهاء إدارة العقار'], unarch: ['info', 'استرجاع من الأرشيف'], del: ['late', 'تأكيد الحذف'] };
let cOk = null;
function confirmOp({ op, title, rows, amount, amountLabel, okText, onOk }) {
  rows = [...rows, ...(op !== 'del' && (formState || {}).odds || []).map(x => ['حُفظ رغم التحذير', x.e.t + ': ' + kdc(x.e.a) + '. ' + x.e.u])];
  const [c, t] = OPS[op]; cOk = onOk;
  $('#cbox').innerHTML = `<div class="cf-h c-${c}"><b>${esc(title || t)}</b><span>راجع البيانات. ${op === 'del' ? 'لن يتغير' : 'لن يُسجَّل'} شيء قبل الضغط على «${esc(okText || 'تأكيد')}».</span></div>
  ${amount != null ? `<div class="cf-amt c-${c}"><small>${esc(amountLabel || 'المبلغ')}</small>${kdc(amount)}${tafqHtml(amount)}</div>` : ''}
  <dl class="cf-rows">${rows.filter(r => r[1] !== '' && r[1] != null).map(([k, v]) => `<div><dt>${esc(k)}</dt><dd>${esc(v)}</dd></div>`).join('')}</dl>
  <div class="cf-acts"><button type="button" class="btn cf-ok c-${c}" data-cact="ok">${esc(okText || 'تأكيد')}</button><button type="button" class="btn alt" data-cact="no">${op === 'del' ? 'رجوع' : 'إلغاء'}</button></div>`;
  $('#cdlg').showModal(); $('#cbox [data-cact=no]').focus();
}
$('#cdlg').addEventListener('click', e => { const a = e.target.closest('[data-cact]'); if (!a) return; $('#cdlg').close(); const f = cOk; cOk = null; if (a.dataset.cact === 'ok' && f) f(); });
$('#cdlg').addEventListener('close', () => { cOk = null; });
['dlg', 'cdlg'].forEach(k => $('#' + k).addEventListener('close', () => { if (CF.length) setTimeout(cfShow, 500); if (DUQ.length) setTimeout(dupSync, 700); }));
const stamp = () => ({ by: me()?.name || '', byId: U.cur || '', at: new Date().toISOString() });
// 0.13.11 منع السند المكرر من جهازين: كل سند مرتبط بعقد (أو بطلب صيانة) يحمل مفتاحاً ck من حالة الشاشة التي رآها المستخدم:
// النوع + العقد + آخر سند من النوع نفسه عليه. والقاعدة تمنع سندين بنفس المفتاح (فهرس فريد records_txn_ck)،
// فإن حصّل جهازان الدفعة نفسها قُبل الأول ورُفض الثاني. سند جديد بعد رؤية الأول يأخذ مفتاحاً مختلفاً فيُقبل.
const txAt = x => String(x.at || x.date || '');
function txCk(kind, lid) {
  if (!lid) return ''; let last = null;
  for (const x of Object.values(S.txns)) if (x.leaseId === lid && x.kind === kind && (!last || txAt(x) > txAt(last) || (txAt(x) === txAt(last) && x.id > last.id))) last = x;
  return kind + ':' + lid + ':' + (last ? last.id : '0');
}
const canVoid = x => isOwner() || can('txns.void') && String(x.at || x.date).slice(0, 10) === today();

// لا خيارين بنص واحد (0.78.0): سجلان مختلفان بالاسم نفسه يُضاف إلى كلٍّ منهما ما يميّزه (الهاتف، المنطقة). لا يُدمجان
const optUniq = (list, more) => { const n = {}; list.forEach(o => n[o.t] = (n[o.t] || 0) + 1); return list.map(o => { const x = n[o.t] > 1 && more(o.v); return x ? { ...o, t: o.t + ' · ' + x } : o; }); };
const tenMark = id => { const t = ten(id) || {}, l = tenantLeases(id).find(x => leaseOn(x)) || tenantLeases(id)[0]; return t.phone || (l ? unitLabel(unit(l.unitId)) : '') || idT(t.civil); };
const propMark = id => { const p = prop(id); return [p.area, p.block && 'ق ' + p.block, p.plot].filter(Boolean).join(' '); };
const propOpts = () => optUniq(L('props').sort((a, b) => a.name.localeCompare(b.name, 'ar')).map(p => ({ v: p.id, t: p.name })), propMark);
const unitOpts = pid => L('units').filter(u => (!pid || u.propId === pid) && rentable(u)).sort((a, b) => unitLabel(a).localeCompare(unitLabel(b), 'ar', { numeric: true })).map(u => ({ v: u.id, t: unitLabel(u) + (u.split ? ' (مقسمة: كاملة)' : '') }));
// للكشوف والتصفية وسندات الصرف: مع العقارات المنقولة
const mvProps = () => Object.values(S.props).filter(p => !p.void && p.moved && isMv(p.id)).sort((a, b) => String(b.moved.date).localeCompare(String(a.moved.date)));
const propOptsA = () => [...propOpts(), ...mvProps().map(p => ({ v: p.id, t: p.name + ' (منقول)' }))];
const unitOptsA = () => [...unitOpts(), ...mvProps().flatMap(p => propUnits(p.id).filter(rentable).map(u => ({ v: u.id, t: unitLabel(u) + ' (منقول)' })))];
const tenOpts = (f = () => 1) => optUniq(L('tenants').filter(f).sort((a, b) => a.name.localeCompare(b.name, 'ar')).map(t => ({ v: t.id, t: t.name + (t.phone ? ' · ' + t.phone : '') })), id => { const l = tenantLeases(id).find(x => leaseOn(x)) || tenantLeases(id)[0]; return (l && unitLabel(unit(l.unitId))) || idT(ten(id).civil); });

function editTenant(id) {
  const o = S.tenants[id] || {};
  openForm({ title: id ? 'تعديل مستأجر' : 'إضافة مستأجر', values: o, draft: id ? null : 'tenant', fields: [
    { k: 'name', label: 'الاسم الكامل', req: 1, full: 1 }, { k: 'civil', label: ctry().id[0] }, { k: 'phone', label: 'الهاتف', type: 'tel' },
    { k: 'nat', label: 'الجنسية' }, { k: 'kind', label: 'النوع', type: 'select', opts: ['فرد', 'شركة'] }, { k: 'work', label: 'جهة العمل' }, { k: 'email', label: 'البريد الإلكتروني', type: 'email' }, { k: 'notes', label: 'ملاحظات', type: 'textarea' }],
    onSave: v => { v.civil = v.civil === o.civil ? v.civil : idFix(v.civil); const ie = bad('civil', idErr(v.civil, o.civil)); if (ie) return ie;
      dupGate('tenants', v, id).then(r => { if (!r) return; formDone(); if (r.use) { tenantDrawer(r.use); toast(id ? 'لم يُحفظ تعديلك. هذا المستأجر الموجود' : 'لم تُنشأ نسخة ثانية. هذا المستأجر الموجود', 'info'); return; } const n = { ...o, ...v, ...r, id: id || uid() }; save('tenants', n); toast((id ? 'تم حفظ ' : 'تمت إضافة ') + svNm('tenants', n)); });
      return 'wait'; },
    live: (frm, e) => nameHint(frm, e, 'name', id),
    delOp: 'people.void', ...archBtn('tenants', id), onDelete: id && (() => { remove('tenants', id); toast('تمت أرشفة ' + svNm('tenants', o) + '. يُسترجع من ' + ARCH_AT); if (location.hash === '#t-' + id) go('tenants'); }) });
}
/* ---------- المستأجر في مكان واحد: شاشة «مستأجر جديد» (بياناته + الوحدة + العقد + التحصيل) وبطاقة المستأجر ---------- */
// عقد يُدخل أو تُعدَّل نهايته إلى تاريخ مضى (0.80.0): يُسأل هل المستأجر ما زال في الوحدة. «لا» = تسليم بتاريخ النهاية فلا يُحسب بعدها شيء
const stayRow = v => !v.end || v.end >= today() ? '' : v.evicted ? 'خرج، ولا يُحسب شيء بعد النهاية' : 'ما زال في الوحدة، ويستمر الإيجار شهرياً';
const stayFld = { k: 'stayQ', label: 'العقد منتهٍ. هل المستأجر ما زال في الوحدة؟', type: 'select', opts: [{ v: 'in', t: 'نعم، ما زال فيها' }, { v: 'out', t: 'لا، خرج' }], blank: '- اختر -' };
/* مدة العقد (0.85.0): قائمة تحسب النهاية = آخر يوم في المدة. لا تُحفظ مع العقد (المحفوظ البداية والنهاية كما كانا)، والنهاية تبقى قابلة للتعديل */
const DUR_OPTS = [['6', '6 أشهر'], ['12', 'سنة'], ['24', 'سنتان'], ['36', '3 سنوات'], ['48', '4 سنوات'], ['60', '5 سنوات'], ['c', 'مخصصة']].map(([v, t]) => ({ v, t }));
const durFld = { k: 'dur', label: 'مدة العقد', type: 'select', opts: DUR_OPTS };
// بداية آخر الشهر التي لا يوم مقابلاً لها (31-8 + 6 أشهر) تنتهي بآخر يوم في شهر النهاية
const durEnd = (start, n) => { const e = addM(start, +n); return e.slice(8) < start.slice(8) ? e : addD(e, -1); };
const durOf = (start, end) => (start && end && DUR_OPTS.find(o => o.v !== 'c' && durEnd(start, o.v) === end) || { v: 'c' }).v;
function durLive(frm, ev) {
  const k = ev && ev.target && ev.target.name, q = frm.querySelector('[name=dur]'), s = frm.querySelector('[name=start]'), e = frm.querySelector('[name=end]');
  if (!q || !s || !e || !['start', 'end', 'dur'].includes(k) || !(s.value >= '1900')) return;
  if (k === 'end') { q.value = durOf(s.value, e.value); return; }
  if (q.value === 'c') { if (k === 'start') q.value = durOf(s.value, e.value); return; }
  e.value = durEnd(s.value, q.value); const h = e.closest('label').querySelector('[data-hj]'); if (h) h.textContent = hj(e.value);
}
const stayAsk = (o, end) => !!end && end < today() && !(o.id && (o.end === end || o.evicted));
function stayLive(frm, o) { const q = frm.querySelector('[name=stayQ]'), e = frm.querySelector('[name=end]'); if (!q || !e) return; const on = stayAsk(o, e.value); q.closest('label').style.display = on ? '' : 'none'; if (!on) q.value = ''; }
function stayPick(v, o) { const q = v.stayQ; delete v.stayQ; if (!stayAsk(o, v.end)) return ''; if (!q) { stayLive($('#frm'), o); return bad('stayQ', 'نهاية العقد مضت. حدد هل المستأجر ما زال في الوحدة'); } if (q === 'out') v.evicted = { date: v.end, note: 'خرج قبل تسجيل العقد', ...stamp() }; return ''; }
const vacOpts = () => L('units').filter(u => rentable(u) && !leaseClash(u.id, today(), u.type === 'شاليه' ? today() : '9999')).sort((a, b) => unitLabel(a).localeCompare(unitLabel(b), 'ar', { numeric: true })).map(u => ({ v: u.id, t: unitLabel(u) + (u.split ? ' (الشقة كاملة)' : '') + (u.rent ? ' · ' + kd(u.rent) : '') }));
// قيمة سطر «منتهٍ والمستأجر باقٍ» في قائمة وحدات العقد الجديد: ليست وحدة، بل عقد يُفتح
const HELD_V = 'held:';
const COLLECT = ['لا شيء الآن', 'التأمين فقط', 'أول إيجار فقط', 'التأمين وأول إيجار'];
function newTenant(preset = {}) {
  if (!L('units').length) { toast('أضف عقاراً أولاً'); return; }
  if (!preset.per && preset.unitId && SHORT[defPer(unit(preset.unitId))]) return editBooking(null, preset);
  const vo = vacOpts();
  const o = { start: today(), kind: 'فرد', collect: COLLECT[0], method: M1(), per: 'm', ...preset };
  if (o.unitId && !o.rent) o.rent = unit(o.unitId)?.rent || '';
  if (!o.end) o.end = durEnd(o.start, 12);
  openForm({ title: 'مستأجر جديد', values: { ...o, dur: durOf(o.start, o.end), ...taxVals(o), ...payVals({}), ...rentVals({}, 1) }, draft: Object.keys(preset).length ? null : 'newTenant', saveText: 'متابعة للتأكيد', fields: [
    { k: '_s1', type: 'sep', label: '1. بيانات المستأجر' },
    { k: 'name', label: 'الاسم الكامل', req: 1, full: 1 }, { k: 'phone', label: 'الهاتف', type: 'tel', req: 1 }, { k: 'civil', label: ctry().id[0] },
    { k: 'kind', label: 'النوع', type: 'select', opts: ['فرد', 'شركة'] }, { k: 'nat', label: 'الجنسية' },
    { k: '_s2', type: 'sep', label: '2. الوحدة وشروط العقد' },
    { k: 'unitId', label: 'الوحدة الشاغرة', type: 'select', opts: vo, blank: vo.length ? '- اختر الوحدة -' : '- لا توجد وحدات شاغرة -', req: 1, full: 1 },
    { k: 'start', label: 'بداية العقد', type: 'date', req: 1 }, durFld, { k: 'end', label: 'نهاية العقد', type: 'date' }, stayFld,
    { k: 'per', label: 'نوع الإيجار', type: 'select', opts: PER_OPTS }, { k: 'rent', label: PER[perOf(o)].l + ' (' + CUR + ')', type: 'number', req: 1 }, ...taxFields(o), ...payFields(), { k: 'deposit', label: 'التأمين (' + CUR + ')', type: 'number' },
    { k: 'purpose', label: 'الغرض', type: 'select', opts: ['سكن عائلي', 'سكن عزاب', 'تجاري', 'مكتبي', 'تخزين'] }, { k: 'no', label: 'رقم العقد (اختياري)' },
    { k: 'notes', label: 'شروط خاصة (تُطبع في العقد)', type: 'textarea' }, ...adjFields(), { k: '_rc', type: 'sep', label: 'حالات خاصة (اختياري)' }, ...rentFields(),
    ...costFields('c_', o.unitId ? prop(unit(o.unitId)?.propId) : null), ...mgFields(),
    { k: '_s3', type: 'sep', label: '3. التحصيل الآن (اختياري)' },
    { k: 'collect', label: 'تحصيل', type: 'select', opts: COLLECT }, { k: 'method', label: 'طريقة الدفع', type: 'select', opts: METH() }],
    live: (frm, e) => { perLive(frm, e); durLive(frm, e); stayLive(frm, o); nameHint(frm, e, 'name'); },
    onSave: v => {
      delete v.dur; v.civil = idFix(v.civil); const ie = bad('civil', idErr(v.civil)); if (ie) return ie;
      if (v.end && v.end < v.start) return bad('end', 'نهاية العقد قبل بدايته');
      const sq = stayPick(v, {}); if (sq) return sq;
      if (!(v.rent > 0)) return bad('rent', 'اكتب ' + PER[perOf(v)].l);
      const me0 = mgErr(v) || payPick(v) || rentPick(v, {}); if (me0) return me0;
      const costs = costPick(v), onT = costTen({ unitId: v.unitId, costs });
      const clash = bad('no', noUsed(v.no, '')) || bad(['unitId', 'start'], leaseClash(v.unitId, v.start, v.end)); if (clash) return clash;
      const ab = adjBuild({ start: v.start, per: perOf(v), rent: v.rent }, adjRows(v)); if (ab.err) return ab.err; const oa = oddAdj({ rent: v.rent }, adjRows(v)); delete v.disc; delete v.addn; if (ab.list.length) v.adj = ab.list;
      taxPick(v); const ci = COLLECT.indexOf(v.collect), dep = (ci === 1 || ci === 3) ? num(v.deposit) : 0, first = (ci === 2 || ci === 3) ? rentG(v, v.start) : 0;
      if ((ci === 1 || ci === 3) && !(dep > 0)) return bad('deposit', 'اكتب مبلغ التأمين لتحصيله');
      if (dep + first > 0 && !can('txns.create')) return NOTX;
      { const od = oddLease(v) || oa; if (od) return od; }
      const oq = oddRec();
      const total = dep + first;
      landGate(v.unitId, v.start, v.end).then(lk => lk && dupGate('tenants', v).then(r => { if (!r) return; const xt = r.use && ten(r.use);
      confirmOp({ op: 'lease', title: xt ? 'تأجير الوحدة لمستأجر موجود' : 'تسجيل مستأجر جديد وتأجير الوحدة', amount: total || v.rent, amountLabel: total ? 'المحصَّل الآن' : PER[perOf(v)].l,
        rows: [...(xt ? [['المستأجر', xt.name + ' (الموجود، تبقى بياناته)'], ['الهاتف', xt.phone]] : [['المستأجر', v.name + (v.kind === 'شركة' ? ' (شركة)' : '')], ['الهاتف', v.phone], [idL(v.civil), v.civil], ['سُجّل رغم التشابه', r.dupOk && r.dupOk.reason]]), ['العقار / الوحدة', unitLabel(unit(v.unitId))], lk.row, ['من', v.start + hjS(v.start)], ['إلى', v.end ? v.end + hjS(v.end) : 'مفتوح'], ['المستأجر بعد النهاية', stayRow(v)], ['نوع الإيجار', PER[perOf(v)].t + ' مقدماً'], ...payInfo(v, 1), [PER[perOf(v)].l, kdc(v.rent)], ...taxInfo(v), ...adjInfo(v), ...rentInfo(v), ...depPlanRows(v), ['التأمين', v.deposit ? kdc(v.deposit) : ''], ['على المستأجر', onT.length ? onT.join('، ') : 'لا شيء (شامل في الإيجار)'],
          ...mgInfo(v), ['تحصيل التأمين', dep ? kdc(dep) + ' · ' + v.method : ''], ['تحصيل أول إيجار', first ? kdc(first) + ' · ' + v.method : '']],
        okText: 'تأكيد',
        onOk: () => noGate(v.no, '', () => {
          formDone();
          const t = xt || { id: uid(), name: v.name, phone: v.phone, civil: v.civil, kind: v.kind, nat: v.nat, created: stamp(), ...r };
          S.tenants[t.id] = t;
          const u = unit(v.unitId), l = mgClean({ id: uid(), unitId: v.unitId, tenantId: t.id, start: v.start, end: v.end, per: perOf(v), rent: v.rent, deposit: v.deposit, purpose: v.purpose, notes: v.notes, no: v.no, ...(Object.keys(costs).length ? { costs } : {}), ...(v.tax ? { tax: v.tax } : {}), ...(v.pay ? { pay: v.pay } : {}), ...(v.adj ? { adj: v.adj } : {}), ...Object.fromEntries(RENT_K.filter(k => v[k]).map(k => [k, v[k]])), ...(v.evicted ? { evicted: v.evicted } : {}), ...oq, ...lk.rec, mgFrom: v.mgFrom, prevDue: v.prevDue, prevPaid: v.prevPaid, depAt: v.depAt, created: stamp() });
          if (!l.no) noAuto(l, leaseNo());
          S.leases[l.id] = l;
          let lastIn = null;
          [[dep, 'تأمين', withNo('تأمين العقد', l.no)], [first, 'إيجار', withNo('أول إيجار للعقد', l.no)]].forEach(([a, cat, note]) => { if (!(a > 0)) return;
            const x = { id: uid(), kind: 'in', date: today(), amount: a, cat, method: v.method, unitId: u.id, propId: u.propId, leaseId: l.id, tenantId: t.id, note, ...stamp() }; noAuto(x, nextNo('in')); S.txns[x.id] = x; lastIn = x; });
          C = null; persist(); render(); toast((xt ? 'تم تأجير الوحدة ' + (u?.no || '') + ' للمستأجر الموجود ' + t.name : 'تم تسجيل المستأجر ' + t.name + ' وتأجير الوحدة ' + (u?.no || '')));
          tenantDrawer(t.id);
        }) }); }));
      return 'wait';
    } });
}
// بطاقة المستأجر صفحة (0.10.7، قرار المستخدم): #t-<id>
const heldEv = (l, c) => heldOn(l) && !l.moved && !l.evicted ? `<button class="${c}" data-act="evict" data-id="${esc(l.id)}">إنهاء وتسليم</button>` : '';
const swBtns = (l, c) => swNew(l) ? '' : `<button class="${c}" data-act="${heldOn(l) ? 'renewHeld' : 'renew'}" data-id="${esc(l.id)}">تجديد</button>${canSwap(l) ? `<button class="${c}" data-act="newLease" data-id="${esc(l.id)}" title="ينهي العقد القديم ويبدأ عقداً جديداً باسم إدارتكم">عقد جديد</button>` : ''}`;
function tenantDrawer(id) { if (!ten(id)) return; closeDrawer(); location.hash = '#t-' + id; }
function tenantHtml(id) {
  const t = ten(id); if (!t) return '';
  const ls = tenantLeases(id).sort((a, b) => b.start.localeCompare(a.start)), on = ls.filter(l => leaseOn(l) || (l.start > today() && !lMoved(l))), old = ls.filter(l => !on.includes(l));
  const ar = tenantArrears(id), lt = tenantLate(id), k = lt > EPS ? 'late' : on.length ? 'ok' : 'vac';
  const fact = factH, dl = num(sum(ls, depLate)), dsh = num(sum(ls, depShort));
  const pays = allTx().filter(x => x.tenantId === id && x.kind === 'in' && !x.void).sort((a, b) => (b.date + b.no).localeCompare(a.date + a.no)).slice(0, 5);
  const tel = String(t.phone || '').replace(/[^\d+]/g, '');
  const html = `<div class="dh c-${k}"><div><div style="font-size:var(--fs-label)">${t.kind === 'شركة' ? 'شركة' : t.guest ? 'ضيف (حجوزات)' : 'مستأجر'}${t.nat ? ' · ' + esc(t.nat) : ''}</div><big>${esc(t.name)}</big><b>${t.guest && ar > EPS ? 'عليه ' + kdc(ar) : lt > EPS ? (dl > EPS ? 'إيجار متأخر ' : 'متأخر ') + kdc(lt) + (ar - lt > EPS ? ' · مستحق ' + kdc(num(ar - lt)) : '') : ar > EPS ? 'مستحق ' + kdc(ar) : ar < -EPS ? 'رصيد مقدّم ' + kdc(-ar) : on.length ? (on.every(freeNow) ? 'شهر مجاني' : 'مسدد') : t.guest ? 'لا يقيم الآن' : 'بلا عقد ساري'}${dl > EPS ? ' · تأمين متأخر ' + kdc(dl) : ''}${dsh > EPS ? ' · تأمين غير محصّل ' + kdc(dsh) : ''}</b></div></div>
  <div class="db">
  <dl class="facts" style="margin:0">${fact('الهاتف', tel ? `<a class="tel" href="tel:${esc(tel)}"><bdi dir="ltr">${esc(t.phone)}</bdi></a>` : '')}${fact(idL(t.civil), esc(idT(t.civil)))}${fact('جهة العمل', esc(t.work || ''))}${fact('البريد', esc(t.email || ''))}${dupFact(t)}</dl>
  ${on.length ? on.map(l => { if (isBk(l)) return bkBlock(l); const a = lateA(l), du = dueA(l); return `<div class="tl"><div class="tl-h"><b>${esc(unitLabel(unit(l.unitId)))}</b>${leaseState(l)}</div>
    <dl class="facts">${fact('رقم العقد', esc(noS(l)))}${fact('نوع الإيجار', PER[perOf(l)].t)}${fact(rentLbl(l), esc(kdc(rentNow(l))))}${taxInfo(l).map(([k, v]) => fact(esc(k), esc(v))).join('')}${[...adjInfo(l), ...rentInfo(l)].map(([k, v]) => fact(esc(k), esc(v))).join('')}${depFacts(l, fact)}${fact('المدة', esc(dmy(l.start) + ' إلى ' + (l.end ? dmy(l.end) : 'مفتوح')))}${HJ() ? fact('المدة بالهجري', esc(hj(l.start) + ' إلى ' + (l.end ? hj(l.end) : 'مفتوح'))) : ''}${fact('التأمين', l.deposit ? esc(kdc(l.deposit)) : '')}${depShort(l) > EPS ? fact('تأمين غير محصّل', esc(kdc(depShort(l))), 'vac') : ''}${mgInfo(l).map(([k, v]) => fact(k, esc(v))).join('')}${swOld(l) ? fact('حلّ محل العقد', esc(swOld(l).no || '-')) : ''}${swNew(l) ? fact('يحل محله', esc((swNew(l).no || '-') + ' من ' + dmy(l.moved.date))) : ''}${fact('على المستأجر', esc(costTen(l).join('، ') || 'لا شيء (شامل في الإيجار)'))}${fact('أكمل رغم تنبيه أملاك الدولة', esc(landTxt(l)))}${heldOn(l) ? fact('بعد نهاية العقد', esc(heldTxt(l)), 'held') : ''}${payInfo(l).map(([k, v]) => fact(esc(k), esc(v))).join('')}${du > EPS ? fact('مستحق في مهلته', esc(kdc(du)), 'vac') : ''}${fact('المتأخر', a > EPS ? esc(kdc(a)) : 'لا يوجد', a > EPS ? 'late' : 'ok')}</dl>
    <div class="dacts"><button class="btn" data-act="collect" data-id="${esc(l.id)}">تحصيل</button>${swBtns(l, 'btn alt')}<button class="btn alt" data-act="editLease" data-id="${esc(l.id)}">تعديل العقد</button><button class="btn alt" data-act="leaseDoc" data-id="${esc(l.id)}">طباعة العقد</button>${pkgBtn(l, 'btn alt')}${extraBtn(l)}${feeBtn(l)}${l.evicted ? evFixBtn(l, 'btn alt') : heldOn(l) && l.moved ? '' : `<button class="btn no" data-act="evict" data-id="${esc(l.id)}">${heldOn(l) ? 'إنهاء وتسليم' : 'إخلاء'}</button>`}</div></div>`; }).join('')
    : `<div class="tl"><p style="margin:0 0 8px">لا يوجد ${t.guest ? 'حجز قادم' : 'عقد ساري'} لهذا ${t.guest ? 'الضيف' : 'المستأجر'}.</p><div class="dacts"><button class="btn" data-act="${t.guest ? 'bookTen' : 'leaseTen'}" data-id="${esc(id)}">${t.guest ? 'حجز جديد له' : 'تأجير وحدة له'}</button>${t.guest ? '' : `<button class="btn alt" data-act="bookTen" data-id="${esc(id)}">حجز قصير له</button>`}</div></div>`}
  <div><b>آخر الدفعات</b>${pays.length ? pays.map(x => `<div class="lrow"><span>${esc(dmy(x.date))} · ${esc(x.no)} · ${esc(x.cat)}</span><span class="acts">${st('ok', kd(x.amount))}<button class="btn sm alt" data-act="rcpt" data-id="${esc(x.id)}">الإيصال</button></span></div>`).join('') : '<p class="mute" style="margin:4px 0">لا توجد دفعات مسجلة.</p>'}</div>
  ${old.length ? `<div><b>${old.every(isBk) ? 'حجوزات سابقة' : 'عقود وحجوزات سابقة'}</b>${old.map(l => isBk(l) ? `<button type="button" class="lrow" data-act="bk" data-id="${esc(l.id)}"><span>${esc(unitLabel(unit(l.unitId)))} · حجز ${esc(dmy(l.start))} (${nights(l.start, addD(l.end, 1))} ليلة)</span>${st(...bkState(l))}</button>` : `<div class="lrow"><span>${esc(unitLabel(unit(l.unitId)))} · ${esc(dmy(l.start))} إلى ${esc(l.end ? dmy(l.end) : '')}</span>${lMoved(l) && mvLive(l, mvDate(l)) ? st('ink', 'منقول') : l.evicted ? `<span class="acts">${l.fin ? st('ink', 'منتهٍ بمخالصة') : st('vac', 'أُخليت')}${arrears(l) > EPS ? arrState(arrears(l), lateA(l), freeNow(l), depLate(l)) : ''}${pkgBtn(l, 'btn sm alt', 'الحزمة')}${finBtn(l, 'btn sm alt')}${evFixBtn(l, 'btn sm alt')}</span>` : swNew(l) ? `<span class="acts">${st('ink', 'حلّ محله ' + (swNew(l).no || 'عقد جديد'))}${arrears(l) > EPS ? arrState(arrears(l), lateA(l), freeNow(l), depLate(l)) + `<button class="btn sm" data-act="collect" data-id="${esc(l.id)}">تحصيل</button>` : ''}</span>` : st('late', 'منتهي')}</div>`).join('')}</div>` : ''}
</div>`;
  const acts = `<button class="btn alt" data-act="stmtTen" data-id="${esc(id)}">كشف حساب</button><button class="btn alt" data-act="editTenant" data-id="${esc(id)}">تعديل البيانات</button>${tel ? `<a class="btn alt" href="https://wa.me/${esc(tel.replace(/^\+/, '').replace(/^(\d{8})$/, '965$1'))}" target="_blank" rel="noopener">واتساب</a>` : ''}${mergeBtn('tenants', id)}`;
  if (tnTabId !== id) { tnTabId = id; tnTab = 'card'; }
  const tabs = `<div class="tabs pg-tabs" role="tablist">${[['card', 'بيانات المستأجر'], ['docs', 'المستندات']].map(([k, n]) => `<button role="tab" aria-selected="${tnTab === k}" class="${tnTab === k ? 'on' : ''}" data-act="tnTab" data-id="${k}">${n}</button>`).join('')}</div>`;
  return `<h1>${esc(t.name)}</h1><div class="bar">${acts}</div>${tabs}${tnTab === 'docs' ? docsPanel(tenantDocs(id), { tenantId: id }) : `<section class="card tpage">${html}</section>`}`;
}
// تأجير: يمكن كتابة اسم مستأجر جديد مباشرة بدل اختياره
function editLease(id, preset = {}) {
  if (id && S.leases[id]?.fin) { toast('العقد منتهٍ بمخالصة معتمدة ولا يتعدل', 'info'); return; }
  const adv = id && preset._add; // التعديل بملحق على عقد موقّع
  if (id && !adv && leaseLocked(id)) { closeDrawer(); toast('العقد موقّع ومقفل. التعديل بنسخة محدّثة أو ملحق من صفحة المستند', 'info'); go('d-' + leaseDocId(id)); return; }
  if (isBk(S.leases[id])) return editBooking(id);
  if (!id && !preset.per && preset.unitId && SHORT[defPer(unit(preset.unitId))]) return editBooking(null, preset);
  const o = S.leases[id] || { start: today(), per: 'm', ...preset };
  if (!L('units').length) { toast('أضف عقاراً أولاً'); return; }
  if (!id && o.unitId && !o.rent) o.rent = unit(o.unitId)?.rent || '';
  if (!id && !o.end) o.end = durEnd(o.start, 12);
  const op = id ? 'edit' : preset._op || 'lease', ol = preset._old ? S.leases[preset._old] : null, hl = ol && op === 'renew', olT = !!(ol && !hl && ol.tax); // hl: تجديد عقد منتهٍ والمستأجر باقٍ (0.80.0)
  // العقد الجديد (0.83.2): الشاغرة وحدها تُختار، وبعدها «منتهٍ والمستأجر باقٍ» واختيارها يفتح الوحدة بعقدها (تجديد أو إنهاء وتسليم)، والعقد الساري لا يظهر.
  // ووحدة غير مؤجرة الآن فُتح النموذج منها تبقى فيه. والتعديل والتجديد بكل الوحدات
  const vo = op === 'lease' ? vacOpts() : null;
  if (vo && o.unitId && !unitLease(o.unitId) && !vo.some(x => x.v === o.unitId)) vo.unshift(...unitOpts().filter(x => x.v === o.unitId));
  const held = vo ? L('leases').filter(l => heldOn(l) && !l.moved && !l.evicted && rentable(unit(l.unitId))).map(l => ({ v: HELD_V + l.id, t: '● ' + (ten(l.tenantId)?.name || '-') + ' · ' + unitLabel(unit(l.unitId)), cls: 'opt-held' })).sort((a, b) => a.t.localeCompare(b.t, 'ar', { numeric: true })) : [];
  const uo = !vo ? unitOpts() : !held.length ? vo : [{ t: 'الشاغرة (' + vo.length + ')', items: vo }, { t: HELD + ' (تفتح العقد)', items: held }];
  openForm({ title: adv ? 'تعديل العقد بملحق: ' + adv.title : id ? 'تعديل عقد إيجار' : ol && !hl ? 'عقد جديد بدل العقد ' + (ol.no || '') : op === 'renew' ? 'تجديد عقد' : 'عقد إيجار جديد', values: { ...o, dur: durOf(o.start, o.end), ...costVals(o.costs), ...taxVals(o, !!id || olT), ...payVals(o, !!id), ...rentVals(o, !id) }, saveText: 'متابعة للتأكيد', fields: [
    ...(ol ? [{ k: '_o', type: 'sep', label: (ten(ol.tenantId)?.name || '') + ' · ' + unitLabel(unit(ol.unitId)) + (hl ? ' · انتهى في ' + dmy(ol.end) + ' والمستأجر باقٍ' : ' · القديم ينتهي قبل بداية الجديد بيوم') }] : [{ k: 'unitId', label: vo ? 'الوحدة الشاغرة' : 'الوحدة', type: 'select', opts: uo, blank: vo ? (vo.length ? '- اختر الوحدة -' : '- لا توجد وحدات شاغرة -') : undefined, req: 1, full: 1 },
    { k: 'tenantId', label: 'المستأجر', type: 'select', opts: tenOpts(), blank: '- مستأجر جديد (اكتب اسمه بالأسفل) -', full: 1 }]),
    ...(id || ol ? [] : [{ k: 'newName', label: 'اسم المستأجر الجديد' }, { k: 'newPhone', label: 'هاتفه', type: 'tel' }]),
    { k: 'start', label: 'بداية العقد', type: 'date', req: 1 }, durFld, { k: 'end', label: 'نهاية العقد', type: 'date' }, stayFld,
    { k: 'per', label: 'نوع الإيجار', type: 'select', opts: ol ? PER_OPTS.filter(x => !SHORT[x.v]) : PER_OPTS }, { k: 'rent', label: PER[perOf(o)].l + ' (' + CUR + ')', type: 'number', req: 1 }, ...taxFields(o, !!id || olT), ...payFields(!!id), { k: 'deposit', label: 'مبلغ التأمين (' + CUR + ')', type: 'number' },
    { k: 'no', label: 'رقم العقد' }, { k: 'purpose', label: 'الغرض', type: 'select', opts: [...new Set([o.purpose, 'سكن عائلي', 'سكن عزاب', 'تجاري', 'مكتبي', 'تخزين'].filter(Boolean))] }, { k: 'notes', label: 'شروط خاصة (تُطبع في العقد)', type: 'textarea' }, ...(id || op !== 'lease' ? [] : adjFields()), { k: '_rc', type: 'sep', label: 'حالات خاصة (اختياري)' }, ...rentFields(), ...costFields('c_', o.unitId ? prop(unit(o.unitId)?.propId) : null), ...(op === 'renew' ? [] : ol ? mgFields().slice(-1) : mgFields())],
    live: (frm, e) => { const pick = e && e.target && e.target.name === 'unitId' ? e.target.value : ''; if (pick.startsWith(HELD_V)) { const l = S.leases[pick.slice(HELD_V.length)]; closeForm(); unitDrawer(l.unitId); return; }
      perLive(frm, e); durLive(frm, e); stayLive(frm, id ? o : {}); nameHint(frm, e, 'newName'); },
    onSave: v => {
      delete v.dur;
      if (v.end && v.end < v.start) return bad('end', 'نهاية العقد قبل بدايته');
      if (ol) { Object.assign(v, { unitId: ol.unitId, tenantId: ol.tenantId }); if (v.taxFrom === o.start) v.taxFrom = v.start; if (v.start <= ol.start) return bad('start', 'بداية العقد الجديد يجب أن تكون بعد بداية القديم (' + dmy(ol.start) + ')'); if (ol.mgFrom && v.start < ol.mgFrom) return bad('start', 'بداية العقد الجديد قبل استلامكم الإدارة (' + dmy(ol.mgFrom) + ')'); }
      const sq = stayPick(v, id ? o : {}); if (sq) return sq;
      if (!(v.rent > 0)) return bad('rent', 'اكتب ' + PER[perOf(v)].l);
      if (id && [o.start, ...adjOn(o).map(x => x.from)].some(d => num(sum(adjOn(o).filter(x => x.sign < 0 && d >= x.from && !(x.to && d >= x.to)), x => x.a)) > num(v.rent))) return bad('rent', 'مجموع الخصم على العقد أكبر من هذا الإيجار. عدّل الخصم أولاً');
      if (noKey(v.no) !== noKey(o.no)) { const du = bad('no', noUsed(v.no, id)); if (du) return du; }
      v.per = perOf(v); const me0 = mgErr(v, id) || payPick(v) || rentPick(v, id ? o : {}) || (id ? rentLocked(o, { ...o, ...v, free: v.free, steps: v.steps }) : ''); if (me0) return me0;
      const nid = id || uid();
      const clash = bad(['unitId', 'start'], leaseClash(v.unitId, v.start, v.end, ol ? ol.id : nid)); if (clash) return clash;
      const { newName, newPhone, disc, addn, ...rest } = v; const ab = adjBuild({ start: rest.start, per: rest.per, rent: rest.rent }, adjRows({ disc, addn })); if (ab.err) return ab.err; if (ab.list.length) rest.adj = ab.list; taxPick(rest); rest.costs = costPick(rest); const onT = costTen(rest);
      if (!rest.tenantId && !newName) return bad(['newName', 'tenantId'], 'اختر المستأجر أو اكتب اسم مستأجر جديد');
      { const od = oddLease(rest, ol || o, !!id) || oddAdj({ rent: rest.rent }, adjRows({ disc, addn })); if (od) return od; }
      const oq = oddRec(id && o);
      const { _op, _old, tax: _tx, pay: _py, pro: _pr, cal: _ca, free: _fr, steps: _sp, depPlan: _dp, ntc: _nt, ...base } = o;
      const oe = ol && (ol.end && ol.end < v.start ? ol.end : addD(v.start, -1)), on = ol && { ...ol, end: oe, moved: { sw: 1, to: nid, date: v.start, end: ol.end || '', ...stamp() } }, ob = ol ? swBal(on) : 0, oc = ol ? charges(on, hl ? addD(v.start, -1) : oe) : [], lc = oc[oc.length - 1], pe = lc ? perEnd(ol, lc.date, lc.h, lc.till) : '', oh = num(sum(oc.filter(c => c.h), c => c.amount));
      if (hl && v.start <= ol.end) return bad('start', 'التجديد يبدأ بعد نهاية العقد (' + dmy(ol.end) + ')');
      if (hl && pe >= v.start && v.start !== addD(ol.end, 1)) return bad('start', 'الإيجار محسوب على العقد القديم حتى ' + dmy(pe) + '. ابدأ التجديد في ' + dmy(addD(ol.end, 1)) + ' أو ' + dmy(addD(pe, 1)));
      const isNew = !rest.tenantId;
      landGate(v.unitId, v.start, v.end, id ? o : null).then(lk => lk && (isNew ? dupGate('tenants', { name: newName, phone: newPhone }) : Promise.resolve({})).then(r => { if (!r) return; if (r.use) rest.tenantId = r.use;
      confirmOp({ op, amount: rest.rent, amountLabel: PER[rest.per].l, rows: [...(ol ? [['العقد القديم', (ol.no || '-') + (hl ? ' انتهى في ' : ' ينتهي في ') + dmy(oe)], ['شهور بعد نهايته تبقى على القديم', oh > EPS ? kdc(oh) : ''], ['متأخرات تبقى على القديم', ob > EPS ? kdc(ob) : ''], ['مقدّم ينتقل إلى الجديد', ob < -EPS ? kdc(-ob) : ''], ['تنبيه', pe && pe >= v.start ? 'الإيجار مستحق على القديم حتى ' + dmy(pe) + '، والجديد يُحسب من ' + dmy(v.start) + '. الأفضل أن يبدأ الجديد في ' + dmy(addD(pe, 1)) : '']] : []), ['العقار / الوحدة', unitLabel(unit(rest.unitId))], lk.row, ['المستأجر', rest.tenantId ? ten(rest.tenantId)?.name + (r.use ? ' (الموجود)' : '') : newName + ' (جديد)'], ['سُجّل رغم التشابه', r.dupOk && r.dupOk.reason], ['من', rest.start + hjS(rest.start)], ['إلى', rest.end ? rest.end + hjS(rest.end) : 'مفتوح'], ['المستأجر بعد النهاية', id && o.evicted ? '' : stayRow(rest)], ['نوع الإيجار', PER[rest.per].t + ' مقدماً'], ...payInfo(rest, 1).slice(0, id ? 1 : 2), ...taxInfo(rest), ...adjInfo(rest), ...rentInfo(rest), ['التأمين', rest.deposit ? kdc(rest.deposit) : ''], ...depPlanRows(rest), ['الغرض', rest.purpose], ...mgInfo(rest), ['على المستأجر', onT.length ? onT.join('، ') : 'لا شيء (شامل في الإيجار)']],
        okText: ol && !hl ? 'تأكيد العقد الجديد' : op === 'renew' ? 'تأكيد التجديد' : op === 'edit' ? 'تأكيد التعديل' : 'تأكيد التأجير',
        onOk: () => noGate(noKey(rest.no) !== noKey(o.no) ? rest.no : '', nid, () => {
          closeForm();
          if (!rest.tenantId) { const t = { id: uid(), name: newName, phone: newPhone || '', kind: isCom(prop(unit(rest.unitId)?.propId)) ? 'شركة' : 'فرد', created: stamp(), ...r }; S.tenants[t.id] = t; rest.tenantId = t.id; }
          // العقد القائم لا يفقد رقمه إن مُسحت الخانة. والرقم المكتوب ليس مبدئياً
          if (!rest.no) { if (id && o.no) rest.no = o.no; else noAuto(rest, leaseNo()); } else if (rest.no !== o.no) delete base.noTmp;
          if (ol) S.leases[ol.id] = on;
          if (!id) delete base.oddOk; const nl = mgClean({ ...base, ...rest, ...oq, ...lk.rec, id: nid, ...(ol ? { from: ol.id } : {}), ...(id ? {} : { created: stamp() }) });
          if (adv) {
            const ch = leaseChg(o, nl); if (!ch.length) { toast('لم يتغير شيء في العقد، فلم يُنشأ ملحق', 'info'); return; }
            const a = addRec(docGet(leaseDocId(id)), { ...adv, note: [adv.note, ch.join('\n')].filter(Boolean).join('\n') }, id);
            S.docs[a.id] = a; save('leases', nl); toast('عُدّل العقد بالملحق ' + a.no + '. اطبعه ووقّعه'); go('d-' + a.id); return;
          }
          save('leases', nl); toast(() => { const x = S.leases[nid] || nl, w = ' · ' + (ten(x.tenantId)?.name || '') + ' · ' + unitLabel(unit(x.unitId)); return (ol && !hl ? noW('تم العقد الجديد', x) + '، وانتهى القديم في ' + dmy(oe) : noW(op === 'renew' ? 'تم تجديد العقد' : op === 'edit' ? 'تم حفظ العقد' : 'تم تسجيل العقد', x)) + w; });
        }) }); }));
      return 'wait';
    },
    deleteText: 'إلغاء العقد', delOp: 'people.void', delChk: () => allTx().some(t => t.leaseId === id) ? 'على العقد سندات مسجلة، لا يمكن إلغاؤه. استخدم «إخلاء الوحدة» لإنهائه' : can('people.void') ? '' : OPDENY, onDelete: id && !adv && (() => { setTimeout(() => cancelRec('leases', id, withNo('إلغاء العقد', o.no), () => { if (o.from) swBack(o.from, id); }), 0); }) });
}
/* ---------- المبلغ الغريب (0.71.0): تحذير قبل الحفظ لا يمنعه ----------
 * القاعدة في odd.js. وهنا تُجمع الأرقام من سجلات المنشأة وتُكتب الرسالة. لا يُسأل عن مبلغ لم يتغير، ولا مرتين عن المبلغ نفسه في النافذة نفسها.
 * النموذج: const od = oddF('rent', oddRent(...)); if (od) return od; بعد فحص الأخطاء وقبل التأكيد */
const OD = window.AqarOdd, oddLim = () => OD.limits(window.CXF[LOC.cur] || 1, window.CXF_HI[LOC.cur] || 1), SMALL_T = ['موقف', 'مخزن'];
// رسالة المبلغ الغريب m كائن: { t نصها، a المبلغ، d أقل أو أعلى، u المعتاد كما قورن به }
const ODD_K = { rent: 'الإيجار', deposit: 'التأمين', disc__a: 'الخصم', addn__a: 'المبلغ الإضافي', amount: 'المبلغ', cost: 'التكلفة', pwd: 'سعر اليوم العادي', pwe: 'سعر يوم نهاية الأسبوع', pwk: 'سعر الأسبوع', parts__rent: 'إيجار الوحدة الفرعية' };
const oddF = (k, m, i = 0) => { if (!m || !formState) return ''; const odd = [k, i, m.t].join('|'); if (!(formState.kept || []).includes(odd)) return { bad: k, m: m.t, i, odd };
  formState.odds = [...(formState.odds || []).filter(x => x.odd !== odd), { odd, i, e: oddE(k, m) }]; return ''; };
// ما اختار المستخدم «الحفظ كما هو» فيه يُحفظ مع السجل (oddOk)، والقاعدة تختمه وتكتبه في سجل التدقيق (ملف 051). o السجل قبل التعديل
const oddE = (k, m) => ({ id: uid(), k, t: ODD_K[k] || 'المبلغ', a: num(m.a), d: m.d, u: m.u, ...stamp() });
const oddRec = (o, i, n) => { const xs = ((formState || {}).odds || []).filter(x => i === undefined || x.i === i).map(x => n > 1 ? { ...x.e, n } : x.e); return xs.length ? { oddOk: [...((o || {}).oddOk || []), ...xs] } : {}; };
const oddT = (v, r, why, x = '') => ({ t: kdc(v) + x + (r.d === 'low' ? ' أقل بكثير من المعتاد. ' : ' أعلى بكثير من المعتاد. ') + why, a: v, d: r.d, u: why });
const oddFix = r => 'المعتاد بين ' + kdc(r.lo) + ' و' + kdc(r.hi);
const monOf = l => rentNow(l) / PER[perOf(l)].n;
// إيجار الوحدة الشهري: المسجل لها، وإلا إيجار عقدها الساري
const unitMon = u => num(u.rent) || (l => l && !isBk(l) ? monOf(l) : 0)(idx().lu[u.id]);
// المعتاد لوحدة من نوع type في العقار pid. own: ما يخص الوحدة نفسها، وskip: وحدات لا تدخل في المقارنة
function usualRent(type, pid, own = [], skip = []) {
  const same = L('units').filter(u => u.type === type && !skip.includes(u.id) && rentable(u)).map(u => [u.propId, unitMon(u)]).filter(x => x[1] > 0);
  return OD.usual({ own: own.map(num).filter(x => x > 0), prop: same.filter(x => x[0] === pid).map(x => x[1]), org: same.map(x => x[1]), lim: oddLim()[SMALL_T.includes(type) ? 'small' : 'rent'] });
}
const usualU = (u, own = []) => usualRent(u.type, u.propId, [u.rent, ...own], [u.id]);
// n: عدد أشهر الدفعة
function oddRent(v, us, type, n = 1) {
  const r = num(v) > 0 && OD.rent(num(v) / n, us); if (!r) return '';
  return oddT(v, r, { own: 'إيجار هذه الوحدة المسجل ' + kdc(us.a), prop: 'الإيجار الأوسط لنوع «' + type + '» في العقار ' + kdc(us.a), org: 'الإيجار الأوسط لنوع «' + type + '» في عقاراتك ' + kdc(us.a), fix: oddFix(r) }[r.src] + ' شهرياً', n > 1 ? ' كل ' + n + (n > 10 ? ' شهراً' : ' أشهر') + '، أي ' + kdc(mny(num(v) / n)) + ' شهرياً،' : '');
}
// عقد إيجار: الإيجار ثم التأمين. o العقد قبل التعديل أو العقد السابق عند التجديد، وchg: قورن بما كان
function oddLease(v, o, chg) {
  const u = unit(v.unitId); if (!u) return ''; const n = PER[perOf(v)].n, us = usualU(u, o && o.rent && o.unitId === v.unitId ? [monOf(o)] : []), same = chg && num(o.rent) === num(v.rent) && perOf(o) === perOf(v) && o.unitId === v.unitId;
  const m = same ? '' : oddRent(v.rent, us, u.type, n), a = oddF('rent', m); if (a) return a;
  if (!(num(v.deposit) > 0) || (same && num(o.deposit) === num(v.deposit))) return '';
  // إيجار غريب أكده المستخدم لا يُقاس عليه التأمين إن عُرف المعتاد
  const mon = m && us.a ? us.a : num(v.rent) / n, r = OD.deposit(num(v.deposit), mon);
  return r ? oddF('deposit', oddT(v.deposit, r, 'الإيجار الشهري ' + kdc(mny(mon)) + '، والتأمين عادةً من ربع شهر إلى 3 أشهر')) : '';
}
// أسطر الخصم والمبلغ الإضافي على العقد l، الجديد والمعدَّل منها فقط
function oddAdj(l, rows) {
  for (const x of rows) { const o = (l.adj || []).find(q => q.id && q.id === x.id); if (o && num(o.a) === num(x.a)) continue; const r = OD.part(num(x.a), num(l.rent)), m = r && oddF((x.sign < 0 ? 'disc__' : 'addn__') + 'a', oddT(x.a, r, 'إيجار الدفعة ' + kdc(l.rent) + (r.d === 'high' ? '، وهذا أكثر من نصفه' : '، وهذا أقل من 1% منه')), x.i); if (m) return m; }
  return '';
}
// أسعار اليوم ونهاية الأسبوع والأسبوع على الوحدة، ما تغيّر منها عن o
const oddNight = (v, n = 1) => { const [lo, hi] = oddLim().night, r = num(v) > 0 && OD.band(num(v), lo * n, hi * n); return r ? oddT(v, r, 'المعتاد بين ' + kdc(r.lo) + ' و' + kdc(r.hi) + (n > 1 ? ' للأسبوع' : ' لليلة')) : ''; };
const NIGHT_K = [['pwd', 1], ['pwe', 1], ['pwk', 7]];
function oddUnit(v, o, id) {
  if (num(v.rent) !== num(o.rent)) { const a = oddF('rent', oddRent(v.rent, usualRent(v.type, v.propId, [o.rent], [id]), v.type)); if (a) return a; }
  for (const [k, n] of NIGHT_K) if (num(v[k]) !== num(o[k])) { const a = oddF(k, oddNight(v[k], n)); if (a) return a; }
  return '';
}
// حجز قصير: المبلغ مع أسعار الوحدة إن وُجدت، ثم التأمين. والمدفوع الآن دفعة جزئية طبيعية
function oddBook(v, u, o) {
  const amt = num(v.amount), px = bkPrice(u, v.start, v.out, v.per), n = nights(v.start, v.out);
  if (!o || num(o.rent) !== amt) { const [lo, hi] = px.amt ? [px.amt / 2, px.amt * 2] : oddLim().night.map(x => x * n), r = OD.band(amt, lo, hi), a = r && oddF('amount', oddT(amt, r, px.amt ? 'الحساب من أسعار الوحدة ' + kdc(px.amt) : oddFix(r) + ' لهذه المدة')); if (a) return a; }
  const d = num(v.deposit); if (d > 0 && !(o && num(o.deposit) === d)) { const r = OD.band(d, oddLim().night[0], amt * 3), a = r && oddF('deposit', oddT(d, r, 'مبلغ الحجز ' + kdc(amt))); if (a) return a; }
  return '';
}
// قبض على عقد أو حجز: يُقارن بالمستحق على المستأجر
function oddPay(a, l, more = 0) {
  const due = num(qcDue(l).total + more), bk = isBk(l), inst = bk ? num(l.rent) : rentG(l, nextDue(l)); if (!(inst > 0)) return '';
  const r = OD.pay(a, due, inst, bk ? 0 : 3); return r ? oddT(a, r, 'المستحق الآن ' + kdc(due) + '، و' + (bk ? 'مبلغ الحجز ' : 'الدفعة ') + kdc(inst)) : '';
}
// سند بلا مستحق يُقارن به: سندات التصنيف نفسه من قبل
function oddCat(a, kind, cat) {
  const r = OD.hist(num(a), L('txns').filter(x => x.kind === kind && x.cat === cat && num(x.amount) > 0).map(x => num(x.amount)), oddLim().txn);
  return r ? oddT(a, r, r.src === 'fix' ? oddFix(r) : 'سندات «' + cat + '» السابقة بين ' + kdc(r.min) + ' و' + kdc(r.max)) : '';
}
// القبض القليل يحدث فعلاً (دفعة جزئية)، فلا يوقف الحفظ: سطر أصفر تحت الخانة وفي نافذة التأكيد فقط
const oddIn = m => m && m.d === 'low' ? '' : m, oddPart = m => m && m.d === 'low' ? 'دفعة جزئية صغيرة. ' + m.u : '';
function partHint(el, m) { const b = el && (el.closest('.qc-part') || el.closest('label')); if (!b) return; const own = b.matches('label'), h = (own ? b : b.parentElement).querySelector('.f-part'); const t = oddPart(m); if (h && h.dataset.t === t) return; if (h) h.remove(); if (t) b.insertAdjacentHTML(own ? 'beforeend' : 'afterend', `<small class="f-part" role="status" data-t="${esc(t)}"><i></i><b>${esc(t)}</b></small>`); }
function oddTxn(r) {
  const l = r.kind === 'in' && r.leaseId ? S.leases[r.leaseId] : null, u = unit(r.unitId);
  if (l && (isBk(l) ? ['إيجار', 'عربون حجز', 'باقي الحجز'].includes(r.cat) : r.cat === 'إيجار')) return oddPay(r.amount, l);
  if (l && !isBk(l) && r.cat === 'تأمين' && (l.depPlan || []).some(p => num(p.a) === num(r.amount))) return '';
  if (l && !isBk(l) && r.cat === 'تأمين') { const x = num(l.deposit) !== num(r.amount) && OD.deposit(r.amount, monOf(l)); return x ? oddT(r.amount, x, 'الإيجار الشهري ' + kdc(mny(monOf(l))) + '، والتأمين عادةً من ربع شهر إلى 3 أشهر') : ''; }
  return r.kind === 'in' && r.cat === 'إيجار' && u ? oddRent(r.amount, usualU(u), u.type) : oddCat(r.amount, r.kind, r.cat);
}
/* ---------- أسطر الخصم والمبلغ الإضافي (0.59.0) ---------- */
const adjCols = [{ k: 'id', type: 'hidden' }, { k: 'a', t: 'المبلغ', dec: 1 }, { k: 'desc', t: 'البيان', type: 'text' }, { k: 'from', t: 'من تاريخ', type: 'date' }, { k: 'n', t: 'عدد الدفعات (فارغ = دائماً)' }];
const adjFields = () => !isMgr() ? [] : [{ k: 'disc', label: 'خصم من إيجار العقد (' + CUR + ')', type: 'rows', cols: adjCols, add: '+ خصم', lab: 1 }, { k: 'addn', label: 'مبلغ إضافي فوق إيجار العقد (' + CUR + ')', type: 'rows', cols: adjCols, add: '+ مبلغ إضافي', lab: 1 }];
const adjRows = v => [...(v.disc || []).map((r, i) => ({ ...r, sign: -1, i })), ...(v.addn || []).map((r, i) => ({ ...r, sign: 1, i }))].filter(r => String(r.a) !== '0' && (num(r.a) > 0 || r.desc || r.id)); // الصفر المكتوب = بلا خصم أو إضافي
const adjBad = (r, c, m) => ({ err: bad((r.sign < 0 ? 'disc__' : 'addn__') + c, m, r.i) });
// الأسطر الجديدة والمعدَّلة على العقد l. ترجع { list } أو { err }
function adjBuild(l, rows) {
  for (const r of rows) { if (!(num(r.a) > 0)) return adjBad(r, 'a', 'اكتب المبلغ، أو احذف السطر'); if (!r.desc) return adjBad(r, 'desc', 'اكتب البيان (مثل: بدل كهرباء)'); }
  const s = stamp(), nd = nextDue(l), t = today(), out = [];
  // الفارغ: بداية العقد للعقد الجديد، والدفعة القادمة للعقد القائم. ولا يبدأ تغيير على عقد قائم قبل الدفعة القادمة (الشهور الماضية لا تتغير)
  for (const r of rows) { const o = (l.adj || []).find(x => x.id === r.id); r.from = r.from || o?.from || (l.id ? nd : l.start); if (l.id && r.from < nd && r.from !== o?.from) return adjBad(r, 'from', 'لا يتغير المطلوب عن شهور مضت: اختر ' + dmy(nd) + ' أو بعده'); }
  const mk = (r, from, n) => ({ id: uid(), sign: r.sign, a: num(r.a), desc: r.desc, from, ...(n ? { n } : {}), ...s });
  const nOf = r => Math.max(0, Math.floor(num(r.n))) || 0;
  const same = (x, r) => num(x.a) === num(r.a) && x.desc === r.desc && x.from === r.from && (x.n || 0) === nOf(r);
  const seen = new Set();
  for (const x of l.adj || []) {
    if (x.void || x.to) { out.push(x); continue; }
    const r = rows.find(q => q.id === x.id); if (r) seen.add(r.id);
    if (r && same(x, r)) { out.push(x); continue; }
    // السطر الذي لم تَحِلّ منه دفعة، أو أُضيف اليوم، يُستبدل كاملاً. وغيره يُغلق من الدفعة القادمة
    const k0 = dueNo(l, x.from), used = Math.max(0, dueNo(l, addD(t, 1)) - k0), fresh = !used || new Date(x.at || 0).toDateString() === new Date().toDateString();
    if (fresh) { out.push({ ...x, void: s }); if (r) out.push(mk(r, r.from, nOf(r))); continue; }
    out.push({ ...x, to: nd, end: s });
    if (r) { const n = nOf(r), left = n ? n - (dueNo(l, nd) - k0) : 0; if (!n || left > 0) out.push(mk(r, r.from > nd ? r.from : nd, left)); }
  }
  rows.filter(r => !r.id || !seen.has(r.id)).forEach(r => { if (!r.id) out.push(mk(r, r.from, nOf(r))); });
  const t2 = { ...l, adj: out };
  for (const d of new Set([l.start, nd, ...out.filter(x => !x.void).map(x => x.from)])) if (num(sum(adjOn(t2).filter(x => x.sign < 0 && d >= x.from && !(x.to && d >= x.to)), x => x.a)) > num(RENT.rentOn(l, d))) return { err: bad('disc__a', 'مجموع الخصم أكبر من إيجار العقد') };
  return { list: out };
}
const adjLine = x => (x.sign < 0 ? 'خصم ' : 'إضافي ') + kdc(x.a) + ' ' + x.desc + ' · من ' + dmy(x.from) + (x.to ? ' إلى ما قبل ' + dmy(x.to) : '') + (x.n ? ' · ' + x.n + ' دفعة' : '');
// للبطاقة ونافذة التأكيد: الأسطر السارية، والمطلوب للدفعة القادمة
function adjInfo(l) {
  const ls = adjOn(l).filter(x => !x.to || x.to > today()); if (!ls.length) return [];
  return [...ls.map(x => [x.sign < 0 ? 'خصم' : 'مبلغ إضافي', kdc(x.a) + ' · ' + x.desc + (x.n ? ' (' + x.n + ' دفعة)' : '')]), ['المطلوب للدفعة', kdc(rentG(l, nextDue(l)))]];
}
function editAdj(id) {
  const l = S.leases[id]; if (!l || isBk(l)) return; if (!isMgr()) { toast('الخصم والمبلغ الإضافي يحتاجان صلاحية المدير'); return; }
  const lk = leaseLocked(id), cur = adjOn(l).filter(x => !x.to), pick = n => cur.filter(x => x.sign === n).map(x => ({ id: x.id, a: x.a, desc: x.desc, from: x.from, n: x.n || '' }));
  const log = (l.adj || []).flatMap(x => [[x.at, 'أضاف ' + (x.by || '') + ': ' + adjLine(x)], ...(x.end ? [[x.end.at, 'أوقف ' + (x.end.by || '') + ': ' + adjLine(x)]] : []), ...(x.void ? [[x.void.at, 'حذف ' + (x.void.by || '') + ': ' + adjLine(x)]] : [])]).sort((a, b) => String(b[0]).localeCompare(String(a[0]))).slice(0, 12);
  openForm({ title: 'الخصم والمبلغ الإضافي · ' + (ten(l.tenantId)?.name || '') + ' · ' + unitLabel(unit(l.unitId)), values: { disc: pick(-1), addn: pick(1) }, saveText: 'متابعة للتأكيد',
    extra: cur.length && docGet(leaseDocId(id)) ? { text: 'ملحق للعقد', fn: () => adjAddendum(id) } : null,
    fields: [{ k: '_i', type: 'sep', label: 'إيجار العقد ' + kdc(l.rent) + '. السطر الجديد يبدأ من الدفعة القادمة (أو تاريخ بعدها)، وتعديل سطر سارٍ أو حذفه يسري من الدفعة القادمة.' }, ...adjFields(), ...log.map(([, t], i) => ({ k: '_h' + i, type: 'sep', label: t }))],
    onSave: v => {
      const r = adjBuild(l, adjRows(v)); if (r.err) return r.err;
      const od = oddAdj(l, adjRows(v)); if (od) return od;
      const nl = { ...l, adj: r.list, ...oddRec(l) };
      confirmOp({ op: 'edit', title: 'الخصم والمبلغ الإضافي', rows: [['المستأجر', ten(l.tenantId)?.name], ['العقار / الوحدة', unitLabel(unit(l.unitId))], ['إيجار العقد', kdc(l.rent)], ...(adjInfo(nl).length ? adjInfo(nl) : [['الأسطر السارية', 'لا يوجد']]), ['المتأخر بعد الحفظ', kdc(Math.max(0, num(leaseDue(nl) - (idx().paid[l.id] || 0))))], ...(lk ? [['العقد موقّع', 'يُنشأ ملحق بالتغيير ليوقَّع']] : [])], okText: 'تأكيد',
        onOk: () => { closeForm(); const ad = lk && JSON.stringify(nl.adj) !== JSON.stringify(l.adj || []) ? addRec(docGet(leaseDocId(id)), { title: ADJ_T, date: today(), note: adjNote(nl) }, id) : null; if (ad) S.docs[ad.id] = ad;
          save('leases', nl); toast(ad ? 'حُفظ الخصم والمبلغ الإضافي بالملحق ' + ad.no + '. اطبعه ووقّعه' : 'حُفظ الخصم والمبلغ الإضافي'); if (ad) { closeDrawer(); go('d-' + ad.id); } } });
      return 'wait';
    } });
}
// ملحق على مستند d. ref: رقم العقد حين يغيّر الملحق بنوده وهو موقّع (كل ملحق يُجيز تعديلاً واحداً، 040)
function addRec(d, v, ref) {
  const nid = uid(), s = stamp(), n = Object.values(S.docs).filter(x => x.parent === d.id).length + 1, no = (d.no || '') + ' / م' + n;
  return { id: nid, src: '', ver: 1, type: 'addendum', parent: d.id, ...v, ...(ref ? { ref } : {}), no, code: dCode(nid), tenantId: d.tenantId || '', unitId: d.unitId || '', propId: d.propId || '', files: [], created: s, ...(d.demo || (d.o && d.o.demo) ? { demo: 1 } : {}), log: [{ t: 'إنشاء', n: 'ملحق ' + no, by: s.by, at: s.at }] };
}
function adjNote(l) {
  const lines = adjOn(l).filter(x => !x.to);
  return 'إيجار العقد ' + kdc(l.rent) + ' كما هو. ' + (lines.length ? 'واتفق الطرفان على ما يلي:\n' + lines.map((x, i) => (i + 1) + '. ' + adjLine(x)).join('\n') : 'واتفق الطرفان على إنهاء الخصم والمبالغ الإضافية من الدفعة القادمة.') + (lines.some(x => x.sign < 0) ? '\nويجوز للمؤجر رفع الخصم عن الدفعة الأخيرة عند طلب المستأجر ترك العين.' : '');
}
const ADJ_T = 'ملحق الخصم والمبالغ الإضافية';
// ما غيّره الملحق في بنود العقد، سطراً لكل خانة
const LS_T = { ntc: 'آخر يوم للإبلاغ بالإخلاء', unitId: 'الوحدة', tenantId: 'المستأجر', start: 'بداية العقد', end: 'نهاية العقد', per: 'نوع الإيجار', rent: 'الإيجار', deposit: 'التأمين', no: 'رقم العقد', purpose: 'الغرض', notes: 'الشروط الخاصة', costs: 'التكاليف على من', tax: 'الضريبة', pay: 'موعد الدفع', mgFrom: 'استلام الإدارة', prevDue: 'متأخرات سابقة', prevPaid: 'مدفوع مقدماً', depAt: 'مكان التأمين', pro: 'كسر الشهر', cal: 'بداية الدفعات', free: 'الأشهر المجانية', steps: 'الإيجار المتدرج', depPlan: 'أقساط التأمين' };
const leaseChg = (a, b, j = v => v && JSON.stringify(v) !== '{}' ? JSON.stringify(v) : '') => Object.keys(LS_T).filter(k => j(a[k]) !== j(b[k])).map(k => {
  const f = v => k === 'ntc' ? (v ? 'يوم ' + v + ' من الشهر' : 'لا يُشترط') : k === 'pro' ? (v ? 'بالأيام' : 'الشهر كامل') : k === 'cal' ? (v ? 'من أول كل شهر' : 'من يوم البداية') : k === 'pay' && !v ? 'حسب إعداد المكتب' : !v ? 'بدون' : k === 'unitId' ? unitLabel(unit(v)) : k === 'tenantId' ? ten(v)?.name || '' : k === 'per' ? PER[v].t : /^(start|end|mgFrom)$/.test(k) ? dmy(v) : /^(rent|deposit|prevDue|prevPaid)$/.test(k) ? kdc(v) : k === 'pay' ? payTxt(DUE.pay(v, dueCfg())) : typeof v === 'object' ? '' : String(v);
  const x = f(a[k]), y = f(b[k]); return k === 'notes' || (k !== 'pay' && typeof (b[k] || a[k]) === 'object') ? LS_T[k] + ': عُدّلت كما في العقد' : LS_T[k] + ': من ' + x + ' إلى ' + y; });
function adjAddendum(id) {
  const l = S.leases[id], d = docGet(leaseDocId(id)); if (!l || !d) return;
  const a = addRec(d, { title: ADJ_T, date: today(), note: adjNote(l) });
  save('docs', a); toast('تم إنشاء الملحق ' + a.no); go('d-' + a.id);
}
function evictLease(id) {
  const l = S.leases[id]; if (!l) return; const u = unit(l.unitId), t = ten(l.tenantId), hd = heldOn(l);
  if (hd && (l.moved || l.evicted)) { toast(l.moved ? 'حلّ محل هذا العقد عقد آخر' : 'التسليم مسجل بتاريخ ' + dmy(l.evicted.date), 'info'); return; }
  const own = !hd && !isBk(l), askPro = own && isMgr(), askNd = own && !!l.ntc;
  openForm({ title: (hd ? 'إنهاء وتسليم الوحدة ' : 'إخلاء الوحدة ') + (u?.no || ''), values: { date: today(), pro: l.pro ? '1' : '0' }, saveText: 'متابعة للتأكيد', fields: [...(hd ? [{ k: '_h', type: 'sep', label: (t?.name || '') + ' · انتهى العقد في ' + dmy(l.end) + '. اكتب يوم التسليم الفعلي، ولو كان سابقاً' }] : []), { k: 'date', label: hd ? 'تاريخ التسليم' : 'تاريخ الإخلاء', type: 'date', req: 1 }, ...(askNd ? [{ k: 'nd', label: 'تاريخ الإبلاغ (فارغ = يوم الإخلاء)', type: 'date' }] : []), ...(askPro ? [{ k: 'pro', label: 'حساب آخر شهر', type: 'select', opts: [{ v: '1', t: 'بالأيام الفعلية' }, { v: '0', t: 'الشهر كامل' }] }] : []), ...(askNd ? [{ k: '_nt', type: 'sep', label: 'العقد يشترط الإبلاغ حتى يوم ' + l.ntc + ' من شهر الإخلاء، وإلا أُضيف إيجار الشهر التالي' }] : []), { k: 'note', label: 'ملاحظات (حالة الوحدة، المفاتيح، العدادات)', type: 'textarea' }],
    onSave: v => {
      if (v.date < l.start) return bad('date', 'تاريخ الإخلاء قبل بداية العقد');
      // بعد نهاية العقد (0.80.0): تبقى النهاية كما وُقّعت، ويُحسب كل شهر بدأ حتى يوم التسليم
      const late = l.end && v.date > l.end;
      if (askNd && v.nd && v.nd > v.date) return bad('nd', 'تاريخ الإبلاغ بعد تاريخ الإخلاء');
      const ev = { date: v.date, note: v.note || '', ...(askNd ? { nd: v.nd || v.date } : {}), ...(own && l.end ? { oe: l.end } : {}), ...stamp() }, nl = late ? { ...l, evicted: ev } : { ...l, end: v.date, evicted: ev };
      if (askPro && !late) { if (+v.pro) nl.pro = 1; else delete nl.pro; }
      const nt = ntcOf(nl), early = own && !late && l.end !== v.date;
      let over = [];
      if (late) {
        const clash = bad('date', leaseClash(l.unitId, l.start, v.date, l.id)); if (clash) return clash;
        const hs = charges(nl, v.date).filter(c => c.h);
        over = [['نهاية العقد', dmy(l.end)], ['شهور بعد نهاية العقد', hs.length ? hs.length + ' · ' + kdc(num(sum(hs, c => c.amount))) : 'لا يوجد']];
      }
      const after = num(sum(charges(nl), c => c.amount) + sum(extras(l), x => x.amount) - (idx().paid[l.id] || 0));
      confirmOp({ op: 'evict', rows: [...over, ['العقار / الوحدة', unitLabel(u)], ['المستأجر', t?.name], [hd ? 'تاريخ التسليم' : 'تاريخ الإخلاء', dmy(v.date)], ['المتبقي على المستأجر بعد الإخلاء', after > EPS ? kdc(after) : 'لا يوجد'], ...(early ? [['حساب آخر شهر', nl.pro ? 'بالأيام الفعلية' : 'الشهر كامل']] : []), ...(nt ? [['الإبلاغ بالإخلاء', nt.late ? 'متأخر: يُضاف ' + kdc(nt.amount) + ' في المخالصة (إيجار ' + monthTxt(nt.from) + ')' : 'في موعده']] : []), ['التأمين', l.deposit ? kdc(l.deposit) : ''], pkgRow(l), ['ملاحظات', v.note]], okText: hd ? 'تأكيد التسليم' : 'تأكيد الإخلاء',
        onOk: () => { closeForm(); closeDrawer(); save('leases', nl); toast((hd ? 'تم تسليم الوحدة ' : 'تم إخلاء الوحدة ') + (u?.no || '')); if (pkgBtn(l, '')) pkgDrawer(id); } });
      return 'wait';
    } });
}
/* ---------- تعديل الإخلاء أو إلغاؤه (0.88.0): للمدير، ما دامت المخالصة لم تُعتمد. بدالة الخادم evict_fix (ملف 058) وتُسجَّل في التدقيق ---------- */
const evFixOk = l => !!l && !l.void && !isBk(l) && !!l.evicted && !l.fin && !l.moved && isMgr();
const evFixBtn = (l, c) => evFixOk(l) ? `<button type="button" class="${c}" data-act="evFix" data-id="${esc(l.id)}">تعديل الإخلاء</button>` : '';
function evFix(id) {
  const l = S.leases[id]; if (!evFixOk(l)) return;
  if (SY.ro) { toast('للمشاهدة فقط'); return; }
  const ev = l.evicted, u = unit(l.unitId), t = ten(l.tenantId);
  // إخلاء سُجّل قبل 0.88.0 لا يحمل نهاية العقد الأصلية، فتُكتب هنا
  const lost = !ev.oe && l.end === ev.date, known = ev.oe || (l.end !== ev.date ? l.end : '');
  openForm({ title: 'تعديل الإخلاء · ' + (t?.name || ''), saveText: 'متابعة للتأكيد', values: { op: 'edit', date: ev.date }, fields: [{ k: 'op', label: 'المطلوب', type: 'select', opts: [{ v: 'edit', t: 'تغيير تاريخ الإخلاء' }, { v: 'cancel', t: 'إلغاء الإخلاء، المستأجر باقٍ' }] }, { k: 'date', label: 'تاريخ الإخلاء الجديد (للتغيير)', type: 'date' }, ...(lost ? [{ k: 'oe', label: 'نهاية العقد كما وُقّع (فارغ = مفتوح)', type: 'date' }] : []), { k: 'reason', label: 'السبب', req: 1, full: 1 }],
    onSave: v => {
      const cancel = v.op === 'cancel', oe = lost ? v.oe || '' : known, why = String(v.reason || '').trim();
      if (!why) return bad('reason', 'اكتب السبب');
      if (!cancel && !v.date) return bad('date', 'اكتب تاريخ الإخلاء');
      if (!cancel && v.date < l.start) return bad('date', 'تاريخ الإخلاء قبل بداية العقد');
      if (lost && oe && oe < ev.date) return bad('oe', 'نهاية العقد لا تكون قبل تاريخ الإخلاء المسجل');
      const end = cancel ? oe : !oe || v.date <= oe ? v.date : oe, clash = bad(cancel ? 'op' : 'date', leaseClash(l.unitId, l.start, cancel ? oe : v.date, l.id)); if (clash) return clash;
      confirmOp({ op: 'edit', title: cancel ? 'إلغاء الإخلاء' : 'تغيير تاريخ الإخلاء', rows: [['المستأجر', t?.name], ['العقار / الوحدة', unitLabel(u)], ['الإخلاء المسجل', dmy(ev.date)], ['بعد التعديل', cancel ? 'لا إخلاء، العقد ' + (oe ? 'حتى ' + dmy(oe) : 'مفتوح') : dmy(v.date)], ['السبب', why]], okText: cancel ? 'إلغاء الإخلاء' : 'حفظ التاريخ',
        onOk: async () => { if (finBusy) return; finBusy = true; closeForm(); closeDrawer();
          try {
            if (CLOUD) await finRpc('evict_fix', { p_lease: id, p: { date: cancel ? '' : v.date, end, oe, reason: why } });
            else { const n = { ...S.leases[id], end }; if (cancel) delete n.evicted; else n.evicted = { ...ev, date: v.date, ...(oe ? { oe } : {}), ...(ev.nd && ev.nd > v.date ? { nd: v.date } : {}), ...stamp() }; save('leases', n); }
            render(); toast(cancel ? 'أُلغي الإخلاء' : 'تغيّر تاريخ الإخلاء');
          } catch (e) { toast(/function|schema/.test(e.message || '') ? 'القاعدة تحتاج تحديثاً (ملف 058)' : finErr(e), 'err'); } finally { finBusy = false; } } });
      return 'wait';
    } });
}
/* ---------- شاليهات أملاك الدولة (0.81.0، البند 183): تنبيه قبل الحجز أو التأجير لا يمنعه، للكويت فقط ----------
 * الوحدة تحمل u.land، والفارغ «غير محددة» فلا يوقف شيئاً. والوحدة الفرعية تأخذ طبيعة شاليهها.
 * «أكمل رغم التنبيه» يُحفظ في l.landOk، ويختمه الخادم ويكتبه في سجل التدقيق (ملف 053) */
const landOf = u => { if (!u || LOC.c !== 'KW') return null; const pa = parentOf(u); return u.type === 'شاليه' ? u.land || (pa && landOf(pa)) || '' : pa ? landOf(pa) : null; };
// ترخيص الشاليه (0.82.0): u.landTo آخر يوم فيه، اختياري. يُذكَّر بتجديده قبل 30 يوماً وبعد انتهائه، ولا يغيّر التنبيه ولا يمنع شيئاً
const licOf = u => { if (landOf(u) !== LAND_S) return ''; const h = u.type === 'شاليه' && u.land ? u : parentOf(u); return (h && h.landTo) || ''; };
const licDue = d => !!d && d <= addD(today(), 30);
const licTxt = d => !d ? '' : d < today() ? 'انتهى في ' + dmy(d) + '. اطلب من صاحب الشاليه تجديده' : 'ينتهي في ' + dmy(d) + (licDue(d) ? '. اطلب من صاحب الشاليه تجديده' : '');
let landDone = null;
const landAsk = (sub, lic = '') => new Promise(done => { landDone = done;
  $('#lbox').innerHTML = `<div class="cf-h c-late"><b>هذا الشاليه مسجّل «${LAND_S}»</b><span>${esc(sub)}</span></div>
  <p class="land-t">أعلنت وزارة المالية في يونيو 2026 حظر تأجير الشاليهات والاستراحات المرخصة منها للغير، وبدأت في يوليو 2026 سحب المواقع المخالفة. راجع شروط الترخيص قبل المتابعة. القرار لك، وإن أكملت يُحفظ باسمك ووقته.</p>${lic ? `
  <p class="land-t land-l${licDue(lic) ? ' due' : ''}"><b>ترخيص الشاليه:</b> ${esc(licTxt(lic))}.</p>` : ''}
  <div class="cf-acts"><button type="button" class="btn" data-land="0">رجوع</button><button type="button" class="btn alt" data-land="1">أكمل رغم التنبيه</button></div>`;
  $('#ldlg').showModal(); $('#lbox [data-land="0"]').focus(); });
function landEnd(ok) { const f = landDone; landDone = null; if ($('#ldlg').open) $('#ldlg').close(); if (f) f(ok); }
$('#ldlg').addEventListener('cancel', e => { e.preventDefault(); landEnd(false); });
$('#ldlg').addEventListener('click', e => { const a = e.target.closest('[data-land]'); if (a) landEnd(a.dataset.land === '1'); });
const landE = (u, start, end) => ({ id: uid(), u: u.id, s: start || '', e: end || '', ...stamp() });
// قبل التأكيد: null = رجع المستخدم. o السجل القائم عند التعديل، ولا يُسأل إلا إن تغيرت الوحدة أو المدة
async function landGate(uId, start, end, o) {
  const u = unit(uId), k = landOf(u), no = { rec: {}, row: ['', ''] };
  if (k === null || k === LANDS[0] || (o && o.unitId === uId && o.start === start && (o.end || '') === (end || ''))) return no;
  if (!k) return { rec: {}, row: ['طبيعة الملكية', 'غير محددة. تُحدَّد من «تعديل الوحدة»'] };
  const fs = formState; if (!await landAsk(unitLabel(u) + '. لم يُحفظ شيء بعد.', licOf(u)) || formState !== fs) return null;
  return { rec: { landOk: [...((o || {}).landOk || []), landE(u, start, end)] }, row: ['طبيعة الملكية', LAND_S + '، وأكملت رغم التنبيه'] };
}
const landTxt = l => (l.landOk || []).map(x => [x.by, whenTxt(x.at)].filter(Boolean).join(' · ')).join('، ');
/* ---------- الحجز القصير (0.13.0): يومي أو أسبوعي، للشاليهات وأي وحدة ----------
 * الحجز عقد خفيف: ضيف بالاسم والهاتف، دخول وخروج، ومبلغ يُحسب من أسعار الوحدة (u.pwd يوم عادي، u.pwe نهاية أسبوع، u.pwk أسبوع) */
const bkNo = (extra = 0) => docNo(letter('book'), Object.values(S.leases).filter(isBk), extra);
const bkOut = l => addD(l.end, 1);
const bkUnitOpts = () => L('units').filter(canBookU).sort((a, b) => unitLabel(a).localeCompare(unitLabel(b), 'ar', { numeric: true })).map(u => ({ v: u.id, t: unitLabel(u) }));
const pxTxt = (u, px, per) => { if (!u) return 'اختر الوحدة'; if (!px.n) return 'اختر تاريخ الخروج بعد الدخول';
  const parts = [px.wk && px.wk + ' أسبوع × ' + kd(u.pwk), px.wd && px.wd + ' يوم عادي × ' + kd(u.pwd || u.pwe), px.we && px.we + ' نهاية أسبوع × ' + kd(u.pwe || u.pwd)].filter(Boolean);
  return px.n + ' ليلة' + (px.amt ? ': ' + parts.join(' + ') + ' = ' + kdc(px.amt) : ' · لا توجد أسعار للوحدة، اكتب المبلغ أو أضف أسعارها من «تعديل الوحدة»') + (per === 'w' && !num(u.pwk) ? ' · لا يوجد سعر أسبوع للوحدة' : ''); };
function editBooking(id, preset = {}) {
  const o0 = S.leases[id]; if (!L('units').length) { toast('أضف عقاراً أولاً'); return; }
  if (o0 && leaseLocked(id)) { closeDrawer(); toast('الحجز موقّع ومقفل', 'info'); go('d-' + leaseDocId(id)); return; }
  const uo = bkUnitOpts(), u0 = unit((o0 || preset).unitId), cf = bkCfg(prop(u0?.propId));
  const per = (o0 && o0.bk.per) || (SHORT[preset.per] ? preset.per : 'd');
  const o = o0 ? { unitId: o0.unitId, tenantId: o0.tenantId, start: o0.start, out: bkOut(o0), inT: o0.bk.inT, outT: o0.bk.outT, amount: o0.rent, deposit: o0.deposit, notes: o0.notes, per }
    : { start: today(), inT: cf.inT, outT: cf.outT, method: M1(), ...preset, newName: preset.newName || preset.name || '', newPhone: preset.newPhone || preset.phone || '', newCivil: preset.newCivil || preset.civil || '', per };
  if (!o.out) o.out = addD(o.start || today(), per === 'w' ? 7 : 1);
  if (!o0 && o.amount == null) { const px = bkPrice(u0, o.start, o.out, per); if (px.amt) o.amount = px.amt; }
  const fields = [
    { k: 'unitId', label: 'الوحدة', type: 'select', opts: uo, blank: '- اختر الوحدة -', req: 1, full: 1 },
    ...(o0 ? [] : [{ k: 'tenantId', label: 'الضيف', type: 'select', opts: tenOpts(t => t.guest || t.id === preset.tenantId), blank: '- ضيف جديد (اكتب اسمه بالأسفل) -', full: 1 }, { k: 'newName', label: 'اسم الضيف الجديد' }, { k: 'newPhone', label: 'هاتفه', type: 'tel' }, { k: 'newCivil', label: optL(ctry().id[0]) }]),
    { k: 'per', label: 'نوع الإيجار', type: 'select', opts: o0 ? PER_OPTS.filter(x => SHORT[x.v]) : PER_OPTS }, { k: 'start', label: 'يوم الدخول', type: 'date', req: 1 }, { k: 'out', label: 'يوم الخروج', type: 'date', req: 1 },
    { k: 'inT', label: 'ساعة الدخول', type: 'time' }, { k: 'outT', label: 'ساعة الخروج', type: 'time' },
    { k: '_px', type: 'sep', id: 'bkPx', label: pxTxt(u0, bkPrice(u0, o.start, o.out, per), per) },
    { k: 'amount', label: 'مبلغ الحجز (' + CUR + ')', type: 'number', req: 1 }, { k: 'deposit', label: 'تأمين مسترد (' + CUR + ')', type: 'number' },
    ...(o0 ? [] : [{ k: 'paid', label: 'المدفوع الآن (' + CUR + ')', type: 'number' }, { k: 'method', label: 'طريقة الدفع', type: 'select', opts: METH() }, { k: 'secNow', label: 'تحصيل التأمين الآن', type: 'select', opts: [{ v: '', t: 'لا' }, { v: '1', t: 'نعم' }] }]),
    { k: 'notes', label: 'ملاحظات (عدد الأشخاص، المناسبة)', type: 'textarea' }];
  openForm({ title: o0 ? withNo('تعديل الحجز', (o0.no || '')) : 'حجز جديد', values: o, saveText: 'متابعة للتأكيد', fields,
    live: (frm, e) => { if (perSwitch(frm, e)) return; nameHint(frm, e, 'newName'); const g = k => (frm.querySelector(`[name=${k}]`) || {}).value || '', u = unit(g('unitId')), pr = g('per') || 'd';
      if (e && e.target.name === 'amount') { frm.dataset.man = '1'; return; }
      if (e && (e.target.name === 'per' || e.target.name === 'start') && g('start')) { const ou = frm.querySelector('[name=out]'); if (ou && (!ou.value || ou.value <= g('start') || e.target.name === 'per')) ou.value = addD(g('start'), pr === 'w' ? 7 : 1); }
      if (e && e.target.name === 'unitId' && u) { const c = bkCfg(prop(u.propId)); ['inT', 'outT'].forEach(k => { const i = frm.querySelector(`[name=${k}]`); if (i) i.value = c[k]; }); }
      const px = bkPrice(u, g('start'), g('out'), pr), h = $('#bkPx'); if (h) h.textContent = pxTxt(u, px, pr);
      const am = frm.querySelector('[name=amount]'); if (e && am && px.amt && frm.dataset.man !== '1') am.value = px.amt; },
    onSave: v => {
      const u = unit(v.unitId); if (!u) return bad('unitId', 'اختر الوحدة');
      if (!(v.out > v.start)) return bad('out', 'يوم الخروج يجب أن يكون بعد يوم الدخول');
      if (!(v.amount > 0)) return bad('amount', 'اكتب مبلغ الحجز');
      const nid = id || uid(), end = addD(v.out, -1), clash = bad('start', leaseClash(v.unitId, v.start, end, nid)); if (clash) return clash;
      if (!o0 && !v.tenantId && !v.newName) return bad('newName', 'اختر الضيف أو اكتب اسم ضيف جديد');
      if (!o0 && !v.tenantId && !v.newPhone) return bad('newPhone', 'اكتب هاتف الضيف');
      v.newCivil = idFix(v.newCivil); const ie = bad('newCivil', idErr(v.newCivil)); if (ie) return ie;
      const n = nights(v.start, v.out), paid = num(v.paid), sec = v.secNow ? num(v.deposit) : 0;
      if (v.secNow && !(sec > 0)) return bad('deposit', 'اكتب مبلغ التأمين لتحصيله');
      if (paid + sec > 0 && !can('txns.create')) return NOTX;
      if (paid > num(v.amount)) return bad('paid', 'المدفوع أكبر من مبلغ الحجز');
      { const od = oddBook(v, u, o0); if (od) return od; }
      const oq = oddRec(o0);
      landGate(v.unitId, v.start, end, o0).then(lk => lk && (o0 || v.tenantId ? Promise.resolve({}) : dupGate('tenants', { name: v.newName, phone: v.newPhone, civil: v.newCivil })).then(r => { if (!r) return; if (r.use) v = { ...v, tenantId: r.use };
      const who = v.tenantId ? ten(v.tenantId)?.name + (r.use ? ' (الموجود)' : '') : o0 ? ten(o0.tenantId)?.name : v.newName + ' (ضيف جديد)';
      confirmOp({ op: 'book', title: o0 ? 'تعديل الحجز' : 'حجز ' + (v.per === 'w' ? 'أسبوعي' : 'يومي'), amount: v.amount, amountLabel: 'مبلغ الحجز',
        rows: [['الضيف', who], ['سُجّل رغم التشابه', r.dupOk && r.dupOk.reason], ['العقار / الوحدة', unitLabel(u)], lk.row, ['الدخول', DAYN[pd(v.start).getDay()] + ' ' + dmy(v.start) + (v.inT ? ' الساعة ' + v.inT : '')], ['الخروج', DAYN[pd(v.out).getDay()] + ' ' + dmy(v.out) + (v.outT ? ' الساعة ' + v.outT : '')], ['عدد الليالي', String(n)],
          ['التأمين المسترد', v.deposit ? kdc(v.deposit) + (sec ? ' · يُحصَّل الآن' : '') : ''], ['المدفوع الآن', paid ? kdc(paid) + ' · ' + v.method : ''], ['المتبقي يوم الدخول', !o0 ? kdc(num(v.amount) - paid) : '']],
        okText: o0 ? 'تأكيد التعديل' : 'تأكيد الحجز',
        onOk: () => {
          closeForm();
          let tid = o0 ? o0.tenantId : v.tenantId;
          if (!tid) { const t = { id: uid(), name: v.newName, phone: v.newPhone || '', civil: v.newCivil || '', kind: 'فرد', guest: 1, created: stamp(), ...r }; S.tenants[t.id] = t; tid = t.id; }
          const l = { ...(o0 || {}), ...oq, ...lk.rec, id: nid, unitId: v.unitId, tenantId: tid, start: v.start, end, rent: v.amount, deposit: v.deposit || '', notes: v.notes || '', bk: { ...((o0 || {}).bk || {}), per: v.per === 'w' ? 'w' : 'd', inT: v.inT, outT: v.outT }, no: (o0 && o0.no) || bkNo(), ...(o0 ? {} : { created: stamp() }) };
          S.leases[l.id] = l;
          [[paid, v.start > today() ? 'عربون حجز' : 'باقي الحجز', withNo('دفعة الحجز', l.no)], [sec, 'تأمين', withNo('تأمين الحجز', l.no)]].forEach(([a, cat, note]) => { if (!(a > 0)) return;
            const x = { id: uid(), kind: 'in', date: today(), amount: a, cat, method: v.method, unitId: u.id, propId: u.propId, leaseId: l.id, tenantId: tid, note, ...stamp() }; noAuto(x, nextNo('in')); S.txns[x.id] = x; });
          C = null; persist(); render(); toast(o0 ? withNo('تم حفظ الحجز', l.no) : withNo('تم تسجيل الحجز', l.no)); bookingDrawer(l.id);
        } }); }));
      return 'wait';
    },
    deleteText: 'إلغاء السجل', delOp: 'people.void', delChk: () => allTx().some(t => t.leaseId === id) ? 'على الحجز سندات مسجلة. استخدم «إلغاء الحجز»' : can('people.void') ? '' : OPDENY, onDelete: o0 && (() => { setTimeout(() => cancelRec('leases', id, withNo('إلغاء سجل الحجز', o0.no || ''), closeDrawer), 0); }) });
}
// ما دفعه الضيف للحجز، والتأمين المحصّل وما رُد منه
const bkSec = l => depOf([l], L('txns').filter(x => x.leaseId === l.id)).held;
function cancelBooking(id) {
  const l = S.leases[id]; if (!l || bkOff(l)) return; const u = unit(l.unitId), t = ten(l.tenantId), paid = num(idx().paid[id] || 0), ck = txCk('out', id);
  openForm({ title: withNo('إلغاء الحجز', (l.no || '')), values: { date: today(), keep: 0, method: M1() }, saveText: 'متابعة للتأكيد', fields: [
    { k: '_i', type: 'sep', label: 'دفع الضيف ' + kdc(paid) + ' لهذا الحجز. اكتب ما تحتفظ به منه، ويُرد الباقي بسند صرف.' },
    { k: 'date', label: 'تاريخ الإلغاء', type: 'date', req: 1 }, { k: 'keep', label: 'المبلغ المحتفظ به (' + CUR + ')', type: 'number' }, { k: 'method', label: 'طريقة الرد', type: 'select', opts: METH() }, { k: 'note', label: 'سبب الإلغاء', type: 'textarea' }],
    onSave: v => { const keep = num(v.keep), back = num(Math.max(0, paid - keep));
      confirmOp({ op: 'book', title: 'إلغاء الحجز', rows: [['الضيف', t?.name], ['العقار / الوحدة', unitLabel(u)], ['الحجز', dmy(l.start) + ' إلى ' + dmy(bkOut(l))], ['المدفوع', kdc(paid)], ['يُحتفظ به', keep ? kdc(keep) + (keep > paid ? ' (الفرق ' + kdc(keep - paid) + ' على الضيف)' : '') : 'لا شيء'], ['يُرد للضيف', back ? kdc(back) + ' · ' + v.method : 'لا شيء'], ['التأمين', bkSec(l) > 0 ? kdc(bkSec(l)) + ' يُرد من «رد التأمين»' : ''], ['السبب', v.note]], amount: back || null, amountLabel: 'المبلغ المردود', okText: 'تأكيد الإلغاء',
        onOk: () => { closeForm(); closeDrawer(); const s0 = stamp(); S.leases[id] = { ...l, bk: { ...l.bk, cancel: { date: v.date, keep, note: v.note || '', by: s0.by, at: s0.at } } };
          if (back > 0) { const x = { id: uid(), kind: 'out', cat: 'رد عربون', date: v.date, amount: back, method: v.method, unitId: u?.id || '', propId: u?.propId || '', leaseId: id, tenantId: l.tenantId, payee: t?.name || '', note: withNo('رد مدفوعات الحجز الملغى', (l.no || '')), ck, ...s0 }; noAuto(x, nextNo('out')); S.txns[x.id] = x; }
          C = null; persist(); render(); toast(withNo('تم إلغاء الحجز', (l.no || ''))); } });
      return 'wait'; } });
}
function bkSecBack(id) {
  const l = S.leases[id]; if (!l) return; const u = unit(l.unitId), t = ten(l.tenantId), rem = bkSec(l), ck = txCk('out', id); if (!(rem > 0)) { toast('لا يوجد تأمين محصّل لهذا الحجز'); return; }
  openForm({ title: withNo('رد تأمين الحجز', (l.no || '')), values: { amount: rem, method: M1(), date: today() }, saveText: 'متابعة للتأكيد', fields: [
    { k: '_i', type: 'sep', label: 'التأمين المحصّل ' + kdc(rem) + '. إن خصمت منه لأضرار اكتب المبلغ المردود وسبب الخصم.' },
    { k: 'amount', label: 'المبلغ المردود (' + CUR + ')', type: 'number', req: 1 }, { k: 'date', label: 'التاريخ', type: 'date', req: 1 }, { k: 'method', label: 'طريقة الرد', type: 'select', opts: METH() }, { k: 'note', label: 'سبب الخصم (إن وُجد)', type: 'textarea' }],
    onSave: v => { const a = num(v.amount); if (a > rem) return bad('amount', 'المردود أكبر من التأمين المحصّل'); if (a < rem && !v.note) return bad('note', 'اكتب سبب الخصم من التأمين');
      confirmOp({ op: 'out', title: 'رد التأمين', amount: a, rows: [['الضيف', t?.name], ['العقار / الوحدة', unitLabel(u)], ['التأمين المحصّل', kdc(rem)], ['الخصم', a < rem ? kdc(rem - a) + ' · ' + v.note : 'لا يوجد'], ['طريقة الرد', v.method]], okText: 'تأكيد الرد',
        onOk: () => { closeForm(); if (a > 0) { const x = { id: uid(), kind: 'out', cat: 'رد تأمين', date: v.date, amount: a, method: v.method, unitId: u?.id || '', propId: u?.propId || '', leaseId: id, tenantId: l.tenantId, payee: t?.name || '', note: withNo('رد تأمين الحجز', (l.no || '')) + (a < rem ? ' بعد خصم ' + kd(rem - a) + ': ' + v.note : ''), ck, ...stamp() }; noAuto(x, nextNo('out')); S.txns[x.id] = x; }
          if (a < rem) S.leases[id] = { ...l, bk: { ...l.bk, secCut: { amount: num(rem - a + num((l.bk.secCut || {}).amount)), note: [(l.bk.secCut || {}).note, v.note].filter(Boolean).join('، ') } } };
          C = null; persist(); render(); toast('تم رد التأمين ' + kdc(a) + ' · ' + (t?.name || '')); if (a > 0) showReceipt(Object.values(S.txns).filter(x => x.leaseId === id && x.cat === 'رد تأمين').pop().id); } });
      return 'wait'; } });
}
// نص تأكيد الحجز للواتساب
function bkText(l) { const u = unit(l.unitId), t = ten(l.tenantId), r = bkRem(l);
  return ['تأكيد حجز ' + (l.no || ''), 'الضيف: ' + (t?.name || ''), 'المكان: ' + unitLabel(u), 'الدخول: ' + DAYN[pd(l.start).getDay()] + ' ' + dmy(l.start) + (l.bk.inT ? ' الساعة ' + l.bk.inT : ''), 'الخروج: ' + DAYN[pd(bkOut(l)).getDay()] + ' ' + dmy(bkOut(l)) + (l.bk.outT ? ' الساعة ' + l.bk.outT : ''),
    'عدد الليالي: ' + nights(l.start, bkOut(l)), 'مبلغ الحجز: ' + kdc(l.rent), r > EPS ? 'المتبقي: ' + kdc(r) + ' يُدفع يوم الدخول' : 'المبلغ مدفوع بالكامل', l.deposit ? 'التأمين المسترد: ' + kdc(l.deposit) : '', orgName()].filter(Boolean).join('\n'); }
// بطاقة الحجز في بطاقة الضيف
function bkBlock(l) { const [k, tt] = bkState(l), r = bkRem(l), f = factH;
  return `<div class="tl"><div class="tl-h"><b>${esc(unitLabel(unit(l.unitId)))}</b>${st(k, tt)}</div><dl class="facts">${f('رقم الحجز', esc(l.no || ''))}${f('نوع الإيجار', perName(l))}${f('الدخول', esc(dmy(l.start) + (l.bk.inT ? ' · ' + l.bk.inT : '')))}${f('الخروج', esc(dmy(bkOut(l)) + (l.bk.outT ? ' · ' + l.bk.outT : '')))}${f('الليالي', String(nights(l.start, bkOut(l))))}${f('مبلغ الحجز', esc(kdc(l.rent)))}${f('المتبقي', r > EPS ? esc(kdc(r)) : 'لا يوجد', r > EPS ? 'late' : 'ok')}</dl>
  <div class="dacts">${r > EPS && !bkOff(l) ? `<button class="btn" data-act="collect" data-id="${esc(l.id)}">تحصيل</button>` : ''}<button class="btn alt" data-act="bk" data-id="${esc(l.id)}">تفاصيل الحجز</button><button class="btn alt" data-act="bkDoc" data-id="${esc(l.id)}">تأكيد الحجز</button></div></div>`; }
function bookingDrawer(id) {
  const l = S.leases[id]; if (!l) return; const u = unit(l.unitId), t = ten(l.tenantId), p = prop(u?.propId), [k, tt] = bkState(l), r = bkRem(l), paid = num(idx().paid[id] || 0), sec = bkSec(l), f = factT, off = bkOff(l);
  const pays = L('txns').filter(x => x.leaseId === id).sort((a, b) => b.date.localeCompare(a.date));
  const tel = String(t?.phone || '').replace(/[^\d+]/g, ''), wa = 'https://wa.me/' + (t?.phone ? waNum(t.phone) : '') + '?text=' + encodeURIComponent(bkText(l));
  const A = [!off && r > EPS ? `<button class="btn" data-act="collect" data-id="${esc(id)}">تحصيل ${esc(kd(r))}</button>` : '', `<button class="btn alt" data-act="bkDoc" data-id="${esc(id)}">تأكيد الحجز</button>`, `<a class="btn alt" href="${esc(wa)}" target="_blank" rel="noopener">واتساب</a>`,
    !off ? `<button class="btn alt" data-act="editBk" data-id="${esc(id)}">تعديل الحجز</button>` : '', sec > 0 ? `<button class="btn alt" data-act="bkSec" data-id="${esc(id)}">رد التأمين</button>` : '', t ? `<button class="btn alt" data-act="tenant" data-id="${esc(t.id)}">بطاقة الضيف</button>` : '', t ? `<button class="btn alt" data-act="stmtTen" data-id="${esc(t.id)}">كشف حساب</button>` : '',
    !off && l.end >= today() ? `<button class="btn no" data-act="bkCancel" data-id="${esc(id)}">إلغاء الحجز</button>` : ''].filter(Boolean);
  openDrawer(`<div class="dh c-${k === 'ink' ? 'info' : k}"><div><div style="font-size:var(--fs-label)">حجز ${esc(perName(l))} ${esc(l.no || '')} · ${esc(p?.name || '')}</div><big>${esc(t?.name || '')}</big><b>${esc(tt)}${!off && r > EPS ? ' · ' + kdc(r) : ''}</b></div><button class="x" data-act="closeD" aria-label="إغلاق">×</button></div>
  <div class="db"><dl class="facts" style="margin:0">${f('العقار / الوحدة', unitLabel(u))}${factH('الهاتف', tel ? `<a class="tel" href="tel:${esc(tel)}"><bdi dir="ltr">${esc(t.phone)}</bdi></a>` : '')}${f('الدخول', DAYN[pd(l.start).getDay()] + ' ' + dmy(l.start) + (l.bk.inT ? ' · ' + l.bk.inT : ''))}${f('الخروج', DAYN[pd(bkOut(l)).getDay()] + ' ' + dmy(bkOut(l)) + (l.bk.outT ? ' · ' + l.bk.outT : ''))}${f('الليالي', String(nights(l.start, bkOut(l))))}
  ${f('مبلغ الحجز', kdc(l.rent))}${f('المدفوع', kdc(paid))}${off ? f('أُلغي في', dmy(l.bk.cancel.date) + (l.bk.cancel.note ? ' · ' + l.bk.cancel.note : '')) + f('المحتفظ به', kdc(l.bk.cancel.keep || 0)) : f('المتبقي', r > EPS ? kdc(r) : 'لا يوجد', r > EPS ? (l.end < today() ? 'late' : 'vac') : 'ok')}${f('التأمين المسترد', l.deposit ? kdc(l.deposit) + (sec > 0 ? ' · محصّل ' + kd(sec) : '') : '')}${l.bk.secCut ? f('خُصم من التأمين', kdc(l.bk.secCut.amount) + ' · ' + l.bk.secCut.note) : ''}${f('أكمل رغم تنبيه أملاك الدولة', landTxt(l))}${f('ملاحظات', l.notes)}</dl>
  <div><b>السندات</b>${pays.length ? pays.map(x => `<div class="lrow"><span>${esc(dmy(x.date))} · ${esc(x.no)} · ${esc(x.cat)}</span><span class="acts">${st(x.kind === 'in' ? 'ok' : 'late', (x.kind === 'in' ? '' : '- ') + kd(x.amount))}<button class="btn sm alt" data-act="rcpt" data-id="${esc(x.id)}">السند</button></span></div>`).join('') : '<p class="mute" style="margin:4px 0">لا توجد دفعات بعد.</p>'}</div>
  <div class="dacts">${dActs(A)}</div></div>`, () => bookingDrawer(id));
}
// 0.17.4: حتى ستة أزرار ظاهرة مباشرة، وما زاد خلف «المزيد»
const dActs = B => { const A = B.filter(b => { const m = /data-act="(\w+)"/.exec(b); return !m || opAct(m[1]); }); return A.length > 6 ? A.slice(0, 5).join('') + `<button class="btn alt d-more" data-act="dMore">المزيد</button><div class="d-rest">${A.slice(5).join('')}</div>` : A.join(''); };
function editTxn(id, preset = {}) {
  if (id) return txnInfo(id);
  const o = { date: today(), method: M1(), ...preset }; const kind = o.kind || 'in';
  if (!L('props').length) { toast('أضف عقاراً أولاً'); return; }
  // السند وما يرتبط به من خانات النموذج
  const txnOf = v => { const r = { ...o, ...v, kind, id: uid() }; if (r.unitId) { const u = unit(r.unitId); r.propId = u?.propId || ''; const l = kind === 'in' ? unitLease(r.unitId, r.date) || L('leases').filter(x => x.unitId === r.unitId && x.start <= r.date).sort((a, b) => b.start.localeCompare(a.start))[0] : r.cat === LED.DEP.out ? depLease(r.unitId, r.date, r.payee) : null; r.leaseId = l?.id || ''; r.tenantId = l?.tenantId || ''; if (l && kind === 'out' && !r.payee) r.payee = ten(l.tenantId)?.name || ''; } return r; };
  openForm({ title: kind === 'in' ? 'سند قبض جديد' : 'سند صرف جديد', values: o, typing: frm => { if (kind !== 'in') return; const g = k => frm.querySelector(`[name=${k}]`).value, a = num(g('amount')); partHint(frm.querySelector('[name=amount]'), a > 0 && g('unitId') && g('date') ? oddTxn(txnOf({ amount: a, unitId: g('unitId'), date: g('date'), cat: g('cat') })) : ''); }, draft: preset._copy || preset.unitId || preset.propId ? null : 'txn-' + kind, saveText: 'متابعة للتأكيد', fields: [
    { k: 'date', label: 'التاريخ', type: 'date', req: 1 }, { k: 'amount', label: 'المبلغ (' + CUR + ')', type: 'number', req: 1 },
    { k: 'cat', label: 'التصنيف', type: 'select', opts: kind === 'in' ? INCATS : OUTCATS, req: 1 }, { k: 'method', label: 'طريقة الدفع', type: 'select', opts: METH() },
    { k: 'unitId', label: 'الوحدة', type: 'select', opts: unitOpts(), blank: kind === 'in' ? '- اختر الوحدة -' : '- على العقار كله -', full: 1 },
    ...(kind === 'out' ? [{ k: 'propId', label: 'العقار (إن لم تحدد وحدة)', type: 'select', opts: isMv(o.propId) ? propOptsA() : propOpts(), blank: '- اختر -', full: 1 }, { k: 'payee', label: 'المستفيد' }] : []),
    { k: 'ref', label: 'رقم مرجعي / شيك' }, { k: 'bank', label: 'اسم البنك (للشيك)' }, { k: 'note', label: 'البيان', type: 'textarea' }],
    onSave: v => {
      if (!(v.amount > 0)) return bad('amount', 'المبلغ يجب أن يكون أكبر من صفر');
      const r = txnOf(v); delete r._copy; delete r.oddOk;
      if (!r.unitId) { if (kind === 'in') return bad('unitId', 'اختر الوحدة لسند القبض'); if (!r.propId) return bad(['propId', 'unitId'], 'اختر الوحدة أو العقار'); r.leaseId = ''; r.tenantId = ''; }
      if (r.leaseId) r.ck = txCk(kind, r.leaseId); else delete r.ck;
      const om = oddTxn(r); { const od = oddF('amount', kind === 'in' ? oddIn(om) : om); if (od) return od; }
      Object.assign(r, oddRec());
      confirmOp({ op: kind, rows: [['التصنيف', r.cat], ['العقار', prop(r.propId)?.name], ['الوحدة', r.unitId ? unit(r.unitId)?.no : 'على العقار كله'], ...(kind === 'out' && r.leaseId ? depRows(r) : []), [kind === 'in' ? 'المستأجر' : 'المستفيد', kind === 'in' ? (ten(r.tenantId)?.name || 'بلا عقد') : r.payee], ['التاريخ', dmy(r.date)], ['طريقة الدفع', r.method], ['البيان', r.note], ['تنبيه', kind === 'in' ? oddPart(om) : '']],
        amount: r.amount, okText: kind === 'in' ? 'تأكيد القبض' : 'تأكيد الصرف',
        onOk: () => { closeForm(); Object.assign(r, stamp()); noAuto(r, nextNo(kind)); save('txns', r); syKick(10); toast(() => noW(kind === 'in' ? 'تم تسجيل سند القبض' : 'تم تسجيل سند الصرف', S.txns[r.id] || r) + ' · ' + kdc(r.amount)); showReceipt(r.id, true); } });
      return 'wait';
    } });
}
// 0.17.4: سند صيانة يبين في تفاصيله على من ذهبت تكلفته ووحدته
function txMaintInfo(x) { const m = x.kind === 'out' && L('maint').find(q => q.txnId === x.id); if (!m) return [];
  const un = m.unitId ? unit(m.unitId)?.no : 'العقار كله', ok = m.charge && m.charge.ok;
  return [{ k: '_mw', type: 'sep', label: 'الصيانة: ' + m.title + ' · الوحدة ' + un + ' · على من: ' + (ok ? 'المستأجر (اعتُمد ' + kdc(m.charge.amount) + ')' : maintWho(m) === 'tenant' ? 'المستأجر (بانتظار الاعتماد)' : 'المالك') }]; }
// السند المسجَّل لا يُعدَّل مبلغه ولا يُحذف: تُعدَّل البيانات الوصفية فقط، أو يُلغى بسبب مكتوب
function txnInfo(id) {
  const x = S.txns[id]; if (!x) return;
  if (x.void) { toast('هذا السند ' + vdT(x.void) + ': ' + x.void.reason); return; }
  if (!canAny('txns.edit', 'txns.void')) { closeDrawer(); showReceipt(id); return; }
  if (S.docs['t-' + id] && S.docs['t-' + id].signed) { closeDrawer(); go('d-' + lastDoc('t-' + id)); return; }
  const lk = !canVoid(x); if (lk && x.kind !== 'in') { toast('السند بعد يوم تسجيله لا يعدّله إلا المدير', 'info'); closeDrawer(); showReceipt(id); return; }
  openForm({ title: withNo(x.kind === 'in' ? 'سند قبض' : 'سند صرف', x.no) + ' · ' + kdc(x.amount) + ' · ' + dmy(x.date), values: x, saveText: 'حفظ', deleteText: 'إلغاء السند', extra: x.void ? null : { text: 'طباعة السند', fn: () => { closeDrawer(); showReceipt(id); } }, fields: [
    ...txMaintInfo(x),
    ...(lk ? [{ k: '_lk', type: 'sep', label: 'بعد يوم تسجيل السند لا يعدّل باقي بياناته إلا المدير' }, { k: 'manualNo', label: 'رقم الإيصال اليدوي', full: 1 }] : [{ k: 'method', label: 'طريقة الدفع', type: 'select', opts: methOpts(x.method) }, { k: 'ref', label: 'رقم مرجعي / شيك' }, { k: 'bank', label: 'اسم البنك (للشيك)' }, ...(x.kind === 'in' ? [{ k: 'manualNo', label: 'رقم الإيصال اليدوي' }] : []), { k: 'note', label: 'البيان', type: 'textarea' }])],
    onSave: v => { save('txns', { ...x, ...v }); toast(withNo('تم حفظ السند', x.no)); },
    saveOp: 'txns.edit', delOp: 'txns.void', delChk: () => canVoid(x) ? '' : 'إلغاء السند بعد يوم تسجيله للمدير وحده. اطلب منه إلغاءه', onDelete: () => { setTimeout(() => voidTxn(id), 0); } });
}
function voidTxn(id) {
  const x = S.txns[id]; if (!x || x.void) return;
  if (x.fin) { toast('هذا سند مخالصة معتمدة، ولا يُلغى وحده. يُلغى بإلغاء المخالصة من صفحتها', 'info'); closeDrawer(); go('f-' + x.leaseId); return; }
  const linked = x.ref ? L('leases').filter(l => rawExtras(l, '9999').some(e => e.ref === x.ref)) : [];
  openForm({ title: withNo('إلغاء السند', x.no), saveText: 'متابعة للتأكيد', values: { ex: 'void' }, fields: [{ k: 'reason', label: 'سبب الإلغاء', type: 'textarea', req: 1 }, ...(linked.length ? [{ k: 'ex', label: 'ما أُضيف على المستأجرين من هذا السند (' + linked.length + ' عقد)', type: 'select', full: 1, opts: [{ v: 'void', t: 'يُلغى مع السند' }, { v: 'keep', t: 'يبقى على المستأجرين' }] }] : [])],
    onSave: v => {
      if (!v.reason) return bad('reason', 'اكتب سبب الإلغاء');
      confirmOp({ op: 'void', title: withNo('إلغاء السند', x.no), amount: x.amount, rows: [['النوع', x.kind === 'in' ? 'قبض' : 'صرف'], ['العقار / الوحدة', x.unitId ? unitLabel(unit(x.unitId)) : prop(x.propId)?.name], ['التاريخ', dmy(x.date)], ['السبب', v.reason], ...(linked.length ? [['المستحقات المرتبطة', v.ex === 'keep' ? 'تبقى' : 'تُلغى']] : []), ['ملاحظة', 'السند لا يُحذف، يبقى في السجل مشطوباً باسمك ووقت الإلغاء']], okText: 'تأكيد الإلغاء',
        onOk: () => { closeForm(); const st0 = stamp(), vd = { reason: v.reason, by: st0.by, byId: st0.byId, at: st0.at };
          if (linked.length && v.ex !== 'keep') linked.forEach(l => { S.leases[l.id] = { ...l, extras: l.extras.map(e => e.ref === x.ref && !e.void ? { ...e, void: vd } : e) }; });
          save('txns', { ...x, void: vd }); toast(withNo('تم إلغاء السند', x.no)); } });
      return 'wait';
    } });
}
function showReceipt(id, fresh) { qc = { ...QC0, rcpt: id, keep: true, fresh: !!fresh }; if (location.hash === '#collect') render(); else location.hash = 'collect'; }
function editProp(id) {
  const o = S.props[id]; if (!o) return;
  const bc = bkCfg(o);
  openForm({ title: 'تعديل بيانات العقار', values: { ...o, ptype: ptypeKey(o), ...costVals(o.costs, 'p_'), b_we: bc.we.map(String), b_in: bc.inT, b_out: bc.outT }, fields: [
    { k: 'name', label: 'اسم العقار', req: 1 }, { k: 'ptype', label: 'نوع العقار', type: 'select', opts: Object.entries(PTYPES).filter(([k]) => isCmp(o) ? k === 'cmp' : k !== 'cmp').map(([k, v]) => ({ v: k, t: v.t + ' (' + v.sub + ')' })), req: 1 },
    ...addrFields(o),
    { k: 'owner', label: 'المالك' }, { k: 'notes', label: 'ملاحظات', type: 'textarea' }, ...costFields('p_'),
    { k: '_bk', type: 'sep', label: 'الإيجار اليومي والأسبوعي (حجوزات قصيرة)' }, { k: 'b_we', label: 'أيام نهاية الأسبوع (سعرها سعر نهاية الأسبوع)', type: 'checks', opts: DAYN.map((d, i) => ({ v: String(i), t: d })) },
    { k: 'b_in', label: 'ساعة الدخول المعتادة', type: 'time' }, { k: 'b_out', label: 'ساعة الخروج المعتادة', type: 'time' }],
    onSave: v => { const G = ctry().gov; if (LOC.c === 'KW' && G[v.gov] && v.area && !G[v.gov].includes(v.area) && allAreas(ctry()).includes(v.area)) return bad('area', 'المنطقة لا تتبع المحافظة المختارة'); const costs = costPick(v, 'p_');
      const bkc = { we: (v.b_we || []).map(Number), inT: v.b_in || BK0.inT, outT: v.b_out || BK0.outT }; delete v.b_we; delete v.b_in; delete v.b_out;
      const n = { ...o, ...v, costs, bkc, cat: PTYPES[v.ptype].t };
      dupGate('props', n, id).then(r => { if (!r) return; closeForm(); if (r.use) { go('p-' + r.use); toast('لم يُحفظ تعديلك. هذا العقار الموجود', 'info'); return; } save('props', { ...n, ...r }); toast('تم حفظ ' + svNm('props', n)); });
      return 'wait'; },
    // خارج الكويت: تتبدل مقترحات المدن مع المحافظة
    live: (frm, e) => { const G = ctry().gov, dl = $('#f_area_l'); if (e && e.target.name === 'gov' && dl) dl.innerHTML = (G[e.target.value] || allAreas(ctry())).map(x => `<option value="${esc(x)}"></option>`).join(''); },
    delOp: UV, ...archBtn('props', id), onDelete: () => { const a = archived(o); Object.values(S.units).filter(u => u.propId === id && !u.void).forEach(u => S.units[u.id] = { ...u, void: a.void }); archMaint(m => m.propId === id); save('props', a); toast('تمت أرشفة ' + svNm('props', o) + '. يُسترجع من ' + ARCH_AT); go('home'); } });
}
function editUnit(id, pid, floor) {
  const p0 = prop((S.units[id] || {}).propId || pid || propSel), o = S.units[id] || { propId: pid || propSel || '', ...(isCmp(p0) ? { bld: curBld(p0.id) || p0.blds[0].id } : {}), floor: floor ?? '', type: floor === 'الأرضي' ? 'محل' : defUType(p0) };
  openForm({ title: id ? 'تعديل وحدة ' + o.no : 'إضافة وحدة', values: o, fields: [
    { k: 'propId', label: 'العقار', type: 'select', opts: propOpts(), req: 1, full: 1 }, ...(isCmp(p0) ? [{ k: 'bld', label: 'العمارة', type: 'select', opts: p0.blds.map(b => ({ v: b.id, t: bldTitle(b.name) })), req: 1 }] : []), { k: 'no', label: 'رقم الوحدة', req: 1 }, { k: 'floor', label: 'الدور' }, { k: 'type', label: 'النوع', type: 'select', opts: UTYPES }, { k: 'desc', label: 'الوصف (مثل كبيرة، صغيرة)' },
    { k: 'maint', label: 'حالة الوحدة', type: 'select', opts: [{ v: '', t: 'في الخدمة' }, { v: 'نعم', t: 'تحت الصيانة' }] }, { k: 'rent', label: 'الإيجار الشهري المطلوب (' + CUR + ')', type: 'number' },
    { k: '_pr', type: 'sep', label: 'أسعار الإيجار اليومي والأسبوعي (اختياري، تُحسب منها الحجوزات)' }, { k: 'pwd', label: 'سعر اليوم العادي (' + CUR + ')', type: 'number' }, { k: 'pwe', label: 'سعر يوم نهاية الأسبوع (' + CUR + ')', type: 'number' }, { k: 'pwk', label: 'سعر الأسبوع (' + CUR + ')', type: 'number' },
    ...(detsFor(o.type).length ? [{ k: '_d', type: 'sep', label: 'تفاصيل الوحدة (' + o.type + ')' }] : []), ...detsFor(o.type).flatMap(d => d.opts ? [{ k: d.k, label: d.t, type: 'select', opts: [{ v: '', t: d.k === 'land' ? 'غير محددة' : '-' }, ...d.opts] }, ...(d.k === 'land' ? [{ k: 'landTo', label: 'تاريخ انتهاء الترخيص (اختياري)', type: 'date' }] : [])] : [{ k: d.k, label: d.t, type: 'number' }]),
    { k: '_p', type: 'sep', label: 'المواقف والعداد' },
    { k: 'pk', label: 'نوع الموقف (للمواقف فقط)', type: 'select', opts: [{ v: '', t: 'ليست موقفاً' }, { v: 'assigned', t: 'مخصص لوحدة (ضمن عقدها)' }, { v: 'rent', t: 'للإيجار منفصل' }] },
    { k: 'link', label: 'مربوط بالوحدة', type: 'select', opts: unitOpts(o.propId).filter(x => x.v !== id), blank: '- بدون ربط -' },
    { k: 'elec', label: 'رقم عداد الكهرباء' }, { k: 'notes', label: 'ملاحظات', type: 'textarea' }],
    // تاريخ الترخيص يظهر لشاليه أملاك الدولة وحده
    live: frm => { const x = frm.querySelector('#f_landTo'); if (x) x.closest('label').hidden = frm.querySelector('#f_land').value !== LAND_S; },
    onSave: v => { const pv = prop(v.propId); if (!isCmp(pv)) delete v.bld; else if (!pv.blds.some(b => b.id === v.bld)) return bad('bld', 'اختر العمارة'); if (L('units').some(u => u.propId === v.propId && (u.bld || '') === (v.bld || '') && String(u.no) === String(v.no) && u.id !== id)) return bad('no', 'رقم الوحدة مكرر في ' + (v.bld ? 'هذه العمارة' : 'هذا العقار')); if (v.pk === 'assigned' && !v.link) return bad('link', 'اختر الوحدة التي يُخصص لها الموقف'); if (v.pk === 'assigned' && L('leases').some(l => l.unitId === id)) return bad('pk', 'على الموقف عقد منفصل، اجعله للإيجار أو احذف العقد'); if (v.pk && v.type !== 'موقف') v.type = 'موقف'; { const od = oddUnit(v, o, id); if (od) return od; } const nu = { ...o, ...v, ...oddRec(o), id: id || uid() }; if (nu.type !== o.type) DETS.forEach(d => { if (!DGRP[ucat(nu.type)].includes(d.k)) delete nu[d.k]; }); if (nu.land !== LAND_S || !nu.landTo) delete nu.landTo; save('units', nu); toast((id ? 'تم حفظ ' : 'تمت إضافة ') + svNm('units', nu) + (id && nu.type !== o.type && detsFor(nu.type).length ? '. تغيّر النوع: افتح «تعديل الوحدة» مرة أخرى لإضافة تفاصيل ' + nu.type : '')); },
    delOp: UV, ...archBtn('units', id), onDelete: id && (() => { archMaint(m => m.unitId === id); remove('units', id); closeDrawer(); toast('تمت أرشفة ' + svNm('units', o) + '. تُسترجع من ' + ARCH_AT); }) });
}
function editDispute(id) {
  const u = S.units[id]; if (!u) return; const d = inDsp(u) ? u.dispute : { stage: DSTG[0], since: today() };
  openForm({ title: (inDsp(u) ? 'تعديل النزاع على الوحدة ' : 'تسجيل نزاع على الوحدة ') + u.no, values: d, saveText: 'حفظ', fields: [
    { k: 'stage', label: 'المرحلة', type: 'select', opts: DSTG, req: 1 }, { k: 'since', label: 'بداية النزاع', type: 'date', req: 1 },
    { k: 'caseNo', label: 'رقم القضية' }, { k: 'court', label: 'المحكمة' }, { k: 'lawyer', label: 'المحامي' }, { k: 'hearing', label: 'الجلسة القادمة', type: 'date' },
    { k: 'notes', label: 'ملاحظات', type: 'textarea', full: 1 }],
    onSave: v => { const old = inDsp(u) ? u.dispute : null, log = [...((old && old.log) || [])];
      if (!old || old.stage !== v.stage) log.push({ d: today(), stage: v.stage, by: me()?.name || '' });
      save('units', { ...u, dispute: { ...(old || {}), ...v, log } }); closeForm(); unitDrawer(id); toast((old ? 'تم حفظ النزاع على ' : 'تم تسجيل النزاع على ') + svNm('units', u)); } });
}
function endDispute(id) {
  const u = S.units[id]; if (!inDsp(u)) return;
  openForm({ title: 'إنهاء النزاع على الوحدة ' + u.no, values: { result: '' }, saveText: 'إنهاء النزاع', fields: [{ k: 'result', label: 'النتيجة (مثل: تمت التسوية، صدر حكم ونُفذ)', type: 'textarea', req: 1, full: 1 }],
    onSave: v => { const dd = u.dispute; save('units', { ...u, dispute: null, disputes: [...(u.disputes || []), { ...dd, closed: today(), result: v.result, log: [...(dd.log || []), { d: today(), stage: 'انتهى: ' + v.result, by: me()?.name || '' }] }] }); closeForm(); unitDrawer(id); toast('تم إنهاء النزاع على ' + svNm('units', u) + '، وعادت لحالتها'); } });
}
function editFloor(pid, f) {
  const us = floorUnits(pid, f);
  // التفاصيل حسب النوع الغالب في الدور
  const cnt = {}; us.forEach(u => cnt[u.type] = (cnt[u.type] || 0) + 1); const mainT = Object.keys(cnt).sort((a, b) => cnt[b] - cnt[a])[0] || 'شقة';
  // القيمة المشتركة بين كل وحدات الدور تظهر في خانتها، والمختلفة تبقى فارغة وعندها MIX (0.82.1). ولا يُحفظ إلا ما تغيّر
  const MIX = 'مختلفة بين الوحدات', KS = ['type', 'desc', 'rent', ...detsFor(mainT).map(d => d.k)], S0 = x => x == null ? '' : String(x).trim(), now = {}, mix = {};
  KS.forEach(k => { mix[k] = us.some(u => S0(u[k]) !== S0(us[0][k])); now[k] = mix[k] ? '' : S0((us[0] || {})[k]); });
  const ph = k => mix[k] ? { ph: MIX } : {}, bl = (k, t) => mix[k] ? { blank: MIX } : t || !now[k] ? { blank: t || '-' } : {};
  // قيمة قديمة ليست في القائمة تُعرض كما هي ولا تتبدل
  const ol = (k, xs) => now[k] && !xs.includes(now[k]) ? [now[k], ...xs] : xs;
  openForm({ title: 'تعديل وحدات ' + floorName(f), values: { floor: f, ...now }, saveText: 'تطبيق على وحدات الدور', fields: [
    { k: 'floor', label: 'اسم الدور أو رقمه', req: 1, full: 1 }, { k: 'type', label: 'نوع الوحدات', type: 'select', opts: ol('type', UTYPES), ...bl('type') }, { k: 'desc', label: 'الوصف', ...ph('desc') }, { k: 'rent', label: 'الإيجار المطلوب (' + CUR + ')', type: 'number', ...ph('rent') },
    ...(detsFor(mainT).length ? [{ k: '_d', type: 'sep', label: 'تفاصيل ' + mainT }] : []), ...detsFor(mainT).map(d => d.opts ? { k: d.k, label: d.t, type: 'select', opts: ol(d.k, d.opts), ...bl(d.k, d.k === 'land' ? 'غير محددة' : '-') } : { k: d.k, label: d.t, type: 'number', ...ph(d.k) })],
    onSave: v => { const ch = {}; if (v.floor !== f) ch.floor = v.floor; KS.forEach(k => { const a = S0(v[k]); if (a !== now[k] && !(k !== 'desc' && a !== '' && now[k] !== '' && +a === +now[k])) ch[k] = v[k]; }); if (!Object.keys(ch).length) return 'لم تغيّر شيئاً'; { const ty = v.type || mainT, od = 'rent' in ch && oddF('rent', oddRent(v.rent, usualRent(ty, pid), ty)); if (od) return od; } saveMany('units', us.map((u, i) => { const n = { ...u, ...ch, ...(i ? {} : oddRec(u, undefined, us.length)) }; if (n.landTo && n.land !== LAND_S) delete n.landTo; return n; })); toast('تم حفظ ' + floorName(ch.floor ?? f) + ': ' + cntT(us.length, 'وحدة واحدة', 'وحدتان', 'وحدات', 'وحدة')); },
    delOp: UV, delChk: () => { const no = us.filter(u => archLinks('units', u.id)); return no.length ? 'على ' + (no.length > 1 ? no.length + ' وحدات' : 'وحدة') + ' في هذا الدور عقود أو حركات مالية (' + no.slice(0, 5).map(u => u.no).join('، ') + (no.length > 5 ? '…' : '') + ')، فلا يُؤرشف الدور كله. ' + (canForce() ? 'افتح الوحدة الخاطئة وأرشفها وحدها «أرشفة قسرية»' : 'أرشف الوحدات الفارغة وحدها، أو اطلب من المدير أرشفة الوحدة الخاطئة') : us.some(u => u.split) ? 'في الدور وحدة مقسمة. ألغِ التقسيم من بطاقتها أولاً' : ''; },
      onDelete: () => { us.forEach(u => { archMaint(m => m.unitId === u.id); S.units[u.id] = archived(S.units[u.id], 'أرشفة الدور'); }); C = null; persist(); render(); toast('تمت أرشفة ' + floorName(f) + ' ووحداته (' + us.length + '). تُسترجع من ' + ARCH_AT); },
      delAsk: () => ({ title: 'أرشفة ' + floorName(f) + (S.props[pid] ? ' · ' + S.props[pid].name : ''), rows: [['الوحدات (' + us.length + ')', us.slice(0, 12).map(u => u.no).join('، ') + (us.length > 12 ? '…' : '')], ['النتيجة', 'تختفي من القوائم والأعداد، ولا تُحذف نهائياً'], ['الاسترجاع', ARCH_AT]] }) });
}
// أرقام وحدات جديدة لأي دور: المرقّم بطريقة ترقيم العقار، والدور الخاص (سرداب، سطح...) بحرف وتسلسل
function floorNos(pid, f, c, ex, type) {
  const n = /^\d+$/.test(f) ? +f : null;
  if (n !== null && n > 0 || isGnd(f) && numCfg(prop(pid)).gnd === 'in') return newFloorNos(pid, n || 0, c, ex);
  const out = []; let j = 1; while (out.length < c && j < 2000) { const no = (type === 'محل' ? 'م' : String(f).replace(/^ال/, '').slice(0, 1)) + j; if (!ex.has(no)) { out.push(no); ex.add(no); } j++; } return out;
}
// نسخ دور (0.10.6): زر واحد في الشريط السفلي، الدور المصدر من قائمة، والأدوار الهدف بمربعات اختيار
function copyFloor(pid, f0) {
  const bd = curBld(pid), pu = scopeU(pid), fl = [...new Set(pu.map(u => String(u.floor ?? '')))].sort((a, b) => floorRank(b) - floorRank(a));
  if (fl.length < 1) return toast('لا توجد أدوار بعد. أضف دوراً أولاً');
  const mx = Math.floor(Math.max(0, ...pu.map(u => floorRank(u.floor)).filter(n => n < 99)));
  openForm({ title: 'نسخ دور', values: { src: f0 || fl.find(f => /^\d+$/.test(f)) || fl[0], to: [] }, saveText: 'نسخ', fields: [
    { k: 'src', label: 'الدور المصدر', type: 'select', opts: fl.map(f => ({ v: f, t: floorName(f) })), req: 1, full: 1 },
    { k: 'to', label: 'انسخ إلى الأدوار', type: 'checks', all: 1, opts: fl.map(f => ({ v: f, t: floorName(f) })), full: 1 },
    { k: 'upto', label: 'وإنشاء أدوار جديدة حتى الدور رقم (اختياري)', type: 'number', full: 1 }],
    onSave: v => {
      const src = floorUnits(pid, v.src), up = v.upto === '' ? 0 : Math.floor(num(v.upto));
      if (up && up <= mx) return bad('upto', 'الأدوار حتى ' + mx + ' موجودة. اكتب رقماً أكبر من ' + mx + ' أو اختر الأدوار من القائمة');
      if (up - mx > 60) return bad('upto', 'الحد 60 دوراً جديداً في المرة');
      const tgs = [...new Set([...(v.to || []), ...(up ? Array.from({ length: up - mx }, (_, k) => String(mx + 1 + k)) : [])])].filter(t => t !== String(v.src));
      if (!tgs.length) return bad('to', 'اختر دوراً واحداً على الأقل غير الدور المصدر');
      const out = [], ex = new Set(pu.map(u => String(u.no))); let made = 0, upd = 0;
      tgs.forEach(t => {
        const tg = floorUnits(pid, t), need = Math.max(0, src.length - tg.length), nos = need ? floorNos(pid, t, need, ex, src[0]?.type) : []; let q = 0;
        src.forEach((s2, k) => { const base = { type: s2.type, rent: s2.rent ?? '', rooms: s2.rooms ?? '', area: s2.area ?? '' }; DETS.forEach(d => { if (s2[d.k] != null) base[d.k] = s2[d.k]; });
          if (tg[k]) { out.push({ ...tg[k], ...base }); upd++; } else { const no = nos[q++]; if (no == null) return; const nu = { id: uid(), propId: pid, ...(bd ? { bld: bd } : {}), no, floor: t, ...base }; out.push(nu); S.units[nu.id] = nu; made++; } });
      });
      saveMany('units', out); toast('نُسخ ' + floorName(v.src) + ' إلى ' + tgs.length + ' دور: أُنشئت ' + made + ' وحدة وعُدّلت ' + upd);
    } });
}
function addFloor(pid) {
  const pu = scopeU(pid), bd = curBld(pid), bx = bd ? { bld: bd } : {}, mx = Math.max(0, ...pu.map(u => floorRank(u.floor)).filter(n => n < 99));
  openForm({ title: 'إضافة دور' + (bd ? ' في ' + bldTitle(S.props[pid].blds.find(b => b.id === bd).name) : ''), values: { floor: String(Math.floor(mx) + 1), count: (floorUnits(pid, String(Math.floor(mx))).length || 4), type: defUType(prop(pid)) }, saveText: 'إنشاء الوحدات', fields: [
    { k: 'floor', label: 'رقم الدور أو اسمه (مثل 5 أو الأرضي أو سرداب)', req: 1, full: 1 }, { k: 'count', label: 'عدد الوحدات', type: 'number', req: 1 }, { k: 'type', label: 'نوع الوحدات', type: 'select', opts: UTYPES }, { k: 'rent', label: 'الإيجار المعتاد (' + CUR + ')', type: 'number' }],
    onSave: v => {
      const c = Math.floor(num(v.count)); if (c < 1 || c > 60) return bad('count', 'عدد الوحدات من 1 إلى 60');
      { const od = oddF('rent', oddRent(v.rent, usualRent(v.type, pid), v.type)); if (od) return od; }
      const f = v.floor, n = /^\d+$/.test(f) ? +f : null, ex = new Set(pu.map(u => String(u.no))), us = []; let j = 1;
      if (n !== null && n > 0 || isGnd(f) && numCfg(prop(pid)).gnd === 'in') { const nos = newFloorNos(pid, n || 0, c, ex); if (nos.length < c) return bad('count', 'طريقة ترقيم العقار لا تكفي لهذا العدد (الحروف محدودة). غيّرها من «طريقة الترقيم»'); nos.forEach(no => us.push({ id: uid(), propId: pid, ...bx, no, type: v.type, floor: f, rent: v.rent || '' })); }
      else while (us.length < c && j < 2000) { const no = (v.type === 'محل' ? 'م' : f.replace(/^ال/, '').slice(0, 1)) + j; if (!ex.has(no)) us.push({ id: uid(), propId: pid, ...bx, no, type: v.type, floor: f, rent: v.rent || '' }); j++; }
      Object.assign(us[0], oddRec(null, undefined, us.length)); saveMany('units', us); toast('تمت إضافة ' + floorName(f) + ': ' + cntT(us.length, 'وحدة واحدة', 'وحدتان', 'وحدات', 'وحدة'));
    } });
}
function mergeUnit(id) {
  const u = unit(id); if (!u) return; const cands = floorUnits(u.propId, u.floor, u.bld || '').filter(x => x.id !== id && !unitUsed(x.id));
  if (!cands.length) { toast('لا توجد وحدة فارغة في نفس الدور يمكن دمجها'); return; }
  openForm({ title: 'دمج وحدة ' + u.no, values: { other: cands[0].id }, saveText: 'دمج', fields: [{ k: 'other', label: 'الوحدة التي تُضم إليها', type: 'select', opts: cands.map(x => ({ v: x.id, t: 'وحدة ' + x.no })), req: 1, full: 1 }, { k: 'no', label: 'رقم الوحدة بعد الدمج (فارغ = ' + u.no + ')' }],
    onSave: v => { const o2 = unit(v.other); if (!o2 || unitUsed(o2.id)) return bad('other', 'لا يمكن دمج وحدة عليها عقود أو حركات'); const no = v.no || u.no;
      confirmOp({ op: 'del', title: 'دمج الوحدة ' + o2.no + ' في الوحدة ' + u.no, okText: 'تأكيد الدمج', rows: [['العقار', prop(u.propId)?.name], ['تبقى', 'الوحدة ' + u.no + (no !== u.no ? '، ويصير رقمها ' + no : '')], ['تُؤرشف', 'الوحدة ' + o2.no + '، وتنتقل طلبات صيانتها'], ['الاسترجاع', ARCH_AT]], onOk: () => { closeForm();
      L('maint').filter(m => m.unitId === o2.id).forEach(m => S.maint[m.id] = { ...m, unitId: u.id });
      S.units[u.id] = { ...u, no, area: (num(u.area) + num(o2.area)) || '', notes: [u.notes, 'مدموجة مع ' + o2.no].filter(Boolean).join(' - ') };
      remove('units', o2.id); closeDrawer(); toast('تم دمج الوحدة ' + o2.no + ' في الوحدة ' + no); } });
      return 'wait'; } });
}
/* ---------- الشقة الأم المقسمة (0.9.0) ----------
   الأم تبقى برقمها الآلي وعدادها ولا تُحسب في العدد، وكل فرعية وحدة كاملة (مستأجر، عقد، حالة، كشف).
   تُؤجَّر الفرعيات كلٌّ على حدة، أو الأم كاملة لمستأجر واحد مع بقاء التقسيم. */
const SPLIT_T = ['شقة', 'استديو', 'ملحق', 'غرفة'];
const SPLIT_N = [{ v: 'abc', t: 'رقم الشقة ثم حرف: 5أ، 5ب' }, { v: 'dash', t: 'رقم الشقة - تسلسل: 5-1، 5-2' }, { v: 'type', t: 'النوع ثم تسلسل: استديو 1، استديو 2' }];
const liveLease = uId => L('leases').some(l => l.unitId === uId && lLive(l));
function splitNames(u, n, mode, type) {
  const abc = numCfg(prop(u.propId)).abc === 'en' ? ABC.en : ABC.ar, types = Array.isArray(type) ? type : Array(n).fill(type), seen = {};
  // «النوع ثم تسلسل» يرقّم كل نوع وحده: شقة 1، استديو 1، استديو 2
  return Array.from({ length: n }, (_, i) => mode === 'abc' ? u.no + abc[i] : mode === 'dash' ? u.no + '-' + (i + 1) : types[i] + ' ' + (seen[types[i]] = (seen[types[i]] || 0) + 1));
}
function splitUnit(id) {
  const u = unit(id); if (!u || u.split || u.parentId || !indep(u)) return;
  if (liveLease(id)) { toast('لا يمكن تقسيم وحدة مؤجرة. سجّل الإخلاء أولاً ثم قسّمها'); return; }
  // أنواع مختلفة في تقسيم واحد (0.10.8، طلب المستخدم): سطر لكل نوع بعدده وإيجاره، وزر «+ نوع آخر»
  const t0 = u.type === 'شقة' ? 'استديو' : 'شقة';
  openForm({ title: 'تقسيم الوحدة ' + u.no, values: { parts: [{ type: t0, count: 2, rent: '' }], naming: 'abc' }, saveText: 'متابعة للتأكيد', fields: [
    { k: 'parts', label: 'الوحدات الفرعية', type: 'rows', add: '+ نوع آخر', cols: [{ k: 'type', t: 'النوع', type: 'select', opts: SPLIT_T }, { k: 'count', t: 'العدد' }, { k: 'rent', t: 'إيجار الوحدة (' + CUR + ')', dec: 1 }] },
    { k: 'naming', label: 'أسماؤها', type: 'select', opts: SPLIT_N, full: 1 },
    { k: '_n', type: 'sep', label: 'الشقة الأم تبقى برقمها الآلي وعدادها ولا تُحسب في عدد الوحدات. يمكن تأجير كل وحدة فرعية وحدها، أو الشقة كاملة لمستأجر واحد.' }],
    onSave: v => {
      const ps = (v.parts || []).map((r, i) => ({ type: r.type, count: Math.floor(num(r.count)) || 0, rent: r.rent, i })).filter(r => r.count > 0);
      const list = ps.flatMap(r => Array.from({ length: r.count }, () => r)), n = list.length;
      if (n < 2 || n > 12) return bad('parts__count', 'مجموع الوحدات الفرعية من 2 إلى 12 (الآن ' + n + ')');
      const names = splitNames(u, n, v.naming, list.map(r => r.type)), taken = new Set(L('units').filter(x => x.propId === u.propId && (x.bld || '') === (u.bld || '')).map(x => String(x.no)));
      const dup = names.find(x => taken.has(x)); if (dup) return bad('naming', 'الرقم ' + dup + ' مستخدم في ' + (u.bld ? 'هذه العمارة' : 'هذا العقار') + '. اختر طريقة أسماء أخرى');
      for (const [i, p] of (v.parts || []).entries()) { const od = Math.floor(num(p.count)) > 0 && oddF('parts__rent', oddRent(p.rent, usualRent(p.type, u.propId), p.type), i); if (od) return od; }
      const oqs = ps.map(r => oddRec(null, r.i, r.count));
      confirmOp({ op: 'split', rows: [['الشقة الأم', unitLabel(u)], ...list.map((r, i) => [names[i], r.type + (r.rent ? ' · ' + kdc(r.rent) : ' · الإيجار غير محدد')]), ['بعد التقسيم', 'تُحسب ' + n + ' وحدات بدل الشقة الأم']], okText: 'تأكيد التقسيم',
        onOk: () => { closeForm(); closeDrawer(); const subs = list.map((r, i) => ({ id: uid(), propId: u.propId, ...(u.bld ? { bld: u.bld } : {}), floor: u.floor, no: names[i], type: r.type, rent: r.rent || '', parentId: u.id, ...(list.indexOf(r) === i ? oqs[ps.indexOf(r)] : {}) }));
          subs.forEach(x => S.units[x.id] = x); save('units', { ...u, split: { at: today(), by: me()?.name || '' } }); toast('قُسّمت الوحدة ' + u.no + ' إلى ' + n + ' وحدات'); unitDrawer(u.id); } });
      return 'wait';
    } });
}
// إلغاء التقسيم: مسموح إن كانت وحدة فرعية واحدة على الأكثر مؤجرة، فينتقل مستأجرها للشقة كاملة بعقد جديد وإيجار جديد
function unsplitUnit(id) {
  const u = unit(id); if (!u || !u.split) return; const subs = subUnits(u), busy = subs.filter(x => liveLease(x.id));
  if (busy.length > 1) { toast('أكثر من وحدة فرعية مؤجرة (' + busy.map(x => x.no).join('، ') + '). يُلغى التقسيم إن بقيت وحدة واحدة مؤجرة على الأكثر'); return; }
  const ol = busy.length ? L('leases').filter(l => l.unitId === busy[0].id && lLive(l)).sort((a, b) => a.start.localeCompare(b.start))[0] : null, t = ol && ten(ol.tenantId);
  const fields = ol ? [{ k: 'rent', label: 'الإيجار الجديد للشقة كاملة (' + CUR + ')', type: 'number', req: 1 }, { k: 'date', label: 'من تاريخ', type: 'date', req: 1 }, { k: '_n', type: 'sep', label: 'المستأجر ' + (t?.name || '') + ' (الوحدة ' + busy[0].no + ') ينتقل للشقة كاملة بعقد جديد، ويبقى عقده القديم وسنداته في كشفه.' }]
    : [{ k: '_n', type: 'sep', label: liveLease(u.id) ? 'الشقة مؤجرة كاملة، ويستمر عقدها كما هو.' : 'لا توجد وحدة فرعية مؤجرة، فتصبح الشقة كاملة شاغرة.' }];
  openForm({ title: 'إلغاء تقسيم الوحدة ' + u.no, values: ol ? { rent: u.rent || ol.rent, date: ol.start > today() ? ol.start : today() } : {}, saveText: 'متابعة للتأكيد', fields,
    onSave: v => {
      if (ol && !(v.rent > 0)) return bad('rent', 'اكتب الإيجار الجديد');
      if (ol && v.date < ol.start) return bad('date', 'التاريخ قبل بداية عقد المستأجر');
      if (ol) { const n = PER[perOf(ol)].n, od = oddF('rent', oddRent(v.rent, usualU(u, [monOf(ol)]), u.type, n)); if (od) return od; }
      const oq = oddRec();
      const keep = subs.filter(x => unitUsed(x.id) || L('maint').some(m => m.unitId === x.id));
      (ol ? landGate(u.id, v.date, ol.end && ol.end < v.date ? addD(addM(v.date, 12), -1) : ol.end) : Promise.resolve({ rec: {}, row: ['', ''] })).then(lk => lk && confirmOp({ op: 'split', title: 'إلغاء التقسيم', rows: [['الشقة', unitLabel(u)], lk.row, ['الوحدات الفرعية', subs.map(x => x.no).join('، ')], ...(ol ? [['المستأجر', t?.name], ['ينتقل من', busy[0].no + ' إلى الشقة كاملة'], ['من تاريخ', dmy(v.date)], ['الإيجار الجديد', kdc(v.rent)]] : []), ['بعد الإلغاء', ol ? 'باقي الوحدات تُضم للشقة' : liveLease(u.id) ? 'يستمر عقد الشقة كاملة' : 'الشقة كاملة شاغرة'], ['ما عليه تاريخ', keep.length ? keep.map(x => x.no).join('، ') + ' تبقى في الكشوف فقط' : '']], okText: 'تأكيد الإلغاء',
        onOk: () => { closeForm(); closeDrawer();
          if (ol) { const nl = { ...ol, id: uid(), unitId: u.id, start: v.date, rent: v.rent, extras: [], from: ol.id, created: stamp() }; delete nl.oddOk; delete nl.landOk; Object.assign(nl, oq, lk.rec); noAuto(nl, leaseNo()); ['evicted', 'oldNo', 'mgFrom', 'prevDue', 'prevPaid', 'ho', 'free', 'steps', 'depPlan'].forEach(k => delete nl[k]);
            S.leases[ol.id] = { ...ol, end: ol.end && ol.end < v.date ? ol.end : addD(v.date, -1), moved: { to: nl.id, date: v.date, ...stamp() } }; if (ol.end && ol.end < v.date) nl.end = addD(addM(v.date, 12), -1); S.leases[nl.id] = nl; }
          subs.forEach(x => { if (keep.includes(x) || (ol && x.id === busy[0].id)) S.units[x.id] = { ...x, retired: today() }; else S.units[x.id] = archived(x, 'إلغاء التقسيم'); });
          const { split, ...rest } = u; save('units', { ...rest, unsplit: today(), ...(ol ? { rent: v.rent } : {}) }); toast('أُلغي تقسيم الوحدة ' + u.no); unitDrawer(u.id); } }));
      return 'wait';
    } });
}
// توزيع فاتورة الكهرباء أو الماء على الوحدات الفرعية: بالتساوي (الافتراضي) أو بنسبة لكل وحدة.
// يُحمَّل فقط من «على من» في عقده = على المستأجر، وحصة الشاغرة والشامل في الإيجار على المالك.
// D9: قسمة لا تقبل القسمة: الفرق يضاف إلى آخر حصة حتى يساوي مجموع الحصص المبلغ
function lastFix(plan, total) { if (plan.length) plan[plan.length - 1].share = num(plan[plan.length - 1].share + total - sum(plan, r => r.share)); return plan; }
// D6: إلغاء مستحق أُضيف على العقد (يبقى في السجل باسم من ألغاه وسببه)
function voidExtra(id) {
  if (!isMgr()) { toast('إلغاء المستحق يحتاج صلاحية المدير'); return; }
  const l = S.leases[id]; if (!l) return; const xs = rawExtras(l, '9999'); if (!xs.length) { toast('لا توجد مستحقات إضافية على العقد'); return; }
  openForm({ title: 'إلغاء مستحق إضافي', saveText: 'متابعة للتأكيد', fields: [{ k: 'x', label: 'المستحق', type: 'select', full: 1, opts: xs.map(x => ({ v: x.id, t: dmy(x.date) + ' · ' + x.desc + ' · ' + kdc(x.amount) })) }, { k: 'reason', label: 'سبب الإلغاء', type: 'textarea', req: 1 }],
    onSave: v => {
      const x = xs.find(e => e.id === v.x); if (!x) return bad('x', 'اختر المستحق');
      if (!v.reason) return bad('reason', 'اكتب سبب الإلغاء');
      confirmOp({ op: 'void', title: 'إلغاء مستحق إضافي', amount: x.amount, rows: [['المستأجر', ten(l.tenantId)?.name], ['البيان', x.desc], ['التاريخ', dmy(x.date)], ['السبب', v.reason]], okText: 'تأكيد الإلغاء',
        onOk: () => { closeForm(); const s0 = stamp(), cur = S.leases[id]; save('leases', { ...cur, extras: cur.extras.map(e => e.id === x.id ? { ...e, void: { reason: v.reason, by: s0.by, byId: s0.byId, at: s0.at } } : e) }); toast('تم إلغاء المستحق: ' + x.desc + ' · ' + kdc(x.amount)); } });
      return 'wait';
    } });
}
const extraBtn = l => l.fin ? '' : (isMgr() && !isBk(l) ? `<button class="btn alt" data-act="editAdj" data-id="${esc(l.id)}">الخصم والإضافي</button>` : '') + (isMgr() && rawExtras(l, '9999').length ? `<button class="btn alt" data-act="voidExtra" data-id="${esc(l.id)}">إلغاء مستحق</button>` : '');
function distUtil(id) {
  const u = unit(id); if (!u || !u.split) return; const subs = subUnits(u).sort((a, b) => String(a.no).localeCompare(String(b.no), 'ar', { numeric: true })), ut = u.util || { mode: 'equal', pct: {} };
  const eq = +(100 / subs.length).toFixed(2), v0 = { what: 'elec', date: today(), mode: ut.mode || 'equal', out: 'نعم' }; subs.forEach(x => v0['p_' + x.id] = (ut.pct || {})[x.id] ?? eq);
  openForm({ title: 'توزيع فاتورة على وحدات ' + u.no, values: v0, saveText: 'متابعة للتأكيد', fields: [
    { k: 'what', label: 'الفاتورة', type: 'select', opts: [{ v: 'elec', t: 'الكهرباء' }, { v: 'water', t: 'الماء' }, { v: 'both', t: 'الكهرباء والماء' }] }, { k: 'amount', label: 'مبلغ الفاتورة (' + CUR + ')', type: 'number', req: 1 }, { k: 'amtW', label: 'منه الماء (' + CUR + ')، لفاتورة الاثنين إن اختلف «على من»', type: 'number' },
    { k: 'date', label: 'تاريخ الفاتورة', type: 'date', req: 1 }, { k: 'mode', label: 'طريقة التوزيع', type: 'select', opts: [{ v: 'equal', t: 'بالتساوي على كل الوحدات' }, { v: 'pct', t: 'بنسبة لكل وحدة' }] },
    { k: 'out', label: 'تسجيل سند صرف بالمبلغ', type: 'select', opts: ['نعم', 'لا'] }, { k: 'note', label: 'البيان (اختياري)' },
    { k: '_p', type: 'sep', label: 'النسب % (تُستعمل مع «بنسبة لكل وحدة»، ومجموعها 100)' }, ...subs.map(x => ({ k: 'p_' + x.id, label: 'الوحدة ' + x.no + ' %', type: 'number' }))],
    onSave: v => {
      const amt = num(v.amount); if (!(amt > 0)) return bad('amount', 'اكتب مبلغ الفاتورة');
      const pct = {}; subs.forEach(x => pct[x.id] = num(v['p_' + x.id]));
      if (v.mode === 'pct' && Math.abs(sum(subs, x => pct[x.id]) - 100) > 0.05) return bad('p_' + subs[0].id, 'مجموع النسب ' + num(sum(subs, x => pct[x.id])) + '% ويجب أن يكون 100%');
      const ck = v.what === 'water' ? 'water' : 'elec', wl = { elec: 'كهرباء', water: 'ماء', both: 'كهرباء وماء' }[v.what], desc = wl + ' ' + monthName(v.date.slice(0, 7)) + (v.note ? ' - ' + v.note : '');
      const whole = unitLease(u.id);
      // الشقة المؤجرة كاملة: الفاتورة كلها على عقدها إن كانت على المستأجر
      const plan = whole ? [{ x: u, share: amt, l: whole }] : lastFix(subs.map(x => ({ x, share: mny(v.mode === 'pct' ? amt * pct[x.id] / 100 : amt / subs.length), l: unitLease(x.id) })), amt);
      // D5: فاتورة الاثنين واختلف «على من»: يُطلب مبلغ الماء، ويُحمَّل المستأجر نصيبه من الخدمة التي عليه وحدها
      const differ = v.what === 'both' && plan.some(r => r.l && (costWho(r.l, 'elec') === 'tenant') !== (costWho(r.l, 'water') === 'tenant'));
      const aw = num(v.amtW); if (differ && !(aw > 0 && aw < amt)) return bad('amtW', 'الكهرباء والماء «على من» فيهما مختلف. اكتب في «منه الماء» مبلغ الماء من الفاتورة');
      plan.forEach(r => {
        const we = r.l ? costWho(r.l, 'elec') : '', ww = r.l ? costWho(r.l, 'water') : '';
        if (differ && r.l && (we === 'tenant') !== (ww === 'tenant')) { const part = we === 'tenant' ? amt - aw : aw; r.tenant = mny(r.share * part / amt); r.on = r.tenant > 0; r.why = (we === 'tenant' ? 'الكهرباء' : 'الماء') + ' على ' + (ten(r.l.tenantId)?.name || 'المستأجر') + ' (' + kd(r.tenant) + ')، والباقي على المالك'; return; }
        const w = r.l ? costWho(r.l, ck) : ''; r.on = !!r.l && w === 'tenant'; r.tenant = r.share; r.why = !r.l ? 'شاغرة: على المالك' : w === 'tenant' ? 'على ' + (ten(r.l.tenantId)?.name || 'المستأجر') : COST_WHO[w] + ': على المالك'; });
      // من له مبلغ إضافي ثابت عن الخدمة نفسها لا تُحمَّل عليه مرتين
      const kinds = v.what === 'both' ? [['كهرب'], ['ماء', 'مياه']] : ck === 'water' ? [['ماء', 'مياه']] : [['كهرب']];
      plan.forEach(r => { if (!r.l || !r.on) return; const ex = adjOn(r.l).filter(x => x.sign > 0 && v.date >= x.from && !(x.to && v.date >= x.to)); const hit = kinds.filter(w => ex.some(x => w.some(t => x.desc.includes(t)))).length;
        if (hit === kinds.length) { r.on = false; r.why = 'له مبلغ إضافي ثابت بالعقد، فلا تُحمَّل عليه مرتين'; } else if (hit) r.why += ' · تنبيه: له مبلغ إضافي ثابت عن جزء من الفاتورة'; });
      { const od = oddF('amount', oddCat(amt, 'out', 'كهرباء وماء')); if (od) return od; }
      const oq = oddRec();
      const onT = num(sum(plan.filter(r => r.on), r => r.tenant));
      confirmOp({ op: 'dist', amount: amt, amountLabel: 'مبلغ الفاتورة', rows: [['الشقة', unitLabel(u)], ['البيان', desc], ...plan.map(r => [(r.x === u ? 'الشقة كاملة' : 'الوحدة ' + r.x.no) + ' · ' + kd(r.share), r.why]), ['يُضاف لكشوف المستأجرين', kdc(onT)], ['على المالك', kdc(num(amt - onT))], ['سند صرف', v.out === 'نعم' ? 'يُسجَّل بالمبلغ على الشقة' : 'لا']], okText: 'تأكيد التوزيع',
        onOk: () => { closeForm(); const ref = uid();
          plan.filter(r => r.on).forEach(r => { const l = S.leases[r.l.id]; S.leases[l.id] = { ...l, extras: [...(l.extras || []), { id: uid(), date: v.date, amount: r.tenant, desc, src: 'util', ref, unitId: r.x.id, ...stamp() }] }; });
          if (v.out === 'نعم') { const x = { id: uid(), kind: 'out', cat: 'كهرباء وماء', amount: amt, date: v.date, method: M1(), propId: u.propId, unitId: u.id, leaseId: '', tenantId: '', payee: ctry().util, note: desc + ' (موزعة)', ref, ...oq, ...stamp() }; noAuto(x, nextNo('out')); S.txns[x.id] = x; }
          save('units', { ...u, util: { mode: v.mode, pct }, ...(v.out !== 'نعم' && oq.oddOk ? { oddOk: [...(u.oddOk || []), ...oq.oddOk] } : {}) }); toast('وُزّعت الفاتورة: ' + kdc(onT) + ' على المستأجرين'); unitDrawer(u.id); } });
      return 'wait';
    } });
}
// تحميل تكلفة الصيانة على المستأجر بعد اعتماد الموظف: على عقد الوحدة، أو توزيع المشتركات بالتساوي على عقود العقار السارية
function maintCharge(id) {
  const m = S.maint[id]; if (!m || !(num(m.cost) > 0) || (m.charge && m.charge.ok)) return; const k = mKey(m), amt = num(m.cost);
  let plan;
  if (m.unitId) { const l = costLease(m.unitId); if (!l) { toast(splitFree(m.unitId) ? 'الشقة مقسمة: عدّل الطلب واختر الوحدة الفرعية' : 'الوحدة شاغرة الآن، فالتكلفة على المالك'); return; } plan = [{ l, share: amt, on: true }]; }
  else { const ls = L('leases').filter(l => leaseOn(l) && unit(l.unitId)?.propId === m.propId && (rentable(unit(l.unitId)))); if (!ls.length) { toast('لا توجد عقود سارية في العقار'); return; }
    const sh = num(amt / ls.length); plan = lastFix(ls.map(l => ({ l, share: sh, on: costWho(l, k) === 'tenant' })), amt); }
  const onT = num(sum(plan.filter(r => r.on), r => r.share)); if (!(onT > 0)) { toast('لا يوجد عقد «' + COST_KEYS.find(c => c[0] === k)[2] + '» فيه على المستأجر'); return; }
  const desc = 'صيانة: ' + m.title;
  confirmOp({ op: 'dist', title: m.unitId ? 'تحميل تكلفة الصيانة على المستأجر' : 'توزيع تكلفة المشتركات على المستأجرين', amount: onT, amountLabel: 'على المستأجرين', rows: [['الطلب', m.title], ['التكلفة', kdc(amt)], ...plan.slice(0, 12).map(r => [unitLabel(unit(r.l.unitId)) + ' · ' + kd(r.share), r.on ? (ten(r.l.tenantId)?.name || '') : 'على المالك (' + COST_WHO[costWho(r.l, k)] + ')']), ...(plan.length > 12 ? [['و', (plan.length - 12) + ' عقداً آخر']] : []), ['على المالك', kdc(num(amt - onT))]], okText: 'اعتماد',
    onOk: () => { const ref = uid(); plan.filter(r => r.on).forEach(r => { const l = S.leases[r.l.id]; S.leases[l.id] = { ...l, extras: [...(l.extras || []), { id: uid(), date: today(), amount: r.share, desc, src: m.unitId ? 'maint' : 'common', ref, maintId: m.id, unitId: l.unitId, ...stamp() }] }; });
      save('maint', { ...m, charge: { ok: 1, amount: onT, n: plan.filter(r => r.on).length, ref, ...stamp() } }); toast('تم اعتماد ' + kdc(onT) + ' على المستأجر: ' + m.title); } });
}
// على من في طلب الصيانة: المختار يدوياً، وإلا من العقد (أو افتراضي العقار للمشتركات)
function maintWho(m) {
  if (m.who) return m.who; const k = mKey(m);
  if (m.unitId) { const l = costLease(m.unitId); return l && costWho(l, k) === 'tenant' ? 'tenant' : 'owner'; }
  return ((prop(m.propId) || {}).costs || {})[k] === 'tenant' ? 'tenant' : 'owner';
}
function maintWhoSt(m) {
  if (m.charge && m.charge.ok) return st('ok', 'حُمّل على المستأجر ' + kd(m.charge.amount));
  const w = maintWho(m);
  return w === 'tenant' ? st('vac', m.status === 'done' && num(m.cost) > 0 ? 'على المستأجر: بانتظار الاعتماد' : 'على المستأجر') : st('ink', 'على المالك');
}
const canCharge = m => !isMaint() && opAct('mCharge') && m.status === 'done' && num(m.cost) > 0 && !(m.charge && m.charge.ok) && maintWho(m) === 'tenant';
// 0.17.4: الشقة الأم المقسمة بلا عقد لا يُحمَّل عليها مستأجر، فتُختار الوحدة الفرعية
const splitFree = uId => { const u = uId && unit(uId); return u && u.split && !costLease(u.id) ? u : null; };
const whoAutoTxt = r => 'تلقائي: ' + (splitFree(r.unitId) ? 'على المالك (الشقة مقسمة)' : (maintWho({ ...r, who: '' }) === 'tenant' ? 'على المستأجر' : 'على المالك') + ' حسب العقد');
const maintUnitOpts = pid => unitOpts(pid).map(o => splitFree(o.v) ? { ...o, t: unitLabel(unit(o.v)) + ' (مقسمة: المشترك)' } : o);
function editMaint(id, preset = {}) {
  const o = { ...(S.maint[id] || { date: today(), status: 'open', block: 'لا', cat: 'تكييف', ...preset }) }; if (o.unitId && !o.propId) o.propId = unit(o.unitId)?.propId || '';
  if (!L('props').length) { toast('أضف عقاراً أولاً'); return; }
  openForm({ title: id ? 'تعديل طلب صيانة' + (o.no ? ' ' + o.no : '') : 'طلب صيانة جديد', values: o,
    live: (frm, e) => { const g = k => frm.querySelector('[name=' + k + ']')?.value || '';
      // الوحدات تتبع العقار المختار (0.78.0)، وتبقى الوحدة المختارة إن كانت منه
      if (e && e.target.name === 'propId') { const us = frm.querySelector('[name=unitId]'), l = maintUnitOpts(g('propId')); us.innerHTML = opts(l, l.some(x => x.v === us.value) ? us.value : '', '- عام على العقار -'); }
      const op = frm.querySelector('[name=who] option[value=""]'); if (op) op.textContent = whoAutoTxt({ propId: g('propId'), unitId: g('unitId'), cat: g('cat') }); }, fields: [
    { k: 'title', label: 'وصف العطل أو العمل', req: 1, full: 1 }, { k: 'propId', label: 'العقار', type: 'select', opts: propOpts(), req: 1 }, { k: 'unitId', label: 'الوحدة', type: 'select', opts: maintUnitOpts(o.propId || propOpts()[0]?.v), blank: '- عام على العقار -' },
    { k: 'date', label: 'تاريخ الطلب', type: 'date', req: 1 }, { k: 'cat', label: 'البند', type: 'select', opts: MCATS }, { k: 'status', label: 'الحالة', type: 'select', opts: [{ v: 'open', t: 'جديد' }, { v: 'prog', t: 'قيد التنفيذ' }, { v: 'done', t: 'منجز' }] }, { k: 'block', label: 'الوحدة خارج الخدمة؟', type: 'select', opts: ['لا', 'نعم'] },
    { k: 'vendor', label: 'المنفذ (فني أو شركة)' }, { k: 'cost', label: 'التكلفة (' + CUR + ')', type: 'number' },
    { k: 'who', label: 'على من التكلفة', type: 'select', opts: [{ v: '', t: whoAutoTxt(o) }, { v: 'owner', t: 'على المالك' }, { v: 'tenant', t: 'على المستأجر' }] }, { k: 'notes', label: 'ملاحظات', type: 'textarea' }].filter(f => !(isMaint() && f.k === 'who')),
    onSave: v => {
      const r = { ...o, ...v, id: id || uid() }; if (!r.no) r.no = maintNo(); if (r.unitId && unit(r.unitId)?.propId !== r.propId) return bad('unitId', 'الوحدة المختارة لا تتبع هذا العقار');
      const sf = r.who === 'tenant' && num(r.cost) > 0 && splitFree(r.unitId); if (sf) return bad('unitId', 'الشقة ' + sf.no + ' مقسمة ولا عقد عليها. اختر في «الوحدة» الوحدة الفرعية: ' + subUnits(sf).map(x => x.no).sort((a, b) => String(a).localeCompare(String(b), 'ar')).join('، '));
      if (r.charge && r.charge.ok && (num(r.cost) !== num(o.cost) || r.unitId !== o.unitId)) return bad('cost', 'التكلفة حُمّلت على المستأجر، فلا يتغير مبلغها أو وحدتها');
      if (num(r.cost) > 0 && num(r.cost) !== num(o.cost)) { const od = oddF('cost', oddCat(r.cost, 'out', 'صيانة')); if (od) return od; }
      Object.assign(r, oddRec(o));
      const after = () => { if (canCharge(r)) setTimeout(() => maintCharge(r.id), 250); };
      const old = r.txnId && S.txns[r.txnId];
      if (r.status === 'done' && num(r.cost) > 0 && !(old && !old.void) && (isMaint() || can('txns.create'))) {
        confirmOp({ op: 'out', title: 'سند صرف بتكلفة الصيانة', amount: num(r.cost), rows: [['العقار', prop(r.propId)?.name], ['الوحدة', r.unitId ? unit(r.unitId)?.no : 'على العقار كله'], ['المستفيد', r.vendor], ['البيان', r.title], ['على من', isMaint() ? '' : maintWho(r) === 'tenant' ? 'على المستأجر (تعتمده بعد الصرف)' : 'على المالك']], okText: 'تأكيد الصرف',
          onOk: () => { closeForm(); const tid = uid(); S.txns[tid] = { id: tid, kind: 'out', cat: 'صيانة', amount: num(r.cost), date: today(), method: 'نقداً', propId: r.propId, unitId: r.unitId || '', leaseId: '', tenantId: '', payee: r.vendor || '', note: r.title, no: '', ck: 'mt:' + r.id + ':' + (o.txnId || '0'), ...stamp() }; noAuto(S.txns[tid], nextNo('out')); r.txnId = tid; save('maint', r); toast(() => 'تم حفظ ' + svNm('maint', S.maint[r.id] || r) + '. ' + noW('وسُجّل سند صرف', S.txns[tid] || { no: '' })); after(); } });
        return 'wait';
      }
      if (old && !old.void && num(old.amount) !== num(r.cost)) return bad('cost', withNo('سند الصرف', old.no) + ' مسجَّل بمبلغ ' + kd(old.amount) + '. لتغيير المبلغ ألغِ السند من المقبوضات والمصروفات أولاً');
      // وحدة السند تتبع وحدة الطلب إن تغيرت
      if (!isMaint() && can('txns.edit') && old && !old.void && canVoid(old) && (old.unitId || '') !== (r.unitId || '')) save('txns', { ...old, unitId: r.unitId || '', propId: r.propId });
      save('maint', r); toast(() => (id ? 'تم حفظ ' : 'تم تسجيل ') + svNm('maint', S.maint[r.id] || r)); after();
    },
    delOp: 'maint.void', delChk: () => maintNoDel(o), onDelete: id && (() => { setTimeout(() => delMaint(id), 0); }), deleteText: 'إلغاء الطلب' });
}
// حذف طلب الصيانة من القائمة أو من نافذته: بسبب، ويبقى محفوظاً برقمه. وسند الصرف المرتبط لا يُلغى معه
const maintNoDel = m => m.charge && m.charge.ok ? 'التكلفة حُمّلت على المستأجر، فلا يُلغى الطلب' : '';
function delMaint(id) {
  const m = S.maint[id]; if (!m || m.void) return; const no = maintNoDel(m), x = m.txnId && S.txns[m.txnId]; if (no) { toast(no, 'err'); return; }
  cancelRec('maint', id, withNo('إلغاء طلب الصيانة', m.no), null, [['الطلب', m.title], ['العقار / الوحدة', m.unitId ? unitLabel(unit(m.unitId)) : (prop(m.propId)?.name || '') + ' / عام'], ['التاريخ', dmy(m.date)],
    ...(x && !x.void ? [['سند الصرف', (noS(x) ? noS(x) + ' · ' : '') + kdc(x.amount) + ' يبقى مسجلاً. لإلغائه افتحه من المقبوضات والمصروفات']] : []), ['النتيجة', 'يختفي من القائمة والأعداد، ويبقى محفوظاً برقمه']]);
}

/* ---------- الحالة العامة والتنقل ---------- */
let view = 'home', finSel = null, propSel = null, tenSel = null, pTab = 'floors', fEdit = false, uFilter = 'all';
let VIEW = document.documentElement.getAttribute('data-view') || 'info';
const isInfo = () => VIEW === 'info';
const ICON = {
  home: 'M3 11l9-8 9 8M5 10v10h14V10', help: 'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM9.5 9a2.5 2.5 0 1 1 3.5 2.3c-.6.3-1 .9-1 1.6V14M12 17h.01', bld: 'M4 21V3h11v18M15 8h5v13M8 7h3M8 11h3M8 15h3M3 21h18', house: 'M3 11l9-7 9 7M5 10v10h5v-6h4v6h5V10',
  users: 'M16 20v-2a4 4 0 0 0-8 0v2M12 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6M20 20v-2a3 3 0 0 0-2-3M4 20v-2a3 3 0 0 1 2-3', file: 'M14 3H6v18h12V7zM14 3v4h4M9 12h6M9 16h6',
  trash: 'M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v6M14 11v6', wallet: 'M3 7h18v12H3zM3 7l3-3h12M16 13h2', tool: 'M14 7a4 4 0 0 0 5 5l-8 8-3-3 8-8a4 4 0 0 0-2-2zM4 20l3-3', chart: 'M4 20V10M10 20V4M16 20v-7M22 20H2',
  gear: 'M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6M12 2v3M12 19v3M2 12h3M19 12h3M4.9 4.9l2.1 2.1M17 17l2.1 2.1M4.9 19.1L7 17M17 7l2.1-2.1', plus: 'M12 5v14M5 12h14', pen: 'M12 20h9M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z'
};
const svg = (d, s = 18) => `<svg width="${s}" height="${s}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${d}"/></svg>`;
/* ---------- المستخدمون والأدوار (محلياً الآن، وتسجيل دخول حقيقي مع قاعدة البيانات) ---------- */
let UK = LS + '-users';
const ROLES = { owner: 'مالك النظام', staff: 'موظف', guard: 'حارس أو مندوب', manager: 'مدير', accountant: 'محاسب', maint: 'صيانة', viewer: 'مشاهد', sa: 'صاحب النظام' };
let U = { list: [], cur: '' };
function loadUsers() {
  try { U = JSON.parse(localStorage.getItem(UK) || 'null') || {}; } catch (e) { U = {}; }
  if (!Array.isArray(U.list) || !U.list.length) { U.list = [{ id: 'owner', name: (CFG.owner && CFG.owner.name) || 'صاحب النظام', role: 'owner', phone: '', propIds: [] }]; U.cur = 'owner'; }
  if (U.cur === undefined) U.cur = U.list[0].id;
}
function saveUsers() { try { localStorage.setItem(UK, JSON.stringify(U)); } catch (e) {} }
const me = () => U.list.find(x => x.id === U.cur) || null;
const isGuard = () => me()?.role === 'guard';
const isMaint = () => CLOUD && me()?.role === 'maint';
// 0.18.0 (S5): دور الصيانة لا يقرأ العقود ولا المستأجرين، فيأخذ اسم مستأجر الوحدة وهاتفه من دالة القاعدة maint_contacts
let MC = {};
async function loadContacts() {
  if (!isMaint()) { MC = {}; return; }
  const { data, error } = await SB.rpc('maint_contacts', { p_org: AU.org.id });
  if (!error) { MC = {}; (data || []).forEach(r => { MC[r.unit_id] = r; }); if (!formOpen()) render(); else SY.dirty = true; }
}
const mContact = uId => { const u = uId && unit(uId), c = u && (MC[u.id] || MC[u.parentId]);
  return c ? `<small class="mc">${esc(c.name || '')}${c.phone ? ' · <a href="tel:' + esc(String(c.phone).replace(/[^\d+]/g, '')) + '"><bdi dir="ltr">' + esc(c.phone) + '</bdi></a>' : ''}</small>` : ''; };
// 0.64.0: ما يحق لي في المنشأة المفتوحة: الدور والعقارات وما مُنح. القاعدة هي التي تفرضه، وهذا لترتيب الشاشة فقط.
// يُسأل عنه مع التحديث الدوري وعند التنقل وعند أي رفض، فيسري تغيير المدير دون خروج ودخول
const AX0 = () => ({ ids: true, docs: true, all: true, sig: '', at: 0 });
let AX = AX0();
// 0.65.0: جدول الصلاحيات. نسخة من private.op_keys وop_rule في القاعدة (044): on للدور أصلاً، off يمكن منحها، '' لا تُمنح للدور
const OPK = ['props.create', 'props.edit', 'props.void', 'props.export', 'people.create', 'people.edit', 'people.void', 'people.export', 'txns.create', 'txns.edit', 'txns.void', 'txns.export', 'maint.view', 'maint.create', 'maint.edit', 'maint.void', 'maint.export', 'docs.view', 'docs.create', 'docs.edit', 'docs.void', 'docs.export', 'settings.edit'];
function opRule(r, k) {
  if (!OPK.includes(k)) return '';
  if (['manager', 'owner', 'sa'].includes(r)) return 'on';
  if (r === 'accountant' || r === 'staff') return ['props.create', 'props.edit', 'props.void', 'people.void', 'maint.void', 'docs.void', 'settings.edit'].includes(k) ? 'off' : 'on';
  if (r === 'viewer') return /\.(view|export)$/.test(k) ? 'on' : 'off';
  if (r === 'maint') return ['maint.create', 'maint.edit'].includes(k) ? 'on' : ['maint.void', 'maint.export'].includes(k) ? 'off' : '';
  if (r === 'guard') return ['txns.create', 'txns.edit', 'txns.void'].includes(k) ? 'on' : '';
  return '';
}
// الصلاحية الفعلية لدور باستثناءاته ops. من لا يرى القسم لا يعمل فيه
function opOk(r, ops, k) {
  const s = k.split('.')[0], o = ops || {}, x = opRule(r, k);
  if (!x) return false; if (opRule(r, 'props.edit') === 'on') return true;
  if ((s === 'maint' || s === 'docs') && opRule(r, s + '.view') && o[s + '.view'] === false) return false;
  return x === 'on' ? o[k] !== false : o[k] === true;
}
const can = k => { const u = me(); return !!u && opOk(u.role, CLOUD && !AU.sup ? AX.ops : null, k); };
const canAny = (...a) => a.some(can);
const OPW = OPK.filter(k => !/\.(view|export)$/.test(k));
// الزر وما يحتاجه من صلاحية (كلها معاً). الزر غير المسموح يغيب من كل الشاشات، والضغط عليه إن بقي لا يعمل، والخادم يرفض الحفظ
const PC = 'people.create', PE_ = 'people.edit', TC = 'txns.create', UE = 'props.edit', UC = 'props.create', UV = 'props.void', DV_ = 'docs.void';
const OPACT = { finDmg: ['people.edit'], finUtil: ['people.edit'], finNote: ['people.edit'], addIn: [TC], addOut: [TC], addOutProp: [TC], collect: [TC], qcPay: [TC], qcOthPay: [TC], qcOpen: [TC], qcNew: [TC], copyTxn: [TC], rcptDet: ['txns.edit'],
  addTenant: [PC], newTenant: [PC], addLease: [PC], leaseUnit: [PC], leaseUnitM: [PC], leaseTen: [PC], newBk: [PC], bookTen: [PC], calDay: [PC], renew: [PC], renewHeld: [PC, PE_], newLease: [PC, PE_],
  editTenant: [PE_], editLease: [PE_], evict: [PE_], editBk: [PE_], bkCancel: [PE_, TC], bkSec: [PE_, TC], mCharge: [PE_, 'maint.edit'],
  addFloor: [UC], addUnit: [UC], addUnitFloor: [UC], bldAdd: [UC, UE], copyFloor: [UC, UE], splitUnit: [UC, UE], unsplitUnit: [UE, UV], mergeUnit: [UE, UV, 'maint.edit'], editProp: [UE], editUnit: [UE], editFloor: [UE], renum: [UE], bldNames: [UE], fEdit: [UE], dspEdit: [UE], dspEnd: [UE], distUtil: [UE, PE_, TC],
  addMaint: ['maint.create'], maintUnit: ['maint.create'], editMaint: ['maint.edit'], delMaint: ['maint.void'],
  docNew: ['docs.create'], formNew: ['docs.create'], leaseForms: ['docs.create'], pkgForm: [PE_, 'docs.create'], feeAdd: [PE_], docCust: ['docs.edit'], docData: ['docs.edit'], docSign: ['docs.edit'], docArch: [DV_], docVoid: [DV_], docUnarch: [DV_], docReplace: [DV_, 'docs.create'], docVer: [DV_, 'docs.create'],
  docZip: ['docs.export'], expProps: ['props.export', 'people.export'], expProp: ['props.export', 'people.export'], mvXls: ['props.export', 'people.export'], export: ['props.export', 'people.export', 'txns.export', 'maint.export', 'docs.export'] };
const canRest = () => canAddProp() && ['people', 'txns', 'maint', 'docs'].every(s => can(s + '.create'));
const OPNAV = { collect: TC, maint: 'maint.view', docs: 'docs.view' };
// الحارس مستنداته من سنداته، والصيانة لا جدول لعرض قسمها
const opAct = act => { const a = OPACT[act]; return !a || isSA() || (isGuard() && /^doc/.test(act) ? canAny('txns.create', 'txns.edit') && !a.includes(DV_) : a.every(can)); };
const opNav = v => !OPNAV[v] || isSA() || (v === 'maint' && isMaint()) || (v === 'collect' && isGuard()) || can(OPNAV[v]);
const canAddProp = () => can(UC) && AX.all;
function opCss() {
  let e = document.getElementById('opCss'); if (!e) { e = document.createElement('style'); e.id = 'opCss'; document.head.appendChild(e); }
  const h = []; if (me() && !isSA()) {
    Object.keys(OPACT).forEach(a => { if (a !== 'calDay' && !opAct(a)) h.push(`button[data-act="${a}"]`, `a[data-act="${a}"]`); });
    Object.keys(OPNAV).forEach(v => { if (!opNav(v)) h.push(`a[href="#${v}"]`, `[data-act="go"][data-id="${v}"]`, `[data-act="tab"][data-id="${v}"]`); });
    if (!opNav('docs')) h.push('[data-act="tnTab"][data-id="docs"]', '[data-act="udTab"][data-id="docs"]');
    if (!canAddProp()) h.push('a[href="#add"]');
  }
  const t = h.length ? h.join(',') + '{display:none!important}' : ''; if (e.textContent !== t) e.textContent = t;
}
const NOTX = 'ليست لديك صلاحية تسجيل السندات: احفظ بلا تحصيل الآن';
const OPDENY = 'ليست لديك صلاحية لهذه العملية. يمنحها المدير من «المستخدمون»';
// التصدير يمر على الخادم أولاً: يرفض من لا يملكه ويسجّله
async function exportOk(secs, what) {
  if (isSA() || !secs.length) return true;
  if (!secs.every(s => can(s + '.export'))) { toast('ليست لديك صلاحية التصدير. يمنحها المدير من «المستخدمون»', 'err'); return false; }
  if (!CLOUD || !SY.on) return true;
  let r; try { r = await SB.rpc('export_start', { p_org: SY.org, p_secs: secs, p_what: what }); } catch (e) { r = { error: e }; }
  if (!r.error || /PGRST202|42883/.test(r.error.code || '')) return true;
  toast(/[\u0600-\u06FF]/.test(r.error.message || '') ? r.error.message : 'تعذّر التصدير: تحقق من الاتصال ثم حاول', 'err'); if (r.error.code === '42501') axCheck(true); return false;
}
// قسم الجدول المعروض، لصلاحية تصديره
const xlsSec = () => ({ tenants: 'people', tenant: 'people', leases: 'people', maint: 'maint', docs: 'docs', doc: 'docs', add: 'props', import: 'props', prop: ({ leases: 'people', maint: 'maint', docs: 'docs', acc: 'txns' })[pTab] || 'props', home: 'txns', money: 'txns', statements: 'txns', collect: 'txns', settings: 'props' })[view] || '';
function axSet(o) {
  const mg = o.role === 'manager', p = o.perms || {}, g = !mg && o.role !== 'maint';
  // قبل ملف القاعدة 043 لا يوجد نطاق ولا منح، فيبقى كل شيء كما كان
  AX = o.perms === undefined ? { ...AX0(), all: o.role !== 'guard', at: Date.now() } : { all: mg || !!o.all && o.role !== 'guard', ids: mg || g && p.ids === true, docs: mg || g && p.docs === true, on: 1, at: Date.now() };
  AX.ops = p.ops || null;
  AX.sig = JSON.stringify([o.role, AX.all, AX.all ? [] : [...(o.propIds || [])].sort(), AX.ids, AX.docs, OPK.filter(k => opOk(o.role, AX.ops, k))]);
}
let axBusy = false;
async function axCheck(now) {
  if (!CLOUD || !AX.on || AU.sup || !AU.org || axBusy || !now && Date.now() - AX.at < 10000) return;
  axBusy = true; const o = AU.org;
  try {
    const { data, error } = await SB.rpc('my_access', { p_org: o.id }); if (error || AU.org !== o || !SY.on) return;
    AX.at = Date.now();
    if (!data) { if (formOpen()) closeForm(); toast('أوقف المدير دخولك إلى هذه المنشأة', 'err'); syStop(); locWipe(AU.user.id); U = { list: [], cur: '' }; LS = LS0; UK = LS + '-users'; COLS.forEach(c => S[c] = {}); C = null; AU.org = null; closePanels(); await afterLogin(AU.user); return; }
    const old = AX.sig, was = AX, n = { role: data.role, all: data.all, propIds: data.props || [], perms: { ids: data.ids, docs: data.docs, ...(data.ops ? { ops: data.ops } : {}) } };
    axSet(n); const same = AX.sig === old; AX = was; if (same) return;
    // نموذج مفتوح: لا يُغلق على صاحبه، ويُعاد السؤال بعد إغلاقه. والقاعدة تفرض الجديد من الآن
    if (formOpen()) { AX.at = 0; return; }
    Object.assign(o, n); await pickOrg(o.id); toast('غيّر المدير صلاحيتك أو عقاراتك، فحُدّثت الشاشة', 'info');
  } catch (e) {} finally { axBusy = false; }
}
const isOwner = () => ['owner', 'manager'].includes(me()?.role);
const isSA = () => me()?.role === 'sa';
// ساعات العمل لصاحب النظام وحده (وفي الوضع المحلي لمالك النظام)
const showHours = () => CLOUD ? isSA() : isOwner();
const myProps = () => isGuard() ? L('props').filter(p => (me().propIds || []).includes(p.id)) : L('props');
// الحرف الأول من الاسم الأول والأخير (أ غ)، لأن الألف وحدها تُقرأ كأنها I
const initial = n => { const w = String(n || '؟').trim().split(/\s+/).filter(Boolean); return w.length > 1 ? w[0].charAt(0) + w[w.length - 1].replace(/^ال(?=..)/, '').charAt(0) : (w[0] || '؟').charAt(0); };
function editUser(id) {
  const o = U.list.find(x => x.id === id) || { role: 'guard', propIds: [] };
  const ps = L('props').sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  openForm({ title: id ? 'تعديل مستخدم' : 'مستخدم جديد', values: o, fields: [
    { k: 'name', label: 'الاسم', req: 1 }, { k: 'phone', label: 'الهاتف' },
    { k: 'role', label: 'الدور', type: 'select', opts: Object.entries(ROLES).map(([v, t]) => ({ v, t })), req: 1, full: 1 },
    { k: 'propIds', label: 'العقارات المخصصة (للحارس والمندوب)', type: 'checks', opts: ps.map(p => ({ v: p.id, t: p.name })), full: 1 }],
    onSave: v => {
      if (v.role !== 'owner' && o.role === 'owner' && U.list.filter(x => x.role === 'owner').length < 2) return bad('role', 'يجب أن يبقى مالك واحد على الأقل');
      if (v.role === 'guard' && !v.propIds.length) return bad('propIds', 'اختر عقاراً واحداً على الأقل للحارس أو المندوب');
      const r = { ...o, ...v, id: id || uid() }; if (id) U.list = U.list.map(x => x.id === id ? r : x); else U.list.push(r); saveUsers(); render(); toast('تم حفظ المستخدم: ' + r.name);
    },
    deleteText: 'إزالة الدخول',
    onDelete: id && (() => { if (id === U.cur) return 'لا يمكن إزالة المستخدم الحالي'; if (o.role === 'owner' && U.list.filter(x => x.role === 'owner').length < 2) return 'يجب أن يبقى مالك واحد على الأقل'; U.list = U.list.filter(x => x.id !== id); saveUsers(); render(); toast('تمت إزالة المستخدم: ' + o.name); }),
    delAsk: () => ({ title: 'إزالة المستخدم: ' + o.name, rows: [['الدور', ROLES[o.role]], ['النتيجة', 'لا يستطيع الدخول، ويبقى ما سجّله باسمه']] }) });
}
function loginAs(id) { U.cur = id; saveUsers(); qc = { ...QC0 }; closePanels(); if (isGuard()) go('collect'); else if (isMaint()) go('maint'); else go('home'); route(); }
/* صفحة الدخول كنظام الصرف: نصفان، يمين لوحة الهوية الداكنة، ويسار صندوق الدخول؛ وعلى الجوال شريط داكن فوق الصندوق */
const LOGIN_PTS = [['bld', 'العقارات والوحدات وحالاتها'], ['wallet', 'التحصيل والسندات والإيصالات'], ['chart', 'الكشوف والتقارير']];
/* وصف النظام (0.57.0): السطر تحت الاسم في الشريط العلوي وشاشة الدخول. يحفظه صاحب النظام للجميع (036)، ونسخة الجهاز تمنع قفزة النص عند الفتح. بلا قيمة = CFG.brandSub */
const SUBK = () => LS0 + '-sub', SUBD = { ok: false };
const subTxt = () => { let t = SUBD.t; if (!SUBD.ok) try { t = localStorage.getItem(SUBK()); } catch (e) {} return t || CFG.brandSub || ''; };
function subSet(t) {
  SUBD.t = t || ''; try { t ? localStorage.setItem(SUBK(), t) : localStorage.removeItem(SUBK()); } catch (e) {}
  $('#brandSub').textContent = subTxt(); const l = $('.lh-sub'); if (l) l.textContent = subTxt();
}
// قبل ملف القاعدة 036 لا تتغير الشاشات ولا تظهر الخانة
async function subLoad() { const r = await SB.rpc('app_sub'); if (r.error) return; SUBD.ok = true; subSet(r.data); if (view === 'admin' && aTb === 'over' && !$('#subForm')) render(); }
async function subSave(b) {
  const i = $('#subTxt'), v = i.value.trim().replace(/\s+/g, ' '); b.disabled = true;
  const r = await SB.rpc('sa_app_sub', { p_text: v === (CFG.brandSub || '') ? '' : v }); b.disabled = false;
  if (r.error) { toast('تعذّر الحفظ: ' + (r.error.message || 'حاول مرة أخرى'), 'err'); return; }
  subSet(r.data); i.value = subTxt(); toast('تم حفظ وصف النظام', 'ok');
}
const subCard = () => SUBD.ok ? `<section class="card pad"><h2>وصف النظام</h2><p class="mute">السطر الذي تحت «${esc(CFG.brandMark || CFG.brandName || '')}» في شاشة الدخول والشريط العلوي، ويراه كل العملاء. اتركه فارغاً ليرجع «${esc(CFG.brandSub || '')}».</p>
    <form class="la-row" id="subForm" novalidate><input type="text" id="subTxt" maxlength="40" value="${esc(subTxt())}" placeholder="${esc(CFG.brandSub || '')}" aria-label="وصف النظام"><button type="submit" class="btn">حفظ</button></form></section>` : '';
function loginSplit(inner) {
  const name = CFG.brandMark || CFG.brandName || 'كراء تك', logo = CFG.logo || '', full = CFG.logoFull || '';
  const mark = full ? `<img class="lh-full" src="${esc(full)}" alt="${esc(name)}">` : `${logo ? `<img class="lh-logo" src="${esc(logo)}" alt="">` : ''}<div class="lh-name">${esc(name)}</div>`;
  return `<div class="login-split"><div class="login-brand">${mark}${subTxt() ? `<div class="lh-sub">${esc(subTxt())}</div>` : ''}
    <div class="lh-tag">كل دينار… من العقد إلى الإيصال</div>
    <ul class="lh-pts">${LOGIN_PTS.map(([i, t]) => `<li>${svg(ICON[i], 22)}<span>${t}</span></li>`).join('')}</ul>
    <div class="lh-tail">لكل عقار ووحدة ومستأجر، وكل عملية موثقة باسم صاحبها ووقتها.</div></div>
    <div class="login-form"><div class="card login-card">${inner}</div></div></div>`;
}
const REMK = () => LS0 + '-remember';
const remOn = () => { try { return localStorage.getItem(REMK()) !== '0'; } catch (e) { return true; } };
function vLogin() {
  if (CLOUD) return vAuth();
  return loginSplit(`<h1>تسجيل الدخول</h1><p class="mute">اختر المستخدم. في موقع التجربة يكون الدخول بالاختيار، وكلمة المرور تأتي مع ربط قاعدة البيانات.</p>
  <div class="ulist">${U.list.map(u => `<button class="urow" data-act="loginAs" data-id="${esc(u.id)}"><span class="tb-av ink">${esc(initial(u.name))}</span><span><b>${esc(u.name)}</b><small>${esc(ROLES[u.role] || '')}</small></span></button>`).join('')}</div>`);
}

/* ---------- الدخول الحقيقي بقاعدة البيانات (Supabase): الجوال وكلمة السر واختيار المنشأة ----------
 * يعمل فقط إذا وُضع رابط القاعدة ومفتاحها العام في config.js، وإلا يبقى الموقع بالوضع المحلي.
 * إنشاء المستخدمين يتم في دالة accounts على الخادم، ولا يوجد أي مفتاح سري في الموقع.
 */
const CROLES = { manager: 'مدير', accountant: 'محاسب', maint: 'صيانة', guard: 'حارس أو مندوب', viewer: 'مشاهد' };
const CROLE_TIP = { manager: 'يرى كل شيء ويضيف المستخدمين', accountant: 'القبض والصرف والتقارير', maint: 'طلبات الصيانة، وهاتف مستأجر الوحدة التي عليها طلب مفتوح', guard: 'سندات القبض في عقاراته المخصصة فقط', viewer: 'يرى ولا يعدّل' };
// 0.18.0 (S7): بعد انتهاء التجربة 7 أيام سماح ثم اطلاع فقط (القاعدة تفرض الشيء نفسه في private.org_writable)
const GRACE_DAYS = 7;
const trialLeft = o => o && o.status === 'trial' && o.trial_ends_at ? Math.ceil((Date.parse(o.trial_ends_at) + GRACE_DAYS * 864e5 - Date.now()) / 864e5) : null;
const trialOver = o => { const d = trialLeft(o); return d !== null && d <= 0; };
const trialNote = o => { const d = trialLeft(o); if (d === null || d > GRACE_DAYS) return '';
  return d <= 0 ? 'انتهت التجربة ومهلتها: الحساب للاطلاع فقط' : 'انتهت التجربة. يبقى ' + (d === 1 ? 'يوم واحد' : d === 2 ? 'يومان' : d + ' أيام') + ' قبل أن يصير الحساب للاطلاع فقط'; };
const ORG_ST = { trial: ['info', 'تجربة'], active: ['ok', 'فعّال'], grace: ['vac', 'مهلة سماح'], readonly: ['late', 'قراءة فقط'], suspended: ['late', 'موقوف'] };
const isUuid = x => /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(x));
let SB = null;
const AU0 = { step: 'loading', err: '', busy: false, user: null, prof: null, orgs: [], org: null, clients: null };
let AU = { ...AU0 };
function normPhone(p) {
  let d = String(p ?? '').replace(/[٠-٩]/g, c => String('٠١٢٣٤٥٦٧٨٩'.indexOf(c))).replace(/\D/g, '');
  if (d.startsWith('00')) d = d.slice(2);
  if (d.length === 8) d = '965' + d;
  return /^\d{10,15}$/.test(d) ? d : null;
}
const showPhone = p => { const d = String(p || ''); return d.startsWith('965') && d.length === 11 ? d.slice(3) : d; };
const acctFn = (action, body) => fnCall('accounts', action, body);
async function fnCall(fn, action, body = {}) {
  const { data } = await SB.auth.getSession(), tok = data && data.session ? data.session.access_token : CFG.supabase.anonKey;
  // 0.17.1: الدالة تعمل بجوار القاعدة لا بجوار المستخدم (تخاطبها مرات متتالية، فكان الدخول من الكويت يمر بمومباي)
  const rg = CFG.supabase.functionRegion;
  let r; try { r = await fetch(CFG.supabase.url + '/functions/v1/' + fn + (rg ? '?forceFunctionRegion=' + rg : ''), { method: 'POST', headers: { 'Content-Type': 'application/json', apikey: CFG.supabase.anonKey, Authorization: 'Bearer ' + tok }, body: JSON.stringify({ action, ...body }) }); }
  catch (e) { throw new Error('تعذّر الاتصال بالخادم، تحقق من الإنترنت'); }
  let j = {}; try { j = await r.json(); } catch (e) {}
  if (!r.ok || j.error) throw new Error(j.error || 'تعذّر تنفيذ الطلب');
  return j;
}
// الخروج العادي وخروج الخمول من هذا الجهاز وحده (0.40.0). بلا هذا الخيار تُخرج المكتبة كل أجهزة المستخدم
const OUT1 = { scope: 'local' };
// رفض القاعدة لجهاز أُخرج (401) يُفحص فوراً بدل انتظار النبضة التالية
async function sbFetch(u, o) { const r = await fetch(u, o); if (r.status === 401 && ACC.ses && !/acc_beat/.test(String(u.url || u))) setTimeout(() => ACC.ses && ACC.ses.check()); return r; }
async function cloudBoot() {
  SB = window.supabase.createClient(CFG.supabase.url, CFG.supabase.anonKey, { auth: { persistSession: true, autoRefreshToken: true, storageKey: LS0 + '-auth', flowType: 'pkce', detectSessionInUrl: true }, global: { fetch: sbFetch } });
  SB.auth.onAuthStateChange(ev => { if (ev === 'SIGNED_OUT' && AU.user) setTimeout(accEnded); });
  // خانات الدخول تظهر فوراً، وفحص الجلسة وجاهزية النظام يكملان في الخلفية.
  // من له جلسة محفوظة (أو عائد من Google) يرى صفحة فارغة لحظة ثم يدخل مباشرة، بلا نص «تحميل» ولا قفزة في الشكل
  let stored = false; try { stored = !!localStorage.getItem(LS0 + '-auth'); } catch (e) {}
  if (/[?&](code|error_description)=/.test(location.search)) stored = true;
  U = { list: [], cur: '' }; AU = { ...AU0, step: stored ? 'loading' : 'login' }; route();
  subLoad().catch(() => {});
  try {
    const { data } = await SB.auth.getSession();
    // العودة من الدخول بحساب Google: تنظيف الرابط وإظهار أي خطأ
    const qs = new URLSearchParams(location.search), oErr = qs.get('error_description');
    if (qs.has('code') || oErr) history.replaceState(null, '', location.pathname + location.hash);
    if (oErr && !(data && data.session)) AU.err = /signup|not allowed|disabled/i.test(oErr) ? 'هذا البريد غير مسجّل في النظام. ادخل بالجوال أولاً، ثم أضف بريدك من صفحة «حسابي»' : 'تعذّر الدخول بحساب Google';
    // الخروج عند الخمول يشمل إغلاق المتصفح وفتحه بعد مدة
    if (data && data.session) { if (!cachedSec()) { try { const s0 = await acctFn('status'); setSec(s0); } catch (x) {} } const im = idleMins(accCache(data.session.user.id)); if (im && lastAct() && Date.now() - lastAct() > im * 60e3) { const wu = data.session.user.id; await SB.auth.signOut(OUT1); locWipe(wu); data.session = null; AU.err = 'خرجت تلقائياً بعد مدة بلا نشاط، لحماية حسابك'; } }
    // «تذكرني» غير مختار: الجلسة تنتهي بإغلاق المتصفح
    if (data && data.session && !remOn()) { let live = false; try { live = sessionStorage.getItem(REMK()) === '1'; } catch (x) {} if (!live) { const wu = data.session.user.id; await SB.auth.signOut(OUT1); locWipe(wu); data.session = null; } }
    if (data && data.session) { await afterLogin(data.session.user); return; }
    const was = AU.step, s = await acctFn('status'); setSec(s);
    if (AU.user || AU.step !== was) return; // دخل المستخدم أو انتقل لشاشة أخرى أثناء الفحص
    AU.step = s.ready ? 'login' : 'boot';
    // لا إعادة رسم إن بقيت شاشة الدخول نفسها، حتى لا يضيع ما بدأ المستخدم كتابته
    if (AU.step !== was) route();
  } catch (e) {
    const msg = 'تعذّر الاتصال بقاعدة البيانات. تحقق من الإنترنت ثم أعد تحميل الصفحة.';
    if (AU.user) return; if (AU.step === 'login') authErr(msg); else { AU.step = 'login'; AU.err = msg; route(); }
  }
}
async function afterLogin(user) {
  AU.user = user;
  // أعمدة الطباعة الجديدة (0.11.0) تُطلب إن وُجدت، وإلا يكمل الدخول بدونها حتى يُطبَّق ملف القاعدة 008
  const mq = cols => SB.from('memberships').select('org_id,role,prop_ids,active,organizations(id,name,kind,status,trial_ends_at,logo_url,demo,letterhead' + cols + ')').eq('user_id', user.id).eq('active', true);
  // 0.14.4: صور المنشأة لا تُطلب مع العضوية، بل من النسخة المحفوظة ما لم تتغير بصمتها img_ver (ملف القاعدة 014)
  // 0.64.0: النطاق وما مُنح من ملف القاعدة 043، وبدونه يكمل الدخول كما كان
  const mqLight = x => SB.from('memberships').select('org_id,role,prop_ids,active' + x + ',organizations(id,name,kind,status,trial_ends_at,demo,img_ver,print_cfg)').eq('user_id', user.id).eq('active', true);
  let [p, m] = await Promise.all([
    SB.from('profiles').select('id,full_name,phone,email,is_super_admin').eq('id', user.id).maybeSingle(),
    mqLight(',all_props,perms')
  ]);
  if (m.error && /all_props|perms/i.test(m.error.message || '')) m = await mqLight('');
  if (m.error && /img_ver|print_cfg|column/i.test(m.error.message || '')) m = await mq(',letterhead_a5,print_cfg');
  if (m.error && /letterhead_a5|print_cfg|column/i.test(m.error.message || '')) m = await mq('');
  if (p.error || m.error) { AU.step = 'login'; AU.err = 'تعذّر تحميل حسابك، حاول مرة أخرى'; AU.user = null; await SB.auth.signOut(OUT1); route(); return; }
  if (!p.data) { AU.user = null; await SB.auth.signOut(OUT1); AU.step = 'login'; AU.err = 'هذا الحساب غير مسجّل في النظام. ادخل بالجوال أولاً، ثم أضف بريدك من صفحة «حسابي»'; route(); return; }
  AU.prof = p.data || {}; accStart(user);
  acctFn('status').then(x => { setSec(x); }).catch(() => {});
  AU.orgs = (m.data || []).filter(x => x.organizations).map(x => ({ ...x.organizations, role: x.role, propIds: x.prop_ids || [], all: x.all_props, perms: x.perms })).sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  if (!AU.prof.is_super_admin) await Promise.all(AU.orgs.map(o => orgImages(o).catch(() => {})));
  // صاحب النظام حساب مستقل: يفتح على لوحته، لا على منشأة
  if (AU.prof.is_super_admin) { supForget(); syStop(); AU.sup = null; U = { list: [{ id: user.id, name: AU.prof.full_name || 'صاحب النظام', role: 'sa', phone: AU.prof.phone || '' }], cur: user.id }; AU.step = 'in'; AU.org = null; AU.clients = null; LS = LS0; UK = LS + '-users'; COLS.forEach(c => S[c] = {}); C = null; closePanels(); route(); dbWatch(); return; }
  // المنشأة الموقوفة تحجبها قاعدة البيانات عن مستخدميها، فعضوية بلا منشأة ظاهرة = حساب موقوف
  if (!AU.orgs.length) { AU.step = (m.data || []).length ? 'suspended' : 'noorg'; AU.org = null; route(); return; }
  let last = ''; try { last = localStorage.getItem(LS0 + '-org') || ''; } catch (e) {}
  const o = AU.orgs.find(x => x.id === last) || (AU.orgs.length === 1 ? AU.orgs[0] : null);
  if (o) await pickOrg(o.id); else { AU.step = 'orgs'; route(); }
}
async function orgImages(o) {
  if (!o.img_ver) return;
  const k = LS0 + '-img-' + o.id; let c = null; try { c = JSON.parse(localStorage.getItem(k) || 'null'); } catch (e) {}
  if (!c || c.v !== o.img_ver) {
    const { data, error } = await SB.from('organizations').select('logo_url,letterhead,letterhead_a5').eq('id', o.id).maybeSingle();
    if (!error && data) { c = { v: o.img_ver, ...data }; try { localStorage.setItem(k, JSON.stringify(c)); } catch (e) {} }
  }
  if (c) { o.logo_url = c.logo_url; o.letterhead = c.letterhead; o.letterhead_a5 = c.letterhead_a5; }
}
async function pickOrg(id) {
  const o = AU.orgs.find(x => x.id === id); if (!o) return;
  if (o.status === 'suspended') { AU.step = 'suspended'; AU.org = o; route(); return; }
  AU.org = o; axSet(o); AU.clients = null; try { localStorage.setItem(LS0 + '-org', id); } catch (e) {}
  // بيانات المنشأة في القاعدة (0.10.0)، ونسختها على هذا الجهاز في مخزن منفصل لكل منشأة للعرض الفوري
  AU.sup = null; locAdopt(id, AU.user.id); LS = LS0 + '-' + id + '-' + AU.user.id; UK = LS + '-users';
  COLS.forEach(c => S[c] = {}); C = null; loadLocal();
  await loadMembers();
  const started = syStart(o, { ro: trialOver(o) || !OPW.some(k => opOk(o.role, AX.ops, k)), exp: trialOver(o), role: o.role });
  if (trialNote(o)) setTimeout(() => toast(trialNote(o), 'err'), 1200);
  AU.step = 'in'; qc = { ...QC0 }; closePanels(); MC = {}; route(); dbWatch(); loadContacts(); setTimeout(photoMigrate, 20000);
  if (await started && !o.demo && o.role === 'manager' && hasDemo()) { const n = purgeDemo(); if (n) setTimeout(() => toast('حُذفت البيانات التجريبية (' + n + ' سجل) وبقيت بياناتك الحقيقية'), 800); }
}
async function loadMembers() {
  const o = AU.org, myId = AU.user.id;
  let rows = [{ id: '', user_id: myId, role: o.role, prop_ids: o.propIds, all_props: o.all, perms: o.perms, active: true }];
  if (o.role === 'manager') { const { data, error } = await SB.from('memberships').select('id,user_id,role,prop_ids,active,created_at' + (AX.on ? ',all_props,perms' : '')).eq('org_id', o.id).neq('role', 'tenant').order('created_at'); if (!error && data && data.length) rows = data; }
  const { data: ps } = await SB.from('profiles').select('id,full_name,phone').in('id', rows.map(r => r.user_id));
  const pm = {}; (ps || []).forEach(p => pm[p.id] = p);
  U = { list: rows.map(r => ({ id: r.user_id, mid: r.id, name: (pm[r.user_id] || {}).full_name || 'مستخدم', phone: (pm[r.user_id] || {}).phone || '', role: r.role, propIds: r.prop_ids || [], all: r.role !== 'guard' && r.all_props !== false, perms: r.perms || {}, active: r.active !== false })), cur: myId };
  if (o.role === 'manager') accPhotos();
}
// خطأ في حقل بشاشة الدخول: عند الحقل نفسه، ولا يتكرر فوق الزر
const authNeed = (id, msg) => { authErr(''); if (!needAt($('#' + id), msg)) authErr(msg); };
function authErr(t) { AU.err = t; const e = $('#aerr'); if (e) e.textContent = t; }
function authBusy(b) { AU.busy = b; document.querySelectorAll('.auth button[type=submit]').forEach(x => { x.disabled = b; x.textContent = b ? 'لحظة…' : x.dataset.t; }); }
async function doBoot() {
  if (AU.busy) return;
  const v = k => ($('#b_' + k).value || '').trim(), ph = phoneVal('b_phone');
  if (!v('name')) return authNeed('b_name', 'اكتب اسمك');
  if (!ph) return authNeed('b_phone', 'اكتب رقم الجوال صحيحاً (' + ccLen($('#b_phone_cc').value) + ' بعد مفتاح الدولة)');
  const pp = pwProblem($('#b_pass').value); if (pp) return authNeed('b_pass', pp);
  if ($('#b_pass').value !== $('#b_pass2').value) return authNeed('b_pass2', 'كلمتا السر غير متطابقتين');
  if (!v('code')) return authNeed('b_code', 'اكتب رمز التجهيز');
  authErr(''); authBusy(true);
  try {
    await acctFn('bootstrap', { name: v('name'), phone: ph, password: $('#b_pass').value, code: v('code') });
    const j = await acctFn('login', { phone: ph, password: $('#b_pass').value, device: devId() }).catch(() => null);
    const { data, error } = j ? await SB.auth.setSession(j.session) : { error: true };
    if (error) throw new Error('أُنشئ الحساب، سجّل الدخول الآن');
    await afterLogin(data.user);
  } catch (e) { authBusy(false); AU.step = 'login'; route(); authErr(e.message); }
}
// ended: أُخرج الجهاز من مكان آخر، فلا إرسال (القاعدة ترفضه) ويبقى ما لم يُرسل محفوظاً
async function cloudLogout(ended) {
  endT = true; const uid = AU.user && AU.user.id; if (!ended) await syDrain();
  accStop(); try { await SB.auth.signOut(OUT1); } catch (e) {}
  clearInterval(dbTimer); DB_OK = true; supForget(); syStop();
  if (uid && locWipe(uid)) toast('بقيت تعديلات لم تصل إلى القاعدة، محفوظة في هذا الجهاز وتُرسل عند دخولك التالي', 'info');
  AU = { ...AU0, step: 'login', lt: AU.lt }; endT = false; U = { list: [], cur: '' }; LS = LS0; UK = LS + '-users';
  COLS.forEach(c => S[c] = {}); C = null; closePanels();
  if (location.hash) history.replaceState(null, '', location.pathname + location.search);
  route();
}
const PW_EYE = '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/></svg>', PW_EYE_OFF = '<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 3l18 18M10.6 5.1A10 10 0 0 1 12 5c6.4 0 10 7 10 7a17 17 0 0 1-3.2 4M6.6 6.6C3.9 8.4 2 12 2 12s3.6 7 10 7a9.8 9.8 0 0 0 5.4-1.6M9.9 9.9a3 3 0 0 0 4.2 4.2"/></svg>';
const pwField = (id, label, ac) => `<label for="${id}">${label}<span class="pw"><input id="${id}" type="password" autocomplete="${ac}" dir="ltr" placeholder="••••••••" required><button type="button" class="pw-eye" data-act="pwEye" data-id="${id}" title="إظهار كلمة السر" aria-label="إظهار كلمة السر">${PW_EYE}</button></span></label>`;
/* ---------- 0.8.1 الدخول والتأمين ----------
 * الدخول عبر دالة الخادم accounts (login) بالجوال مع مفتاح الدولة أو بالبريد: قفل بعد المحاولات الخاطئة ورسالة خطأ واحدة وسجل دخول.
 * وضع الأمان من لوحة صاحب النظام: dev تطوير سهل، prod تشغيل مشدد (قفل أسرع، خروج عند الخمول، كلمة سر قوية).
 */
const CCS = [['965', 'الكويت', '🇰🇼', 8, 8], ['966', 'السعودية', '🇸🇦', 9, 9], ['971', 'الإمارات', '🇦🇪', 9, 9], ['974', 'قطر', '🇶🇦', 8, 8], ['973', 'البحرين', '🇧🇭', 8, 8], ['968', 'عُمان', '🇴🇲', 8, 8],
  ['20', 'مصر', '🇪🇬', 10, 10], ['962', 'الأردن', '🇯🇴', 9, 9], ['961', 'لبنان', '🇱🇧', 7, 8], ['963', 'سوريا', '🇸🇾', 9, 9], ['964', 'العراق', '🇮🇶', 10, 10], ['967', 'اليمن', '🇾🇪', 9, 9], ['970', 'فلسطين', '🇵🇸', 9, 9],
  ['249', 'السودان', '🇸🇩', 9, 9], ['218', 'ليبيا', '🇱🇾', 9, 10], ['216', 'تونس', '🇹🇳', 8, 8], ['213', 'الجزائر', '🇩🇿', 9, 9], ['212', 'المغرب', '🇲🇦', 9, 9],
  ['91', 'الهند', '🇮🇳', 10, 10], ['92', 'باكستان', '🇵🇰', 10, 10], ['880', 'بنغلاديش', '🇧🇩', 10, 10], ['63', 'الفلبين', '🇵🇭', 10, 10], ['94', 'سريلانكا', '🇱🇰', 9, 9], ['977', 'نيبال', '🇳🇵', 10, 10],
  ['98', 'إيران', '🇮🇷', 10, 10], ['90', 'تركيا', '🇹🇷', 10, 10], ['44', 'بريطانيا', '🇬🇧', 10, 10], ['1', 'أمريكا وكندا', '🇺🇸', 10, 10],
  ['222', 'موريتانيا', '🇲🇷', 8, 8], ['252', 'الصومال', '🇸🇴', 7, 9], ['253', 'جيبوتي', '🇩🇯', 8, 8], ['269', 'جزر القمر', '🇰🇲', 7, 7]];
const TZ_CC = { 'Asia/Kuwait': '965', 'Asia/Riyadh': '966', 'Asia/Dubai': '971', 'Asia/Qatar': '974', 'Asia/Bahrain': '973', 'Asia/Muscat': '968', 'Africa/Cairo': '20', 'Asia/Amman': '962', 'Asia/Beirut': '961', 'Asia/Damascus': '963', 'Asia/Baghdad': '964', 'Asia/Aden': '967', 'Asia/Gaza': '970', 'Asia/Hebron': '970', 'Africa/Khartoum': '249', 'Africa/Tripoli': '218', 'Africa/Tunis': '216', 'Africa/Algiers': '213', 'Africa/Casablanca': '212', 'Asia/Kolkata': '91', 'Asia/Calcutta': '91', 'Asia/Karachi': '92', 'Asia/Dhaka': '880', 'Asia/Manila': '63', 'Asia/Colombo': '94', 'Asia/Kathmandu': '977', 'Asia/Tehran': '98', 'Europe/Istanbul': '90', 'Europe/London': '44' };
// المفتاح الافتراضي: آخر مفتاح استُعمل على هذا الجهاز، وإلا من المنطقة الزمنية للجهاز (الكويت تعطي +965)
function defCC() {
  try { const s = localStorage.getItem(LS0 + '-cc'); if (s && CCS.some(c => c[0] === s)) return s; } catch (e) {}
  let tz = ''; try { tz = Intl.DateTimeFormat().resolvedOptions().timeZone || ''; } catch (e) {}
  if (TZ_CC[tz]) return TZ_CC[tz];
  if (/^America\/(New_York|Chicago|Denver|Los_Angeles|Toronto|Vancouver|Phoenix)/.test(tz)) return '1';
  return '965';
}
// مفتاح دولة المنشأة إن اختارت دولتها، وإلا مفتاح الجهاز
const orgCC = () => { const c = ((office() || {}).pr || {}).loc && ctry().cc; return c || defCC(); };
// رقم بكسر: تُحوَّل الأرقام العربية والفاصلة، وتُحذف العلامات. digitsOf تحذف النقطة فلا تصلح للكسور
const decOf = s => String(s ?? '').replace(/[٠-٩]/g, c => '٠١٢٣٤٥٦٧٨٩'.indexOf(c)).replace(/[۰-۹]/g, c => '۰۱۲۳۴۵۶۷۸۹'.indexOf(c)).replace(/[٫,]/g, '.').replace(/[%٪\s]/g, '');
const digitsOf = s => String(s ?? '').replace(/[٠-٩]/g, c => String('٠١٢٣٤٥٦٧٨٩'.indexOf(c))).replace(/[۰-۹]/g, c => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(c))).replace(/\D/g, '');
// يقرأ الرقم: المحلي يأخذ المفتاح المختار، وما يبدأ بـ + أو 00 يُؤخذ مفتاحه منه. النتيجة { cc, loc } أو null
const CCS_BY_LEN = () => CCS.slice().sort((a, b) => b[0].length - a[0].length);
function parsePhone(cc, raw) {
  const r = String(raw ?? '').trim(); let d = digitsOf(r);
  const fit = (c, loc) => loc.length >= c[3] && loc.length <= c[4];
  if (/^\+/.test(r) || d.startsWith('00')) { d = d.replace(/^00/, ''); for (const c of CCS_BY_LEN()) if (d.startsWith(c[0])) { const loc = d.slice(c[0].length).replace(/^0+/, ''); if (fit(c, loc)) return { cc: c[0], loc }; } return null; }
  const c = CCS.find(x => x[0] === cc) || CCS[0];
  if (d.startsWith(c[0]) && fit(c, d.slice(c[0].length))) return { cc: c[0], loc: d.slice(c[0].length) };
  d = d.replace(/^0+/, '');
  return fit(c, d) ? { cc: c[0], loc: d } : null;
}
function intlPhone(cc, local) { const x = parsePhone(cc, local); return x ? x.cc + x.loc : null; }
// للحفظ في بيانات المستأجرين: رقم الكويت يبقى 8 أرقام كما كان، وغيره بمفتاحه
const telStore = x => x.cc === '965' ? x.loc : '+' + x.cc + ' ' + x.loc;
// لتعبئة الحقل من رقم محفوظ: 8 أرقام بلا مفتاح = الكويت (البيانات القديمة)
function telSplit(v) {
  const r = String(v || '').trim(), d = digitsOf(r);
  if (!r) return { cc: orgCC(), loc: '' };
  if (!/^\+|^00/.test(r) && d.length === 8) return { cc: '965', loc: d };
  if (/^\+|^00/.test(r) || d.length > 10) { const x = parsePhone('', /^\+|^00/.test(r) ? r : '+' + d); if (x) return x; }
  return parsePhone(orgCC(), r) || { cc: orgCC(), loc: r };
}
const ccLab = cc => { const c = CCS.find(x => x[0] === cc) || CCS[0]; return c[2] + ' +' + c[0]; };
const ccSel = (attrs, sel) => `<span class="ph-ccw"><span class="ph-ccv" aria-hidden="true">${ccLab(sel)}</span><select ${attrs} class="ph-cc" aria-label="مفتاح الدولة">${ccOpts(sel)}</select></span>`;
const ccOpts = sel => CCS.map(c => `<option value="${c[0]}" title="${c[1]}"${c[0] === sel ? ' selected' : ''}>${c[2]} +${c[0]} · ${c[1]}</option>`).join('');
const ccLen = cc => { const c = CCS.find(x => x[0] === cc) || CCS[0]; return c[3] === c[4] ? c[3] + ' أرقام' : c[3] + ' إلى ' + c[4] + ' أرقام'; };
const phoneVal = id => { const s = $('#' + id + '_cc'); return s ? intlPhone(s.value, $('#' + id).value) : normPhone($('#' + id).value); };
const phoneField = (id, label = 'رقم الجوال') => { const cc = defCC();
  return `<label for="${id}">${label}<span class="ph-row" dir="ltr">${ccSel(`id="${id}_cc"`, cc)}<input id="${id}" type="tel" inputmode="numeric" autocomplete="username" dir="ltr" placeholder="${'X'.repeat((CCS.find(c => c[0] === cc) || CCS[0])[3])}" required></span></label>`; };
const emailOk = e => /^[^\s@]{1,64}@[^\s@]{1,190}\.[a-z]{2,24}$/i.test(String(e || '').trim());
const realEmail = e => e && !/@phone\.aqar\.app$/i.test(e) ? e : '';
// وضع الأمان كما يرسله الخادم بعد الدخول (0.59.1). الزائر لا يصله شيء منه، واسم الوضع للمدير وصاحب النظام فقط
let SEC = { mode: 'dev', idle: 0, strong: false };
const setSec = s => { if (s && s.idle !== undefined) { SEC = { mode: s.mode || '', idle: +s.idle || 0, strong: !!s.strong, phone: !!s.phone }; try { localStorage.setItem(LS0 + '-sec', JSON.stringify(SEC)); } catch (e) {} } };
// 0.14.8: آخر إعدادات أمان محفوظة، حتى لا ينتظر الفتح رد خدمة الحسابات (ثانية إلى 6 ثوانٍ)
function cachedSec() { try { const s = JSON.parse(localStorage.getItem(LS0 + '-sec') || 'null'); if (s && s.idle !== undefined) { setSec(s); return true; } } catch (e) {} return false; }
const COMMON_PW = ['12345678', '123456789', '1234567890', '87654321', '11111111', '00000000', '12341234', '11223344', 'password', 'password1', 'password123', 'qwerty123', 'qwertyuiop', 'abc12345', 'abcd1234', 'aa123456', 'a1234567', 'kuwait123', 'kuwait1234', 'q1w2e3r4', '1q2w3e4r', 'admin123', 'pass1234', 'asdf1234', 'zxcv1234'];
function pwProblem(pw) {
  const s = String(pw || '');
  if (s.length < 8) return 'كلمة السر 8 أحرف على الأقل';
  if (s.length > 72) return 'كلمة السر طويلة جداً';
  if (!SEC.strong) return '';
  if (!/[A-Za-z؀-ۿ]/.test(s) || !/[0-9٠-٩]/.test(s)) return 'كلمة السر تحتاج حروفاً وأرقاماً معاً';
  if (COMMON_PW.includes(s.toLowerCase()) || /^(.)\1+$/.test(s)) return 'كلمة السر سهلة التخمين، اختر غيرها';
  return '';
}
const pwHint = () => SEC.strong ? '8 أحرف على الأقل، فيها حروف وأرقام' : '8 أحرف على الأقل';
// معرّف هذا الجهاز (عشوائي، لا يحمل أي بيانات) لتمييز الأجهزة في سجل الدخول
function devId() { const k = LS0 + '-dev'; try { let d = localStorage.getItem(k); if (!d) { d = (crypto.randomUUID ? crypto.randomUUID() : String(Math.random()).slice(2) + Date.now()).replace(/[^\w-]/g, ''); localStorage.setItem(k, d); } return d; } catch (e) { return ''; } }
const lockMsg = m => { const n = parseInt(String(m).replace(/\D+/g, ' ').trim(), 10) || 15; return 'محاولات خاطئة كثيرة. حاول بعد ' + n + (n <= 10 ? ' دقائق' : ' دقيقة'); };
const saveRem = () => { try { localStorage.setItem(REMK(), $('#a_rem') && !$('#a_rem').checked ? '0' : '1'); sessionStorage.setItem(REMK(), '1'); } catch (x) {} };
async function doLogin() {
  if (AU.busy) return;
  const byMail = AU.lt === 'email', pw = $('#a_pass').value; let body;
  if (byMail) { const em = ($('#a_email').value || '').trim(); if (!emailOk(em)) return authNeed('a_email', 'اكتب البريد الإلكتروني صحيحاً'); body = { email: em }; }
  else { const cc = $('#a_phone_cc').value, ph = phoneVal('a_phone'); if (!ph) return authNeed('a_phone', 'اكتب رقم الجوال صحيحاً (' + ccLen(cc) + ' بعد مفتاح الدولة)'); body = { phone: ph }; try { localStorage.setItem(LS0 + '-cc', cc); } catch (x) {} }
  if (!pw) return authNeed('a_pass', 'اكتب كلمة السر');
  authErr(''); authBusy(true);
  let j; try { j = await acctFn('login', { ...body, password: pw, device: devId() }); }
  catch (e) { authBusy(false); return authErr(/محاولات/.test(e.message) ? lockMsg(e.message) : e.message); }
  const { data, error } = await SB.auth.setSession(j.session);
  if (error || !data || !data.user) { authBusy(false); return authErr('تعذّر الدخول، حاول مرة أخرى'); }
  saveRem(); SEC.idle = +j.idle || 0; touchAct(true);
  if (j.new_device) setTimeout(() => toast('دخول من جهاز جديد، وسُجّل في «سجل الدخول» بصفحة الأمان'), 900);
  try { await afterLogin(data.user); } catch (e) { authBusy(false); authErr('تعذّر تحميل حسابك، حاول مرة أخرى'); }
}
async function googleLogin() {
  // 0.13.10: قبل الانتقال نتأكد أن مزوّد Google مفعّل في Supabase، وإلا رسالة واضحة بدل صفحة خطأ خارج النظام
  try { const r = await fetch(CFG.supabase.url + '/auth/v1/settings', { headers: { apikey: CFG.supabase.anonKey } }); const j = await r.json(); if (j && j.external && j.external.google === false) { authErr('الدخول بحساب Google لم يُفعَّل بعد. ادخل بالجوال الآن'); return; } } catch (e) { }
  saveRem();
  const { error } = await SB.auth.signInWithOAuth({ provider: 'google', options: { redirectTo: location.origin + location.pathname, queryParams: { prompt: 'select_account' } } });
  if (error) authErr('تعذّر فتح الدخول بحساب Google');
}
// استعادة كلمة السر برمز من 6 أرقام يصل على البريد المسجّل في الحساب
async function doForgot() {
  if (AU.busy) return;
  const em = ($('#f_email').value || '').trim(); if (!emailOk(em)) return authNeed('f_email', 'اكتب البريد الإلكتروني صحيحاً');
  authErr(''); authBusy(true);
  const { error } = await SB.auth.resetPasswordForEmail(em);
  authBusy(false);
  if (error && /rate|seconds|many/i.test(error.message)) return authErr('طلبت رموزاً كثيرة. انتظر قليلاً ثم حاول');
  AU.fEmail = em; AU.fUser = null; AU.step = 'reset'; AU.err = ''; route();
  toast('إن كان البريد مسجلاً في حساب، يصلك رمز من 6 أرقام خلال دقائق. افحص البريد المزعج أيضاً');
}
async function doReset() {
  if (AU.busy) return;
  const code = digitsOf($('#r_code').value), p1 = $('#r_pass').value, p2 = $('#r_pass2').value;
  if (code.length !== 6) return authNeed('r_code', 'اكتب الرمز المكون من 6 أرقام');
  const pp = pwProblem(p1); if (pp) return authNeed('r_pass', pp);
  if (p1 !== p2) return authNeed('r_pass2', 'كلمتا السر غير متطابقتين');
  authErr(''); authBusy(true);
  // الرمز يُستعمل مرة واحدة، فإن رفض الخادم كلمة سر سهلة يكتب المستخدم غيرها دون رمز جديد
  if (!AU.fUser) {
    const { data, error } = await SB.auth.verifyOtp({ email: AU.fEmail, token: code, type: 'recovery' });
    if (error || !data || !data.user) { authBusy(false); return authErr('الرمز غير صحيح أو انتهت صلاحيته'); }
    AU.fUser = data.user;
  }
  // الخادم هو من يحفظ كلمة السر (0.51.2)، والتغيير يُنهي الجلسة المؤقتة فيعيد جلسة جديدة
  let j; try { j = await acctFn('reset_password', { password: p1 }); }
  catch (e) { authBusy(false); if (/^كلمة السر (تحتاج|سهلة)/.test(e.message)) return authNeed('r_pass', e.message); AU.fUser = null; await SB.auth.signOut(OUT1); return authErr(e.message); }
  const fu = AU.fUser; AU.fUser = null;
  const ns = j.session ? await SB.auth.setSession(j.session) : null;
  if (!ns || ns.error) { await SB.auth.signOut(OUT1); authBusy(false); AU.step = 'login'; route(); toast('تغيّرت كلمة السر. ادخل بها الآن', 'ok'); return; }
  saveRem(); touchAct(true); toast('تغيّرت كلمة السر ودخلت إلى حسابك');
  try { await afterLogin(fu); } catch (e) { authBusy(false); authErr('تعذّر تحميل حسابك، حاول مرة أخرى'); }
}
/* الخروج التلقائي عند الخمول (في وضع التشغيل فقط). آخر نشاط يُحفظ ليشمل كل نوافذ المتصفح */
const ACTK = () => LS0 + '-act';
let actT = 0;
function touchAct(force) { const n = Date.now(); if (!force && n - actT < 15000) return; const m = idleMins(), l = lastAct(); if (!force && m && l && n - l > m * 60e3) return; actT = n; try { localStorage.setItem(ACTK(), String(n)); } catch (e) {} }
const lastAct = () => { try { return +localStorage.getItem(ACTK()) || 0; } catch (e) { return 0; } };
['pointerdown', 'keydown', 'scroll', 'touchstart'].forEach(ev => addEventListener(ev, () => { if (AU.user) touchAct(); }, { passive: true }));
/* صفحة «حسابي» (0.33.0) بالمحرك المعياري account-engine: بياناتي، التوقيع، الأصوات، العرض، الأمان.
   تبويباتها في الشريط الداكن وأزرارها في الشريط السفلي كبقية الصفحات. وقاعدتها ملف 025. */
const AE = window.AccountEngine;
// me ما في القاعدة (الصورة ومدة الخمول)، وok هل طُبِّق ملف القاعدة 025، وph صور مستخدمي المنشأة لمديرها
const ACC0 = () => ({ id: '', me: {}, ok: null, ph: {}, close: [], h: null, host: null, key: '', theme: '', idle: null, ses: null, dev: false, push: null });
let ACC = ACC0(), aTab = 'me';
const ACCK = () => LS0 + '-acc';
function accCache(id) { try { const c = JSON.parse(localStorage.getItem(ACCK()) || 'null'); if (c && c.id === id) return c.me || {}; } catch (e) {} return {}; }
function accKeep(me1) { ACC.me = me1; try { localStorage.setItem(ACCK(), JSON.stringify({ id: ACC.id, me: me1 })); } catch (e) {} }
// صف acc_me كما تعرفه الصفحة. ما ليس في القاعدة القديمة يبقى غير معرّف فلا يظهر
const accRow = r => ({ photo: r.photo, idleMin: r.idle_min, cap: r.idle_cap, nameEn: r.name_en, quiet: r.quiet, pwAt: r.pw_at, closeAt: r.close_at, signed: r.signed });
// طلبات إغلاق الحساب التي تصل إلى المدير أو صاحب النظام
async function accCloses() {
  const id = ACC.id, r = await SB.rpc('acc_close_list'); if (r.error || ACC.id !== id) return; const l = r.data || [], was = ACC.close.map(x => x.user_id + x.at).join();
  if (l.length) { const { data } = await SB.from('profiles').select('id,full_name,phone').in('id', l.map(x => x.user_id)); const m = Object.fromEntries((data || []).map(x => [x.id, x])); l.forEach(x => { x.name = (m[x.user_id] || {}).full_name || 'مستخدم'; x.phone = (m[x.user_id] || {}).phone || ''; }); }
  if (ACC.id !== id || l.map(x => x.user_id + x.at).join() === was) return; ACC.close = l;
  if (me()) { renderTools(); if (view !== 'security' && !formOpen()) render(); }
}
const closeOf = id => ACC.close.find(x => x.user_id === id);
// إشعارات الجهاز (ملف 031 ودالة push): أنواعها حسب الدور كما في private.push_to
const PUSH_EV = [['late', 'إيجار متأخر'], ['end', 'عقد ينتهي قريباً'], ['mnt', 'طلب صيانة جديد']];
// ترجع سبب عدم الجاهزية: na الخادم بلا ملف 031، وfail انقطاع اتصال
async function accPush() {
  const id = ACC.id, r = await SB.rpc('acc_push_ready'); if (ACC.id !== id) return 'fail';
  if (r.error) return /PGRST202|42883/.test(r.error.code || '') ? 'na' : 'fail'; if (!r.data) return 'na';
  ACC.push = AE.supabase(SB, { vapidKey: async () => (await fnCall('push', 'key')).key }).push;
}
// محرك «حسابي» يأخذه دائماً، فزر التفعيل لا يغيب إن فُتحت الصفحة قبل رد الخادم أو انقطع الاتصال
function accPushA() {
  if (!CLOUD) return { why: 'تعمل إشعارات الجهاز بعد الدخول بحساب، لا في التجربة على هذا الجهاز.' };
  if (!isSA() && !pushEv().length) return { why: 'إشعارات الجهاز لمستخدمي المنشأة، ولا تعمل في دخول الدعم.' };
  const go = k => async (...x) => { if (!ACC.push) await accPush(); if (!ACC.push) throw new Error('تعذّر الاتصال بالخادم، حاول مرة أخرى'); return ACC.push[k](...x); };
  return { events: pushEv(), status: async () => { const no = ACC.push ? '' : await accPush(); return no || ACC.push.status(); }, enable: go('enable'), disable: go('disable'), getEvents: go('getEvents'), setEvents: go('setEvents') };
}
const pushEv = () => isSA() || AU.sup || !AU.org ? [] : PUSH_EV.filter(e => isGuard() ? e[0] === 'late' : isMaint() ? e[0] === 'mnt' : true);
// من الضغط على إشعار الجهاز: تُفتح قائمة الإشعارات، ومن لا قائمة له تكفيه صفحته
let bellAsk = location.hash === '#bell';
function bellOpen() { if (!me()) { bellAsk = true; return; } bellAsk = false; if (isSA()) laLoad(); if (!(isGuard() || isMaint()) && panelK !== 'bell') openPanel('bell'); }
async function accLoad() {
  const id = ACC.id, { data, error } = await SB.rpc('acc_me'); if (ACC.id !== id) return;
  if (error) { ACC.ok = !/PGRST202|42883/.test(error.code || ''); return; }
  ACC.dev = 'pw_at' in (data || {}); // ملف القاعدة 027
  const old = ACC.me.photo; ACC.ok = true; accKeep(accRow(data)); if (ACC.dev) { AE.setPref('quiet', data.quiet || null); accCloses(); }
  if (old !== data.photo) renderBars1();
}
// صورة أو حروف الاسم
const avatar = (id, name, cls = '') => { const p = id && id === ACC.id ? ACC.me.photo : ACC.ph[id]; return safeImg(p) ? `<img class="tb-av${cls}" src="${esc(p)}" alt="">` : `<span class="tb-av${cls}">${esc(initial(name))}</span>`; };
async function accPhotos() { const id = ACC.id, r = await SB.rpc('acc_photos', { p_ids: U.list.map(u => u.id) }); if (r.error || ACC.id !== id) return; ACC.ph = Object.fromEntries((r.data || []).map(x => [x.user_id, x.photo])); if (view === 'settings' && r.data.length && !formOpen()) render(); }
// مدة الخمول: ما اختاره المستخدم ضمن سقف وضع الأمان، وإلا مدة الوضع نفسه (0 = بلا خروج)
const idleMins = me1 => { const own = +(me1 || ACC.me).idleMin || 0; return own ? (SEC.idle ? Math.min(own, SEC.idle) : own) : SEC.idle; };
function accStart(user) {
  accStopW(); ACC = { ...ACC0(), id: user.id, me: accCache(user.id) }; if (AE) accPush().then(() => ACC.push && ACC.push.resume()).catch(() => {}); accLoad();
  if (AE) ACC.idle = AE.idleWatch({ key: LS0, minutes: () => idleMins(), theme: () => isDark() ? 'dark' : 'light', onTimeout: async () => { const n = idleMins(); await cloudLogout(); authErr('خرجت تلقائياً بعد ' + n + (n <= 10 ? ' دقائق' : ' دقيقة') + ' بلا نشاط، لحماية حسابك'); } });
  if (AE) ACC.ses = AE.sessionWatch({ client: SB, deviceId: devId(), theme: () => isDark() ? 'dark' : 'light', onEnded: accEnded, onReject: accPass, toast: t => toast(t, 'ok') });
}
function accStopW() { accClose(); if (ACC.idle) ACC.idle.stop(); if (ACC.ses) ACC.ses.stop(); }
// الجلسة انتهت من جهاز آخر أو من المدير: رجوع لصفحة الدخول، وما لم يُرسل يبقى محفوظاً
let endT = false; // خروج جارٍ، فلا يُعامل كإخراج من جهاز آخر
async function accEnded() { if (!AU.user || endT) return; await cloudLogout(true); authErr('انتهى دخول هذا الجهاز. ادخل من جديد للمتابعة'); }
function accPass() { aTab = 'security'; if (view === 'security' && ACC.h) return ACC.h.changePassword(); ACC.askPass = true; location.hash = '#security'; }
function accStop() { accStopW(); ACC = ACC0(); try { localStorage.removeItem(ACCK()); } catch (e) {} }
function accClose() { if (ACC.h) ACC.h.destroy(); ACC.h = ACC.host = null; }
const pageWidth = v => document.documentElement.style.setProperty('--pgw', v ? v + 'px' : 'none');
if (AE) { AE.use(LS0); const w = AE.prefs(LS0).width; if (w != null) pageWidth(+w); }

const accTabs = () => ACC.h ? ACC.h.tabs.map(([k, t]) => `<button role="tab" aria-selected="${ACC.h.tab === k}" class="${ACC.h.tab === k ? 'on' : ''}" data-act="atab" data-id="${esc(k)}">${esc(t)}</button>`).join('') : '<button role="tab" aria-selected="true" class="on">بياناتي</button>';
function vSecurity() {
  return `<h1>حسابي</h1><div class="tabs pg-tabs acc-tabs" role="tablist">${accTabs()}</div>
  <div class="bar">${CLOUD ? '<button type="button" class="btn gold" data-act="accSave" disabled>حفظ</button><button type="button" class="btn alt" data-act="accUndo" disabled>تراجع</button>' : ''}${isGuard() || isSA() || isMaint() ? '' : '<a class="btn alt" href="#settings">الإعدادات</a>'}</div><div class="acc-host" id="accHost"></div>`;
}
const accKey = () => [U.cur, (AU.org || {}).id || '', SEC.mode, SEC.idle, SEC.strong].join('|');
// وصول بيانات أو تغيير الثيم لا يعيد بناء الصفحة المفتوحة، حتى لا يضيع ما لم يُحفظ
function accHold() {
  if (view !== 'security' || !me() || !ACC.h || !ACC.host.isConnected || ACC.key !== accKey()) return false;
  renderBars1(); if (ACC.theme !== curTheme()) { ACC.theme = curTheme(); ACC.h.setTheme(isDark() ? 'dark' : 'light', curTheme()); }
  return true;
}
// رسم الأشرطة مع بقاء أزرار الصفحة المفتوحة فيها
function renderBars1() {
  const on = $('#mActs') && $('#mActs').children.length ? '#mActs' : '#foot .f-acts', bs = [...document.querySelectorAll('#mActs>*,#foot .f-acts>:not(.f-back)')];
  renderBars(); const to = $(on); if (to) to.replaceChildren(...[...to.children].filter(x => x.matches('.f-back')), ...bs);
}
function accAdapter() {
  if (!CLOUD) return { push: accPushA() };
  const base = AE.supabase(SB, { devices: ACC.dev }), mgr = AU.org && AU.org.role === 'manager' && !AU.sup;
  const a = {
    getLogins: async () => { const r = await SB.rpc('get_my_logins', { p_limit: 200 }); if (r.error) throw r.error; return r.data || []; },
    sendEmailCode: base.sendEmailCode, signOutOthers: base.signOutOthers,
    verifyEmailCode: async (em, code) => {
      await base.verifyEmailCode(em, code); if (ACC.dev) SB.rpc('acc_activity_tag').then(() => {}, () => {}); const r = await SB.rpc('sync_my_email'); if (r.error) return;
      if (r.data) AU.prof = { ...AU.prof, email: r.data };
      if ((r.data || '').toLowerCase() !== em) throw new Error('قُبل الرمز. بقي تأكيد بريدك القديم: افحص رسالة وصلت إليه، أو راجع الدعم الفني');
    },
    signOutAll: async () => { await syDrain(); endT = true; try { await base.signOutAll(); } catch (e) { endT = false; throw e; } },
    changePassword: async (old, password) => { try { await acctFn('change_password', { old, password, device: devId() }); } catch (e) { throw /محاولات/.test(e.message) ? new Error(lockMsg(e.message)) : e; } if (ACC.dev) SB.rpc('acc_activity_tag').then(() => {}, () => {}); }
  };
  if (ACC.dev) for (const k of ['getDevices', 'endDevices', 'nameDevice', 'getActivity', 'closeAccount']) a[k] = base[k];
  a.push = accPushA();
  if (SEC.phone) { const go = async (act, x) => { const phone = normPhone(x.phone); if (!phone) throw new Error('اكتب رقم الجوال صحيحاً مع مفتاح الدولة'); try { return await acctFn(act, { ...x, phone, device: devId() }); } catch (e) { throw /محاولات/.test(e.message) ? new Error(lockMsg(e.message)) : e; } };
    a.sendPhoneCode = (old, phone) => go('phone_code', { old, phone }); a.changePhone = async (old, phone, code) => '+' + (await go('change_phone', { old, phone, code })).phone; }
  if (mgr) a.getOrgLogins = async () => { const r = await SB.rpc('get_login_log', { p_org: AU.org.id, p_limit: 200 }); if (r.error) throw r.error; return (r.data || []).map(x => ({ ...x, name: x.full_name })); };
  if (ACC.ok || isSA()) a.save = async ch => {
    const { custom, ...p } = ch;
    if (Object.keys(p).length) {
      if (!ACC.ok) throw new Error('حفظ بيانات الحساب يحتاج تحديث قاعدة البيانات (ملف 025)');
      const r = await base.save(p); accKeep(accRow(r));
      if (p.name) { AU.prof = { ...AU.prof, full_name: p.name }; const u = U.list.find(x => x.id === U.cur); if (u) u.name = p.name; }
    }
    if (custom && custom.mode) { await acctFn('set_mode', { mode: custom.mode.mode }); setSec(await acctFn('status')); }
  };
  if (ACC.ok) { a.load = async () => { await accLoad(); const { cap, ...x } = ACC.me; if (!ACC.dev) delete x.quiet; return { ...x, idleCap: cap }; }; a.getSign = base.getSign; }
  return a;
}
async function accMount() {
  const on = view === 'security' && !!me(); document.body.classList.toggle('acc-on', on);
  const host = on && $('#accHost'); if (ACC.h) accClose(); if (!host) return;
  if (!AE) { host.textContent = 'لم يُحمَّل محرك «حسابي». حدّث الصفحة.'; return; }
  if (CLOUD && (ACC.ok == null || !ACC.dev)) { host.innerHTML = '<p>جارٍ التحميل…</p>'; await accLoad().catch(() => {}); if (!host.isConnected || ACC.h) return; host.textContent = ''; }
  const u = me(), p = AU.prof || {}, multi = CLOUD && (AU.orgs || []).length > 1, orgTxt = document.createElement('i'); orgTxt.innerHTML = CLOUD && AU.org ? orgLine() : '';
  ACC.host = host; ACC.key = accKey(); ACC.theme = curTheme();
  ACC.h = AE.mount(host, {
    adapter: accAdapter(), storageKey: LS0, deviceId: devId(), noTabs: true, noFoot: true, tab: aTab, theme: isDark() ? 'dark' : 'light',
    user: { name: u.name, phone: p.phone ? '+' + p.phone : '', email: realEmail(p.email) || '', ...ACC.me },
    systemName: CFG.brandName || 'كراء تك', nameEn: ACC.dev, quiet: ACC.dev, phonePh: 'مثال: 96500000000', onPhone: ph => { const d = ph.replace(/\D/g, ''); AU.prof = { ...AU.prof, phone: d }; const x = U.list.find(u => u.id === U.cur); if (x) x.phone = d; if (ACC.dev) SB.rpc('acc_activity_tag').then(() => {}, () => {}); },
    info: [['الدور', (isSA() ? 'صاحب النظام' : ROLES[u.role]) || ''], ...(CLOUD && AU.org ? [...(multi ? [] : [['المنشأة', AU.org.name]]), ['الاشتراك', orgTxt.textContent.replace(/(\d+)-(\d+)-(\d+)/, '$1/$2/$3')]] : [])],
    orgs: multi ? AU.orgs.map(o => ({ id: o.id, name: o.name, current: !!AU.org && o.id === AU.org.id })) : null,
    onSwitchOrg: id => { closePanels(); U = { list: [], cur: '' }; AU.step = 'orgs'; route(); pickOrg(id); },
    emailHelp: 'تدخل به بدل رقم الجوال، وتستعيد كلمة السر برمز يصلك عليه.' + (CFG.auth && CFG.auth.google ? ' وإن كان بريد Gmail تدخل به بزر Google.' : ''),
    sign: isSA() ? null : { stamp: true, stampLabel: 'الختم الشخصي', stampText: CLOUD && AU.org ? AU.org.name : orgName(), stamp2: true, stamp2Label: 'ختم الحالة', stamp2Words: [['صُرف', 'out'], ['مدفوع', 'in'], ['استُلم', 'in']],
      stamp2On: { def: 'out', opts: [['out', 'سندات الصرف'], ['in', 'سندات القبض'], ['all', 'الاثنين']] }, help: 'يُطبع التوقيع والختم الشخصي على السندات والحجوزات التي تسجّلها أنت، وختم الحالة مع التاريخ على السند غير الملغي. المقاس بالمليمتر هو مقاس الورق، والصورة هنا مكبّرة للوضوح. ما زاد عرضه عن خانته في السند (نحو 42 مم في A4 وA5 العرضي) يُصغَّر ليدخل فيها.' }, orgLogTitle: 'سجل دخول مستخدمي المنشأة',
    idle: ACC.ok ? { min: 5, cap: ACC.me.cap || SEC.idle || 120, def: SEC.idle } : null, password: { min: 8, strong: SEC.strong },
    themes: { list: THEMES, value: curTheme(), set: setTheme }, widths: { presets: [1000, 1200, 1500, 1800], def: 1500, set: pageWidth }, install: standalone() ? null : installApp,
    custom: isSA() ? [{ id: 'mode', into: 'security', title: 'وضع الأمان للنظام كله', values: { mode: SEC.mode },
      help: 'تجربة وتطوير: قفل 5 دقائق بعد 10 محاولات خاطئة، ولا خروج عند الخمول إلا لمن اختاره، وكلمة السر 8 خانات. تشغيل فعلي: قفل 15 دقيقة بعد 5 محاولات، وخروج بعد 30 دقيقة بلا نشاط، وكلمة السر الجديدة بحروف وأرقام.',
      fields: [{ k: 'mode', label: 'الوضع', type: 'select', opts: [['dev', 'تجربة وتطوير (سهل)'], ['prod', 'تشغيل فعلي (مشدد)']] }],
      confirm: v => v.mode === SEC.mode ? '' : v.mode === 'prod' ? 'يطبق على كل المستخدمين فوراً: قفل أسرع، وخروج تلقائي بعد 30 دقيقة بلا نشاط، وكلمة سر قوية لكل كلمة سر جديدة.' : 'يخفف القفل ويلغي الخروج الإجباري عند الخمول وشروط قوة كلمة السر لكل المستخدمين.' }] : [],
    toast: (t, k) => toast(t, k === 'error' ? 'err' : 'ok'),
    onTab: k => { aTab = k; const t = $('.acc-tabs'); if (t && ACC.h) { t.innerHTML = accTabs(); t.querySelector('.on')?.scrollIntoView({ block: 'nearest', inline: 'center' }); } },
    onDirty: (d, busy) => document.querySelectorAll('[data-act=accSave],[data-act=accUndo]').forEach(b => { b.disabled = !d || busy; if (b.dataset.act === 'accSave') b.textContent = busy ? 'جارٍ الحفظ…' : 'حفظ'; }),
    onSaved: () => render(), onSignedOut: async () => { await cloudLogout(); authErr('خرجت من كل الأجهزة'); }
  });
  if (ACC.askPass) { ACC.askPass = false; ACC.h.changePassword(); }
  aTab = ACC.h.tab; const t = $('.acc-tabs'); if (t) t.innerHTML = accTabs();
}
// الانتقال إلى صفحة أخرى وفي «حسابي» تغييرات لم تُحفظ: سؤال أولاً
function onHash() {
  const to = location.hash;
  if (view === 'security' && to !== '#security' && ACC.h && ACC.h.isDirty()) { history.pushState(null, '', '#security'); closeNav(); accLeave().then(ok => { if (ok) location.hash = to; }); return; }
  route();
}
const accLeave = async () => { if (!ACC.h || !ACC.h.isDirty()) return true; const ok = await ACC.h.canLeave(); if (ok) accClose(); return ok; };

/* إشعار صاحب النظام بمحاولات الدخول الخاطئة (0.53.0، ملف القاعدة 033). الاختيار واحد لكل أجهزته، والتفعيل لكل جهاز وحده */
const LA_M = [['all', 'فوراً مع كل محاولة خاطئة'], ['lock', 'عند قفل الحساب فقط (موصى به)'], ['day', 'ملخص يومي صباحاً'], ['off', 'إيقاف']];
// d رد الخادم، وs حالة الإشعارات على هذا الجهاز، وf سجل المحاولات (ملف 034). وبلا الملف 033 لا يظهر القسم، وبلا 034 لا يظهر السجل
let LA = { id: '', d: null, s: '', f: null, n: -1 }, aTb = 'over';
async function laLoad() {
  const id = ACC.id; if (LA.id !== id) LA = { id, d: null, s: '', f: null, n: -1 };
  const [r, f] = await Promise.all([SB.rpc('sa_login_alert'), SB.rpc('sa_login_fails')]); if (ACC.id !== id) return;
  const was = JSON.stringify([LA.d, LA.s, LA.f]);
  if (!f.error) LA.f = f.data || [];
  if (!r.error) {
    if (!ACC.push) await accPush().catch(() => {});
    const s = ACC.push ? await ACC.push.status().catch(() => 'unsupported') : 'unsupported'; if (ACC.id !== id) return;
    LA.d = r.data; LA.s = s;
  }
  if (JSON.stringify([LA.d, LA.s, LA.f]) !== was) laDraw();
  laBell();
}
// تحديث اللوحة دون قطع كتابة في البحث أو الساعات
function laDraw() { if (view === 'admin' && isSA() && !formOpen() && !document.activeElement?.matches('#main input')) render(); }
// عدّاد الجرس، ونغمة عند زيادته بعد أول تحميل
function laBell() { if (!isSA()) return; const n = ntfUnread(notifs()).length; if (AE && LA.n >= 0 && n > LA.n) AE.sound('notify'); LA.n = n; ntfDraw(); }
const laCnt = (n, one, two, few, many) => n === 1 ? one : n === 2 ? two : n % 100 >= 3 && n % 100 <= 10 ? n + ' ' + few : n + ' ' + many;
// الرقم كاملاً (035) ليتصل بصاحبه، وقبل الملف آخر 4 أرقام. call: رابط اتصال في السجل، وفي الجرس نص لأن السطر كله زر
const laWho = (x, call) => { const t = x.phone ? `<bdi dir="ltr">+${esc(x.phone)}</bdi>` : ''; return t ? (call ? `<a class="tel" href="tel:+${esc(x.phone)}" title="اتصال">${t}</a>` : t) : x.last4 ? 'رقم ينتهي بـ ' + esc(x.last4) : 'بريد إلكتروني'; };
function laHtml() {
  const d = LA.id === ACC.id ? LA.d : null; if (!d) return '';
  const on = LA.s === 'on', can = on || LA.s === 'off', other = d.devices - (on ? 1 : 0);
  return `<section class="card pad"><h2>إشعار الدخول الخاطئ</h2><p class="mute">يصلك على أجهزتك المفعّلة والنظام مغلق، برقم الجوال كاملاً لتتصل بصاحبه، وبلا اسم ولا كلمة سر. الرقم يظهر على الشاشة المقفلة. لا يصل جهازاً خرجت منه، وكل متصفح يستقبل لحساب واحد. الملخص اليومي بعد التاسعة صباحاً عن محاولات أمس. و«كل محاولة» حدها 30 إشعاراً في الساعة، ويبقى إشعار القفل.</p>
    <div class="la-row"><select id="laMode" aria-label="متى يصلك الإشعار">${LA_M.map(([k, t]) => `<option value="${k}"${k === d.mode ? ' selected' : ''}>${t}</option>`).join('')}</select></div>
    <p class="la-st">${on ? st('ok', 'مفعّلة على هذا الجهاز') : st('late', can ? 'غير مفعّلة على هذا الجهاز' : 'غير متاحة على هذا الجهاز بعد')}${other > 0 ? `<span>ومفعّلة على ${laCnt(other, 'جهاز آخر', 'جهازين آخرين', 'أجهزة أخرى', 'جهازاً آخر')}</span>` : ''}<span>آخر 24 ساعة: ${d.fails ? laCnt(d.fails, 'محاولة خاطئة واحدة', 'محاولتان خاطئتان', 'محاولات خاطئة', 'محاولة خاطئة') + ' على ' + laCnt(d.idents, 'حساب واحد', 'حسابين', 'حسابات', 'حساباً') : 'لا محاولات خاطئة'}</span></p></section>`;
}
// أزرار التفعيل والتجربة في الشريط السفلي
function laBtns() {
  const d = LA.id === ACC.id ? LA.d : null; if (!d) return ''; const on = LA.s === 'on';
  return (on || LA.s === 'off' ? `<button type="button" class="btn${on ? ' alt' : ' gold'}" data-act="laPush" data-id="${on ? 'off' : 'on'}"${on ? ' title="يوقف الإشعار على هذا الجهاز وحده"' : ''}>${on ? 'إيقاف الإشعار' : 'تفعيل الإشعارات'}</button>` : '<button type="button" class="btn gold" data-act="laHow">طريقة التفعيل</button>') + (on ? '<button type="button" class="btn alt" data-act="laTest">إشعار تجريبي</button>' : '');
}
function laLog() {
  const f = LA.id === ACC.id ? LA.f : null; if (!f) return '';
  if (!f.length) return emptyBox('لا توجد محاولات دخول خاطئة خلال 90 يوماً.', '');
  return `<h2>المحاولات الخاطئة</h2>${pagedBox(['التاريخ', 'الوقت', 'الحساب', 'التسجيل', 'الجهاز', 'النتيجة'], f.map(x => { const t = dtTxt(x.at).split(' '); return `<tr><td class="n">${esc(t[0])}</td><td class="n">${esc(t[1])}</td><td><b>${laWho(x, true)}</b></td><td>${x.known ? 'مسجّل' : 'غير مسجّل'}</td><td>${esc(AE ? AE.deviceName(x.ua) : '')}</td><td>${x.lock ? st('late', 'قُفل الدخول') : st('vac', 'رُفضت')}</td></tr>`; }), x => x, '', null, 'loginFails')}`;
}
// إشعارات جرس صاحب النظام: محاولات آخر 7 أيام مجمّعة لكل حساب، وطلبات الإغلاق، والتجارب القريبة من نهايتها
function saNotifs() {
  const g = new Map(), from = Date.now() - 7 * 864e5;
  (LA.id === ACC.id && LA.f || []).forEach(x => { if (Date.parse(x.at) < from) return; const o = g.get(x.grp); if (o) { o.n++; o.lock = o.lock || x.lock; } else g.set(x.grp, { x, n: 1, lock: x.lock }); });
  return [...[...g.values()].map(b => ({ g: 'bad', b })), ...ACC.close.map(c => ({ g: 'close', c })), ...saSoon().map(c => ({ g: 'trial', t: c }))];
}
const saSoon = () => (AU.clients || []).filter(c => c.status === 'trial' && c.trial_ends_at && new Date(c.trial_ends_at) - new Date() < 14 * 864e5);
const laErr = e => toast('تعذّر: ' + (e && e.message || 'حاول مرة أخرى'), 'err');
async function laSet(mode) {
  const r = await SB.rpc('sa_login_alert', { p_mode: mode }); if (r.error) { laDraw(); laErr(r.error); return; }
  LA.d = r.data; laDraw(); toast(mode !== 'off' && !r.data.devices ? 'تم الحفظ. فعّل الإشعارات على جهازك حتى تصلك' : 'تم الحفظ', 'ok');
}
async function laPush(on, b) {
  b.disabled = true;
  try { await (on ? ACC.push.enable() : ACC.push.disable()); toast(on ? 'تم تفعيل الإشعارات على هذا الجهاز' : 'تم إيقاف الإشعارات على هذا الجهاز', 'ok'); } catch (e) { laErr(e); }
  await laLoad(); b.disabled = false;
}
async function laTest(b) {
  b.disabled = true; const r = await SB.rpc('sa_login_alert_test'); b.disabled = false;
  if (r.error) laErr(r.error); else toast(r.data ? 'تم إرسال إشعار تجريبي، يصلك خلال ثوانٍ' : 'أنت في وقت الهدوء، فيصلك الإشعار التجريبي بعد نهايته', r.data ? 'ok' : 'info');
}

function secModeSection() {
  const prod = SEC.mode === 'prod';
  return `<section class="card pad"><h2>وضع الأمان للنظام كله</h2><p class="mute">يسري على كل المستخدمين فوراً. تجربة وتطوير: قفل 5 دقائق بعد 10 محاولات خاطئة، بلا خروج عند الخمول، وكلمة السر 8 أحرف. تشغيل فعلي: قفل 15 دقيقة بعد 5 محاولات، وخروج بعد 30 دقيقة بلا نشاط، وكلمة السر الجديدة بحروف وأرقام وترفض السهلة.</p>
    <p class="la-st">${prod ? st('ok', 'تشغيل فعلي (مشدد)') : st('vac', 'تجربة وتطوير (سهل)')}<span>${prod ? 'قفل 15 دقيقة بعد 5 محاولات · خروج بعد 30 دقيقة خمول' : 'قفل 5 دقائق بعد 10 محاولات · بلا خروج عند الخمول'}</span></p></section>`;
}
const G_LOGO = '<svg width="20" height="20" viewBox="0 0 48 48" aria-hidden="true"><path fill="#FFC107" d="M43.6 20.5H42V20H24v8h11.3C33.7 32.7 29.2 36 24 36c-6.6 0-12-5.4-12-12s5.4-12 12-12c3.1 0 5.8 1.2 7.9 3.1l5.7-5.7C34 6.1 29.3 4 24 4 12.9 4 4 12.9 4 24s8.9 20 20 20 20-8.9 20-20c0-1.3-.1-2.4-.4-3.5z"/><path fill="#FF3D00" d="M6.3 14.7l6.6 4.8C14.7 15.1 19 12 24 12c3.1 0 5.8 1.2 7.9 3.1l5.7-5.7C34 6.1 29.3 4 24 4 16.3 4 9.7 8.3 6.3 14.7z"/><path fill="#4CAF50" d="M24 44c5.2 0 9.9-2 13.4-5.2l-6.2-5.2C29.2 35.1 26.7 36 24 36c-5.2 0-9.6-3.3-11.3-7.9l-6.5 5C9.5 39.6 16.2 44 24 44z"/><path fill="#1976D2" d="M43.6 20.5H42V20H24v8h11.3c-.8 2.2-2.2 4.2-4.1 5.6l6.2 5.2C37 39.2 44 34 44 24c0-1.3-.1-2.4-.4-3.5z"/></svg>';
function vAuth() {
  const s = AU.step, err = `<div class="err" id="aerr" role="alert">${esc(AU.err)}</div>`, brand = esc(CFG.brandName || '');
  const wrap = h => loginSplit(h);
  if (s === 'loading') return '<p class="boot-wait" role="status">جارٍ فتح النظام…</p>';
  if (s === 'boot') return wrap(`<h1>تجهيز النظام لأول مرة</h1><p class="mute">هذا الحساب يكون حساب صاحب النظام، ومنه تفتح حسابات العملاء وتتابعها. هذه الشاشة تظهر مرة واحدة فقط، وبعدها يدخل الجميع بالجوال وكلمة السر.</p>
    <form class="form flat" id="bootForm" novalidate><label for="b_code">رمز التجهيز (من محرر SQL، انظر دليل الموقع الجديد)<input id="b_code" autocomplete="off" required></label><label for="b_name">اسمك<input id="b_name" autocomplete="name" required></label>${phoneField('b_phone')}
    ${pwField('b_pass', 'كلمة السر (8 أحرف على الأقل)', 'new-password')}${pwField('b_pass2', 'تأكيد كلمة السر', 'new-password')}
    ${err}<button type="submit" class="btn big" data-t="إنشاء الحساب">إنشاء الحساب</button></form>`);
  if (s === 'orgs') return wrap(`<h1>اختر المنشأة</h1><p class="mute">حسابك مرتبط بأكثر من منشأة. بيانات كل منشأة منفصلة تماماً.</p>
    <div class="ulist">${AU.orgs.map(o => `<button class="urow" data-act="pickOrg" data-id="${esc(o.id)}"><span class="tb-av ink">${esc(initial(o.name))}</span><span><b>${esc(o.name)}</b><small>${esc(CROLES[o.role] || '')} · ${o.kind === 'office' ? 'مكتب إدارة عقارات' : 'مالك عقار'}</small></span></button>`).join('')}</div>
    <div class="acts" style="margin-top:14px"><button class="btn alt" data-act="logout">خروج</button></div>`);
  if (s === 'suspended') { const sup = (CFG.support && CFG.support.numbers) || [];
    return wrap(`<h1>حساب منشأتك موقوف مؤقتاً</h1><p>${AU.org && AU.org.name ? '«' + esc(AU.org.name) + '»: ' : ''}بياناتك محفوظة كاملة، ولم يُحذف منها شيء. لإعادة تفعيل الحساب تواصل مع الدعم الفني:</p>
    <div class="acts">${sup.map(n => `<a class="btn wa" href="https://wa.me/${waNum(n)}" target="_blank" rel="noopener">واتساب <bdi dir="ltr">${esc(n)}</bdi></a>`).join('')}</div>
    <div class="acts" style="margin-top:10px">${AU.orgs.length > 1 ? '<button class="btn" data-act="switchOrg">منشأة أخرى</button>' : ''}<button class="btn alt" data-act="logout">خروج</button></div>`); }
  if (s === 'noorg') return wrap(`<h1>حسابك غير مرتبط بمنشأة</h1><p class="mute">اطلب من مدير منشأتك إضافتك، أو تواصل مع الدعم الفني.</p><div class="acts"><button class="btn alt" data-act="logout">خروج</button></div>`);
  if (s === 'forgot') return wrap(`<h1>استعادة كلمة السر</h1><p class="mute">اكتب البريد المضاف إلى حسابك، ونرسل لك رمزاً من 6 أرقام. إن كان حسابك بالجوال فقط بلا بريد، فاطلب من مدير منشأتك تغيير كلمة السر.</p>
    <form class="form flat" id="forgotForm" novalidate><label for="f_email">البريد الإلكتروني<input id="f_email" type="email" autocomplete="email" dir="ltr" value="${esc(AU.fEmail || '')}" required></label>
    ${err}<button type="submit" class="btn big" data-t="إرسال الرمز">إرسال الرمز</button></form>
    <p class="lg-forgot"><a href="#" data-act="lgBack">رجوع إلى الدخول</a></p>`);
  if (s === 'reset') return wrap(`<h1>كلمة سر جديدة</h1><p class="mute">اكتب الرمز الذي وصلك على <bdi dir="ltr">${esc(AU.fEmail || '')}</bdi>، ثم كلمة السر الجديدة.</p>
    <form class="form flat" id="resetForm" novalidate><label for="r_code">الرمز<input id="r_code" inputmode="numeric" autocomplete="one-time-code" dir="ltr" maxlength="6" placeholder="000000" required></label>
    ${pwField('r_pass', 'كلمة السر الجديدة (' + pwHint() + ')', 'new-password')}${pwField('r_pass2', 'تأكيد كلمة السر', 'new-password')}
    ${err}<button type="submit" class="btn big" data-t="تغيير كلمة السر والدخول">تغيير كلمة السر والدخول</button></form>
    <p class="lg-forgot"><a href="#" data-act="forgotPw">إعادة إرسال الرمز</a> · <a href="#" data-act="lgBack">رجوع إلى الدخول</a></p>`);
  const byMail = AU.lt === 'email';
  return wrap(`<h1>تسجيل الدخول</h1>
    <div class="lg-tabs" role="tablist"><button type="button" role="tab" aria-selected="${!byMail}" class="${byMail ? '' : 'on'}" data-act="lgTab" data-id="phone">الجوال</button><button type="button" role="tab" aria-selected="${byMail}" class="${byMail ? 'on' : ''}" data-act="lgTab" data-id="email">البريد الإلكتروني</button></div>
    <form class="form flat" id="authForm" novalidate>${byMail ? '<label for="a_email">البريد الإلكتروني<input id="a_email" type="email" autocomplete="username" dir="ltr" placeholder="name@example.com" required></label>' : phoneField('a_phone')}${pwField('a_pass', 'كلمة السر', 'current-password')}
    <label class="chk"><input id="a_rem" type="checkbox"${remOn() ? ' checked' : ''}>تذكرني على هذا الجهاز</label>
    ${err}<button type="submit" class="btn big" data-t="دخول">دخول</button></form>
    ${CFG.auth && CFG.auth.google ? `<div class="lg-or"><span>أو</span></div><button type="button" class="btn big g-btn" data-act="googleLogin">${G_LOGO}الدخول بحساب Google</button>` : ''}
    <p class="lg-forgot"><a href="#" data-act="forgotPw">نسيت كلمة السر؟</a></p>`);
}
/* شريط الاتصال بقاعدة البيانات (كما في نظام الصرف، بنصف الارتفاع) */
let DB_OK = true, dbTimer = 0;
const dbRef = () => { try { return new URL(CFG.supabase.url).hostname.split('.')[0]; } catch (e) { return ''; } };
async function dbPing() {
  if (!CLOUD || !SB || !AU.user) return;
  let ok = navigator.onLine !== false;
  // 0.14.4: التحديث الدوري الناجح خلال آخر دقيقة ونصف دليل اتصال، فلا طلب زائد
  if (ok && !(SY.on && Date.now() - SY.at < 90000)) { netSilent = true; try { const { error } = await SB.from('profiles').select('id', { head: true, count: 'exact' }).eq('id', AU.user.id); ok = !error; } catch (e) { ok = false; } netSilent = false; }
  if (ok && isSA() && !document.hidden) laLoad().catch(() => {});
  if (ok !== DB_OK) { DB_OK = ok; if (me()) renderBars(); if (ok) { SY.rn = 0; syKick(1000 + Math.random() * 4000); } }
}
function dbWatch() { clearInterval(dbTimer); dbTimer = setInterval(dbPing, 60000); dbPing(); }
addEventListener('online', () => dbPing());
addEventListener('offline', () => { DB_OK = false; if (me()) renderBars(); });
/* لوحة صاحب النظام وصفحة العملاء (الاشتراكات والفواتير في 0.8.0) */
async function allRows(make) {
  const out = [];
  for (let from = 0; ; from += 1000) { const { data, error } = await make().range(from, from + 999); if (error) throw error; out.push(...data); if (data.length < 1000) return out; }
}
function loadClients() {
  AU.clients = [];
  (async () => {
    const os = await allRows(() => SB.from('organizations').select('id,name,kind,status,trial_ends_at,created_at,demo').order('created_at', { ascending: false }).order('id'));
    const ms = await allRows(() => SB.from('memberships').select('org_id,user_id,role,active').neq('role', 'tenant').order('id'));
    const ids = [...new Set(ms.map(m => m.user_id))], ps = [];
    for (let n = 0; n < ids.length; n += 200) { const { data } = await SB.from('profiles').select('id,full_name,phone').in('id', ids.slice(n, n + 200)); ps.push(...(data || [])); }
    const pm = {}; ps.forEach(p => pm[p.id] = p);
    const gs = await allRows(() => SB.from('support_grants').select('org_id,level,ends_at,revoked_at').order('id'));
    const cn = await allRows(() => SB.rpc('org_counts').order('org_id')).catch(() => []); const cm = {}; cn.forEach(x => cm[x.org_id] = x);
    AU.clients = (os || []).map(o => { const g = (gs || []).filter(x => x.org_id === o.id && supLive(x)).sort((a, b) => (b.ends_at ? 0 : 1) - (a.ends_at ? 0 : 1))[0]; const mm = (ms || []).filter(m => m.org_id === o.id && m.active); const mg = mm.find(m => m.role === 'manager'); return { ...o, sup: g || null, nProps: (cm[o.id] || {}).props || 0, nUnits: (cm[o.id] || {}).units || 0, users: mm.length, mgrId: mg ? mg.user_id : '', mgr: mg ? pm[mg.user_id] || {} : null }; });
    AU.clientsAt = Date.now(); render(); laBell();
  })().catch(() => { AU.clients = []; AU.clientsAt = Date.now(); toast('تعذّر تحميل العملاء'); render(); });
}
const kindT = c => c.kind === 'office' ? 'مكتب إدارة عقارات' : 'مالك عقار';
function clientsReady() { if (AU.clients === null) loadClients(); return !!AU.clientsAt; }
function vAdmin() {
  if (LA.id !== ACC.id) { LA = { id: ACC.id, d: null, s: '', f: null, n: -1 }; laLoad().catch(() => {}); }
  const tabs = `<h1>لوحة صاحب النظام</h1><div class="tabs pg-tabs" role="tablist">${[['over', 'نظرة عامة'], ['sec', 'الأمان والدخول'], ['rec', 'فرض المخطط'], ['work', 'ساعات العمل']].map(([k, t]) => `<button role="tab" aria-selected="${aTb === k}" class="${aTb === k ? 'on' : ''}" data-act="admTab" data-id="${k}">${t}</button>`).join('')}</div>`;
  if (aTb === 'sec') return `${tabs}<div class="bar">${laBtns()}${SEC.mode === 'prod' ? '<button type="button" class="btn alt" data-act="secMode" data-id="dev" title="يخفف القفل ويلغي الخروج عند الخمول">وضع التجربة</button>' : '<button type="button" class="btn warn" data-act="secMode" data-id="prod" title="يشدد القفل ويفعّل الخروج عند الخمول لكل المستخدمين">تشغيل فعلي</button>'}</div>
    <div class="sa-two">${laHtml()}${secModeSection()}</div>${laLog()}`;
  if (aTb === 'rec') return tabs + rmSection();
  if (aTb === 'work') return `${tabs}<div class="bar"><button type="button" class="btn" data-act="saveWork">حفظ</button></div><section class="card pad"><h2>ساعات العمل على النظام</h2><p style="margin:0 0 8px">تظهر لك وحدك بجانب رقم الإصدار. ${esc(workTip()).replace(/\d\d-\d\d-\d{4}/g, '<span class="nw">$&</span>')}</p>
    <div class="acts"><label class="field" style="flex-direction:row;align-items:center;gap:8px">تعديل يدوي (ساعات)<input id="workBase" type="text" inputmode="numeric" value="${workAdj() || ''}" style="width:100px"></label></div></section>`;
  const ready = clientsReady(), cs = AU.clients || [], soon = saSoon(), cnt = k => cs.filter(c => CL_F[k][1](c)).length;
  const kpi = (k, c, t) => `<button type="button" class="kpi" data-act="clKpi" data-id="${k}" title="فتح العملاء: ${t}">${st(c, t)}<b>${ready ? cnt(k) : '…'}</b></button>`;
  return `${tabs}<div class="bar"><button type="button" class="btn gold" data-act="addClient">+ عميل جديد</button><a class="btn alt" href="#clients">كل العملاء</a></div>
    <div class="kpis sa-k">${kpi('', 'ink', 'العملاء')}${kpi('trial', 'info', 'في التجربة')}${kpi('active', 'ok', 'مشتركون')}${kpi('stop', 'late', 'موقوف أو محدود')}</div>
    <section class="card pad"><h2>تجارب تنتهي خلال 14 يوماً</h2><p class="mute">لتجربة النظام كعميل: افتح عميلاً تجريبياً برقم جوال آخر، ثم اخرج وادخل بذلك الرقم.</p>
    ${soon.length ? `<div class="ulist">${soon.map(c => `<button class="urow mrow" data-act="editClient" data-id="${esc(c.id)}"><span class="tb-av ink">${esc(initial(c.name))}</span><span class="mi"><b>${esc(c.name)}</b><small>التجربة حتى ${esc(dmy(String(c.trial_ends_at).slice(0, 10)))}${c.mgr ? ' · ' + esc(c.mgr.full_name || '') + ' · <bdi dir="ltr">' + esc(showPhone(c.mgr.phone)) + '</bdi>' : ''}</small></span></button>`).join('')}</div>` : `<p style="margin:0">${ready ? 'لا توجد تجارب قريبة الانتهاء.' : 'جارٍ التحميل…'}</p>`}</section>
    ${ACC.close.length ? `<section class="card pad"><h2>طلبات إغلاق حساب</h2><div class="ulist">${ACC.close.map(c => `<div class="urow mrow"><span class="tb-av ink">${esc(initial(c.name))}</span><span class="mi"><b>${esc(c.name)}</b><small><bdi dir="ltr">${esc(showPhone(c.phone))}</bdi> · ${esc(dmy(String(c.at).slice(0, 10)))}${c.note ? ' · ' + esc(c.note) : ''}</small></span></div>`).join('')}</div></section>` : ''}${subCard()}`;
}
// فلتر حالة العملاء، ومنه تفتح بطاقات اللوحة
const CL_F = { '': ['الكل', () => true], trial: ['في التجربة', c => c.status === 'trial'], active: ['مشتركون', c => c.status === 'active'], stop: ['موقوف أو محدود', c => ['readonly', 'suspended', 'grace'].includes(c.status)] };
let clF = '';
function vClients() {
  const ready = clientsReady(), all = AU.clients || [], cs = all.filter(CL_F[clF][1]);
  return `<div class="bar"><h1>العملاء</h1><button class="btn gold" data-act="addClient">+ عميل جديد</button></div>
    ${!ready ? '<p>جارٍ التحميل…</p>' : all.length ? `<div class="fsel"><label>الحالة<select id="clF">${Object.entries(CL_F).map(([k, x]) => `<option value="${k}"${k === clF ? ' selected' : ''}>${x[0]}</option>`).join('')}</select></label></div>` + pagedBox(['العميل', 'النوع', 'المدير', 'الحجم', 'المستخدمون', 'فُتح', 'الحالة', 'إذن الدعم', ''], cs.map(c => { const s = ORG_ST[c.status] || ['info', c.status]; return `<tr><td><b>${esc(c.name)}</b>${c.demo ? '<small class="sub2">منشأة تجريبية</small>' : ''}</td><td>${kindT(c)}</td><td><b>${esc(c.mgr ? c.mgr.full_name || '' : '-')}</b>${c.mgr ? `<small class="sub2"><bdi dir="ltr">${esc(showPhone(c.mgr.phone))}</bdi></small>` : ''}</td><td>${c.nProps} عقار<small class="sub2">${c.nUnits} وحدة</small></td><td class="n">${c.users}</td><td class="n">${esc(dmy(String(c.created_at).slice(0, 10)))}</td><td>${st(s[0], s[1])}${c.trial_ends_at ? `<small class="sub2" style="white-space:nowrap">التجربة حتى ${esc(dmy(String(c.trial_ends_at).slice(0, 10)))}</small>` : ''}</td><td>${c.sup ? st('ok', SUP_LV[c.sup.level || 'view'][0]) + `<small class="sub2">${c.sup.ends_at ? 'حتى ' + esc(dtTxt(c.sup.ends_at)) : 'دائم'}</small>` : st('info', 'لا يوجد')}</td><td><div class="acts">${c.sup ? `<button class="btn sm" data-act="openClient" data-id="${esc(c.id)}" title="يفتح بيانات العميل بمستوى الإذن الذي منحه، ويُسجَّل الاطلاع في سجل يراه العميل">فتح البيانات</button>` : ''}<button class="btn sm alt" data-act="editClient" data-id="${esc(c.id)}">تعديل</button></div></td></tr>`; }), x => x, clF, null, 'clients')
      : emptyBox('لا يوجد عملاء بعد.', '<button class="btn gold" data-act="addClient">+ افتح أول عميل</button>')}`;
}
function editClient(id) {
  const c = (AU.clients || []).find(x => x.id === id); if (!c) return;

  openForm({ title: 'العميل: ' + c.name, values: { name: c.name, kind: c.kind, status: c.status, demo: c.demo ? '1' : '0', trial: c.trial_ends_at ? String(c.trial_ends_at).slice(0, 10) : '' }, fields: [
    { k: 'name', label: 'اسم المنشأة', req: 1, full: 1 }, { k: 'kind', label: 'النوع', type: 'select', opts: [{ v: 'office', t: 'مكتب إدارة عقارات' }, { v: 'owner', t: 'مالك عقار' }] },
    { k: 'status', label: 'الحالة', type: 'select', opts: Object.entries(ORG_ST).map(([v, x]) => ({ v, t: x[1] })) },
    { k: 'demo', label: 'منشأة تجريبية', type: 'select', opts: [{ v: '0', t: 'لا: عميل حقيقي' }, { v: '1', t: 'نعم: يظهر لها زر البيانات التجريبية' }], full: 1 },
    { k: 'trial', label: 'نهاية التجربة', type: 'date' }, { k: 'password', label: 'كلمة سر جديدة للمدير (اتركها فارغة إن لم تغيّرها)', type: 'text' },
    ],
    onSave: v => {
      if (v.password && v.password.length < 8) return bad('password', 'كلمة السر 8 أحرف على الأقل');
      if (v.password && !c.mgrId) return 'لا يوجد مدير لهذا العميل';
      formWait(true);
      (async () => {
        const { error } = await SB.from('organizations').update({ name: v.name, kind: v.kind, status: v.status, demo: v.demo === '1', trial_ends_at: v.trial ? v.trial + 'T23:59:59+03:00' : null }).eq('id', id);
        if (error) throw new Error('تعذّر الحفظ');
        if (v.password) await acctFn('set_password', { org_id: id, user_id: c.mgrId, password: v.password });
      })().then(() => { closeForm(); AU.clients = null; AU.clientsAt = 0; render(); toast(v.password ? 'تم حفظ العميل ' + v.name + ' وتغيير كلمة سر المدير' : 'تم حفظ العميل: ' + v.name); })
        .catch(e => { formWait(false); srvErr(e.message); });
      return 'wait';
    },
    // لا حذف لعميل (0.14.0): يُوقف من خانة الحالة وتبقى بياناته
  });
}
function orgLine() { const o = AU.org; if (!o) return ''; const s = ORG_ST[o.status] || ['info', o.status]; const te = o.status === 'trial' && o.trial_ends_at ? ' حتى ' + dmy(String(o.trial_ends_at).slice(0, 10)) : ''; return `${st(s[0], s[1] + te)}`; }

/* المستخدمون: يراهم ويديرهم مدير المنشأة */
function cloudUsersSection() {
  const act = U.list.filter(u => u.active).length;
  return `<section class="card pad"><div class="bar"><h2 style="margin:0">المستخدمون والصلاحيات</h2><button class="btn" data-act="addMember">+ مستخدم</button></div>
    <p class="mute" style="margin:6px 0 10px">كل مستخدم يدخل بجواله وكلمة سره، ويرى ما يسمح به دوره وعقاراته فقط، والخادم يفرض ذلك. وأي تغيير هنا يسري دون خروجه ودخوله. ${act} مستخدم فعّال${AU.org.users_limit ? ' من ' + AU.org.users_limit + ' في باقتك' : ''}.</p>
    <div class="ulist">${U.list.map(u => `<button class="urow mrow" data-act="editMember" data-id="${esc(u.id)}">${avatar(u.id, u.name, ' ink')}
      <span class="mi"><b>${esc(u.name)}${u.id === U.cur ? ' <small class="you">(أنت)</small>' : ''}</b><small>${esc(CROLES[u.role] || u.role)} · ${esc(CROLE_TIP[u.role] || '')}</small>
      ${u.role === 'guard' || AX.on && u.role !== 'manager' ? `<small>العقارات: ${esc(memScope(u))}</small>` : ''}${memGr(u) ? `<small>مُنح أيضاً: ${esc(memGr(u))}</small>` : ''}${AX.on && memOps(u) ? `<small>${esc(memOps(u))}</small>` : ''}<small><bdi dir="ltr">${esc(showPhone(u.phone))}</bdi></small></span>
      <span class="ms">${closeOf(u.id) ? st('vac', 'يطلب إغلاق حسابه') : ''}${u.active ? st('ok', 'فعّال') : st('late', 'موقوف')}</span></button>`).join('')}</div></section>`;
}
const memberProps = () => L('props').filter(p => isUuid(p.id)).sort((a, b) => a.name.localeCompare(b.name, 'ar'));
const roleOpts = () => Object.entries(CROLES).map(([v, t]) => ({ v, t: t + ' (' + CROLE_TIP[v] + ')' }));
// 0.64.0: نطاق الموظف (كل العقارات أو عقارات محددة) وما يمنحه المدير فوق دوره
const GRANTS = { ids: 'رقم الهوية الكامل', docs: 'المستندات الموقّعة' };
const memScope = u => u.all ? 'كل العقارات' : (u.propIds || []).map(id => prop(id)?.name).filter(Boolean).join('، ') || '-';
const memGr = u => u.role === 'manager' || u.role === 'maint' ? '' : Object.keys(GRANTS).filter(k => (u.perms || {})[k] === true).map(k => GRANTS[k]).join('، ');
const scopeFields = () => [
  ...(AX.on ? [{ k: 'scope', label: 'العقارات التي يراها ويعمل عليها', type: 'select', opts: [{ v: 'all', t: 'كل العقارات، وما يُضاف لاحقاً' }, { v: 'some', t: 'عقارات محددة' }], blank: '- اختر -', full: 1 }] : []),
  { k: 'propIds', label: AX.on ? 'العقارات المحددة' : 'العقارات المخصصة (للحارس والمندوب)', type: 'checks', all: 1, opts: memberProps().map(p => ({ v: p.id, t: p.name })), full: 1 },
  ...(AX.on ? [{ k: 'gr', label: 'يُمنح أيضاً (بدونهما يرى آخر 4 أرقام من الهوية، ولا يفتح ملفات العقود والهويات والمستندات الموقّعة)', type: 'checks', opts: Object.entries(GRANTS).map(([v, t]) => ({ v, t })), full: 1 }, { k: 'ops', label: 'ما يُسمح له به', type: 'ops', full: 1 }] : [])];
// 0.65.0: جدول الصلاحيات في نافذة المستخدم. يبدأ بأصل الدور، وتُحفظ الفروق عنه وحدها
const OPS_S = [['props', 'العقارات والوحدات'], ['people', 'المستأجرون والعقود'], ['txns', 'السندات'], ['maint', 'الصيانة'], ['docs', 'المستندات'], ['settings', 'الإعدادات']];
const OPS_O = [['view', 'عرض'], ['create', 'إضافة'], ['edit', 'تعديل'], ['void', 'إلغاء'], ['export', 'تصدير']];
const opsDiff = (r, ops) => OPK.filter(k => opRule(r, k) && (opRule(r, k) === 'on') !== (opRule(r, k) === 'on' ? (ops || {})[k] !== false : (ops || {})[k] === true));
const opName = k => { const [a, b] = k.split('.'); return a === 'settings' ? 'الإعدادات' : OPS_O.find(x => x[0] === b)[1] + ' ' + OPS_S.find(x => x[0] === a)[1]; };
const memOps = u => { if (u.role === 'manager') return ''; const d = opsDiff(u.role, (u.perms || {}).ops), f = w => d.filter(k => opRule(u.role, k) === w).map(opName).join('، '), a = f('off'), b = f('on'); return [a && 'مسموح له أيضاً: ' + a, b && 'ممنوع عنه: ' + b].filter(Boolean).join(' · '); };
function opsTable(role, ops) {
  const rows = OPS_S.filter(([s]) => OPS_O.some(([o]) => opRule(role, s + '.' + o)));
  const cell = (s, o) => { const k = s + '.' + o, x = opRule(role, k);
    if (!x) return `<td>${o === 'view' && s !== 'settings' ? '<b class="op-f" title="ثابت لهذا الدور">✓</b>' : '<span class="op-n">-</span>'}</td>`;
    const on = x === 'on' ? (ops || {})[k] !== false : (ops || {})[k] === true; return `<td><label title="${esc(opName(k))}"><input type="checkbox" name="ops" value="${k}" data-d="${x === 'on' ? 1 : 0}" aria-label="${esc(opName(k))}"${on ? ' checked' : ''}></label></td>`; };
  const tip = 'العلامة ✓ عرض ثابت للدور. «إلغاء» تشمل الأرشفة. السند بعد يوم تسجيله، والخصم على العقد، والمستخدمون، ونقل إدارة العقار: للمدير وحده دائماً. «الإعدادات» هي اسم الشركة والشعار والطباعة وبنود العقد. منع «التصدير» يوقف Excel والملفات المضغوطة والنسخة الاحتياطية، ولا يمنع نسخ ما يظهر على الشاشة.';
  return `<div class="opt"><table><thead><tr><th>القسم <span class="itip" role="button" tabindex="0" data-tip="${esc(tip)}" aria-label="شرح">ⓘ</span></th>${OPS_O.map(o => `<th>${o[1]}</th>`).join('')}</tr></thead><tbody>${rows.map(([s, t]) => `<tr><th>${t}</th>${OPS_O.map(([o]) => cell(s, o)).join('')}</tr>`).join('')}</tbody></table></div>
    <div class="op-b"><b class="op-c"></b><button type="button" class="btn alt" data-opsreset="1">رجوع لأصل الدور</button></div>`;
}
function opsMark(w) {
  const all = [...w.querySelectorAll('input[name=ops]')]; let n = 0;
  // من لا يرى القسم لا يعمل فيه
  all.forEach(i => { const s = i.value.split('.')[0], v = all.find(x => x.value === s + '.view'); i.disabled = !!v && v !== i && !v.checked; const df = i.checked !== (i.dataset.d === '1'); i.closest('td').classList.toggle('op-df', df); if (df) n++; });
  w.querySelector('.op-c').textContent = n ? 'مختلف عن أصل الدور: ' + n : 'كما هو أصل الدور'; w.querySelector('[data-opsreset]').hidden = !n;
}
const opsVals = v => { const w = $('#frm').querySelector('.opx'); return w ? Object.fromEntries([...w.querySelectorAll('input[name=ops]')].map(i => [i.value, i.checked])) : {}; };
$('#frm').addEventListener('click', e => { const b = e.target.closest('[data-opsreset]'); if (!b) return; const w = b.closest('.opx'); w.querySelectorAll('input[name=ops]').forEach(i => i.checked = i.dataset.d === '1'); opsMark(w); });
// الخانات تتبع الدور: المدير يرى كل شيء، والحارس عقارات محددة دائماً، والصيانة لا تُمنح
let scopeU0 = {};
function scopeLive(frm) {
  if (!AX.on) return; const role = frm.querySelector('[name=role]').value, sc = frm.querySelector('[name=scope]').value;
  const show = (k, on) => { const i = frm.querySelector(`[name="${k}"]`), b = i && (i.closest('.f-full') || i.closest('.field') || i.closest('label')); if (b) b.hidden = !on; };
  show('scope', role !== 'manager' && role !== 'guard'); show('propIds', role === 'guard' || role !== 'manager' && sc === 'some'); show('gr', role !== 'manager' && role !== 'maint');
  const w = frm.querySelector('.opx'); if (!w) return; w.closest('.f-full,.field').hidden = role === 'manager'; if (role === 'manager') { w.innerHTML = ''; w.dataset.r = role; return; }
  if (w.dataset.r !== role) { w.innerHTML = opsTable(role, role === scopeU0.role ? scopeU0.ops : null); w.dataset.r = role; } opsMark(w);
}
function scopeErr(v) {
  if (v.role === 'guard' && !v.propIds.length) return bad('propIds', 'اختر عقاراً واحداً على الأقل للحارس أو المندوب');
  if (!AX.on || v.role === 'manager' || v.role === 'guard') return '';
  return !v.scope ? bad('scope', 'اختر كل العقارات أو عقارات محددة') : v.scope === 'some' && !v.propIds.length ? bad('propIds', 'اختر عقاراً واحداً على الأقل، أو «كل العقارات»') : '';
}
const scopeVals = v => { const all = AX.on ? v.role === 'manager' || v.role !== 'guard' && v.scope === 'all' : v.role !== 'guard';
  return { all, props: all ? [] : v.propIds, perms: { ...Object.fromEntries((v.gr || []).map(k => [k, true])), ops: opsVals() } }; };
function addMember() {
  scopeU0 = {};
  openForm({ title: 'مستخدم جديد', values: { role: 'accountant', propIds: [], gr: [] }, saveText: 'إضافة', live: scopeLive, fields: [
    { k: 'name', label: 'الاسم', req: 1 }, { k: 'phone', label: 'رقم الجوال', type: 'tel', req: 1 },
    { k: 'role', label: 'الدور', type: 'select', opts: roleOpts(), req: 1, full: 1 },
    { k: 'password', label: 'كلمة السر المؤقتة (8 أحرف على الأقل)', type: 'text', full: 1 },
    ...scopeFields()],
    onSave: v => {
      const ph = normPhone(v.phone); if (!ph) return bad('phone', 'اكتب رقم الجوال صحيحاً مع مفتاح الدولة');
      const se = scopeErr(v), sv = scopeVals(v); if (se) return se;
      if (U.list.some(u => u.phone === ph)) return bad('phone', 'هذا الجوال موجود في المنشأة');
      formWait(true);
      acctFn('add_member', { org_id: AU.org.id, name: v.name, phone: ph, role: v.role, password: v.password, prop_ids: sv.props, ...(AX.on ? { all: sv.all, perms: sv.perms } : {}) })
        .then(async r => { closeForm(); await loadMembers(); render(); toast('تمت إضافة المستخدم: ' + v.name + (r.existing_user ? '. له حساب سابق فيدخل بكلمة سره الحالية' : '. أعطه جواله وكلمة السر المؤقتة')); })
        .catch(e => { formWait(false); srvErr(e.message); });
      return 'wait';
    } });
}
// 0.63.0: تعديل العضوية وإيقافها وإزالتها بدوال الخادم وحدها (ملف 042)، وهي التي تفحص وتسجّل. الجدول لا يقبل كتابة من المتصفح
async function memberFn(fn, args) {
  const { error } = await SB.rpc(fn, { p_org: AU.org.id, ...args });
  if (error) throw new Error(/[\u0600-\u06FF]/.test(error.message || '') ? error.message : 'تعذّر الحفظ، تحقق من الإنترنت ثم حاول');
}
function editMember(id) {
  const o = U.list.find(x => x.id === id); if (!o) return; const self = id === U.cur; scopeU0 = { role: o.role, ops: (o.perms || {}).ops };
  openForm({ title: 'المستخدم: ' + o.name, values: { role: o.role, propIds: o.propIds, scope: o.all ? 'all' : 'some', gr: Object.keys(GRANTS).filter(k => (o.perms || {})[k] === true), active: o.active ? '1' : '0', phone: o.phone ? '+' + o.phone : '' }, live: scopeLive, fields: [
    ...(self || !SEC.phone ? [] : [{ k: 'phone', label: 'رقم الجوال (اسم الدخول)', type: 'tel', req: 1 }]),
    { k: 'role', label: 'الدور', type: 'select', opts: roleOpts(), req: 1, full: 1 },
    { k: 'active', label: 'الحالة', type: 'select', opts: [{ v: '1', t: 'فعّال' }, { v: '0', t: 'موقوف (لا يستطيع الدخول للمنشأة)' }], full: 1 },
    { k: 'password', label: 'كلمة سر جديدة (اتركها فارغة إن لم تغيّرها)', type: 'text', full: 1 },
    ...(self || !ACC.dev ? [] : [{ k: 'out', label: 'أجهزته', type: 'checks', opts: [{ v: '1', t: 'إخراجه الآن من كل أجهزته' }], full: 1 }]),
    ...scopeFields()],
    deleteText: 'إزالة من المنشأة',
    onSave: v => {
      const se = scopeErr(v), sv = scopeVals(v); if (se) return se;
      if (v.password && v.password.length < 8) return bad('password', 'كلمة السر 8 أحرف على الأقل');
      const ph = 'phone' in v ? normPhone(v.phone) : ''; if (ph === null) return bad('phone', 'اكتب رقم الجوال صحيحاً مع مفتاح الدولة');
      formWait(true);
      (async () => {
        if (ph && ph !== o.phone) await acctFn('set_phone', { org_id: AU.org.id, user_id: id, phone: ph });
        await memberFn('member_update', { p_user: id, p_role: v.role, p_active: v.active === '1', p_props: sv.props, ...(AX.on ? { p_all: sv.all, p_perms: sv.perms } : {}) });
        if (v.password) await acctFn('set_password', { org_id: AU.org.id, user_id: id, password: v.password });
        if ((v.out || []).length) { const x = await SB.rpc('acc_user_end', { p_user: id }); if (x.error) throw new Error('حُفظ الباقي، ولم يُخرج من أجهزته: ' + (/[\u0600-\u06FF]/.test(x.error.message || '') ? x.error.message : 'تعذّر الاتصال')); return x.data; }
      })().then(async n => { closeForm(); await loadMembers(); render(); toast(n != null ? (n ? 'أُخرج ' + o.name + ' من أجهزته' : 'لا توجد أجهزة داخلة بحساب ' + o.name) : v.password ? 'تم حفظ المستخدم ' + o.name + ' وتغيير كلمة سره' : 'تم حفظ المستخدم: ' + o.name); })
        .catch(e => { formWait(false); srvErr(e.message); });
      return 'wait';
    },
    onDelete: () => {
      formWait(true); $('#ferr').textContent = '';
      memberFn('member_remove', { p_user: id }).then(async () => { closeForm(); await loadMembers(); render(); toast('تمت إزالة ' + o.name + ' من المنشأة'); })
        .catch(e => { formWait(false); srvErr(e.message); });
      return 'wait';
    },
    delAsk: () => ({ title: 'إزالة ' + o.name + ' من المنشأة', okText: 'تأكيد الإزالة', rows: [['الدور', ROLES[o.role]], ['الجوال', o.phone ? '+' + o.phone : ''], ['النتيجة', 'لا يستطيع الدخول إلى المنشأة، ويبقى ما سجّله باسمه']] }) });
}
function formWait(b) { const s = $('#frm button[type=submit]'), d = $('#frm [data-fact=del]'); if (d) d.disabled = b; if (s) { s.disabled = b; if (b) { s.dataset.t = s.textContent; s.textContent = 'لحظة…'; } else if (s.dataset.t) s.textContent = s.dataset.t; } }

/* صاحب النظام: فتح حساب عميل جديد */
const TRIALS = [{ v: '7', t: 'أسبوع' }, { v: '14', t: 'أسبوعان' }, { v: '30', t: 'شهر' }, { v: '60', t: 'شهران' }, { v: '92', t: '3 أشهر' }, { v: 'custom', t: 'عدد أيام محدد' }];
const trialTxt = d => { const x = TRIALS.find(t => +t.v === d); return x ? x.t : d + ' يوم'; };
function addClient() {
  openForm({ title: 'عميل جديد', values: { org_kind: 'office', trial: '92' }, saveText: 'فتح الحساب', fields: [
    { k: 'org_name', label: 'اسم المنشأة', req: 1, full: 1 }, { k: 'org_kind', label: 'النوع', type: 'select', opts: [{ v: 'office', t: 'مكتب إدارة عقارات' }, { v: 'owner', t: 'مالك عقار' }], full: 1 },
    { k: 'name', label: 'اسم المدير', req: 1 }, { k: 'phone', label: 'جوال المدير', type: 'tel', req: 1 },
    { k: 'password', label: 'كلمة السر المؤقتة للمدير (8 أحرف على الأقل)', type: 'text', full: 1 },
    { k: 'trial', label: 'مدة التجربة', type: 'select', opts: TRIALS }, { k: 'days', label: 'عدد الأيام (عند اختيار عدد محدد)', type: 'number' }],
    onSave: v => {
      const ph = normPhone(v.phone); if (!ph) return bad('phone', 'اكتب رقم الجوال صحيحاً مع مفتاح الدولة');
      const days = v.trial === 'custom' ? Math.round(num(v.days)) : +v.trial;
      if (!(days >= 1 && days <= 3650)) return bad('days', 'اكتب عدد أيام التجربة من 1 إلى 3650');
      formWait(true);
      acctFn('create_client', { org_name: v.org_name, org_kind: v.org_kind, name: v.name, phone: ph, password: v.password, trial_days: days })
        .then(r => { closeForm(); AU.clients = null; AU.clientsAt = 0; render(); toast((r.existing_user ? 'فُتح الحساب. للمدير حساب سابق فيدخل بكلمة سره الحالية' : 'فُتح حساب العميل') + ' · تجربة ' + trialTxt(days)); })
        .catch(e => { formWait(false); srvErr(e.message); });
      return 'wait';
    } });
  const tg = () => daysTgl('#f_trial', 'custom');
  tg(); $('#f_trial').addEventListener('change', tg);
}

/* ---------- أيقونات الشريط العلوي (نفس رسوم نظام الصرف) ---------- */
const TI = {
  chat: 'M21 12a8 8 0 0 1-11.6 7.1L4 20l1-4.6A8 8 0 1 1 21 12zM8.5 12h.01M12 12h.01M15.5 12h.01',
  dl: 'M12 3v12M7 10l5 5 5-5M5 21h14',
  xls: 'M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9zM14 3v6h6M8 13l4 5M12 13l-4 5',
  cols: 'M4 4h16v16H4zM9.5 4v16M14.5 4v16',
  search: 'M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM21 21l-4.3-4.3', snd: 'M4 9v6h4l5 4V5L8 9zM16.5 8.5a5 5 0 0 1 0 7M19 6a8.5 8.5 0 0 1 0 12', mute: 'M4 9v6h4l5 4V5L8 9zM17 9.5l5 5M22 9.5l-5 5', bell: 'M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9M10.3 21a1.94 1.94 0 0 0 3.4 0',
  print: 'M6 9V3h12v6M6 18H4a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2h-2M6 14h12v8H6z',
  sun: 'M12 17a5 5 0 1 0 0-10 5 5 0 0 0 0 10zM12 1v2M12 21v2M4.2 4.2l1.4 1.4M18.4 18.4l1.4 1.4M1 12h2M21 12h2M4.2 19.8l1.4-1.4M18.4 5.6l1.4-1.4',
  moon: 'M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8z', out: 'M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4M16 17l5-5-5-5M21 12H9',
  menu: 'M3 6h18M3 12h18M3 18h18', kebab: 'M12 5h.01M12 12h.01M12 19h.01', table: 'M3 5h18v14H3zM3 10h18M3 15h18M9 5v14', pie: 'M21 12A9 9 0 1 1 12 3v9zM15 2.5A9 9 0 0 1 21.5 9H15z', cash: 'M2 6h20v12H2zM12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6M6 12h.01M18 12h.01', more: 'M5 12h.01M12 12h.01M19 12h.01', back: 'M5 12h14M13 6l6 6-6 6'
};
const WA_ICON = '<svg viewBox="0 0 24 24" width="22" height="22" fill="#25D366" aria-hidden="true"><path d="M12 2a10 10 0 0 0-8.5 15.2L2 22l4.9-1.5A10 10 0 1 0 12 2zm5.8 14.2c-.2.7-1.4 1.3-2 1.4-.5.1-1.2.2-3.5-.7-2.9-1.1-4.8-4.1-5-4.3-.1-.2-1.2-1.6-1.2-3s.7-2.1 1-2.4c.3-.3.6-.4.8-.4h.6c.2 0 .4 0 .6.5.2.6.8 2 .9 2.1.1.2.1.3 0 .5-.6 1.2-1.2 1.1-.6 2 .9 1.6 1.7 2.1 3 2.7.2.1.4.1.5-.1.2-.2.7-.8.9-1.1.2-.3.4-.2.6-.1.2.1 1.5.7 1.8.9.3.1.4.2.5.3.1.2.1.9-.1 1.6z"/></svg>';
const waNum = n => { let d = String(n || '').replace(/\D/g, '').replace(/^00/, ''); if (d.length === 8) return '965' + d; if (/^\s*(\+|00)/.test(String(n || ''))) return d; const x = parsePhone(orgCC(), n); return x ? x.cc + x.loc : d; };
const WK = CFG.work || { hours: 0, base: 0, extra: 0, at: '', since: '' };
const dmy = d => String(d || '').slice(0, 10).split('-').reverse().join('-');
function workAdj() { try { const v = Number(localStorage.getItem(LS + '-workbase')); return isFinite(v) ? v : 0; } catch (e) { return 0; } }
const workTotal = () => Math.round(workAdj() + (+WK.hours || 0));
const workTip = () => { const adj = workAdj(); return `≈ ${workTotal()} ساعة عمل منذ ${dmy(WK.since)}: ${WK.base} حتى ${dmy(WK.at)} + ${WK.extra} بعده (وقت المحادثات + 25% للتجربة)${adj ? ` + ${adj} تعديل يدوي` : ''}`; };
const isDark = () => document.documentElement.getAttribute('data-theme') === 'dark';
const THEMES = [['light', 'نهاري', '#F7F6F2'], ['dark', 'ليلي', '#10161D'], ['gold', 'ذهبي', '#6B4A1E'], ['teal', 'تركواز', '#00656B'], ['royal', 'أزرق ملكي', '#1E3A5F'], ['emerald', 'أخضر زمردي', '#1F5C3F'], ['maroon', 'عنابي', '#6B1F2A'], ['slate', 'رمادي أنيق', '#3A4652'], ['rose', 'وردي', '#8E3B5C'], ['lavender', 'بنفسجي', '#4A3B6B'], ['mauve', 'موف', '#6B4060']];
const curTheme = () => document.documentElement.getAttribute('data-theme') || 'light';
const themeName = () => (THEMES.find(t => t[0] === curTheme()) || THEMES[0])[1];

/* ---------- الإشعارات ---------- */
function notifs() {
  if (isSA()) return saNotifs();
  const t = today(), ids = new Set(myProps().map(p => p.id)), out = [];
  const inMine = l => ids.has(unit(l.unitId)?.propId);
  L('leases').filter(inMine).map(l => ({ l, a: lateA(l) })).filter(x => x.a > EPS).sort((a, b) => b.a - a.a).forEach(x => out.push({ g: 'late', l: x.l, a: x.a }));
  // دخول الضيوف اليوم وغداً
  L('leases').filter(l => inMine(l) && isBk(l) && !bkOff(l) && l.start >= t && l.start <= addD(t, 1)).sort((a, b) => a.start.localeCompare(b.start)).forEach(l => out.push({ g: 'bkin', l }));
  if (!isGuard()) {
    L('leases').filter(l => inMine(l) && !isBk(l) && !swNew(l) && l.end && l.end >= t && l.end <= addD(t, 60)).sort((a, b) => a.end.localeCompare(b.end)).forEach(l => out.push({ g: 'end', l }));
    L('leases').filter(l => inMine(l) && heldOn(l)).sort((a, b) => a.end.localeCompare(b.end)).forEach(l => out.push({ g: 'held', l }));
    L('maint').filter(m => m.status !== 'done' && ids.has(m.propId)).forEach(m => out.push({ g: 'mnt', m }));
    ACC.close.forEach(c => out.push({ g: 'close', c }));
    L('units').filter(u => inDsp(u) && ids.has(u.propId) && u.dispute.hearing && u.dispute.hearing >= t && u.dispute.hearing <= addD(t, 3)).sort((a, b) => a.dispute.hearing.localeCompare(b.dispute.hearing)).forEach(u => out.push({ g: 'dsp', u }));
    L('units').filter(u => u.landTo && u.land && ids.has(u.propId) && licDue(licOf(u))).sort((a, b) => a.landTo.localeCompare(b.landTo)).forEach(u => out.push({ g: 'lic', u }));
  }
  return out;
}
// المقروء (0.37.0، كنظام الصرف): يُحفظ على هذا الجهاز لكل مستخدم ومنشأة. مفتاح الإشعار فيه تاريخه، والمتأخر يُحفظ بمبلغه، فيعود غير مقروء إذا تغيّر الموعد أو زاد المبلغ
const ntfKey = n => n.g === 'bad' ? 'bad:' + n.b.x.grp + ':' + n.b.x.id : n.g === 'trial' ? 'trial:' + n.t.id + ':' + n.t.trial_ends_at : n.g === 'close' ? 'close:' + n.c.user_id + ':' + n.c.at : n.g === 'mnt' ? 'mnt:' + n.m.id : n.g === 'dsp' ? 'dsp:' + n.u.id + ':' + n.u.dispute.hearing : n.g === 'lic' ? 'lic:' + n.u.id + ':' + n.u.landTo + (n.u.landTo < today() ? ':x' : '') : n.g === 'end' || n.g === 'held' ? n.g + ':' + n.l.id + ':' + n.l.end : n.g === 'bkin' ? 'bkin:' + n.l.id + ':' + n.l.start : 'late:' + n.l.id;
const ntfLs = k => LS0 + '-ntf-' + k + '-' + (CLOUD ? (AU.user?.id || '') + '-' + (AU.org?.id || '') : U.cur || '');
const ntfRead = () => { try { return JSON.parse(localStorage.getItem(ntfLs('read')) || '{}') || {}; } catch (e) { return {}; } };
const ntfNew = (n, rd) => { const v = rd[ntfKey(n)]; return v == null || n.g === 'late' && n.a > v + EPS; };
const ntfUnread = ns => { const rd = ntfRead(); return ns.filter(n => ntfNew(n, rd)); };
const ntfHide = () => { try { return localStorage.getItem(ntfLs('hide')) !== '0'; } catch (e) { return true; } };
// keys: مفاتيح بعينها، أو null للكل. on = false يعيدها غير مقروءة
function ntfMark(keys, on = true) {
  const rd = ntfRead(), ns = notifs();
  ns.forEach(n => { const k = ntfKey(n); if (keys && !keys.includes(k)) return; delete rd[k]; if (on) rd[k] = n.g === 'late' ? n.a : 1; });
  try { localStorage.setItem(ntfLs('read'), JSON.stringify(Object.fromEntries(Object.entries(rd).slice(-3000)))); } catch (e) {}
}
function ntfDraw() { renderTools(); if (panelK === 'bell') $('#tbPanel').innerHTML = panelHtml('bell'); }
let ntfAll = new Set();
function bellHtml() {
  const all = notifs(), rd = ntfRead(), hide = ntfHide(), ns = hide ? all.filter(n => ntfNew(n, rd)) : all, un = all.some(n => ntfNew(n, rd));
  const lv = AE ? AE.LEVELS.find(l => l[0] === +AE.prefs().notify) || AE.LEVELS[0] : null;
  const row = (n, act, id, body) => { const nw = ntfNew(n, rd), k = esc(ntfKey(n)); return `<div class="ntf${nw ? ' new' : ''}"><button type="button" class="pi" data-act="${act}" data-id="${esc(id)}" data-nk="${k}">${body}</button><button type="button" class="ntf-r" data-act="${nw ? 'ntfOk' : 'ntfNo'}" data-id="${k}" title="${nw ? 'تعليم كمقروء' : 'إرجاعه غير مقروء'}">${nw ? 'مقروء' : 'غير مقروء'}</button></div>`; };
  const grp = (g, title, f) => { const xs = ns.filter(n => n.g === g), full = ntfAll.has(g); return xs.length ? `<div class="pgrp">${title} (${xs.length})</div>` + (full ? xs : xs.slice(0, 8)).map(f).join('') + (xs.length > 8 && !full ? `<button type="button" class="pi ntf-more" data-act="ntfMore" data-id="${g}">عرض الباقي (${xs.length - 8})</button>` : '') : ''; };
  const who = l => whoHtml(ten(l.tenantId)?.name, unit(l.unitId));
  return `<div class="ntf-h"><h3>الإشعارات</h3>${lv ? `<button type="button" class="ntf-i" data-act="ntfSnd" title="صوت الإشعارات: ${lv[1]}. اضغط لتغييره">${svg(lv[0] ? TI.snd : TI.mute, 20)}<span>${lv[1]}</span></button>` : ''}<button type="button" class="ntf-i x" data-act="ntfX" title="إغلاق" aria-label="إغلاق">×</button></div>
  ${ns.length ? '' : `<p class="ntf-e">${all.length ? 'لا توجد إشعارات غير مقروءة' : 'لا توجد إشعارات'}</p>`}
  ${grp('bad', 'دخول خاطئ خلال 7 أيام', n => row(n, 'saGo', 'sec', `<span>${laWho(n.b.x)}<br><small>${n.b.x.known ? '' : 'غير مسجّل · '}<span class="nw">${esc(dtTxt(n.b.x.at))}</span></small></span>${st(n.b.lock ? 'late' : 'vac', n.b.lock ? 'قُفل الدخول' : laCnt(n.b.n, 'محاولة واحدة', 'محاولتان', 'محاولات', 'محاولة'))}`))}
  ${grp('trial', 'تجارب تنتهي خلال 14 يوماً', n => row(n, 'editClient', n.t.id, `<span>${esc(n.t.name)}</span>${st('vac', dmy(String(n.t.trial_ends_at).slice(0, 10)))}`))}
  ${grp('close', 'طلبات إغلاق حساب', n => row(n, isSA() ? 'saGo' : 'editMember', isSA() ? 'over' : n.c.user_id, `<span>${esc(n.c.name)}${n.c.note ? `<br><small>${esc(n.c.note)}</small>` : ''}</span>${st('late', 'يطلب الإغلاق')}`))}
  ${grp('bkin', 'دخول ضيوف اليوم وغداً', n => row(n, 'bk', n.l.id, who(n.l) + st(...bkState(n.l).slice(0, 1), n.l.start === today() ? 'اليوم' : 'غداً')))}
  ${grp('late', 'متأخرات إيجار', n => row(n, 'qcOpen', n.l.id, who(n.l) + st('late', kd(n.a))))}
  ${grp('held', 'عقود منتهية والمستأجر باقٍ', n => row(n, 'unit', n.l.unitId, who(n.l) + st('held', 'انتهى ' + dmy(n.l.end))))}
  ${grp('end', 'عقود تنتهي خلال 60 يوماً', n => row(n, 'unit', n.l.unitId, who(n.l) + st('vac', dmy(n.l.end))))}
  ${grp('dsp', 'جلسات نزاع خلال 3 أيام', n => row(n, 'unit', n.u.id, `<span>${esc(unitLabel(n.u))}<br><small>${esc(n.u.dispute.stage || '')}${n.u.dispute.court ? ' · ' + esc(n.u.dispute.court) : ''}</small></span>${st('dsp', dmy(n.u.dispute.hearing))}`))}
  ${grp('lic', 'تراخيص شاليهات تحتاج تجديداً', n => row(n, 'unit', n.u.id, `<span>${esc(unitLabel(n.u))}<br><small>اطلب من صاحب الشاليه تجديد الترخيص</small></span>${st(n.u.landTo < today() ? 'late' : 'vac', (n.u.landTo < today() ? 'انتهى ' : 'ينتهي ') + dmy(n.u.landTo))}`))}
  ${grp('mnt', 'صيانة مفتوحة', n => row(n, 'editMaint', n.m.id, `<span>${esc(n.m.title)}<br><small>${esc(n.m.unitId ? unitLabel(unit(n.m.unitId)) : prop(n.m.propId)?.name)}</small></span>${mst(n.m)}`))}
  ${all.length ? `<div class="ntf-f"><button type="button" class="btn alt" data-act="ntfOkAll"${un ? '' : ' disabled title="كل الإشعارات مقروءة"'}>تعليم الكل كمقروء</button><button type="button" class="btn alt" data-act="ntfTog">${hide ? 'إظهار المقروء' : 'إخفاء المقروء'}</button></div>` : ''}`;
}
function panelHtml(k) {
  if (k === 'theme') { const cur = curTheme(); return `<h3>الثيم</h3><div class="th-grid">${THEMES.map(([v, t, c]) => `<button class="th-i${cur === v ? ' on' : ''}" data-act="setTheme" data-id="${v}"><i style="background:${c}"></i><b>${t}</b>${cur === v ? '<small>الحالي</small>' : ''}</button>`).join('')}</div>`; }
  if (k === 'acc') { 
    return `${CLOUD && AU.org ? `<div class="org-box"><b>${esc(AU.org.name)}</b><div>${orgLine()}</div>${AU.orgs.length > 1 ? '<button class="btn sm alt" data-act="switchOrg">تبديل المنشأة</button>' : ''}</div>` : ''}
    ${isGuard() || isSA() || isMaint() ? '' : '<a class="pi" href="#settings">الإعدادات</a>'}${CLOUD ? '<a class="pi" href="#security">الأمان وسجل الدخول</a>' : ''}${standalone() ? '' : `<button class="pi" data-act="installApp"><span style="display:flex;align-items:center;gap:8px">${svg(TI.dl)}تثبيت التطبيق</span></button>`}`; }
  return bellHtml();
}
let panelK = '';
function openPanel(k) { ntfAll = new Set(); if (panelK === k) { closePanels(); return; } closePanels(); panelK = k; if (k === 'bell' && ACC.dev) accCloses(); $('#tbPanel').innerHTML = panelHtml(k); $('#tbPanel').classList.toggle('p-acc', k === 'acc'); $('#tbPanel').classList.toggle('p-bell', k === 'bell'); $('#tbPanel').hidden = false; placeAcc(); renderTools(); }
// قائمة الحساب ملاصقة لبطاقة الحساب: بجانبها على الكمبيوتر، وفوقها على الجوال
function placeAcc() { const pn = $('#tbPanel'), c = document.querySelector('.nav-user'); pn.style.bottom = '';
  if (panelK !== 'acc' || !c) return; const r = c.getBoundingClientRect(), wide = !matchMedia('(max-width:900px)').matches;
  pn.style.bottom = Math.max(8, innerHeight - (wide ? r.bottom : r.top - 6)) + 'px'; }
function closePanels() { panelK = ''; tbMore = false; $('#tbPanel').hidden = true; $('#searchFloat').hidden = true; $('#msheet').hidden = true; $('#msheetBg').hidden = true; renderTools(); }

/* ---------- البحث العام ---------- */
// البحث الذكي (كالصرف): أ إ آ ٱ = ا، ة = ه، ى = ي، ؤ = و، ئ = ي، بلا تشكيل ولا تطويل، والأرقام العربية = الإنجليزية
const nz = s => String(s ?? '').replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/[۰-۹]/g, d => '۰۱۲۳۴۵۶۷۸۹'.indexOf(d)).toLowerCase().replace(/[\u064B-\u065F\u0670ـ]/g, '').replace(/[أإآٱ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي').replace(/ؤ/g, 'و').replace(/ئ/g, 'ي').replace(/\s+/g, ' ').trim();
function searchHtml(q) {
  q = nz(q); if (!q) return '<p class="mute" style="padding:8px 10px;margin:0">اكتب اسم عقار أو رقم وحدة أو اسم مستأجر أو ' + ctry().id[0] + ' أو الهاتف.</p>';
  const ps = L('props').filter(p => nz(p.name + ' ' + (p.area || '')).includes(q)).slice(0, 5);
  const us = L('units').filter(u => indep(u) && nz(u.no) === q || nz(u.no).startsWith(q) && indep(u)).slice(0, 8);
  const ts = L('tenants').filter(t => nz(t.name).includes(q) || (t.civil && q.length > 3 && nz(t.civil).includes(q)) || (t.phone && String(t.phone).replace(/\D/g, '').includes(q.replace(/\D/g, '') || '§'))).slice(0, 8);
  const cs = q.length < 2 && !/\d/.test(q) ? [] : Object.values(S.leases).filter(l => !inArch(l) && (l.no && nz(l.no).includes(q)) || !inArch(l) && (l.oldNo && nz(l.oldNo).includes(q))).slice(0, 6);
  const row = (act, id, a, b, c = '') => `<button class="pi" data-act="${act}" data-id="${esc(id)}"><span>${a}<br><small>${b}</small></span>${c}</button>`;
  const out = (ps.length ? '<div class="pgrp">العقارات</div>' + ps.map(p => row('openProp', p.id, esc(p.name), esc(ptype(p).t + (p.area ? ' · ' + p.area : '')))).join('') : '')
    + (us.length ? '<div class="pgrp">الوحدات</div>' + us.map(u => { const s = uStatus(u); return row('unit', u.id, 'وحدة ' + esc(u.no), esc(prop(u.propId)?.name), st(s.k, s.t)); }).join('') : '')
    + (ts.length ? '<div class="pgrp">المستأجرون</div>' + ts.map(t => row('stmtTen', t.id, esc(t.name), esc([idT(t.civil), t.phone].filter(Boolean).join(' · ')), arrState(tenantArrears(t.id), tenantLate(t.id), tenantLeases(t.id).some(leaseOn) && tenantLeases(t.id).filter(leaseOn).every(freeNow), sum(tenantLeases(t.id), depLate), sum(tenantLeases(t.id), depShort)))).join('') : '')
    + (cs.length ? '<div class="pgrp">العقود</div>' + cs.map(l => row('doc', leaseDocId(l.id), esc(withNo(isBk(l) ? 'حجز' : 'عقد', l.no)) + (l.oldNo ? ' · السابق ' + esc(l.oldNo) : ''), esc([ten(l.tenantId)?.name, unitLabel(unit(l.unitId))].filter(Boolean).join(' · ')), l.void ? st('late', 'ملغي') : isBk(l) ? st(...bkState(l)) : leaseState(l))).join('') : '');
  return out || '<p class="mute" style="padding:8px 10px;margin:0">لا توجد نتائج.</p>';
}

/* ---------- الشريط العلوي والجانبي والسفلي ---------- */
function renderTools() {
  if (!me()) { $('#tools').innerHTML = ''; return; }
  const g = isGuard() || isSA() || isMaint(), nb = isGuard() || isMaint(), n = nb ? 0 : ntfUnread(notifs()).length, on = k => panelK === k ? ' on' : '';
  // نغمة عند زيادة الإشعارات بعد اكتمال تحميل بيانات المنشأة نفسها
  if (AE && SY.at && SY.org === ntfSeen.org && n > ntfSeen.n) AE.sound('notify'); if (SY.at) ntfSeen = { org: SY.org, n };
  const ml = t => `<span class="ml">${t}</span>`;
  // على الجوال (كنظام الصرف): الإشعارات ثم زر ⋮ يفتح بقية الأدوات؛ وعلى الكمبيوتر تظهر كلها. «حسابي» في القائمة الجانبية لا في الشريط العلوي
  const supX = AU.sup ? `<button type="button" class="tb-supx" data-act="closeClient" title="${esc('أنت في بيانات «' + AU.sup.name + '» بإذن ' + SUP_LV[AU.sup.level][0] + '. اضغط للرجوع إلى لوحتك')}" aria-label="إغلاق بيانات العميل"><svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"/></svg><span class="t">إغلاق بيانات العميل</span></button>` : '';
  $('#tools').innerHTML = supX + (g ? '' : `<button type="button" class="tb-collect" data-act="go" data-id="collect">${svg(TI.cash, 20)}<span class="t">تحصيل سريع</span></button>`) + (nb ? '' : `<button type="button" class="tb-ico tb-bell${on('bell')}" data-act="panel" data-id="bell" title="الإشعارات${n ? ': ' + n + ' غير مقروء' : ''}" aria-label="الإشعارات${n ? ': ' + n + ' غير مقروء' : ''}">${svg(TI.bell, 22)}${n ? `<span class="tb-badge">${n}</span>` : ''}</button>`)
    + `<button type="button" class="tb-ico tb-more${tbMore ? ' on' : ''}" data-act="tbMore" title="أدوات أخرى" aria-label="أدوات أخرى" aria-expanded="${tbMore}">${svg(TI.kebab, 24)}</button>
    <div class="tb-more-p${tbMore ? ' open' : ''}">`
    + (g ? '' : `<button type="button" class="tb-ico${$('#searchFloat').hidden ? '' : ' on'}" data-act="tbSearch" title="البحث" aria-label="البحث">${svg(TI.search, 22)}${ml('البحث')}</button>
    <button type="button" class="tb-ico tb-print" data-act="print" title="طباعة" aria-label="طباعة">${svg(TI.print, 22)}${ml('طباعة')}</button>
    <button type="button" class="tb-ico" data-act="view" data-id="${VIEW === 'info' ? 'classic' : 'info'}" title="العرض: ${VIEW === 'info' ? 'إنفوجرافيك، اضغط للتبديل إلى الكلاسيكي' : 'كلاسيكي، اضغط للتبديل إلى الإنفوجرافيك'}" aria-label="تبديل نوع العرض">${svg(VIEW === 'info' ? TI.pie : TI.table, 22)}${ml('العرض: ' + (VIEW === 'info' ? 'إنفوجرافيك' : 'كلاسيكي'))}</button>`)
    + `<button type="button" class="tb-ico${on('theme')}" data-act="panel" data-id="theme" title="الثيم: ${themeName()}" aria-label="الثيم">${svg(isDark() ? TI.moon : TI.sun, 22)}${ml('الثيم: ' + themeName())}</button></div>`;
}
let tbMore = false, ntfSeen = { org: '', n: 0 };
const NAV = [['home', 'الرئيسية', 'home'], ['tenants', 'المستأجرون', 'users'], ['leases', 'العقود', 'file'], ['money', 'المقبوضات والمصروفات', 'wallet'], ['maint', 'الصيانة', 'tool'], ['docs', 'المستندات', 'file'], ['statements', 'الكشوف', 'chart'], ['settings', 'الإعدادات', 'gear'], ['guide', 'دليل الاستخدام', 'help']];
function verHtml() { const vd = dmy(CFG.versionDate); return `<span>الإصدار ${esc(CFG.version)}${vd ? ' · ' + esc(vd) : ''}</span>${showHours() ? `<span>≈ ${workTotal()} ساعة عمل</span>` : ''}`; }
// عناصر القائمة حسب الدور: صاحب النظام لوحته وعملاؤه، والحارس التحصيل فقط
const navItems = () => isSA() ? [['admin', 'لوحة صاحب النظام', ICON.chart], ['clients', 'العملاء', ICON.users]] : isGuard() ? [['collect', 'تحصيل سريع', TI.cash]] : isMaint() ? [['maint', 'الصيانة', ICON.tool], ['guide', 'دليل الاستخدام', ICON.help]] : NAV.map(([k, t, ic]) => [k, t, ICON[ic]]);
// شارة الزاوية كما في نظام الصرف: بيان الاتصال ومعرّف المشروع لصاحب النظام وحده، والإصدار للجميع
function verBadge() {
  const ref = CLOUD ? dbRef() : '', short = ref.length > 14 ? ref.slice(0, 9) + '…' + ref.slice(-3) : ref;
  const db = CLOUD && isSA() ? `<button type="button" class="db-l1" data-act="copyRef" title="${esc('مشروع قاعدة البيانات: ' + ref + ' — اضغط للنسخ')}"><span class="db-dot ${DB_OK ? 'ok' : 'bad'}"></span><span class="db-ref">${esc(short)}</span></button>` : '';
  return db + verHtml();
}
function renderBars() {
  opCss();
  const u = me(), navKey = view === 'prop' ? 'home' : view === 'add' || view === 'setup' ? 'settings' : view === 'tenant' ? 'tenants' : view === 'doc' ? 'docs' : view === 'fin' ? 'leases' : view;
  document.body.classList.toggle('r-guard', !!u && (isGuard() || isMaint()));
  document.body.classList.toggle('r-sa', !!u && isSA());
  document.body.classList.toggle('r-login', !u);
  renderTools();
  syncAssistant();
  const sup = CFG.support || {}, nums = sup.numbers || [];
  $('#nav').innerHTML = u ? `<div class="nav-list">${navItems().map(([k, t, ic]) => `<a href="#${k}" class="${navKey === k ? 'on' : ''}">${svg(ic)}${t}</a>`).join('')}${AST.webhook ? `<button type="button" class="nav-ast" data-act="assistant" title="اسأل المساعد عن أي خطوة في النظام">${svg(TI.chat)}المساعد الذكي</button>` : ''}</div>
    <div class="nav-foot"><a href="#security" class="nav-user${navKey === 'security' ? ' on' : ''}" title="${esc('حسابي: ' + u.name)}">${avatar(u.id, u.name)}<span class="nav-uinfo"><span class="nav-uname">${esc(u.name)}</span><span class="nav-urole">${esc(ROLES[u.role] || '')}</span></span></a>
    <button type="button" class="nav-out" data-act="logout" title="خروج">${svg(TI.out)}خروج</button></div>
    <div class="nav-ver" title="${esc(showHours() ? workTip() : '')}">${verHtml()}${nums.length ? `<div class="nav-sup">${esc(sup.label || 'للدعم الفني')}: ${nums.map(n => `<a href="https://wa.me/${waNum(n)}" target="_blank" rel="noopener">${esc(n)}</a>`).join(' ')}</div>` : ''}</div>` : '';
  const mt = (k, t, ic, cls = '') => `<button type="button" class="mtab ${cls}${navKey === k ? ' on' : ''}" data-act="${k === 'more' ? 'more' : 'go'}" data-id="${k}">${cls ? `<span class="c">${svg(ic, 24)}</span>` : svg(ic, 22)}${t}</button>`;
  // الجوال كنظام الصرف: «القائمة» أول عنصر (أقصى اليمين) لأن القائمة تنفتح من اليمين، والرجوع بزر رجوع الهاتف نفسه
  $('#mtabs').innerHTML = !u ? '' : mt('more', 'القائمة', TI.menu) + (isSA() ? mt('admin', 'لوحتي', ICON.chart) + mt('clients', 'العملاء', ICON.users) : isGuard() ? mt('collect', 'تحصيل سريع', TI.cash, 'main-t') : isMaint() ? mt('maint', 'الصيانة', ICON.tool, 'main-t') : mt('home', 'الرئيسية', ICON.home) + mt('collect', 'تحصيل سريع', TI.cash, 'main-t') + mt('tenants', 'المستأجرون', ICON.users) + mt('leases', 'العقود', ICON.file));
  const back = u ? `<button type="button" class="btn f-back" data-act="back">${svg(TI.back, 18)}رجوع</button>` : '';
  const ctx = (!u || isGuard() || isSA() || isMaint() ? '' : view === 'home' && !SY.ro ? '<button type="button" class="btn" data-act="addIn">+ سند قبض</button><button type="button" class="btn" data-act="addOut">+ سند صرف</button><button type="button" class="btn alt" data-act="addTenant">+ مستأجر جديد</button>' : '');
  // الجوال كنظام الصرف: أزرار الصفحة في سطر فوق أيقونات التنقل
  let ma = $('#mActs'); if (!ma) { ma = document.createElement('div'); ma.id = 'mActs'; ma.className = 'macts no-print'; document.body.appendChild(ma); }
  // الجوال بلا شريط سفلي للرجوع: بطاقة التحصيل المفتوحة من القائمة يرجع منها بزر هنا (0.89.0)
  ma.innerHTML = ctx + (u && view === 'collect' && qc.sel && qc.list && !qc.rcpt ? `<button type="button" class="btn alt" data-act="back">${svg(TI.back, 18)}رجوع</button>` : '');
  $('#foot').innerHTML = `<div class="f-ver" title="${esc('الإصدار ' + CFG.version + ' · ' + dmy(CFG.versionDate) + (showHours() ? '\n' + workTip() : ''))}">${verBadge()}</div>
  <div class="f-acts">${back}${ctx}</div>
  ${nums.length ? `<div class="f-sup"><span>${esc(sup.label || 'للدعم الفني')}</span><a href="https://wa.me/${waNum(nums[0])}" target="_blank" rel="noopener" title="واتساب">${WA_ICON}</a><div class="f-nums">${nums.map(n => `<a href="https://wa.me/${waNum(n)}" target="_blank" rel="noopener">${esc(n)}</a>`).join('')}</div></div>` : ''}`;
}
function openNav() { closePanels(); document.body.classList.add('nav-open'); $('#navBg').hidden = false; }
function closeNav() { document.body.classList.remove('nav-open'); $('#navBg').hidden = true; }

/* ---------- اختيار العقار أعلى المستأجرين والعقود ---------- */
// بطاقات مختصرة (0.75.0): الاسم والعدد في سطر واحد، ومعها قائمة الصفحة (lead) إن وُجدت. ما زاد على صفين يفتحه زر «المزيد»
let pSel = '', pMore = false;
function propPicker(unitName, countFn, lead = '') {
  const ps = L('props').sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  if (ps.length < 2) return lead && `<div class="ppick no-print">${lead}</div>`;
  if (pSel && (!S.props[pSel] || S.props[pSel].void)) pSel = '';
  const chip = (id, name, color) => { const n = countFn(id), t = `${name}: ${n} ${unitName}`; return `<button type="button" class="ppk${pSel === id ? ' on' : ''}" aria-pressed="${pSel === id}" data-act="pSel" data-id="${esc(id)}" title="${esc(t)}" aria-label="${esc(t)}"${color ? ` style="--hc:${color}"` : ''}><b>${esc(name)}</b><span>${n}</span></button>`; };
  const one = `<select id="pSelM" class="ppk-l" aria-label="العقار" title="اختر العقار">${opts(optUniq([{ v: '', t: 'كل العقارات · ' + countFn('') }, ...ps.map(p => ({ v: p.id, t: p.name + ' · ' + countFn(p.id) }))], propMark), pSel)}</select>`;   // الجوال: قائمة واحدة بدل البطاقات و«المزيد» (0.78.2)
  return `<div class="ppick no-print" role="group" aria-label="اختر العقار">${lead}${one}${chip('', 'كل العقارات')}${ps.map(p => chip(p.id, p.name, ptype(p).color)).join('')}<button type="button" class="ppk ppk-m" data-act="pMore" aria-expanded="${pMore}" hidden></button></div>`;
}
// صفان على الأكثر على الكمبيوتر. البطاقة المختارة تبقى ظاهرة دائماً
function fitPick() {
  document.querySelectorAll('.ppick').forEach(g => {
    const m = g.querySelector('.ppk-m'); if (!m || !g.offsetParent || matchMedia('(max-width:700px)').matches) return;   // الجوال قائمة واحدة
    const cs = [...g.querySelectorAll('.ppk:not(.ppk-m)')]; const max = 2;
    const top = g.querySelector('select:not(.ppk-l),.ppk').offsetTop, fits = e => Math.round((e.offsetTop - top) / (e.offsetHeight + 6)) < max;
    const show = () => cs.forEach(c => { c.hidden = false; });
    show(); m.hidden = true; if (fits(cs[cs.length - 1])) return;
    m.hidden = false; if (pMore) { m.textContent = 'أقل'; m.title = 'إخفاء بقية العقارات'; return; }
    const cut = () => { let n = 0; for (let i = cs.length - 1; i > 0 && (!n || !fits(m)); i--) { if (cs[i].classList.contains('on')) continue; cs[i].hidden = true; n++; m.textContent = `المزيد (${n})`; m.title = `عرض بقية العقارات (${n})`; } };
    cut();
  });
}
const inProp = (l, pid) => !pid || unit(l.unitId)?.propId === pid;

/* ---------- التحصيل السريع: ابحث، اختر، حصّل ---------- */
const QC0 = { q: '', prop: '', sel: '', method: 'نقداً', rcpt: '', lift: '', n: null, nd: null, nx: null, oth: false, more: '', list: false };
let qc = { ...QC0 };
function qcLeases() {
  // العقار المنقول: متأخراته السابقة فقط
  const ids = new Set([...myProps(), ...mvProps().filter(p => !isGuard() || (me().propIds || []).includes(p.id))].filter(p => !qc.prop || p.id === qc.prop).map(p => p.id));
  return L('leases').filter(l => ids.has(unit(l.unitId)?.propId) && (leaseOn(l) || arrears(l) > EPS || (!lMoved(l) && isBk(l) && !bkOff(l) && l.start > today() && bkRem(l) > EPS)));
}
// الحجز: المستحق هو كل المتبقي من مبلغه حتى قبل يوم الدخول (عربون أو باقٍ)
function qcDue(l) { if (isBk(l)) { const r = Math.max(0, bkRem(l)); return { total: r, prev: 0, cur: r }; } const a = Math.max(0, arrears(l)), ch = charges(l).filter(c => c.amount > 0), r = ch.length ? ch[ch.length - 1].amount : num(l.rent); const cur = Math.min(a, r); return { total: num(a), prev: num(a - cur), cur: num(cur) }; }
// الخصم الذي يمكن رفعه الآن: آخر دفعة حلّت ولم تُسدَّد، وإلا القادمة، وإلا الأخيرة
function liftTarget(l) {
  if (isBk(l) || !(l.adj || []).length) return null;
  const taken = new Set((idx().lifts[l.id] || []).map(r => r.date)), ok = c => c && c.disc > EPS && !taken.has(c.date), ch = charges(l);
  let c = arrears(l) > EPS ? [...ch].reverse().find(ok) : null;
  if (!c) { const nd = nextDue(l); c = charges(l, nd).find(q => q.date === nd && ok(q)) || (ok(ch[ch.length - 1]) ? ch[ch.length - 1] : null); }
  if (!c) return null;
  return { due: c.date, a: num(c.disc + taxOf(c.rent, taxR(l, c.date)) - (c.tax || 0)), desc: c.adj.filter(x => x.sign < 0).map(x => x.desc).join('، ') };
}
/* بنود التحصيل السريع (0.89.0): أشهر الإيجار غير المسددة والقادمة، والإضافي، والتأمين. كل قائمة تُختار بالترتيب من الأقدم */
function qcItems(l) {
  const t = today(), mine = L('txns').filter(x => x.leaseId === l.id && !x.void), dues = dueList(l, addD(t, 400), t);
  const r = LED.split(dues, mine.filter(x => x.kind === 'in' && PAYC.includes(x.cat)).sort((a, b) => payKey(a).localeCompare(payKey(b))));
  // المردود من المدفوع (مخالصة) يعود مستحقاً من الأحدث
  let back = sum(mine.filter(x => x.kind === 'out' && LED.BACK.includes(x.cat)), x => x.amount);
  for (let i = dues.length - 1; i >= 0 && back > EPS; i--) { const g = Math.min(back, Math.max(0, dues[i].a) - r.rem[i]); if (g > 0) { r.rem[i] = num(r.rem[i] + g); back = num(back - g); } }
  const open = dues.map((d, i) => ({ ...d, rem: r.rem[i] })).filter(d => d.rem > EPS), monthly = PER[perOf(l)].n === 1;
  const name = d => (d.rent ? 'إيجار ' + (monthly ? 'شهر ' + monthName(monthKey(d.date)) : 'الفترة من ' + dmy(d.date)) : d.desc || 'مستحقات') + (d.rem < d.a - EPS ? ' (الباقي)' : '') + (d.date > t ? ' (مقدماً)' : '');
  const item = d => ({ t: name(d), a: d.rem, fut: d.date > t });
  const rent = open.filter(d => !d.oth && (d.date <= t || !d.h || heldOn(l))).map(item), other = open.filter(d => d.oth && d.date <= t).map(item);
  const plan = depState(l), short = plan.length ? 0 : depShort(l);
  const dep = plan.length ? plan.filter(x => ['late', 'part', 'due'].includes(x.k)).map(x => ({ t: 'قسط التأمين ' + x.n + (x.k === 'late' ? ' (متأخر)' : ''), a: x.rem })) : short > EPS ? [{ t: 'تأمين غير محصّل', a: short }] : [];
  return { rent, other, dep, due: rent.filter(x => !x.fut).length };
}
// المختار: عدد من أول القائمة. للإيجار افتراضياً كل المستحق، وإن لم يوجد فالدفعة القادمة
function qcPick(l) {
  const it = qcItems(l), tg = liftTarget(l), lf = qc.lift ? tg : null;
  const n = Math.min(it.rent.length, qc.n ?? (it.due || (lf && lf.due <= today() ? 0 : 1))), nd = Math.min(it.dep.length, qc.nd ?? it.dep.length), nx = Math.min(it.other.length, qc.nx ?? it.other.length);
  const tot = a => num(sum(a, x => x.a));
  return { it, tg, lf, n, nd, nx, rent: tot(it.rent.slice(0, n)), dep: tot(it.dep.slice(0, nd)), ex: tot(it.other.slice(0, nx)), rentDue: tot(it.rent.filter(x => !x.fut)), allOther: tot([...it.dep, ...it.other]) };
}
const qcChk = (act, list, n, x, i) => `<button type="button" class="qc-it${i < n ? ' on' : ''}" role="checkbox" aria-checked="${i < n}" data-act="${act}" data-id="${i}"><i></i><span>${esc(x.t)}</span><b>${kd(x.a)}</b></button>`;
function qcCard(l) {
  const u = unit(l.unitId), t = ten(l.tenantId), d = qcDue(l), bk = isBk(l), P = bk ? null : qcPick(l), tg = P ? P.tg : liftTarget(l), lf = qc.lift ? tg : null, gr = bk ? num(l.rent) : rentG(l, today());
  const total = bk ? d.total : num(P.rentDue + sum(P.it.other, x => x.a)), late = bk ? 0 : Math.max(0, lateA(l));
  const shown = P ? Math.min(P.it.rent.length, P.it.due + Math.max(1, P.n - P.it.due + 1)) : 0, nOth = P ? P.it.dep.length + P.it.other.length : 0;
  const full = bk ? num((d.total > EPS ? d.total : num(l.rent)) + (lf ? lf.a : 0)) : num(P.rent + (lf ? lf.a : 0));
  const main = bk ? (d.total > EPS ? 'تحصيل كامل' : 'تحصيل الإيجار مقدّماً') : !P.n && lf ? 'تحصيل فرق الخصم' : 'تحصيل الإيجار';
  return `<div class="qc"><div class="bar"><h1>تحصيل سريع</h1></div>
    <section class="card qc-sel"><div class="qc-h"><span class="qn big">${esc(u?.no)}</span><div><b>${esc(t?.name)}</b><small>${esc(unitLabel(u))} · ${esc(floorName(u?.floor))}${t?.phone ? ' · <bdi dir="ltr">' + esc(t.phone) + '</bdi>' : ''}</small></div></div>
    <div class="qc-k"><div><span>${esc(bk ? 'مبلغ الحجز' : adjOn(l).length ? 'المطلوب للدفعة' : PER[perOf(l)].l + (gr > num(l.rent) ? ' مع الضريبة' : ''))}</span><b>${kd(gr)}</b></div>${bk ? `<div><span>المدفوع</span><b>${kd(idx().paid[l.id] || 0)}</b></div>` : `<div><span>المتأخر</span><b class="${late > EPS ? 'c-late' : ''}">${kd(late)}</b></div>`}<div><span>الإجمالي المستحق</span><b class="${total > EPS ? bk || late > EPS ? 'c-late' : 'c-vac' : 'c-ok'}">${kd(total)}</b></div></div>
    ${bk ? `<p style="margin:0">حجز ${esc(dmy(l.start))} إلى ${esc(dmy(bkOut(l)))} · ${nights(l.start, bkOut(l))} ليلة</p>` : dueA(l) > EPS ? `<p style="margin:0">${st('vac', 'مستحق ' + kd(dueA(l)) + '، آخر موعد ' + dmy(lastDay(l, dueNext(l))))}</p>` : total > EPS ? '' : `<p class="mute" style="margin:0">لا يوجد مبلغ مستحق الآن. أي دفعة تُسجَّل مقدّماً للفترات القادمة.</p>`}
    ${P && shown ? `<div class="qc-list" role="group" aria-label="أشهر الإيجار">${P.it.rent.slice(0, shown).map((x, i) => qcChk('qcM', P.it.rent, P.n, x, i)).join('')}</div>` : ''}
    ${P && P.it.due > 1 && P.n !== P.it.due ? `<button type="button" class="btn alt qc-wide" data-act="qcAll">كل الإيجار المستحق: ${kd(P.rentDue)}</button>` : ''}
    <div class="qc-m" role="group" aria-label="طريقة الدفع">${METH().map(m => `<button type="button" class="fbtn${qc.method === m ? ' on' : ''}" data-act="qcMethod" data-id="${esc(m)}">${esc(m)}</button>`).join('')}</div>
    ${tg ? `<div class="qc-m qc-lift" role="group" aria-label="الخصم"><b>خصم ${esc(monthName(monthKey(tg.due)))}: ${kd(tg.a)}</b>${[['', 'يبقى الخصم'], ['owner', 'يُرفع لصاحب العقار'], ['office', 'يُرفع إكرامية للمكتب']].map(([v, t]) => `<button type="button" class="fbtn${qc.lift === v ? ' on' : ''}" aria-pressed="${qc.lift === v}" data-act="qcLift" data-id="${v}">${t}</button>`).join('')}</div>` : ''}
    <button type="button" class="btn qc-full" data-act="qcPay" data-id="full" data-ck="${esc(txCk('in', l.id))}">${main}: ${kdc(full)}</button>
    <div class="qc-part"><input id="qcAmt" type="text" inputmode="decimal" placeholder="أو اكتب مبلغاً آخر" aria-label="مبلغ آخر"><button type="button" class="btn alt" data-act="qcPay" data-id="part" data-ck="${esc(txCk('in', l.id))}">تحصيل المبلغ</button></div>
    ${nOth ? `<button type="button" class="btn alt qc-wide" aria-expanded="${!!qc.oth}" data-act="qcOth">تحصيلات أخرى (${nOth}): ${kd(P.allOther)}</button>` : ''}
    ${nOth && qc.oth ? `<div class="qc-list" role="group" aria-label="تحصيلات أخرى">${P.it.dep.map((x, i) => qcChk('qcD', P.it.dep, P.nd, x, i)).join('')}${P.it.other.map((x, i) => qcChk('qcX', P.it.other, P.nx, x, i)).join('')}</div>
    <button type="button" class="btn qc-wide" data-act="qcOthPay" data-ck="${esc(txCk('in', l.id))}">تحصيل المحدد: ${kdc(num(P.dep + P.ex))}</button>` : ''}
    <div class="err" id="qcErr"></div></section></div>`;
}
// التأمين بسند «تأمين»، والإضافي بسند «مستحقات إضافية»: كلٌّ برقمه
function qcOthPay(ck) {
  const l = S.leases[qc.sel]; if (!l || isBk(l)) return;
  const P = qcPick(l), u = unit(l.unitId), t = ten(l.tenantId), parts = [['تأمين', P.dep, P.it.dep.slice(0, P.nd)], ['مستحقات إضافية', P.ex, P.it.other.slice(0, P.nx)]].filter(p => p[1] > EPS);
  if (!parts.length) return pgErr('qcErr', 'اختر بنداً واحداً على الأقل');
  const amt = num(P.dep + P.ex);
  confirmOp({ op: 'in', title: 'تحصيلات أخرى', amount: amt, rows: [['المستأجر', t?.name], ['العقار / الوحدة', unitLabel(u)], ['طريقة الدفع', qc.method], ['التاريخ', dmy(today())], ...parts.map(([cat, a, xs]) => ['سند ' + cat, xs.map(x => x.t).join('، ') + ' · ' + kdc(a)])], okText: 'تأكيد القبض',
    onOk: () => { let k = ck || txCk('in', l.id); const rs = parts.map(([cat, a, xs]) => { const r = { id: uid(), kind: 'in', cat, amount: a, date: today(), method: qc.method, unitId: l.unitId, propId: u?.propId || '', leaseId: l.id, tenantId: l.tenantId, note: cat === 'تأمين' ? withNo('تأمين العقد', l.no) : xs.map(x => x.t).join('، '), ck: k, ...stamp() }; noAuto(r, nextNo('in')); S.txns[r.id] = r; k = 'in:' + l.id + ':' + r.id; return r; });
      qc.rcpt = rs[0].id; qc.more = rs[1] ? rs[1].id : ''; qc.fresh = true; qc.sel = ''; saveMany('txns', rs); syKick(10);
      toast(() => 'تم تحصيل ' + kdc(amt) + rs.map(r => { const x = S.txns[r.id] || r; return x.noTmp && !noOff() ? '' : '، سند ' + x.cat + ' ' + noS(x); }).join('')); scrollTo(0, 0); } });
}
function qcRow(l) {
  const u = unit(l.unitId), t = ten(l.tenantId), a = isBk(l) ? bkRem(l) : arrears(l);
  return `<button type="button" class="qc-row" data-act="qcSel" data-id="${esc(l.id)}"><span class="qn">${esc(u?.no)}</span><span class="qt"><b>${esc(t?.name)}</b><small>${esc(unitLabel(u))}${lMoved(l) ? ' (منقول)' : ''}${t?.civil ? ' · ' + esc(idT(t.civil)) : ''}</small></span><span class="qa">${a > EPS ? isBk(l) ? st(lateA(l) > EPS ? 'late' : 'vac', kd(a)) : arrState(a, lateA(l)) : st('ok', 'مسدد')}</span></button>`;
}
// يعيد الرسم دون أن يمسح المبلغ المكتوب
function qcKeep(f) { const v = ($('#qcAmt') || {}).value; f(); render(); if (v && $('#qcAmt')) $('#qcAmt').value = v; }
// الاختيار بالترتيب: الضغط على غير المختار يختاره وما قبله، وعلى المختار يلغيه وما بعده
function qcSet(k, i) { const l = S.leases[qc.sel]; if (!l) return; const n = qcPick(l)[k]; qcKeep(() => { qc[k] = i == null ? null : i < n ? i : i + 1; }); }
function qcResults() {
  const q = nz(qc.q), ls = qcLeases();
  let xs;
  if (!q) xs = ls.filter(l => lateA(l) > EPS).sort((a, b) => lateA(b) - lateA(a));
  else xs = ls.filter(l => { const u = unit(l.unitId), t = ten(l.tenantId); return nz(u?.no).startsWith(q) || nz(t?.name).includes(q) || (t?.civil && q.length > 3 && nz(t.civil).includes(q)) || (t?.phone && q.replace(/\D/g, '').length > 3 && String(t.phone).replace(/\D/g, '').includes(q.replace(/\D/g, ''))); })
    .sort((a, b) => String(unit(a.unitId)?.no).localeCompare(String(unit(b.unitId)?.no), 'ar', { numeric: true }));
  const head = q ? `${xs.length} نتيجة` : `عليهم متأخرات (${xs.length})`;
  // من عليه دفعة لم يمضِ آخر موعد لها، مرتبين بالموعد الأقرب
  const ds = q ? [] : ls.filter(l => !isBk(l) && dueA(l) > EPS && !(lateA(l) > EPS)).map(l => ({ l, d: lastDay(l, dueNext(l)) })).sort((a, b) => a.d.localeCompare(b.d));
  return `<div class="pgrp">${head}</div>${xs.slice(0, 40).map(qcRow).join('') || `<p class="mute">${q ? 'لا توجد نتيجة. جرّب رقم الوحدة أو جزءاً من الاسم.' : 'لا توجد متأخرات. ابحث عن المستأجر لتسجيل دفعة.'}</p>`}${ds.length ? `<div class="pgrp">مستحق ولم يمضِ آخر موعد (${ds.length})</div>${ds.slice(0, 40).map(x => qcRow(x.l)).join('')}` : ''}`;
}
function vCollect() {
  const mp = myProps();
  if (!mp.length) return `<h1>تحصيل سريع</h1>${emptyBox(isGuard() ? 'لم تُخصَّص لك عقارات بعد. اطلب من صاحب النظام تخصيصها من الإعدادات.' : 'أضف عقاراً أولاً من الإعدادات.')}`;
  if (qc.rcpt && S.txns[qc.rcpt]) return qcReceipt(S.txns[qc.rcpt]);
  const l = qc.sel && S.leases[qc.sel];
  if (l && lMoved(l) && !(qcDue(l).total > EPS)) return `<div class="qc"><div class="bar"><h1>تحصيل سريع</h1></div>${emptyBox('العقار منقول إلى إدارة أخرى، ولا يوجد على المستأجر متأخر لدينا.')}</div>`;
  if (l) return qcCard(l);
  return `<div class="qc"><div class="bar"><div><h1>تحصيل سريع</h1></div></div>
  <div class="qc-search"><input id="qcQ" type="search" value="${esc(qc.q)}" placeholder="رقم الوحدة أو اسم المستأجر أو ${esc(ctry().id[0])}" autocomplete="off" aria-label="بحث">
  ${mp.length > 1 ? `<select id="qcProp" aria-label="العقار">${opts(mp.sort((a, b) => a.name.localeCompare(b.name, 'ar')).map(p => ({ v: p.id, t: p.name })), qc.prop, isGuard() ? 'كل عقاراتي' : 'كل العقارات')}</select>` : ''}</div>
  <div id="qcRes" class="qc-res">${qcResults()}</div></div>`;
}
function qcPay(kind, ck, kept) {
  const l = S.leases[qc.sel]; if (!l) return; ck = ck || txCk('in', l.id);
  const d = qcDue(l); if (isBk(l) && kind === 'full' && !(d.total > EPS)) { return pgErr('qcErr', 'الحجز مدفوع بالكامل'); }
  const lf = qc.lift ? liftTarget(l) : null, P = isBk(l) ? null : qcPick(l);
  let amt = kind === 'full' ? num((P ? P.rent : d.total > EPS ? d.total : num(l.rent)) + (lf ? lf.a : 0)) : mny(String(($('#qcAmt') || {}).value || '').replace(/[٠-٩]/g, x => '٠١٢٣٤٥٦٧٨٩'.indexOf(x)).replace(/[^\d.]/g, ''));
  if (!(amt > 0)) return kind === 'part' ? need('#qcAmt', 'اكتب مبلغاً أكبر من صفر') : pgErr('qcErr', 'لا يوجد مبلغ للتحصيل. اختر شهراً أو اكتب مبلغاً');
  const cap = P ? P.rentDue : d.total;
  if (lMoved(l) && amt > cap + EPS) { const t = 'العقار منقول، فيُحصَّل المتأخر السابق فقط: ' + kdc(cap); return kind === 'part' ? need('#qcAmt', t) : pgErr('qcErr', t); }
  const om = kind === 'part' ? oddPay(amt, l, lf ? lf.a : 0) : '', oh = oddIn(om); if (oh && kept !== amt) return need('#qcAmt', oh.t, () => qcPay(kind, ck, amt));
  const u = unit(l.unitId), t = ten(l.tenantId), r = { id: uid(), kind: 'in', cat: isBk(l) ? (l.start > today() ? 'عربون حجز' : 'باقي الحجز') : 'إيجار', amount: amt, date: today(), method: qc.method, unitId: l.unitId, propId: u?.propId || '', leaseId: l.id, tenantId: l.tenantId, ck, ...(lf ? { lift: { ...lf, to: qc.lift } } : {}), ...(oh ? { oddOk: [oddE('amount', oh)] } : {}) };
  confirmOp({ op: 'in', title: isBk(l) ? 'تحصيل ' + r.cat : 'تحصيل إيجار', amount: amt, rows: [['المستأجر', t?.name], ['العقار / الوحدة', unitLabel(u)], ['طريقة الدفع', qc.method], ['التاريخ', dmy(r.date)], ['عن', P && kind === 'full' ? P.it.rent.slice(0, P.n).map(x => x.t).join('، ') : ''], ['تنبيه', oddPart(om)], ['حُفظ رغم التحذير', oh && oh.t], ...(lf ? [['رفع الخصم', kdc(lf.a) + (qc.lift === 'office' ? ' إكرامية للمكتب' : ' لصاحب العقار')]] : []), ['المتبقي بعد الدفع', num(d.total + (lf && (lf.due <= today()) ? lf.a : 0) - amt) > EPS ? kdc(num(d.total + (lf && lf.due <= today() ? lf.a : 0) - amt)) : 'لا يوجد']], okText: 'تأكيد القبض',
    onOk: () => { Object.assign(r, stamp()); noAuto(r, nextNo('in')); qc.rcpt = r.id; qc.more = ''; qc.fresh = true; qc.sel = ''; save('txns', r); syKick(10); toast(() => { const x = S.txns[r.id] || r; return 'تم تحصيل ' + kdc(r.amount) + (x.noTmp && !noOff() ? '' : '، السند ' + noS(x)); }); scrollTo(0, 0); } });
}
function rcptText(x) {
  const l = S.leases[x.leaseId], u = unit(x.unitId), t = ten(x.tenantId), rest = l ? (isBk(l) ? bkRem(l) : arrears(l)) : 0;
  return [isBk(l) ? 'إيصال حجز ' + (l.no || '') + ' (' + dmy(l.start) + ' إلى ' + dmy(bkOut(l)) + ')' : RENTC.includes(x.cat || 'إيجار') ? 'إيصال استلام إيجار' : 'سند قبض: ' + x.cat + (x.note ? ' (' + x.note + ')' : ''), 'رقم السند: ' + noS(x), 'التاريخ: ' + dmy(x.date) + hjS(x.date), 'المستأجر: ' + (t?.name || ''), 'العقار / الوحدة: ' + unitLabel(u), 'المبلغ: ' + kdc(x.amount) + ' (' + x.method + ')' + '\n' + tafq(x.amount) + '', voucherAdj(x).map(([k, v]) => k + ': ' + kdc(v)).join('\n'), (v => v ? 'منه ' + taxLbl(v.r) + ': ' + kdc(v.a) : '')(voucherTax(x)), rest > EPS ? 'المتبقي عليكم: ' + kdc(rest) : (rest < -EPS ? 'رصيد مقدّم لكم: ' + kdc(-rest) : 'لا يوجد مبلغ متبقٍ'), 'المستلم: ' + (x.by || ''), CFG.brandName || ''].filter(Boolean).join('\n');
}
/* صيغة دفتر الوصولات (0.27.0): «استلمنا من… مبلغاً وقدره… وذلك عن… نقداً أو بشيك».
   «عن إيجار شهر كذا» يُحسب من ترتيب الدفعات على المستحقات، ويُثبَّت في السند عند أول طباعة (x.for) */
const payKey = t => [t.date, String(t.at || ''), String(t.no || '')].join('|');
// مستحقات العقد صفاً صفاً بترتيب التاريخ: دفعات الإيجار حتى upto، والإضافي حتى exUpto
const dueList = (l, upto, exUpto) => [...charges(l, upto).map(c => ({ date: c.date, a: num(c.amount), h: c.h, tax: c.tax || 0, rent: 1, add: c.add || 0, base: c.rent, adj: c.adj, till: c.till })), ...extras(l, exUpto).map(e => ({ date: e.date, a: num(e.amount), desc: e.desc, lift: e.lift, tip: e.tip, oth: e.src ? 1 : 0 }))].sort((a, b) => a.date.localeCompare(b.date));
function coverRows(x, l, txs = L('txns')) {
  const me = payKey(x), prev = txs.filter(t => t.id !== x.id && t.leaseId === l.id && t.kind === 'in' && !t.void && PAYC.includes(t.cat) && payKey(t) < me).sort((a, b) => payKey(a).localeCompare(payKey(b)));
  const dues = dueList(l, addD(x.date, 1830), '9999'), r = LED.split(dues, [...prev, x]), mine = r.by[r.by.length - 1], rent = [], other = [];
  for (const { i, got } of mine.got.sort((a, b) => a.i - b.i)) { const d = dues[i]; (d.rent ? rent : other).push({ ...d, got, part: got < d.a - EPS }); }
  return { rent, other, ahead: mine.left > EPS };
}
function coverText(x, l) {
  const { rent, other, ahead } = coverRows(x, l);
  const mon = d => monthName(monthKey(d.date)).replace(' ', ' لسنة '), monthly = PER[perOf(l)].n === 1, out = [];
  if (rent.length) {
    const a = rent[0], b = rent[rent.length - 1];
    if (monthly) out.push(rent.length === 1 ? (a.part ? 'جزء من ' : '') + 'إيجار شهر ' + mon(a) : 'إيجار الأشهر من ' + mon(a) + ' إلى ' + mon(b) + (rent.some(r => r.part) ? ' (منها دفعة جزئية عن ' + rent.filter(r => r.part).map(mon).join(' و') + ')' : ''));
    else out.push((rent.length === 1 && a.part ? 'جزء من ' : '') + 'إيجار الفترة من ' + dmy(a.date) + ' إلى ' + dmy(perEnd(l, b.date, b.h, b.till)));
  }
  other.filter(d => !d.lift || d.tip).forEach(d => out.push((d.part ? 'جزء من ' : '') + (d.desc || 'مستحقات إضافية')));
  if (ahead) out.push('دفعة مقدمة');
  return out.join('، و') || 'إيجار';
}
// ضريبة الإيجار داخل السند: نصيبها من الدفعات التي غطاها المبلغ. تُثبَّت مع «وذلك عن» عند أول طباعة (x.vat)
function voucherTax(x, txs) {
  if (x.vat) return x.vat.a > 0 ? x.vat : null;
  const l = x.kind === 'in' && x.leaseId ? S.leases[x.leaseId] : null; if (!l || isBk(l) || !l.tax || (x.cat || 'إيجار') !== 'إيجار' || x.for) return null;
  const a = mny(coverRows(x, l, txs).rent.reduce((t, d) => t + d.got * d.tax / d.a, 0) + 1e-9); return a > EPS ? { r: +l.tax.r, a } : null;
}
// نصيب السند من المبالغ الإضافية والإكرامية: لا يُحسبان ضمن دخل الإيجار
function splitTx(x, txs) {
  const l = x.kind === 'in' && x.leaseId ? S.leases[x.leaseId] : null;
  if (!l || isBk(l) || !PAYC.includes(x.cat || 'إيجار') || !((l.adj || []).length || idx().lifts[l.id])) return { add: 0, tip: 0 };
  const c = coverRows(x, l, txs);
  return { add: num(sum(c.rent.filter(d => d.add), d => mny(d.got * d.add / d.a + 1e-9))), tip: num(sum(c.other.filter(d => d.tip), d => d.got)) };
}
const rentIn = x => { const p = splitTx(x); return num(num(x.amount) - p.add - p.tip); };
// تفصيل السند: إيجار العقد وكل خصم ومبلغ إضافي ببيانه. يُخفى بخيار السند x.nodet، والإكرامية تظهر دائماً
function voucherAdj(x) {
  const l = x.kind === 'in' && x.leaseId ? S.leases[x.leaseId] : null; if (!l || isBk(l) || !PAYC.includes(x.cat || 'إيجار')) return [];
  const out = [], lf = x.lift;
  if (!x.nodet && (l.adj || []).length) {
    const rs = coverRows(x, l).rent.filter(d => d.adj);
    if (rs.length) {
      const many = rs.length > 1 ? ' (' + rs.length + ' دفعات)' : '', by = new Map();
      rs.forEach(d => d.adj.forEach(a => { const k = (a.sign < 0 ? 'خصم' : 'إضافي') + (a.desc ? ': ' + a.desc : ''); by.set(k, num((by.get(k) || 0) + a.a)); }));
      out.push(['إيجار العقد' + many, num(sum(rs, d => d.base)), 'money'], ...[...by].map(([k, v]) => [k + many, v, 'money']));
      const due = num(sum(rs, d => d.a)); out.push(['المطلوب بعد ذلك', due, 'money']);
    }
  }
  if (lf && lf.to === 'office') out.push(['إكرامية للمكتب', num(lf.a), 'money']);
  else if (lf && !x.nodet) out.push(['رفع خصم' + (lf.desc ? ': ' + lf.desc : ''), num(lf.a), 'money']);
  return out;
}
const voucherOld = x => { const d = S.docs['t-' + x.id]; return !!(d && d.signed && !d.tpl); };
function payText(x) {
  const m = x.method || '';
  if (/شيك/.test(m)) return 'بشيك رقم ' + (x.ref || '............') + ' على بنك ' + (x.bank || '............') + ' بتاريخ ' + dmy(x.date);
  if (/نقد|كاش/.test(m) || !m) return 'نقداً';
  return 'بطريقة ' + m + (x.ref ? '، رقم مرجعي ' + x.ref : '');
}
function voucherFor(x) {
  if (x.for) return x.for;
  const l = x.leaseId ? S.leases[x.leaseId] : null, note = x.note || '';
  if (x.kind === 'in' && l && isBk(l)) return 'حجز ' + (l.no || '') + ' من ' + dmy(l.start) + ' إلى ' + dmy(bkOut(l));
  if (x.kind === 'in' && l && (x.cat || 'إيجار') === 'إيجار') return coverText(x, l);
  return [x.cat, note].filter(Boolean).join('، ') || (x.kind === 'in' ? 'إيجار' : '............');
}
function voucherLines(x) {
  const out = x.kind === 'out', t = ten(x.tenantId), name = out ? x.payee || '............' : (t && t.name) || x.payer || '............';
  return [(out ? 'صرفنا إلى ' : 'استلمنا من ') + (t && t.kind === 'شركة' && !out ? 'السادة ' : 'السيد/ة ') + name,
    'مبلغاً وقدره ' + kdc(x.amount) + ' (' + tafq(x.amount) + ')', 'وذلك عن ' + voucherFor(x), payText(x) + '.'];
}
// ما يبقى تحت نص السند: المكان، والمتبقي، والبيان إن لم يدخل في «وذلك عن»
function voucherFacts(x) {
  const out = x.kind === 'out', l = !out && x.leaseId ? S.leases[x.leaseId] : null, u = unit(x.unitId), p = prop(x.propId), rent = !out && RENTC.includes(x.cat || 'إيجار'), vt = voucherTax(x);
  const rest = l && rent ? (isBk(l) ? bkRem(l) : arrears(l)) : null, noteIn = !rent && !x.for;
  return [['العقار / الوحدة', u ? unitLabel(u) : p ? p.name + ' (العقار كله)' : ''],
    ...voucherAdj(x),
    ...(vt ? [['الإيجار قبل الضريبة', num(num(x.amount) - vt.a), 'money'], [taxLbl(vt.r), vt.a, 'money']] : []),
    ...(rest == null ? [] : [rest > EPS ? ['المتبقي بعد الدفع', num(rest), 'money'] : rest < -EPS ? ['رصيد مقدّم لكم', num(-rest), 'money'] : ['المتبقي بعد الدفع', 'لا يوجد']]),
    ['البيان', noteIn ? '' : x.note || '', '', 1], [out ? 'حرّره' : 'المستلم', x.by || '']];
}
function voucherNew(x) {
  const out = x.kind === 'out', rent = !out && RENTC.includes(x.cat || 'إيجار'), bk = isBk(x.leaseId ? S.leases[x.leaseId] : null);
  const facts = voucherFacts(x).map(([k, v, kind]) => factH(esc(k), v === '' ? '' : esc(kind === 'money' ? kdc(v) : v))).join('');
  const sign = out ? '<span>توقيع المستلم: ..................</span><span>المحاسب: ..................</span><span>المعتمد: ..................</span>' : '<span>توقيع المستلم: ............................</span><span>الختم</span>';
  return `<div class="rcpt-wrap"><div class="stmt rcpt${out ? ' r-out' : ''}"><div class="head rcpt-hd"><div><h2>${out ? 'سند صرف' : rent ? (bk ? 'إيصال حجز' : 'إيصال استلام إيجار') : 'سند قبض'}</h2><div class="mute">رقم السند <b>${esc(noS(x))}</b> · التاريخ ${esc(x.date + hjS(x.date))}</div><div class="mute">${esc(orgName())}</div></div>
  <div class="rcpt-amt">${kdc(x.amount)}</div></div>
  <div class="rcpt-text">${voucherLines(x).map(t => `<p>${esc(bidiD(t))}</p>`).join('')}</div><dl class="facts">${facts}</dl>
  <div class="rcpt-sign">${sign}</div>${docMark('t-' + x.id)}</div></div>`;
}
// السند على الشاشة (0.12.0): إيصال استلام إيجار، أو سند قبض عام، أو سند صرف. المطبوع يبنيه peDoc
function voucherDoc(x) {
  if (!voucherOld(x)) return voucherNew(x);
  const out = x.kind === 'out', l = !out && x.leaseId ? S.leases[x.leaseId] : null, u = unit(x.unitId), p = prop(x.propId), t = ten(x.tenantId), rent = !out && RENTC.includes(x.cat || 'إيجار'), bk = isBk(l);
  const f = (k, v, c) => v === '' || v == null ? '' : `<div><dt>${k}</dt><dd${c ? ` class="st c-${c}"` : ''}>${v}</dd></div>`;
  const where = u ? esc(unitLabel(u)) : p ? esc(p.name) + ' (العقار كله)' : '';
  const rest = l ? (bk ? bkRem(l) : arrears(l)) : 0;
  const facts = out
    ? f('صرفنا إلى', esc(x.payee || '-')) + f('العقار / الوحدة', where) + f('البند', esc(x.cat || '')) + f('طريقة الدفع', esc(x.method || '')) + f('رقم مرجعي / شيك', x.ref ? esc(x.ref) : '') + f('البيان', x.note ? esc(x.note) : '') + f('حرّره', esc(x.by || ''))
    : f('استلمنا من', esc(t?.name || x.payer || '-')) + f('العقار / الوحدة', where) + f('طريقة الدفع', esc(x.method || '')) + f('عن', esc(x.cat || 'إيجار') + (rent && l ? (bk ? ' · حجز ' + esc(l.no || '') + ' من ' + esc(dmy(l.start)) + ' إلى ' + esc(dmy(bkOut(l))) : ' · ' + PER[perOf(l)].l + ' ' + kd(l.rent)) : ''))
      + (l && rent ? f('المتبقي بعد الدفع', rest > EPS ? kdc(rest) : rest < -EPS ? 'رصيد مقدّم ' + kdc(-rest) : 'لا يوجد', rest > EPS ? 'late' : 'ok') : '') + (x.ref ? f('رقم مرجعي / شيك', esc(x.ref)) : '') + (!rent && x.note ? f('البيان', esc(x.note)) : '') + f('المستلم', esc(x.by || ''));
  const sign = out ? '<span>توقيع المستلم: ..................</span><span>المحاسب: ..................</span><span>المعتمد: ..................</span>' : '<span>توقيع المستلم: ............................</span><span>الختم</span>';
  return `<div class="rcpt-wrap"><div class="stmt rcpt${out ? ' r-out' : ''}"><div class="head rcpt-hd"><div><h2>${out ? 'سند صرف' : rent ? (bk ? 'إيصال حجز' : 'إيصال استلام إيجار') : 'سند قبض'}</h2><div class="mute">رقم السند <b>${esc(noS(x))}</b> · التاريخ ${esc(x.date + hjS(x.date))}</div><div class="mute">${esc(orgName())}</div></div>
  <div class="rcpt-amt">${kdc(x.amount)}${tafqHtml(x.amount)}</div></div>
  <dl class="facts">${facts}</dl>
  <div class="rcpt-sign">${sign}</div>${docMark('t-' + x.id)}</div></div>`;
}
function qcReceipt(x) {
  const t = ten(x.tenantId), out = x.kind === 'out', nm = out ? 'سند الصرف' : 'سند القبض';
  if (x.void) return `<div class="qc"><h1>${esc(withNo(nm, x.no))} ${vdT(x.void)}</h1><p>${st('late', vdT(x.void))} ${esc(x.void.reason)} · ${esc(x.void.by)}</p><button class="btn alt" data-act="${out ? 'addOut' : 'qcNew'}">${out ? 'سند صرف جديد' : 'تحصيل جديد'}</button></div>`;
  if (out) return `<div class="qc"><div class="bar no-print"><div><h1>${esc(noW(nm, x))}</h1><span class="mute">اطبع السند ووقّعه من المستلم، أو احفظه PDF من نافذة الطباعة.</span></div></div>
  <div class="rmodes no-print"><section class="card pad"><div class="acts"><button type="button" class="btn" data-act="qcPrint" data-id="${esc(x.id)}">طباعة السند</button><button type="button" class="btn alt" data-act="doc" data-id="t-${esc(x.id)}">النسخة الموقّعة</button><button type="button" class="btn alt" data-act="addOut">سند صرف جديد</button></div>${x.printed ? `<p style="margin:6px 0 0">${st('ok', 'طُبع السند')}</p>` : ''}</section></div>
  ${voucherDoc(x)}</div>`;
  const wa = 'https://wa.me/' + (t?.phone ? waNum(t.phone) : '') + '?text=' + encodeURIComponent(rcptText(x));
  return `<div class="qc"><div class="bar no-print"><div><h1>${qc.fresh ? 'تم تسجيل ' : ''}${esc(noW(nm, x))}</h1><span class="mute">اختر طريقة الإيصال: إيصال النظام، أو صورة الإيصال المكتوب باليد.</span></div></div>
  <div class="rmodes no-print">
    <section class="card pad"><h2>إيصال النظام</h2><p class="mute">يُطبع أو يُرسل للمستأجر واتساب.</p><div class="acts"><button type="button" class="btn" data-act="qcPrint" data-id="${esc(x.id)}">طباعة الإيصال</button><button type="button" class="btn alt" data-act="doc" data-id="t-${esc(x.id)}">النسخة الموقّعة</button>${x.lift || (S.leases[x.leaseId] || {}).adj ? `<button type="button" class="btn alt" data-act="rcptDet" data-id="${esc(x.id)}">${x.nodet ? 'إظهار التفصيل' : 'إخفاء التفصيل'}</button>` : ''}<a class="btn wa" href="${esc(wa)}" target="_blank" rel="noopener">${WA_ICON}إرسال واتساب</a></div>
    ${t?.phone ? '' : '<p class="mute" style="margin:6px 0 0">لا يوجد هاتف للمستأجر، سيطلب منك واتساب اختيار جهة الاتصال.</p>'}${x.printed ? `<p style="margin:6px 0 0">${st('ok', 'طُبع إيصال النظام')}</p>` : ''}</section>
    <section class="card pad"${can('txns.edit') ? '' : ' hidden'}><h2>إيصال يدوي</h2><p class="mute">صوّر الإيصال المكتوب باليد بكاميرا الجوال، واكتب رقمه.</p>
    <div class="qc-part"><input id="rcptManNo" type="text" inputmode="numeric" placeholder="رقم الإيصال اليدوي" value="${esc(x.manualNo || '')}" aria-label="رقم الإيصال اليدوي"><label class="btn" for="rcptPhoto">${x.photo || x.photoPath ? 'تغيير الصورة' : 'تصوير الإيصال'}</label><input id="rcptPhoto" type="file" accept="image/*" capture="environment" hidden data-id="${esc(x.id)}"></div>
    ${x.photoPath || safeImg(x.photo) ? `<div class="rphoto"><img ${x.photoPath ? `data-spath="${esc(x.photoPath)}"` : `src="${esc(x.photo)}"`} alt="صورة الإيصال اليدوي">${st('ok', 'حُفظت صورة الإيصال' + (x.manualNo ? ' رقم ' + x.manualNo : ''))}</div>` : ''}</section>
  </div>
  ${voucherDoc(x)}
  <div class="qc-acts no-print">${qc.more && S.txns[qc.more] ? '<button type="button" class="btn alt" data-act="qcMore">السند الآخر</button>' : ''}<button type="button" class="btn alt" data-act="qcNew">تحصيل جديد</button></div></div>`;
}
// تصغير الصورة قبل حفظها (دالة واحدة لكل الصور: إيصال، ترويسة، شعار). type: 'image/jpeg' أو 'image/png' للشفافية
function compressImg(file, max = 1100, q = 0.6, type = 'image/jpeg') {
  return new Promise((res, rej) => { const fr = new FileReader(); fr.onload = () => { const im = new Image(); im.onload = () => { const k = Math.min(1, max / Math.max(im.width, im.height)), c = document.createElement('canvas'); c.width = Math.round(im.width * k); c.height = Math.round(im.height * k); c.getContext('2d').drawImage(im, 0, 0, c.width, c.height); res(c.toDataURL(type, q)); }; im.onerror = rej; im.src = fr.result; }; fr.onerror = rej; fr.readAsDataURL(file); });
}
// الصورة المحفوظة تُعرض فقط إن كانت صورة مضمّنة صحيحة (لا رابط ولا نص غريب)
const safeImg = v => typeof v === 'string' && /^data:image\/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$/.test(v);

// لا نتائج بسبب بحث أو فلتر: زر يعيد القائمة كاملة (0.73.0). القائمة التي لا سجلات فيها أصلاً تبقى برسالتها
const noRes = () => emptyBox('لا توجد نتائج', '<button type="button" class="btn" data-act="fClr" title="مسح البحث والفلاتر وعرض القائمة كاملة">مسح الفلاتر</button>');
function emptyBox(t, btn) { return `<div class="empty"><p>${esc(t)}</p>${btn || ''}</div>`; }
function tableBox(head, rows, foot, key) { return `<div class="tbl"${key ? ` data-key="${key}"` : ''}><table><thead><tr>${head.map(h => `<th>${h}</th>`).join('')}</tr></thead><tbody>${rows}</tbody>${foot || ''}</table></div>`; }

/* ---------- الشريط العلوي: النظام | المكتب | عنوان الصفحة ---------- */
const OFK = () => LS + '-office';
function office() {
  if (CLOUD) return AU.org ? { name: (AU.org.print_cfg || {}).nm || AU.org.name || '', logo: AU.org.logo_url || '', lh: AU.org.letterhead || '', lh5: AU.org.letterhead_a5 || '', pr: AU.org.print_cfg || null } : null;
  try { return JSON.parse(localStorage.getItem(OFK()) || 'null') || { name: '', logo: '' }; } catch (e) { return { name: '', logo: '' }; }
}
const orgName = () => (office() || {}).name || CFG.brandName || '';
/* ---------- الطباعة بمحرك print-engine (0.15.0) ----------
   كل مطبوع (سند، حجز، عقد، كشف، جدول) يُبنى هنا كمستند، والمحرك يرسمه حسب «الإعدادات ← عامة ← الطباعة».
   الإعدادات في print_cfg.pe: { prefs: الفرق عن الافتراضي، org: بيانات الرأس والتذييل، files: مسارات الختم والتوقيع والخطوط في المخزن } */
const PE_TYPES = ['lease', 'receipt', 'payment', 'booking', 'statement', 'table'];
const peF = arr => arr.filter(a => a && a[1] !== '' && a[1] != null).map(([label, value, kind, wide]) => ({ label, value, kind, wide: !!wide }));
// التاريخ المكتوب داخل نص عربي يُعزل اتجاهه حتى لا ينقلب
const bidiD = s => String(s == null ? '' : s).replace(/\d{1,4}[-/]\d{1,2}[-/]\d{1,4}|\+\d[\d ]{6,}\d/g, '\u2066$&\u2069');
// نص خلية جدول الشاشة إلى قيمة بنوعها، فتأخذ المبالغ والتواريخ تنسيق الطباعة
function peCell(v) {
  v = String(v == null ? '' : v).trim(); if (/^\+\d+$/.test(v)) return '\u200E' + v; // رقم هاتف: + على يساره
  const m = /^(-?)([\d,]+\.\d+)(?: (.+))?$/.exec(v), d = /^(\d{1,2})-(\d{1,2})-(\d{4})$/.exec(v);
  if (!DEC) { const w = /^(-?)(\d{1,3}(?:,\d{3})+|\d+)(?: (.+))?$/.exec(v); if (w && (w[3] === CUR || (!w[3] && /,/.test(w[2])))) return { v: +(w[1] + w[2].replace(/,/g, '')), kind: w[3] ? 'money' : 'amount' }; }
  if (m && m[2].split('.')[1].length === DEC && (!m[3] || m[3] === CUR)) return { v: +(m[1] + m[2].replace(/,/g, '')), kind: m[3] ? 'money' : 'amount' };
  if (d) return { v: `${d[3]}-${d[2].padStart(2, '0')}-${d[1].padStart(2, '0')}`, kind: 'date' };
  if (/^\d{4}-\d{2}-\d{2}$/.test(v)) return { v, kind: 'date' };
  return /^\+?\d[\d ]*$/.test(v) ? { v, kind: 'ref' } : { v: bidiD(v), kind: DEC && new RegExp('\\d\\.\\d{' + DEC + '}(?!\\d)').test(v) ? 'mixed' : '' };
}
const peRaw = () => { const p = (office() || {}).pr; return p && typeof p === 'object' ? p : {}; };
// إعدادات ما قبل 0.15.0: مقاس كل مستند، ونصوص الرأس والتذييل، تنتقل كما هي إلى المحرك
function peOld(c, name) {
  const P = window.PrintEngine.defaults(), org = {}, ls = g => ['r', 'c', 'l'].flatMap(p => String((c[g] || {})[p] || '').split('\n')).map(x => x.trim()).filter(Boolean);
  const to = { rcpt: ['receipt', 'payment', 'booking'], lease: ['lease'], stmt: ['statement'], tbl: ['table'] };
  Object.entries(to).forEach(([k, a]) => { const z = (c.sz || {})[k]; if (z) a.forEach(t => { P.docTypes[t].size = z; }); });
  if (c.mode === 'text') {
    org.sub = ls('hd').filter(x => x !== name).join(' · '); org.footerText = ls('ft').join(' · ');
    Object.values(P.sizes).forEach(z => { if (c.logo === '') z.show.logo = false; if (c.pg === 0) z.show.pages = false; });
  }
  return { prefs: P, org };
}
const peImg = {}; // الختم والتوقيع بعد تنزيلهما: المسار ← الصورة
function peCfg() {
  const o = office() || {}, raw = peRaw(), s = raw.pe && typeof raw.pe === 'object' ? raw.pe : peOld(raw, orgName()), x = s.org || {}, f = s.files || {};
  const t = k => typeof x[k] === 'string' ? x[k].slice(0, 400) : '', im = k => CLOUD ? peImg[f[k]] || '' : safeImg(o[k]) ? o[k] : '';
  // صور «عناصر الصفحة» المضافة: محفوظة وحدها، وتعود هنا إلى عناصرها
  const prefs = window.PrintEngine.normalize(s.prefs); if (HJ() && !(((raw.pe || {}).prefs || {}).general || {}).dateCal) prefs.general.dateCal = 'both'; prefs.items.forEach(i => { if (i.kind === 'image') { const v = CLOUD ? peImg[(f.items || {})[i.id]] : (o.peImgs || {})[i.id]; i.src = safeImg(v) ? v : ''; } });
  return { prefs, files: f, org: { name: t('name') || orgName(), sub: t('sub'), reg: t('reg'), tax: t('tax'), footerText: t('footerText'), taxName: t('taxName'), verifyUrl: /^https:\/\//.test(t('verifyUrl')) ? t('verifyUrl') : '',
    // العملة تتبع دولة النظام، إلا إن اختير غيرها في إعدادات الطباعة (x.code)
    currency: { code: CURS[x.code] ? x.code : LOC.cur, system: LOC.cur, systemLabel: CUR, label: t('cur') || (CURS[x.code] ? CURS[x.code][1] : CUR), decimals: [0, 2, 3].includes(x.dec) ? x.dec : CURS[CURS[x.code] ? x.code : LOC.cur][2] }, logo: safeImg(o.logo) ? o.logo : '', stamp: im('stamp'), signature: im('signature') } };
}
const peDown = async path => { const { data, error } = await SB.storage.from('docs').download(path); if (error) throw error; return data; };
// ينزّل الختم والتوقيع والصور المضافة والخطوط المحفوظة للمنشأة مرة واحدة. تعذّر أحدها لا يوقف الطباعة
async function peFiles() {
  if (!CLOUD) return; const f = peCfg().files;
  const img = async p => { if (typeof p !== 'string' || peImg[p]) return; const d = await readURL(await peDown(p)); if (safeImg(d)) peImg[p] = d; };
  const font = async (name, w, p) => { const k = LS0 + '-pefont:' + p; if (localStorage.getItem(k) && await window.PrintEngine.fontData(name)) return; await window.PrintEngine.addFont(name, await (await peDown(p)).arrayBuffer(), +w, true); localStorage.setItem(k, '1'); };
  await Promise.allSettled([img(f.stamp), img(f.signature), ...Object.values(f.items || {}).map(img), ...Object.entries(f.fonts || {}).flatMap(([n, o]) => Object.entries(o || {}).map(([w, p]) => font(n, w, p)))]);
}
/* البيانات التلقائية داخل نصوص المطبوع: {اسم المستخدم}. بيانات المستند تُترك فارغة فيما لا سجل له (كشف، جدول) */
const PE_VARS = ['اسم المستأجر', 'هاتف المستأجر', 'العقار', 'الوحدة', 'عنوان العقار'];
const peVars = v => { const u = me() || {}; return { 'اسم المستخدم': u.name || '', 'هاتف المستخدم': u.phone || (AU.prof || {}).phone || '', ...Object.fromEntries(PE_VARS.map((k, i) => [k, (v && v[i]) || ''])) }; };
function peDocVars(d) {
  const t = ten(d.tenantId) || {}, o = d.o || {}, u = unit(o.unitId || d.unitId), p = prop((u && u.propId) || o.propId || d.propId);
  return peVars([t.name || o.payer || o.payee, t.phone, p && p.name, u && u.no, p && addrLine(p)]);
}
let peBusy = false;
async function pePrint(doc, { loc, ...o } = {}) {
  if (peBusy) return; if (!window.PrintEngine) { toast('لم يُحمَّل محرك الطباعة. حدّث الصفحة', 'err'); return; }
  peBusy = true;
  try { await peFiles(); const c = peCfg(); if (loc && (loc.cur !== LOC.cur || c.org.currency.code !== LOC.cur)) c.org.currency = { code: loc.cur, label: curSym(loc.cur, loc.sy), decimals: CURS[loc.cur][2] }; await window.PrintEngine.print({ org: c.org, prefs: c.prefs, doc, vars: peVars(), ...o }); }
  catch (e) { toast('تعذّرت الطباعة: ' + e.message, 'err'); }
  peBusy = false;
}
// أعمدة ملخص الكشف: أربعة على الورق العرضي واثنان على الطولي
const peCols = () => { const PE = window.PrintEngine; return PE && (PE.SIZES[peCfg().prefs.docTypes.statement.size] || {}).land ? 4 : 2; };
/* مدة العقد من تاريخيه: أشهر كاملة، وإلا بالأيام */
function peTerm(l) {
  if (!l.end) return [{ label: 'تاريخ بداية العقد', value: l.start, kind: 'date' }, { label: 'مدة العقد', value: 'مفتوحة' }];
  const a = pd(l.start), b = pd(addD(l.end, 1)), n = (b.getFullYear() - a.getFullYear()) * 12 + b.getMonth() - a.getMonth();
  if (n > 0 && a.getDate() === b.getDate()) return [{ kind: 'term', start: l.start, months: n }];
  return [{ label: 'تاريخ بداية العقد', value: l.start, kind: 'date' }, { label: 'مدة العقد', value: nights(l.start, addD(l.end, 1)) + ' يوماً' }];
}
// مستند العقد أو السند أو الحجز كما يطبعه المحرك
function peDoc(id) {
  const doc = inLoc(docLoc(id), () => peDocBase(id));
  if (doc) doc.vars = peDocVars(docGet(id));
  if (doc && !doc.noBc && BC_DEF[doc.type]) doc.barcode = bcLetter(doc.type) + '-' + String(doc.number || '').replace(/^.*?(\d[\d/]*)$/, '$1');
  // العنوان فيه حروف الرقم («سند قبض»): يُطبع الرقم وحده حتى لا تتكرر الكلمة
  if (doc && doc.title && doc.number) { const n = String(doc.number), num = n.split(' ').pop(); if (num !== n && withNo(doc.title, n) === doc.title + ' ' + num) doc.number = num; }
  // رقم لم يؤكده الخادم بعد (بلا إنترنت): يُطبع بعبارته وبلا باركود
  { const o = (docGet(id) || {}).o; if (doc && o && o.noTmp) { doc.number = doc.number + ' (رقم مؤقت)'; delete doc.barcode; doc.noBc = 1; } }
  return doc;
}
function peDocBase(id) {
  const d = docGet(id); if (!d || !(d.o || d.paras)) return null;
  if (d.paras) return { type: 'lease', noBc: 1, title: d.title, number: d.no, date: d.date, printCount: d.printedN + 1, verify: { code: d.code }, status: d.status === 'cancelled' ? 'void' : undefined,
    blocks: [...d.paras.map(b => b.type === 'table' ? b : { ...b, text: bidiD(b.text) }), { type: 'signatures', items: d.signs || [] }] };
  const x = d.o, t = ten(x.tenantId) || {}, base = { number: d.no, date: d.date, printCount: d.printedN + 1, verify: { code: d.code }, status: d.status === 'cancelled' ? 'void' : undefined };
  const amt = (label, v) => ({ type: 'amount', label, value: num(v), words: tafq(v) }), where = docWhere(d);
  if (d.src === 't') {
    const out = x.kind === 'out', l = !out && x.leaseId ? S.leases[x.leaseId] : null, bk = isBk(l), rent = !out && RENTC.includes(x.cat || 'إيجار'), rest = l && rent ? (bk ? bkRem(l) : arrears(l)) : null;
    const place = where + (x.unitId ? '' : where ? ' (العقار كله)' : '');
    if (!(d.signed && !d.tpl)) return { ...base, type: out ? 'payment' : 'receipt', title: out ? 'سند صرف' : rent ? (bk ? 'إيصال حجز' : 'إيصال استلام إيجار') : 'سند قبض', total: num(x.amount), data: {},
      blocks: [{ type: 'amount', label: 'المبلغ', value: num(x.amount) }, ...voucherLines(x).map(t => ({ type: 'text', text: bidiD(t) })), { type: 'fields', items: peF(voucherFacts(x).map(([k, v, kind, wide]) => [k, kind || v === '' ? v : bidiD(v), kind, wide])) },
        out ? { type: 'signatures', stamp: false, items: [{ label: 'المستلم', name: x.payee || '' }, { label: 'المحاسب', user: true, userName: x.by || '' }, { label: 'المعتمد', org: true }] } : { type: 'signatures', items: [{ label: 'المستلم', name: x.by || '', org: true, user: true }] }] };
    return { ...base, type: out ? 'payment' : 'receipt', title: out ? 'سند صرف' : rent ? (bk ? 'إيصال حجز' : 'إيصال استلام إيجار') : 'سند قبض', total: num(x.amount),
      data: bk ? { من: { v: l.start, kind: 'date' }, إلى: { v: bkOut(l), kind: 'date' } } : {},
      blocks: [amt('المبلغ', x.amount), { type: 'fields', items: out
        ? peF([['صرفنا إلى', x.payee || '-'], ['العقار / الوحدة', place], ['البند', x.cat], ['طريقة الدفع', x.method], ['رقم مرجعي / شيك', x.ref, 'ref'], ['حرّره', x.by], ['البيان', bidiD(x.note), '', 1]])
        : [...peF([['استلمنا من', t.name || x.payer || '-'], ['العقار / الوحدة', place], ['عن', (x.cat || 'إيجار') + (bk ? ' · حجز ' + (l.no || '') : '')], ['طريقة الدفع', x.method]]),
          ...(bk ? [{ label: 'فترة الحجز', text: '{{من}} إلى {{إلى}}' }] : l && rent ? peF([[PER[perOf(l)].l, num(l.rent), 'money']]) : []),
          ...(rest == null ? [] : peF([rest > EPS ? ['المتبقي بعد الدفع', num(rest), 'money'] : rest < -EPS ? ['رصيد مقدّم لكم', num(-rest), 'money'] : ['المتبقي بعد الدفع', 'لا يوجد']])),
          ...peF([['رقم مرجعي / شيك', x.ref, 'ref'], ['البيان', rent ? '' : bidiD(x.note), '', 1]])] },
        out ? { type: 'signatures', stamp: false, items: [{ label: 'المستلم', name: x.payee || '' }, { label: 'المحاسب', user: true, userName: x.by || '' }, { label: 'المعتمد', org: true }] } : { type: 'signatures', items: [{ label: 'المستلم', name: x.by || '', org: true, user: true }] }] };
  }
  const l = x, u = unit(l.unitId) || {}, p = prop(u.propId) || {}, off = isBk(l) && bkOff(l);
  if (isBk(l)) {
    const r = bkRem(l), at = (day, h) => `${DAYN[pd(day).getDay()]} {{${h}}}${hjP(day)}`, h = (a, v) => a + (v ? ' الساعة ' + v : '');
    return { ...base, type: 'booking', title: off ? 'إلغاء حجز' : 'تأكيد حجز', total: num(l.rent), data: { دخول: { v: l.start, kind: 'date' }, خروج: { v: bkOut(l), kind: 'date' } },
      blocks: [amt('مبلغ الحجز', l.rent), { type: 'fields', items: [...peF([['الضيف', t.name], ['الهاتف', t.phone, 'ref'], ['المكان', where], ['نوع الإيجار', perName(l)]]),
        { label: 'الدخول', text: h(at(l.start, 'دخول'), l.bk.inT) }, { label: 'الخروج', text: h(at(bkOut(l), 'خروج'), l.bk.outT) },
        ...peF([['عدد الليالي', nights(l.start, bkOut(l)), 'num'], ['المدفوع', num(idx().paid[l.id] || 0), 'money'], off ? ['أُلغي في', l.bk.cancel.date, 'date'] : r > EPS ? ['المتبقي يوم الدخول', num(r), 'money'] : ['المتبقي', 'لا يوجد، مدفوع بالكامل'],
          ['التأمين المسترد', l.deposit ? num(l.deposit) : '', 'money'], ['ملاحظات', bidiD(l.notes), '', 1]])] },
        { type: 'signatures', items: [{ label: 'المكتب', org: true, user: true, userName: (l.created || {}).by || '' }, { label: 'توقيع الضيف', name: t.name || '' }] }] };
  }
  const pa = parentOf(u), subs = u.split ? subUnits(u) : [], own = p.owner || orgName();
  if (!leaseSignedOld(d)) { const c = leaseText(l); return { ...base, type: 'lease', title: 'عقد إيجار', total: rent0(l), blocks: [
    ...c.parties.map(p => ({ type: 'text', text: bidiD(p) })), { type: 'heading', text: 'على ما يأتي' }, { type: 'clauses', items: c.clauses.map(bidiD) },
    ...(c.meter ? [{ type: 'text', text: c.meter }] : []), ...(l.notes ? [{ type: 'heading', text: 'شروط خاصة' }, { type: 'text', text: bidiD(l.notes) }] : []),
    { type: 'signatures', items: [{ label: 'الطرف الأول (المؤجر)', name: c.own, org: true }, { label: 'الطرف الثاني (المستأجر)', name: t.name || '' }] }] }; }
  return { ...base, type: 'lease', title: 'عقد إيجار', total: rent0(l), blocks: [
    { type: 'fields', items: peF([['الطرف الأول (المؤجر)', own], ['ويمثله', p.owner && orgName() !== p.owner ? orgName() : ''], ['الطرف الثاني (المستأجر)', t.name], t.kind === 'شركة' ? ['النوع', 'شركة'] : [idL(t.civil), idT(t.civil), 'ref'], ['الجنسية', t.nat], ['الهاتف', t.phone, 'ref']]) },
    { type: 'heading', text: 'العين المؤجرة' },
    { type: 'fields', items: peF([['العقار / الوحدة', where], ['النوع', utName(u)], ['الدور', floorName(u.floor)], [paciL(p, 2), p.paci, 'ref'], ['عداد الكهرباء', (pa || u).elec, 'ref'], ['جزء من', pa ? 'الشقة ' + pa.no + ' (' + onePaci(p) + ')' : ''], ['العنوان', addrLine(p), '', 1], ['تشمل', subs.length ? 'الشقة كاملة بوحداتها: ' + subs.map(s => s.no).join('، ') : '', '', 1]]) },
    { type: 'heading', text: 'المدة والإيجار' },
    { type: 'fields', items: [...peTerm(l), ...peF([['نوع الإيجار', PER[perOf(l)].t], ['الغرض', l.purpose], [rentLbl(l), rent0(l), 'money'], ['التأمين', l.deposit ? num(l.deposit) : '', 'money'], ['الإيجار بالحروف', tafq(l.rent), '', 1]])] },
    { type: 'text', text: `يُدفع الإيجار مقدماً في أول كل ${PER[perOf(l)].u}، ويُرد التأمين عند الإخلاء بعد خصم ما على المستأجر.` },
    { type: 'heading', text: 'على من التكاليف' },
    { type: 'fields', items: COST_KEYS.map(([k, full]) => ({ label: full, value: COST_WHO[costWho(l, k)], wide: full.length > 32 })) },
    { type: 'note', text: '«شامل في الإيجار» يعني أن المؤجر يتحمّلها. ما على المستأجر يُضاف إلى كشف حسابه عند استحقاقه.' },
    ...(l.notes ? [{ type: 'heading', text: 'شروط وملاحظات' }, { type: 'text', text: bidiD(l.notes) }] : []),
    { type: 'signatures', items: [{ label: 'الطرف الأول (المؤجر)', name: own, org: true }, { label: 'الطرف الثاني (المستأجر)', name: t.name || '' }] }] };
}
// target: 'digital' لنسخة PDF التي يظهر فيها الختم والتوقيع. كل طباعة تُسجَّل في سجل المستند
/* توقيع من سجّل السند أو الحجز وختمه بمقاسهما، وختم الحالة، من الخادم (doc_sign في ملف 028، وقبله doc_signature): يتأكد أنه سجّله ولم يغيّره غيره.
   بلا توقيع يُطبع كما كان. العقد يوقّعه المؤجر بيده */
async function peUserSign(id) {
  const d = docGet(id); if (!d || !d.o || !(d.src === 't' || d.src === 'l' && isBk(d.o))) return {};
  const ok = d.status !== 'cancelled', state = (src, mm) => ok && safeImg(src) ? { src, mm, date: d.o.date } : null, demo = () => d.src === 't' && d.o.demo && AE ? { stateStamp: state(AE._.wordStamp(d.o.kind === 'out' ? 'صُرف' : 'مدفوع', '#B23A2E', [40, 15]).toDataURL('image/png'), [40, 15]) } : {};
  if (!CLOUD || !AU.org) return demo();
  const wait = new Promise(ok => setTimeout(() => ok({ late: 1 }), 6000)), a = { p_org: AU.org.id, p_col: d.src === 't' ? 'txns' : 'leases', p_id: d.o.id };
  const get = async () => { const r = await SB.rpc('doc_sign', a); if (!r.error || !/PGRST202|42883/.test(r.error.code)) return r; const o = await SB.rpc('doc_signature', a); return { ...o, data: o.data && { signature: o.data } }; };
  const r = await Promise.race([get(), wait]).catch(() => ({ late: 1 }));
  if (r.late) toast('تعذّر تحميل التوقيع، فطُبع المستند بدونه', 'err');
  const x = r.data || {}, m = x.opts || {};
  return { ...(x.stamp2 ? {} : demo()), ...(safeImg(x.signature) && { userSign: x.signature, userSignMm: m.signature }), ...(safeImg(x.stamp) && { userStamp: { src: x.stamp, mm: m.stamp } }), ...(x.stamp2 && { stateStamp: state(x.stamp2, m.stamp2) }) };
}
async function peDocPrint(id, target) {
  { const d = docGet(id); if (d && d.o && d.o.noTmp) await noReady(d.src === 't' ? 'txns' : 'leases', d.o.id); }
  const doc = peDoc(id); if (!doc || peBusy) return;
  peBusy = true; try { Object.assign(doc, await peUserSign(id)); } finally { peBusy = false; }
  pePrint(doc, { target, loc: docLoc(id), onPrint: () => {
    const x = S.txns[id.slice(2)]; if (id.startsWith('t-') && x && (!x.printed || !x.for) && !voucherOld(x) && can('txns.edit') && !SY.ro) { S.txns[x.id] = { ...x, printed: x.printed || stamp(), for: voucherFor(x), ...(!x.for && voucherTax(x) ? { vat: voucherTax(x) } : {}) }; persist(); }
    if (canDocRec(id)) docPrinted(id);
  } });
}
// عدة مستندات في طباعة واحدة، كل مستند يبدأ بصفحة جديدة وله رقمه وكوده
function peDocsPrint(ids) { const docs = ids.map(peDoc).filter(Boolean); if (docs.length) pePrint(docs[0], { docs, onPrint: () => { const a = ids.filter(canDocRec); if (a.length) docPrinted(...a); } }); }
// زر الطباعة العام: المستند أو الكشف المعروض، وإلا الصفحة نفسها كما هي
function printPage() {
  const id = curDocId(); if (id) return peDocPrint(id);
  if (view === 'prop' && pTab === 'hand' && handDoc) return pePrint({ type: 'statement', date: today(), verify: false, ...handDoc });
  if (view === 'statements' && ['rev', 'tax'].includes(stK)) return pePrint({ type: 'statement', date: today(), verify: false, ...stDoc });
  if (view === 'statements' && stId && stDoc) return pePrint({ type: 'statement', date: today(), verify: false, period: { from: stFrom, to: stTo }, ...stDoc });
  print();
}
/* ---- تبويب «الطباعة» في الإعدادات: صفحة إعدادات المحرك نفسها، وأزرارها في الشريط السفلي ---- */
const PES = { host: null, h: null, org: '', base: null, draft: null };
const peOrg = () => CLOUD ? (AU.org || {}).id || '' : 'local';
function peSettingsHtml() {
  const b = (k, t, c, tip) => `<button type="button" class="btn ${c || ''}" data-act="peA" data-id="${k}"${tip ? ` title="${tip}"` : ''}>${t}</button>`, more = matchMedia('(max-width:900px)').matches;
  return `<div class="bar">${b('save', 'حفظ')}${b('test', more ? 'صفحة اختبار' : 'طباعة صفحة اختبار', 'gold', 'يطبع المستند الظاهر في المعاينة')}${more ? b('more', 'المزيد', 'alt') : b('export', 'تصدير الإعدادات', 'alt', 'ملف لنقل التنسيق إلى نظام آخر') + b('import', 'استيراد الإعدادات', 'alt') + b('copypos', 'نسخ الترتيب', 'alt', 'ينسخ ترتيب هذا المقاس إلى باقي المقاسات') + b('reset', 'استعادة الافتراضي', 'alt')}</div><div class="pe-host" id="peHost"><p>جارٍ التحميل…</p></div>`;
}
const peOpen = () => view === 'settings' && sTab === 'print' && !!me();
const peSize = () => { const h = PES.host; if (h && h.isConnected) h.style.height = Math.max(380, innerHeight - (h.getBoundingClientRect().top + scrollY) - parseFloat(getComputedStyle(document.body).paddingBottom)) + 'px'; };
addEventListener('resize', () => requestAnimationFrame(peSize));
// تحديث الصفحة (وصول بيانات، تغيير الثيم) لا يعيد بناء الإعدادات المفتوحة حتى لا يضيع ما لم يُحفظ
function peHold() {
  if (!peOpen() || !PES.h || !PES.host.isConnected || PES.org !== peOrg()) return false;
  const bs = [...document.querySelectorAll('[data-act="peA"]')], on = $('#mActs') && $('#mActs').contains(bs[0]) ? '#mActs' : '#foot .f-acts';
  renderBars(); bs.forEach(b => $(on).appendChild(b)); PES.h.theme(isDark() ? 'dark' : 'light');
  if (!$('#tbPanel').hidden && panelK) $('#tbPanel').innerHTML = panelHtml(panelK);
  return true;
}
async function peMount() {
  document.body.classList.toggle('pe-on', peOpen());
  if (PES.h) { PES.h.destroy(); PES.h = null; }
  const host = $('#peHost'); if (!host) return;
  PES.host = host; peSize(); if (!window.PrintEngine) { host.textContent = 'لم يُحمَّل محرك الطباعة. حدّث الصفحة.'; return; }
  await peFiles(); if (!host.isConnected) return;
  const c = peCfg(), org = peOrg(), dr = PES.draft && PES.org === org ? PES.draft : null; PES.org = org; PES.base = c.org; PES.draft = dr; host.textContent = '';
  PES.h = window.PrintEngine.mountSettings(host, { prefs: (dr || c).prefs, org: (dr || c).org, types: PE_TYPES, vars: peVars(['سالم أحمد (مثال)', '00000000', 'عمارة المثال', '12', 'شارع المثال، المدينة']), noFoot: true, theme: isDark() ? 'dark' : 'light', onChange: v => { PES.draft = { prefs: JSON.parse(JSON.stringify(v.prefs)), org: { ...v.org } }; }, onSave: peSave });
  if (dr) PES.h.message('رجعت تعديلاتك التي لم تُحفظ', 'dirty');
}
const peUp = async (blob, ext, type) => { const path = [SY.org, '_', 'print', uid() + '.' + ext].join('/'), { error } = await SB.storage.from('docs').upload(path, blob, { contentType: type, upsert: false }); if (error) throw error; return path; };
async function peSave({ prefs, org }) {
  if (SY.ro) throw new Error('للمشاهدة فقط');
  const PE = window.PrintEngine, raw = peRaw(), b = PES.base, patch = {}, files = { ...((raw.pe || {}).files || {}) }; let note = '';
  if (org.logo !== b.logo) {
    let d = ''; if (org.logo) for (const max of [512, 384, 256]) { d = await compressImg(fetchData(org.logo), max, undefined, 'image/png'); if (d.length <= 200000) break; }
    if (d.length > 200000) throw new Error('صورة الشعار كبيرة، اختر صورة أصغر'); patch.logo = org.logo = d;
  }
  for (const k of ['stamp', 'signature']) if (org[k] !== b[k]) {
    if (!CLOUD) patch[k] = org[k]; else if (!org[k]) delete files[k];
    else { files[k] = await peUp(fetchData(org[k]), 'png', 'image/png'); peImg[files[k]] = org[k]; }
  }
  // صور العناصر المضافة: لا تدخل في نص الإعدادات (حجمه محدود). ما تعذّر تنزيله يبقى مساره كما هو
  const had = files.items || {}, items = {}, local = {};
  for (const i of prefs.items.filter(x => x.kind === 'image')) {
    if (!safeImg(i.src)) { if (had[i.id]) items[i.id] = had[i.id]; continue; }
    if (!CLOUD) local[i.id] = await compressImg(fetchData(i.src), 500, undefined, 'image/png');
    else if (peImg[had[i.id]] === i.src) items[i.id] = had[i.id];
    else { items[i.id] = await peUp(fetchData(i.src), 'png', 'image/png'); peImg[items[i.id]] = i.src; }
  }
  if (CLOUD) files.items = items; else patch.peImgs = local;
  const slim = PE.compactPrefs({ ...prefs, items: prefs.items.map(i => i.kind === 'image' ? { ...i, src: '' } : i) });
  // الافتراضي في السعودية «الاثنان»، فيُحفظ اختيار «ميلادي» صراحة
  if (HJ()) slim.general = { ...(slim.general || {}), dateCal: prefs.general.dateCal };
  // ملفات الخطوط: تُرفع للمنشأة لتصل كل أجهزتها. إن لم يقبلها المخزن بقيت على هذا الجهاز
  if (CLOUD) {
    const had = files.fonts || {}, fonts = {};
    for (const f of prefs.fonts.filter(x => x.src === 'file')) {
      const data = await PE.fontData(f.name), o = { ...(had[f.name] || {}) };
      for (const w of [400, 700]) if (data && data[w] && !o[w]) try {
        const m = String.fromCharCode(...new Uint8Array(data[w]).subarray(0, 4)), e = m === 'OTTO' ? 'otf' : m === 'wOFF' ? 'woff' : m === 'wOF2' ? 'woff2' : 'ttf';
        o[w] = await peUp(new Blob([data[w]], { type: 'font/' + e }), e, 'font/' + e); try { localStorage.setItem(LS0 + '-pefont:' + o[w], '1'); } catch (x) {}
      } catch (x) { note = 'تم الحفظ. الخط المرفوع محفوظ على هذا الجهاز فقط'; }
      if (Object.keys(o).length) fonts[f.name] = o;
    }
    files.fonts = fonts;
  }
  const x = { sub: org.sub, reg: org.reg, tax: org.tax, footerText: org.footerText, taxName: org.taxName, verifyUrl: org.verifyUrl };
  if (org.name !== orgName()) x.name = org.name; const cc = CURS[org.currency.code] && org.currency.code !== LOC.cur ? org.currency.code : ''; if (cc) x.code = cc; if (org.currency.label !== (cc ? CURS[cc][1] : CUR)) x.cur = org.currency.label; if (org.currency.decimals !== (cc ? CURS[cc][2] : DEC)) x.dec = org.currency.decimals;
  patch.pr = { ...raw, pe: { prefs: slim, org: x, files } };
  if (JSON.stringify(patch.pr).length > 18000) throw new Error('الإعدادات أكبر من المسموح، احذف بعض الخطوط أو العناصر المضافة أو اختصر النصوص');
  await officePut(patch); PES.base = { ...org }; PES.draft = null;
  const im = $('#tbOrg img'); if (im && org.logo) im.src = org.logo;
  return note || (CLOUD ? 'تم الحفظ لكل أجهزة المكتب' : 'تم الحفظ');
}
function setPageTitle() {
  const h = me() && view !== 'login' ? $('#main h1') : null, t = h ? h.textContent.trim() : '';
  if (h) h.classList.add('pg-h');
  // الصفّان تحت الشريط العلوي كنظام الصرف: الداكن لتبويبات الصفحة، والفاتح لسطر الملاحظة (يختفي على الجوال)
  const inApp = !!(me() && view !== 'login');
  const tabs = inApp ? $('#main .pg-tabs') : null;
  let note = '';
  if (h) { const box = h.parentElement, sub = [...box.children].find(e => e !== h && e.classList.contains('mute') && !e.matches('a')); if (sub) { note = sub.textContent.trim(); sub.remove(); } }
  if (!note && inApp) note = VNOTE[view] || '';
  // لا أزرار في الصف الفاتح: أزرار رأس الصفحة تنزل إلى الشريط السفلي على الكمبيوتر، وتبقى في الصفحة على الجوال
  const wide = !matchMedia('(max-width:900px)').matches;
  if (h) { const bar = h.closest('.bar'), hb = bar && [...bar.children].find(e => e.contains(h)); if (bar && hb && bar.parentElement === $('#main')) { const rest = [...bar.children].filter(e => e !== hb); if (rest.length) { const fa = wide ? $('#foot .f-acts') : $('#mActs'); rest.forEach(e => { (e.matches('.acts') ? [...e.children] : [e]).forEach(b => { if (b.matches('.btn,a.btn,label.btn')) fa && fa.appendChild(b); }); }); bar.remove(); $('#main').prepend(hb); hb.style.display = 'none'; } } }
  // أزرار الصفحة والتبويبات (عقد جديد، طلب صيانة، سند قبض/صرف، كشف حساب، تعديل بيانات العقار) تنتقل للشريط السفلي كذلك، ولا يبقى فوق المحتوى إلا السطر النصي إن وُجد
  if (inApp) [...$('#main').children, ...$('#main').querySelectorAll(':scope>section>.bar.to-foot')].filter(e => e.matches('.bar:not(.fbar)') && !(h && e.contains(h))).forEach(bar => {
    const bs = [...bar.querySelectorAll(':scope>.btn,:scope>.acts>.btn')], fa = wide ? $('#foot .f-acts') : $('#mActs');
    if (!bs.length || !fa) return;
    bs.forEach(b => fa.appendChild(b)); bar.querySelectorAll(':scope>.acts').forEach(x => { if (!x.children.length) x.remove(); });
    if (!bar.textContent.trim()) bar.remove();
  });
  // أي مجموعة أزرار معلَّمة foot-acts داخل الصفحة (مثل أدوات الأدوار تحت الفلاتر) تنتقل للشريط السفلي كذلك (0.10.6)
  // ومجموعات .xl-acts (زر وتحته شرح): الزر ينزل، والشرح يصير title على الزر وعلامة ⓘ واحدة بجانب عنوان المجموعة
  if (inApp) $('#main').querySelectorAll('.foot-acts').forEach(g => { const fa = wide ? $('#foot .f-acts') : $('#mActs'); if (!fa) return;
    const sec = g.closest('section'), tips = [];
    [...g.children].forEach(c => { const b = c.matches('.btn,a.btn,label.btn') ? c : c.querySelector(':scope>.btn,:scope>label.btn'); if (!b) return;
      const ex = [...c.querySelectorAll(':scope>small:not(.dz-h)')].map(x => x.textContent.trim()).join(' '); if (ex) { b.title = ex; tips.push('«' + b.textContent.trim() + '»: ' + ex); }
      const fi = b.querySelector('input[type=file]'); if (fi && sec) sec._dzIn = fi;
      fa.appendChild(b); if (c !== b) c.remove(); });
    if (!g.children.length) { const pv = g.previousElementSibling, hd = sec?.querySelector('h2'); if (pv && pv.matches('h3') && !g.nextElementSibling) pv.remove(); if (hd && tips.length) hd.appendChild(itip(tips.join(' · '))); g.remove(); } });
  { const ma = $('#mActs'), n = ma && !wide && me() && view !== 'login' ? ma.children.length : 0; document.body.classList.toggle('m-acts', n > 0);
    if (n) { const lng = [...ma.children].some(b => b.textContent.trim().length > 13), cols = Math.min(lng ? 2 : 3, n); ma.style.gridTemplateColumns = `repeat(${cols},minmax(0,1fr))`; document.body.style.setProperty('--macts-h', (Math.ceil(n / cols) * 48 + 10) + 'px'); } }
  // الصفّان ثابتان في كل الصفحات: الداكن لأقسام الصفحة (أو اسمها)، والفاتح لسطر التعريف
  $('#sbTabs').innerHTML = '';
  if (tabs) $('#sbTabs').appendChild(tabs); else if (inApp && t) $('#sbTabs').innerHTML = `<div class="tabs"><button class="on" type="button" tabindex="-1">${esc(t)}</button></div>`;
  // صف ثانٍ لأقسام التبويب المفتوح (الإعدادات)، والقسم المفتوح يبقى ظاهراً إن كان الصف أعرض من الشاشة
  const sub = inApp ? $('#main .pg-sub') : null, sb = $('#sbSub'); sb.innerHTML = ''; if (sub) sb.appendChild(sub);
  document.body.classList.toggle('sb-s', !!sub);
  if (view === 'money') $('#main select.tt-f[aria-label="النوع"]')?.remove();   // تغني عنه التبويبات
  const inTabs = !!note && ['home', 'tenants', 'leases', 'maint', 'prop', 'doc'].includes(view);
  if (inTabs) $('#sbTabs').insertAdjacentHTML('beforeend', `<span class="sb-info" title="${esc(note)}">${esc(note)}</span>`);
  $('#sbNote').innerHTML = note && !inTabs ? `<span>${esc(note)}</span>` : '';
  const hasT = inApp && !!(tabs || t), hasN = inApp && !!note && !inTabs;
  $('#subbar').hidden = !(hasT || hasN);
  document.body.classList.toggle('sb-t', hasT); document.body.classList.toggle('sb-n', hasN);
  document.body.classList.toggle('sb-solo', hasT && !tabs);
  { const on = sub && sub.querySelector('.on'); if (on) { const a = on.getBoundingClientRect(), b = sb.getBoundingClientRect(); if (a.left < b.left) sb.scrollLeft += a.left - b.left - 8; else if (a.right > b.right) sb.scrollLeft += a.right - b.right + 8; } }
  const o = me() && !isSA() ? office() : null, og = $('#tbOrg');
  og.hidden = !(o && (o.name || o.logo));
  if (!og.hidden) og.innerHTML = `${o.logo ? `<span class="org-logo"><img src="${esc(o.logo)}" alt=""></span>` : ''}<span class="org-t"><b>${esc(o.name)}</b><span class="org-pg">${esc(t)}</span></span>`;
  $('#tbPage').textContent = t;
  let bp = $('#brandPg'); if (!bp) { bp = document.createElement('span'); bp.id = 'brandPg'; bp.className = 'brand-pg'; $('#brandSub').after(bp); } bp.textContent = t;
  document.body.classList.toggle('has-org', !og.hidden);
  document.title = (t ? t + ' · ' : '') + (CFG.brandName || '');
  // شريط العنوان الذي لم يبقَ فيه إلا العنوان المخفي (للطباعة) يُخفى على الشاشة حتى لا يترك فراغاً فوق المحتوى
  if (h) { const bar = h.closest('.bar'); if (bar && bar.parentElement === $('#main')) { bar.classList.remove('bar-ttl'); bar.classList.toggle('bar-ttl', !bar.offsetHeight); } }
}
const LET_N = { in: 'سند القبض', out: 'سند الصرف', lease: 'عقد الإيجار', book: 'الحجز', maint: 'طلب الصيانة', doc: 'المستند اليدوي' };
const lettersFields = () => `<div class="let-g">${Object.keys(LET_DEF).map(k => `<label class="field">${LET_N[k]}<input id="let_${k}" maxlength="10" value="${esc(letter(k))}" placeholder="${LET_DEF[k]}" autocomplete="off"><small class="n">التالي: ${esc(k === 'in' || k === 'out' ? nextNo(k) : k === 'lease' ? leaseNo() : k === 'book' ? bkNo() : k === 'maint' ? maintNo() : docNo(letter(k), Object.values(S.docs)))}</small></label>`).join('')}</div>
  <h3 class="fsep">حروف الباركود: لابد أن تكون حروفاً إنجليزية</h3><div class="let-g">${Object.keys(BC_DEF).map(k => `<label class="field">${LET_N[{ receipt: 'in', payment: 'out', lease: 'lease', booking: 'book' }[k]]}<input id="bc_${k}" maxlength="6" dir="ltr" value="${esc(bcLetter(k))}" placeholder="${BC_DEF[k]}" autocomplete="off"></label>`).join('')}</div>`;
function lettersSection() {
  return `<section class="card pad"><div class="bar to-foot"><h2 style="margin:0">حروف الأرقام</h2><button class="btn" data-act="letSave">حفظ الحروف</button></div>
    ${lettersFields()}</section>`;
}
// يقرأ الخانات let_* ويفحصها ثم يحفظ. يرجع true عند نجاح الحفظ
async function saveLetters() {
  if (SY.ro) { toast('للمشاهدة فقط'); return false; }
  const no = {}, seen = {};
  const used = { in: allTx().filter(t => t.kind === 'in'), out: allTx().filter(t => t.kind === 'out'), lease: Object.values(S.leases).filter(l => !l.bk), book: Object.values(S.leases).filter(l => l.bk), maint: Object.values(S.maint), doc: Object.values(S.docs) };
  for (const k of Object.keys(LET_DEF)) {
    const v = (($('#let_' + k) || {}).value || '').trim().replace(/\s+/g, ' ') || LET_DEF[k];
    if (!LET_RE.test(v)) { need('#let_' + k, 'حتى 10 حروف بلا رموز. المسافة للعربية فقط'); return false; }
    if (seen[v.toLowerCase()]) { need('#let_' + k, '«' + v + '» مكرر في ' + seen[v.toLowerCase()]); return false; }
    seen[v.toLowerCase()] = LET_N[k];
    const other = v !== letter(k) && Object.keys(used).find(o => o !== k && used[o].some(x => String(x.no || '').replace(/ \S+$/, '') === v));
    if (other) { need('#let_' + k, '«' + v + '» مستعمل في أرقام ' + LET_N[other] + '، اختر غيره'); return false; }
    no[k] = v;
  }
  no.bc = {};
  for (const k of Object.keys(BC_DEF)) {
    const el = $('#bc_' + k), v = (el ? el.value.trim() : bcLetter(k)) || BC_DEF[k];
    if (!BC_RE.test(v)) { need('#bc_' + k, 'حروف الباركود إنجليزية فقط (حتى 6)'); return false; }
    no.bc[k] = v;
  }
  try { await officePut({ pr: { ...peRaw(), no } }); } catch (e) { toast('تعذّر الحفظ: ' + e.message, 'err'); return false; }
  toast('تم حفظ حروف أرقام المستندات'); render(); return true;
}
/* تبويب «الدولة والعملة» وخطوتها في شاشة الإعداد الأول: الدولة تختار عملتها، ويمكن اختيار عملة غيرها. المعاينة تتغير مع الاختيار ولا يُحفظ شيء قبل الزر */
let LCD = null; // ما اختير ولم يُحفظ
const locPrev = l => { const v = 1234567.891, dec = CURS[l.cur][2], txt = n => n.toLocaleString('en-US', { minimumFractionDigits: dec, maximumFractionDigits: dec }), a = Math.floor(v % 1e4 * 10 ** dec) / 10 ** dec, [i, f] = txt(a).split('.');
  return `<b class="loc-amt no-fils"><bdi dir="ltr">${i}${f ? `<small class="fils">.${f}</small>` : ''}</bdi> <bdi>${esc(curSym(l.cur, l.sy))}</bdi></b><span class="no-fils">${esc(tafq(a, l.cur))}</span><span class="no-fils">${esc(tafq(300, l.cur))}</span><b>${dec ? 'خانات الكسر: ' + dec : 'بلا كسور'}</b>${(x => `<span>الهوية: ${esc(x.id[0] + (x.id[2] ? '، ' + x.id[2] : ''))}</span>${x.cc ? `<span>مفتاح الهاتف: <bdi dir="ltr">+${x.cc}</bdi></span>` : ''}<span>العنوان: ${esc([x.ad.gov, x.ad.area, x.ad.block[0]].join('، '))}</span><span>الدفع: ${esc(x.pay.join('، '))}</span>`)(CXS[l.c] || CXS.XX)}`; };
const locSyms = cur => [['ar', 'عربي'], ['code', 'الرمز الدولي'], ...(CURS[cur][7] ? [['sign', 'العلامة']] : [])].map(([v, t]) => ({ v, t: curSym(cur, v) + ' · ' + t }));
function locFields() {
  const l = LCD || LOC;
  return `<div class="let-g loc-g"><label class="field">الدولة<select id="loc_c">${opts(Object.entries(CTRY).map(([v, x]) => ({ v, t: x[0] })), l.c)}</select></label>
    <label class="field">العملة<select id="loc_cur">${opts(Object.entries(CURS).map(([v, x]) => ({ v, t: x[0] })), l.cur)}</select></label>
    <label class="field">رمز العملة<select id="loc_sy">${opts(locSyms(l.cur), l.sy)}</select></label></div>
    <div class="su-paper loc-p" id="locPrev" aria-live="polite">${locPrev(l)}</div>`;
}
let TXD = null; // ما كُتب في خانات الضريبة ولم يُحفظ
const taxSug = c => ((CXS[c] || CXS.XX).tax || {});
const taxNote = c => taxSug(c).n || 'اكتب النسبة المعمول بها في بلدك بعد مراجعة محاسبك.';
function taxBox() {
  const c = (LCD || LOC).c, t = TXD || { on: taxCfg().on, r: taxCfg().r || taxSug(c).r || '' };
  return `<h3 class="fsep">ضريبة الإيجار التجاري (اختيارية)</h3><div class="let-g tax-g"><label class="chk"><input type="checkbox" id="tax_on"${t.on ? ' checked' : ''}>تفعيل الضريبة</label>
    <label class="field">النسبة %<input id="tax_r" type="text" inputmode="decimal" maxlength="6" value="${esc(t.r)}"${t.on ? '' : ' disabled'}></label></div>
    <p class="tax-n"><span id="taxNote">${esc(taxNote(c))}</span> عند التفعيل تُضاف على عقود المكاتب والمحلات والمخازن الجديدة، وتظهر في العقد والسند والكشف. العقود المسجلة لا تتغير إلا بتعديلها.</p><div class="err" id="taxErr" role="alert"></div>`;
}
const taxRead = () => ({ on: !!($('#tax_on') || {}).checked, r: decOf(($('#tax_r') || {}).value) });
document.addEventListener('input', e => { if (e.target.id !== 'tax_on' && e.target.id !== 'tax_r') return; TXD = taxRead(); $('#tax_r').disabled = !TXD.on; $('#taxErr').textContent = ''; });
function locSave() {
  const t = taxRead(), r = +t.r;
  if (t.on && !(r > 0 && r <= 100)) { $('#taxErr').textContent = 'اكتب نسبة الضريبة من 0.01 إلى 100'; $('#tax_r').focus(); return; }
  return saveLoc(() => { TXD = null; toast('تم حفظ الدولة والعملة والضريبة'); render(); }, { tax: { on: t.on ? 1 : 0, r: r > 0 && r <= 100 ? r : 0 } });
}
function locSection() {
  return `<section class="card pad"><div class="bar to-foot"><h2 style="margin:0">الدولة والعملة والضريبة</h2><button class="btn" data-act="locSave">حفظ</button></div>${locFields()}${taxBox()}</section>`;
}
document.addEventListener('change', e => { const k = (/^loc_(c|cur|sy)$/.exec(e.target.id || '') || [])[1]; if (!k) return;
  const l = { ...(LCD || LOC), [k]: e.target.value }; if (k === 'c') l.cur = CTRY[l.c][1]; if (l.sy === 'sign' && !CURS[l.cur][7]) l.sy = 'ar'; LCD = l;
  $('#loc_cur').value = l.cur; $('#loc_sy').innerHTML = opts(locSyms(l.cur), l.sy); $('#locPrev').innerHTML = locPrev(l);
  if (k === 'c' && $('#tax_r')) { $('#tax_r').value = taxSug(l.c).r || ''; $('#taxNote').textContent = taxNote(l.c); TXD = taxRead(); } });
// يغيّر العملة لكل المنشأة. المبالغ المخزنة لا تُحوَّل، فإن وُجدت مبالغ مسجلة يُطلب التأكيد أولاً. more: ما يُحفظ معها (خطوة شاشة الإعداد)
function saveLoc(done, more = {}) {
  if (SY.ro) { toast('للمشاهدة فقط'); return; }
  const l = locOf(LCD || LOC), was = LOC, n = Object.values(S.txns).length + Object.values(S.leases).length;
  const put = async () => {
    const pr = { ...peRaw(), loc: l, ...more };
    // اسم العملة وكسورها في «الطباعة» يرجعان إلى عملة المنشأة حتى لا يختلف المطبوع عن الشاشة
    if ((l.cur !== was.cur || l.sy !== was.sy) && pr.pe && pr.pe.org) { pr.pe = { ...pr.pe, org: { ...pr.pe.org } }; delete pr.pe.org.cur; delete pr.pe.org.dec; delete pr.pe.org.code; }
    try { await officePut({ pr }); } catch (e) { toast('تعذّر الحفظ: ' + e.message, 'err'); return; }
    LCD = null; PES.draft = null; locSync(); done();
  };
  if (l.cur === was.cur || !n) return put();
  confirmOp({ op: 'move', title: 'تغيير العملة', rows: [['من', CURS[was.cur][0]], ['إلى', CURS[l.cur][0]], ['المبالغ المسجلة', 'تبقى بأرقامها بلا تحويل، ويتغير اسم العملة ورمزها فقط'], ['مثال', '300 ' + curSym(was.cur, was.sy) + ' تظهر 300 ' + curSym(l.cur, l.sy)], ['المستندات الموقّعة', 'تبقى بعملتها يوم التوقيع']], okText: 'تغيير العملة', onOk: put });
}
function officeSection() {
  const o = office() || { name: '', logo: '' };
  return `<section class="card pad"><div class="bar to-foot"><h2 style="margin:0 0 6px">اسم الشركة والشعار</h2>${suCan() ? `<button class="btn alt" data-act="suOpen">${(suState() || {}).done || !suState() ? 'إعادة شاشة الإعداد' : 'إكمال الإعداد الأول'}</button>` : ''}</div>
    <div class="ofc"><span class="ofc-logo">${o.logo ? `<img src="${esc(o.logo)}" alt="">` : 'الشعار'}</span>
    <div class="ofc-f"><div class="ofc-n"><label>اسم الشركة<input id="ofcName" maxlength="80" value="${esc(o.name)}" placeholder="مثال: مكتب الأمانة لإدارة العقارات"></label><button class="btn" data-act="ofcSave">حفظ الاسم</button></div>
    <div class="acts"><label class="btn alt">رفع شعار<input type="file" id="ofcLogo" accept="image/png,image/jpeg,image/webp" hidden></label><small class="dz-h">أو اسحب الملف وأفلته هنا</small>${o.logo ? '<button class="btn no" data-act="ofcDel">حذف الشعار</button>' : ''}</div></div></div></section>`;
}
// يحفظ شعار المكتب أو إعدادات الطباعة، ويرمي خطأً مفهوماً إن تعذّر الحفظ
async function officePut(patch) {
  if (!CLOUD) { localStorage.setItem(OFK(), JSON.stringify({ ...(office() || {}), ...patch })); return; }
  const org = AU.org, set = async (fn, args, col, v) => {
    const { error } = await SB.rpc(fn, { p_org: org.id, ...args });
    if (error) throw new Error(/function|schema|column/.test(error.message) ? 'القاعدة تحتاج تحديثاً' : /not allowed/.test(error.message) ? 'الحفظ للمدير أو من منحه «الإعدادات»' : error.message);
    org[col] = v; const x = AU.orgs.find(o => o.id === org.id); if (x) x[col] = v;
  };
  if ('pr' in patch) await set('set_org_print', { p_cfg: patch.pr }, 'print_cfg', patch.pr);
  if ('logo' in patch) await set('set_org_logo', { p_logo: patch.logo || null }, 'logo_url', patch.logo || null);
}
async function saveOffice(patch, msg) {
  try { await officePut(patch); } catch (e) { toast('تعذّر الحفظ: ' + e.message, 'err'); return; }
  if (msg) toast(msg); render();
}
// اسم الشركة كما يظهر في الشريط والمطبوعات. مع قاعدة البيانات يُحفظ في إعدادات المنشأة (print_cfg.nm)، ويبقى اسم الحساب عند صاحب النظام كما هو
function namePatch(v) {
  const raw = { ...peRaw() }; if (raw.pe && raw.pe.org && raw.pe.org.name) { raw.pe = { ...raw.pe, org: { ...raw.pe.org } }; delete raw.pe.org.name; }
  if (!CLOUD) return { name: v, ...(Object.keys(raw).length ? { pr: raw } : {}) };
  if (v === (AU.org || {}).name) delete raw.nm; else raw.nm = v;
  return { pr: raw };
}
/* ---------- شاشة الإعداد الأول (0.20.0) ----------
   تظهر للمدير عند أول دخول ما دامت المنشأة بلا شعار ولا إعدادات محفوظة، وتُفتح ثانية من «الإعدادات ← عامة ← الشركة والشعار».
   كل خطوة تُحفظ عند «التالي» في نفس مكان الإعدادات. الحالة في print_cfg.setup: { s: آخر خطوة، done: 1 } */
const SU_STEPS = ['الاسم', 'العملة', 'الشعار', 'الحروف', 'البداية'];
let SU = { s: 1, name: null, auto: '', busy: false };
const suCan = () => !!me() && isOwner() && !AU.sup && !SY.ro;
const suState = () => peRaw().setup || null;
const suDue = () => { const o = office(); return suCan() && !!o && !o.logo && !o.pr && SU.auto !== peOrg(); };
const suMark = (s, done) => ({ ...(suState() || {}), s, v: 2, ...(done ? { done: 1 } : {}) });
function suOpen() { const x = suState(); SU = { ...SU, s: x && !x.done && x.s ? Math.min(x.v ? 4 : 2, x.s) : 1, name: null }; LCD = null; go('setup'); }
function suGo(n) { SU.s = n; render(); scrollTo(0, 0); }
async function suNext() {
  if (SU.busy) return; const err = t => pgErr('suErr', t), patch = {}; let pr = null;
  if (SU.s === 1) { const v = (($('#suName') || {}).value || '').trim(); if (!v) { need('#suName', 'اكتب اسم الشركة'); return; } if (v !== orgName()) { const p = namePatch(v); Object.assign(patch, p); pr = p.pr; } }
  if (SU.s === 2) return saveLoc(() => { if (view === 'setup') suGo(3); }, { setup: suMark(3) });
  if (SU.s === 4) { SU.busy = true; const ok = await saveLetters(); SU.busy = false; if (!ok || view !== 'setup') return; }
  patch.pr = { ...(pr || peRaw()), setup: suMark(SU.s + 1, SU.s === 4) };
  SU.busy = true; document.querySelectorAll('[data-act=suNext]').forEach(b => { b.disabled = true; });
  try { await officePut(patch); SU.name = null; if (view === 'setup') suGo(SU.s + 1); }
  catch (e) { document.querySelectorAll('[data-act=suNext]').forEach(b => { b.disabled = false; }); err('تعذّر الحفظ: ' + e.message); }
  finally { SU.busy = false; }
}
async function suSkip() {
  const was = suState(); go('home');
  if (was && was.done) return;
  try { await officePut({ pr: { ...peRaw(), setup: suMark(SU.s) } }); toast('تكمله متى شئت من الإعدادات ← عامة ← الشركة والشعار'); } catch (e) { toast('تعذّر الحفظ: ' + e.message, 'err'); }
}
function vSetup() {
  const o = office() || { name: '', logo: '' }, s = SU.s, nm = SU.name === null ? o.name : SU.name;
  const img = o.logo ? `<img src="${esc(o.logo)}" alt="">` : 'الشعار';
  const paper = n => `<div class="su-paper" aria-label="معاينة رأس المطبوعات"><span class="ofc-logo">${img}</span><b id="suPrev">${esc(n || 'اسم الشركة')}</b><span>سند قبض</span></div>`;
  const row = (t, v, n) => `<div class="lrow"><span><b>${t}</b> · ${v}</span><button class="btn sm alt" data-act="suGo" data-id="${n}">تعديل</button></div>`;
  const link = (t, w, to) => `<button type="button" class="lrow" data-act="suTo" data-id="${to}"><b>${t}</b><span>${w} <b aria-hidden="true">‹</b></span></button>`;
  const body = {
    1: () => `<h2>ما اسم شركتك أو مكتبك؟</h2><label class="field">اسم الشركة<input id="suName" maxlength="80" autocomplete="organization" value="${esc(nm)}" placeholder="مثال: مكتب الأمانة لإدارة العقارات"></label>${paper(nm)}`,
    2: () => `<h2>الدولة والعملة</h2>${locFields()}`,
    3: () => `<h2>ارفع شعار الشركة</h2><div class="acts"><label class="btn">${o.logo ? 'تغيير الشعار' : 'رفع الشعار'}<input type="file" id="ofcLogo" accept="image/png,image/jpeg,image/webp" hidden></label>${o.logo ? '<button class="btn no" data-act="ofcDel">حذف الشعار</button>' : ''}<small class="dz-h">أو اسحب الملف وأفلته هنا</small></div>${paper(nm)}`,
    4: () => `<h2>حروف أرقام المستندات</h2>${lettersFields()}`,
    5: () => `<h2>تم الإعداد</h2><div class="slist">${row('الشركة', esc(o.name), 1)}${row('العملة', esc(CTRY[LOC.c][0] + ' · ' + CURS[LOC.cur][0] + ' (' + CUR + ')'), 2)}${row('الشعار', o.logo ? st('ok', 'مرفوع') : st('vac', 'لم يُرفع'), 3)}${row('الحروف', Object.keys(LET_DEF).map(k => `${LET_N[k]} <b>${esc(letter(k))}</b>`).join(' · '), 4)}</div>
      <h2 class="su-h">الخطوة التالية</h2><div class="slist">${link('إضافة أول عقار', 'الاسم والأدوار والوحدات', 'add')}${link('استيراد من Excel', 'لمن عنده بيانات كثيرة', 'settings:props')}${link('الطباعة', 'مقاس الورق والختم والتذييل', 'settings:print')}${link('المستخدمون', 'موظفوك وصلاحياتهم', 'settings:users')}${link('دليل الاستخدام', 'أين تضبط كل إعداد', 'guide')}</div>`
  };
  return `<h1>الإعداد الأول</h1><div class="tabs pg-tabs su-tabs" role="tablist">${SU_STEPS.map((t, i) => `<button role="tab" aria-selected="${s === i + 1}" class="${s === i + 1 ? 'on' : ''}" data-act="suGo" data-id="${i + 1}">${i + 1}. ${t}</button>`).join('')}</div>
  <section class="card pad su">${body[s]()}<div class="err" id="suErr" role="alert"></div></section>
  <div class="bar"><div class="acts">${s > 1 ? `<button class="btn alt" data-act="suGo" data-id="${s - 1}">السابق</button>` : ''}${s < 5 ? `<button class="btn" data-act="suNext">${s === 4 ? 'حفظ وإنهاء' : 'التالي'}</button><button class="btn alt" data-act="suSkip">تخطي الآن</button>` : '<button class="btn" data-act="go" data-id="home">إلى الرئيسية</button>'}</div></div>`;
}
// الرقم التالي تحت كل خانة حرف يتغير مع الكتابة
document.addEventListener('input', e => { const k = (/^let_(\w+)$/.exec(e.target.id || '') || [])[1], n = k && e.target.parentElement.querySelector('small'); if (n) n.textContent = 'التالي: ' + (e.target.value.trim() || LET_DEF[k]) + ' ' + n.textContent.split(' ').pop(); });
document.addEventListener('input', e => { if (e.target.id === 'suName') { SU.name = e.target.value; $('#suErr').textContent = ''; $('#suPrev').textContent = e.target.value.trim() || 'اسم الشركة'; } });
document.addEventListener('keydown', e => { if (e.key === 'Enter' && e.target.closest && e.target.closest('.su') && e.target.matches('input:not([type=file])')) { e.preventDefault(); suNext(); } });
// سحب الملفات وإفلاتها على أي بطاقة فيها حقل ملف (مثل نظام الصرف)
const dzIn = z => z.querySelector('input[type=file]') || z._dzIn || null;
const dzOf = el => { const z = el && el.closest && el.closest('section.card, .card, .modal, .sheet'); return z && dzIn(z) ? z : null; };
const dzOk = (inp, f) => { const a = (inp.accept || '').split(',').map(x => x.trim().toLowerCase()).filter(Boolean); if (!a.length) return true; const n = f.name.toLowerCase(), t = (f.type || '').toLowerCase(); return a.some(x => x.startsWith('.') ? n.endsWith(x) : x.endsWith('/*') ? t.startsWith(x.slice(0, -1)) : t === x); };
let dzCur = null; const dzSet = z => { if (dzCur && dzCur !== z) dzCur.classList.remove('dz-on'); dzCur = z; if (z) z.classList.add('dz-on'); };
document.addEventListener('dragover', e => { if (![...(e.dataTransfer?.types || [])].includes('Files')) return; e.preventDefault(); const z = dzOf(e.target); e.dataTransfer.dropEffect = z ? 'copy' : 'none'; dzSet(z); });
document.addEventListener('dragleave', e => { if (!e.relatedTarget || !document.documentElement.contains(e.relatedTarget)) dzSet(null); });
document.addEventListener('drop', e => { if (![...(e.dataTransfer?.types || [])].includes('Files')) return; e.preventDefault(); const z = dzOf(e.target); dzSet(null); if (!z) return;
  const inp = dzIn(z), f = e.dataTransfer.files[0]; if (!f) return;
  if (!dzOk(inp, f)) { toast('نوع الملف غير مناسب هنا: ' + (inp.accept || '')); return; }
  const dt = new DataTransfer(); dt.items.add(f); inp.files = dt.files; inp.dispatchEvent(new Event('change', { bubbles: true })); });
document.addEventListener('change', e => { if (e.target.id === 'flPick') { flSel = e.target.value; render(); } const ca = e.target.dataset && e.target.dataset.chkall; if (ca) e.target.closest('.checks').querySelectorAll(`input[name="${ca}"]`).forEach(x => { x.checked = e.target.checked; }); });
document.addEventListener('change', async e => {
  if (e.target.id !== 'ofcLogo' || !e.target.files[0]) return;
  try { const d = await compressImg(e.target.files[0], 256, undefined, 'image/png'); if (d.length > 200000) { toast('الصورة كبيرة، اختر صورة أصغر'); return; } await saveOffice({ logo: d }, 'تم حفظ شعار الشركة'); } catch (x) { toast('تعذر قراءة الصورة'); }
});
/* ---------- تثبيت النظام كتطبيق (كنظام الصرف) ---------- */
let instEvt = null;
const standalone = () => matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
window.addEventListener('beforeinstallprompt', e => { e.preventDefault(); instEvt = e; });
window.addEventListener('appinstalled', () => { instEvt = null; toast('تم تثبيت التطبيق'); });
try { if ('serviceWorker' in navigator && (location.protocol === 'https:' || location.hostname === 'localhost')) window.addEventListener('load', () => { navigator.serviceWorker.register('sw.js').catch(() => {}); navigator.serviceWorker.addEventListener('message', e => { if (e.data === 'bell') bellOpen(); }); }); } catch (e) {}
/* ---------- صفحة مفتوحة من نسخة سابقة تحدّث نفسها: عند الرجوع إليها، أو في صفحة الدخول، أو بعد 5 دقائق بلا استعمال. لا تحديث مع نافذة مفتوحة أو تغيير لم يُحفظ ---------- */
const UPD = { at: Date.now(), v: '', use: Date.now(), hid: 0 };
['pointerdown', 'keydown'].forEach(e => addEventListener(e, () => { UPD.use = Date.now(); }, { capture: true, passive: true }));
const updBusy = () => { const a = document.activeElement; return formOpen() || peBusy || (ACC.h && ACC.h.isDirty()) || !!PES.draft || !!(a && /^(INPUT|TEXTAREA)$/.test(a.tagName) && a.value) || !!document.querySelector('dialog[open],.print-page'); };
async function updCheck(back) {
  if (navigator.onLine === false) return;
  if (!UPD.v && (back || Date.now() - UPD.at > 6e5)) { UPD.at = Date.now(); try { const r = await fetch('config.js?t=' + Date.now(), { cache: 'no-store' }), m = r.ok && /version:\s*'(\d+\.\d+\.\d+)'/.exec(await r.text()); if (m && m[1] !== CFG.version) UPD.v = m[1]; } catch (e) { return; } }
  if (!UPD.v || updBusy() || !(back || !AU.user && CLOUD || Date.now() - UPD.use > 3e5)) return;
  // محاولة كل 15 دقيقة على الأكثر، فلا تتكرر إعادة التحميل إن تأخر وصول الملفات
  try { if (Date.now() - (+sessionStorage.getItem(LS0 + '-upd') || 0) < 9e5) return; sessionStorage.setItem(LS0 + '-upd', Date.now()); } catch (e) { return; }
  location.reload();
}
document.addEventListener('visibilitychange', () => { if (document.hidden) UPD.hid = Date.now(); else if (UPD.hid && Date.now() - UPD.hid > 3e4) updCheck(true); });
setInterval(() => { if (!document.hidden) updCheck(); }, 60e3);
async function installApp() {
  closePanels();
  if (instEvt) { instEvt.prompt(); try { await instEvt.userChoice; } catch (e) {} instEvt = null; return; }
  const ios = /iphone|ipad|ipod/i.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  openForm({ title: 'تثبيت التطبيق', saveText: 'تم', fields: [{ k: '_i', type: 'sep', label: ios ? 'على الآيفون من متصفح Safari:' : 'من قائمة المتصفح:' }], onSave: () => {} });
  $('#frm .fsep').insertAdjacentHTML('afterend', ios
    ? '<ol class="inst-steps"><li>اضغط زر المشاركة (المربع والسهم للأعلى) أسفل الشاشة.</li><li>اختر «إضافة إلى الشاشة الرئيسية».</li><li>اضغط «إضافة»، فتظهر أيقونة «' + esc(CFG.brandName || 'كراء تك') + '» مع تطبيقاتك.</li></ol>'
    : '<ol class="inst-steps"><li>افتح قائمة المتصفح (⋮ أو ⋯).</li><li>اختر «تثبيت التطبيق» أو «إضافة إلى الشاشة الرئيسية».</li><li>أكّد التثبيت، فتظهر أيقونة «' + esc(CFG.brandName || 'كراء تك') + '» مع تطبيقاتك.</li></ol>');
}
/* ---------- أدوات الجداول: بحث، فلتر، ترتيب، تصدير Excel، طباعة احترافية (لكل جداول النظام) ---------- */
const TBS = {};
/* ترقيم الصفحات (0.72.0): للعرض فقط، والبيانات كلها على الجهاز. البحث والفلتر والترتيب والتصدير والطباعة تقرأ نص كل الصفوف
   من قالب الصف نفسه، ولا يُرسم في الصفحة إلا المعروض. sig = فلاتر الشاشة، وتغيّرها يرجع إلى الصفحة الأولى */
const PGS = {}, PG_N = [5, 10, 20, 50, 100], PGK = () => LS0 + '-pgn';
const pgDef = () => matchMedia('(max-width:600px)').matches ? 10 : 20;
const pgSize = () => { let n = 0; try { n = +localStorage.getItem(PGK()); } catch (e) {} return PG_N.includes(n) ? n : pgDef(); };
// sums (اختياري، 0.73.0): { col: عمود المبلغ, of(items) ⇒ { note, rows: [[الاسم, المبلغ, اللون]] }, cards(items) } لصف «إجمالي النتائج» ومجموع الصفحة والبطاقات
// foot: تذييل ثابت (الكشف). key: مفتاح ثابت للجدول
function pagedBox(head, items, row, sig, sums, key, foot) { const id = 'g' + Object.keys(PGS).length; PGS[id] = { items, row, sums, sig: String(sig) }; return tableBox(head, '', foot, key).replace('<div class="tbl"', `<div class="tbl" data-pg="${id}"`); }
const UNESC = { '&amp;': '&', '&lt;': '<', '&gt;': '>', '&quot;': '"', '&#39;': "'" };
const htmlTxt = h => h.replace(/<(?:br|small|div|p)\b[^>]*>/g, ' ').replace(/<[^>]*>/g, '').replace(/&(?:amp|lt|gt|quot|#39);/g, m => UNESC[m]).replace(/\s+/g, ' ').trim();
const rowTxt = h => h.split(/<td(?=[\s>])/).slice(1).map(c => htmlTxt('<td' + c));
const pgColl = new Intl.Collator('ar');
// إظهار/إخفاء الأعمدة وعرضها بالسحب، محفوظة لكل جدول على هذا الجهاز (كالصرف)
const COLK = () => LS0 + '-cols';
const colPrefs = () => { try { return JSON.parse(localStorage.getItem(COLK()) || '{}'); } catch (e) { return {}; } };
const colSave = (key, v) => { const all = colPrefs(); all[key] = v; try { localStorage.setItem(COLK(), JSON.stringify(all)); } catch (e) {} };
const colKey = (box, heads) => (box.dataset.key || view) + ':' + heads.filter(Boolean).join('|').slice(0, 80);
const cellTxt = td => (td ? td.innerText : '').replace(/\s+/g, ' ').trim();
const sortVal = t => {
  const d = t.match(/^(\d{1,2})-(\d{1,2})-(\d{4})$/); if (d) return +(d[3] + d[2].padStart(2, '0') + d[1].padStart(2, '0'));
  const d2 = t.match(/^(\d{4})-(\d{2})-(\d{2})/); if (d2) return +(d2[1] + d2[2] + d2[3]);
  const n = t.replace(CUR, '').replace(/[,\s]/g, ''); if (/^-?\d+(\.\d+)?$/.test(n)) return +n;
  const f = t.match(/^(-?[\d,]+(\.\d+)?)\s*\//); if (f) return +f[1].replace(/,/g, '');
  return null;
};
function tblKey(box, i) { return box.dataset.key || (view + ':' + i + ':' + [...box.querySelectorAll('thead th')].map(th => th.textContent).join('|').slice(0, 60)); }
function tblTitle(box) {
  // جدول داخل كشف: عنوانه عنوان الكشف نفسه (لا أقرب عنوان قسم قبله مثل «المصروفات حسب البند»)
  const sd = box.closest('.stmt'), sh = sd && sd.querySelector('.head h2'); if (sh) return ({ stmtdep: 'التأمين - ', stmtoth: 'مبالغ خارج الرصيد - ' }[box.dataset.key] || '') + sh.textContent.trim();
  let e = box; while (e && e !== document.body) { let p = e.previousElementSibling; while (p) { const h = p.matches('.al-top') ? null : p.matches('h1,h2,h3') ? p : p.querySelector && p.querySelector('h1,h2,h3'); if (h) return h.textContent.trim(); p = p.previousElementSibling; } e = e.parentElement; }
  return ($('#tbPage') && $('#tbPage').textContent) || document.title;
}
function enhanceTables(root) {
  (root || document).querySelectorAll('.tbl').forEach((box, i) => {
    if (box.dataset.tt) return; box.dataset.tt = '1';
    const tb = box.querySelector('tbody'), ths = [...box.querySelectorAll('thead th')];
    if (!tb || !ths.length) return;
    const heads = ths.map(th => th.textContent.trim());
    const pg = PGS[box.dataset.pg]; if (pg) { pg.tx = pg.items.map(x => rowTxt(pg.row(x))); pg.vis = pg.items.map((x, k) => k); }
    let rows = pg ? [] : [...tb.rows].filter(r => !(r.cells.length === 1 && r.cells[0].colSpan > 1));
    const lab = () => rows.forEach(r => [...r.cells].forEach((td, k) => { if (heads[k]) td.dataset.label = heads[k]; else td.classList.add('td-act'); })); lab();
    box.querySelectorAll('tfoot td').forEach((td, k) => { if (heads[k]) td.dataset.label = heads[k]; });
    const key = tblKey(box, i), stt = TBS[key] || (TBS[key] = { q: '', sort: -1, dir: 1, f: {} }), total = pg ? pg.items.length : rows.length;
    if (pg && stt.sig !== pg.sig) { stt.sig = pg.sig; stt.p = 0; }
    const ledger = !!box.querySelector('tfoot');   // الكشوف برصيد متراكم: بحث فقط بلا ترتيب أو فلتر حتى لا يختل الرصيد
    const filt = ledger || total < 3 ? [] : heads.map((h, k) => { if (!h) return null; const vs = [...new Set((pg ? pg.tx.map(t => t[k]) : rows.map(r => cellTxt(r.cells[k]))).filter(Boolean))]; return vs.length >= 2 && vs.length <= 8 && vs.length < total && vs.every(v => sortVal(v) === null && v.length <= 40) ? { k, h, vs: vs.sort((a, b) => a.localeCompare(b, 'ar')) } : null; }).filter(Boolean);
    // فلتر عمود لم يعد في القائمة (بعد تغيير التبويب مثلاً) لا يبقى يخفي الصفوف بلا أن يظهر
    if (pg) Object.keys(stt.f).forEach(k => { const f = filt.find(x => x.k === +k); if (!f || !f.vs.includes(stt.f[k])) delete stt.f[k]; });
    const bar = document.createElement('div'); bar.className = 'tt no-print';
    bar.innerHTML = qFloat(`<input type="search" class="tt-q" placeholder="بحث في الجدول" value="${esc(stt.q)}" aria-label="بحث في الجدول">`, stt.q)
      + filt.map(f => `<select class="tt-f" data-k="${f.k}" aria-label="${esc(f.h)}"><option value="">${esc(f.h)}: الكل</option>${f.vs.map(v => `<option${stt.f[f.k] === v ? ' selected' : ''}>${esc(v)}</option>`).join('')}</select>`).join('')
      + `<span class="tt-n"></span><button type="button" class="btn sm alt tt-c" title="إظهار أو إخفاء أعمدة الجدول">${svg(TI.cols || TI.print, 16)}الأعمدة</button><button type="button" class="btn sm alt tt-x" title="تصدير Excel">${svg(TI.xls || TI.print, 16)}Excel</button><button type="button" class="btn sm alt tt-p" title="طباعة الجدول">${svg(TI.print, 16)}طباعة</button>`;
    // عنوان الجدول (h2/h3 قبله مباشرة) ينتقل إلى سطر البحث نفسه في أقصى اليمين، ويبقى الأصلي للطباعة فقط
    let hd = box.previousElementSibling;
    // قوائم الفلترة فوق الجدول (.fsel بقوائم فقط) تنتقل إلى سطر البحث نفسه باسمها داخل القائمة، ويُحذف فلتر العمود المكرر لها
    if (hd && hd.matches('.fsel') && [...hd.children].every(l => l.matches('label') && l.querySelector('select') && !l.querySelector('input'))) {
      let at = bar.querySelector('.qf');
      [...hd.children].forEach(l => { const sel = l.querySelector('select'), name = [...l.childNodes].filter(n => n.nodeType === 3).map(n => n.textContent).join('').trim();
        [...sel.options].forEach(o => o.textContent = name + ': ' + o.textContent); sel.classList.add('tt-f', 'tt-own'); sel.setAttribute('aria-label', name);
        bar.querySelectorAll('select.tt-f:not(.tt-own)').forEach(x => { if (x.getAttribute('aria-label') === name) { x.remove(); } });
        at.after(sel); at = sel; });
      const prev = hd.previousElementSibling; hd.remove(); hd = prev;
    }
    if (hd && /^H[23]$/.test(hd.tagName) && !hd.querySelector('button,a,input,select')) { const t = document.createElement('span'); t.className = 'tt-h'; t.textContent = hd.textContent.trim(); bar.prepend(t); hd.classList.add('tt-h-src'); }
    box.parentNode.insertBefore(bar, box);
    // المستندات على الكمبيوتر: أزرار الجدول في صف الفلاتر نفسه
    const dfx = box.closest('.docs-tbl') && $('#main .dfx'); if (dfx && dfx.offsetParent && !matchMedia('(max-width:700px)').matches) dfx.appendChild(bar);
    // «لا توجد نتائج» مكان الجدول حين يخفي البحث أو الفلتر كل صفوفه
    const none = document.createElement('div'); none.className = 'tt-none no-print'; none.hidden = true; none.innerHTML = noRes(); box.after(none);
    const setNone = on => { none.hidden = !on; box.hidden = on; };
    const visN = () => heads.filter((h, k) => !ths[k].classList.contains('col-h')).length;
    const pgFoot = (cur, multi) => {
      if (!pg.sums) return;
      const line = (t, its, c) => { const x = pg.sums.of(its); return `<tr class="${c}"><td class="sum-c" colspan="${visN()}"><div><b>${t}${x.note}</b>${x.rows.map(([n, v, k]) => `<span class="sum-i">${st(k, n)} <b>${kd(v)}</b></span>`).join('')}</div></td></tr>`; };
      const tf = box.querySelector('tfoot') || box.querySelector('table').createTFoot();
      tf.innerHTML = pg.vis.length ? (multi ? line('مجموع هذه الصفحة', cur.map(k => pg.items[k]), 'sum-p') : '') + line('إجمالي النتائج', pg.vis.map(k => pg.items[k]), 'sum-a') : '';
    };
    const totName = part => box.querySelectorAll('tfoot td').forEach(td => { if (td.dataset.tot || td.textContent.trim() === 'الإجمالي') { td.dataset.tot = 1; td.textContent = part ? 'إجمالي الكشف كاملاً' : 'الإجمالي'; } });
    let pgb = null, colApply = () => {};
    const sortMark = () => ths.forEach((th, k) => { th.classList.toggle('s-up', stt.sort === k && stt.dir === 1); th.classList.toggle('s-dn', stt.sort === k && stt.dir === -1); });
    const pgDraw = () => {
      const n = pg.vis.length, sz = pgSize(), pages = Math.max(1, Math.ceil(n / sz)); stt.p = Math.min(Math.max(0, stt.p || 0), pages - 1);
      const from = stt.p * sz, cur = pg.vis.slice(from, from + sz);
      tb.innerHTML = cur.map(k => pg.row(pg.items[k])).join('');
      rows = [...tb.rows]; lab(); colApply(); pgFoot(cur, pages > 1); if (ledger) totName(n < total || pages > 1); setNone(!n); filsify(box);
      const cnt = (n ? `عرض ${from + 1}–${from + cur.length} من ${n}` : 'لا نتائج') + (n < total ? ` (الكل ${total})` : ''); bar.querySelector('.tt-n').textContent = cnt;
      pgb.hidden = !n; pgb.querySelector('.pg-n').innerHTML = n ? `<span>عرض ${from + 1}–${from + cur.length}</span> <span>من ${n}</span>${n < total ? ` <span class="pg-all">(الكل ${total})</span>` : ''}` : cnt; pgb.querySelector('.pg-n').title = cnt;
      const pp = pgb.querySelector('.pg-p'); if (pp.options.length !== pages) pp.innerHTML = Array.from({ length: pages }, (x, k) => `<option value="${k}">${k + 1}${pgDef() === 10 ? '/' : ' من '}${pages}</option>`).join(''); pp.value = stt.p;
      pgb.querySelector('[data-pg-go="-1"]').disabled = !stt.p; pgb.querySelector('[data-pg-go="1"]').disabled = stt.p >= pages - 1;
    };
    // الانتقال لا يحرّك الصفحة إلى أعلى: شريط الصفحات يبقى مكانه على الشاشة
    const pgGo = p => { const y = pgb.getBoundingClientRect().top; stt.p = p; pgDraw(); if (!pgb.hidden) scrollBy(0, pgb.getBoundingClientRect().top - y); };
    if (pg) {
      pgb = document.createElement('div'); pgb.className = 'pgb no-print';
      pgb.innerHTML = `<button type="button" class="btn sm alt" data-pg-go="-1" title="الصفحة السابقة">السابق</button><select class="tt-f pg-p" aria-label="رقم الصفحة" title="رقم الصفحة"></select><button type="button" class="btn sm alt" data-pg-go="1" title="الصفحة التالية">التالي</button><select class="tt-f pg-s" aria-label="عدد الصفوف في الصفحة" title="عدد الصفوف في الصفحة">${PG_N.map(n => `<option value="${n}">${n}${pgDef() === 10 ? '' : n > 99 ? ' صف' : n > 10 ? ' صفاً' : ' صفوف'}</option>`).join('')}</select><span class="pg-n"></span>`;
      none.after(pgb); bar.classList.add('tt-pgd');
      const ps = pgb.querySelector('.pg-s'); ps.value = pgSize();
      pgb.addEventListener('click', e => { const b = e.target.closest('[data-pg-go]'); if (b) pgGo(stt.p + +b.dataset.pgGo); });
      pgb.querySelector('.pg-p').addEventListener('change', e => pgGo(+e.target.value));
      // تغيير العدد يبقي أول صف معروض ظاهراً
      ps.addEventListener('change', e => { const at = stt.p * pgSize(), n = +e.target.value; try { localStorage.setItem(PGK(), n); } catch (x) {} stt.p = Math.floor(at / n); pgDraw(); });
    }
    const apply = keep => {
      if (pg) {
        const q = nz(stt.q), fs = Object.entries(stt.f).filter(([k, v]) => v);
        let v = pg.items.map((x, k) => k); if (fs.length) v = v.filter(k => fs.every(([c, x]) => pg.tx[k][c] === x));
        if (q) v = v.filter(k => nz(pg.tx[k].filter((t, c) => heads[c]).join(' ')).includes(q));
        if (stt.sort >= 0) { const c = stt.sort, sv = pg.tx.map(t => sortVal(t[c])); v.sort((a, b) => stt.dir * (sv[a] !== null && sv[b] !== null ? sv[a] - sv[b] : pgColl.compare(pg.tx[a][c], pg.tx[b][c]))); }
        pg.vis = v; if (keep !== true) stt.p = 0; sortMark(); pgDraw(); if (pg.sums) pg.sums.cards(v.map(k => pg.items[k])); return;
      }
      const q = nz(stt.q);
      let list = rows.slice();
      if (!ledger && stt.sort >= 0) { const k = stt.sort; list.sort((a, b) => { const x = cellTxt(a.cells[k]), y = cellTxt(b.cells[k]), nx = sortVal(x), ny = sortVal(y); return stt.dir * (nx !== null && ny !== null ? nx - ny : x.localeCompare(y, 'ar')); }); list.forEach(r => tb.appendChild(r)); }
      let n = 0;
      rows.forEach(r => { const ok = (!q || nz(r.innerText).includes(q)) && Object.entries(stt.f).every(([k, v]) => !v || cellTxt(r.cells[k]) === v); r.hidden = !ok; if (ok) n++; });
      bar.querySelector('.tt-n').textContent = n === rows.length ? rows.length + ' سجل' : n + ' من ' + rows.length;
      setNone(!n && rows.length > 0);
      // الكشف برصيد متراكم فإجماليه لا يتبع البحث، ويُسمّى باسمه حتى لا يُظن مجموع النتائج
      if (ledger) totName(n < rows.length);
      sortMark();
    };
    bar.querySelector('.tt-q').addEventListener('input', e => { stt.q = e.target.value; apply(); });
    bar.querySelectorAll('.tt-f[data-k]').forEach(sel => sel.addEventListener('change', () => { stt.f[sel.dataset.k] = sel.value; apply(); }));
    if (!ledger) ths.forEach((th, k) => { if (!heads[k]) return; th.classList.add('sortable'); th.title = 'ترتيب'; th.addEventListener('click', () => { if (stt.sort === k) stt.dir = -stt.dir; else { stt.sort = k; stt.dir = 1; } apply(); }); });
    // الأعمدة: المخفية بالاسم، والعرض بالبكسل
    const ck = colKey(box, heads), cp = colPrefs()[ck] || { h: [], w: {} }; box.dataset.ck = ck;
    colApply = () => { const hid = new Set(cp.h); heads.forEach((h, k) => { const off = h && hid.has(h); ths[k].classList.toggle('col-h', off); rows.forEach(r => r.cells[k] && r.cells[k].classList.toggle('col-h', off)); box.querySelectorAll('tfoot tr:not([class])').forEach(r => r.cells[k] && r.cells[k].classList.toggle('col-h', off)); if (cp.w[h]) { ths[k].style.width = ths[k].style.minWidth = cp.w[h] + 'px'; } });
      box.querySelectorAll('.sum-c').forEach(td => { td.colSpan = visN(); }); bar.querySelector('.tt-c').classList.toggle('on', cp.h.length > 0); };
    bar.querySelector('.tt-c').addEventListener('click', ev => {
      ev.stopPropagation(); let pop = bar.querySelector('.tt-pop'); if (pop) { pop.remove(); return; }
      pop = document.createElement('div'); pop.className = 'tt-pop';
      pop.innerHTML = '<b>الأعمدة الظاهرة</b>' + heads.map((h, k) => h && k > 0 ? `<label class="chk"><input type="checkbox" value="${esc(h)}"${cp.h.includes(h) ? '' : ' checked'}>${esc(h)}</label>` : '').join('') + '<button type="button" class="btn sm alt tt-reset">إظهار الكل وإعادة العرض</button>';
      bar.appendChild(pop);
      pop.addEventListener('change', e => { const h = e.target.value; cp.h = e.target.checked ? cp.h.filter(x => x !== h) : [...cp.h, h]; colSave(ck, cp); colApply(); });
      pop.querySelector('.tt-reset').addEventListener('click', () => { cp.h = []; cp.w = {}; ths.forEach(th => { th.style.width = th.style.minWidth = ''; }); colSave(ck, cp); colApply(); pop.remove(); });
      setTimeout(() => document.addEventListener('click', function cl(e2) { if (!pop.contains(e2.target)) { pop.remove(); document.removeEventListener('click', cl); } }), 0);
    });
    // تغيير العرض بالسحب من حافة رأس العمود (على الكمبيوتر)
    ths.forEach((th, k) => { if (!heads[k]) return; const rz = document.createElement('span'); rz.className = 'col-rz'; rz.title = 'اسحب لتغيير عرض العمود'; th.appendChild(rz);
      rz.addEventListener('click', e => e.stopPropagation());
      rz.addEventListener('pointerdown', e => { e.preventDefault(); e.stopPropagation(); const x0 = e.clientX, w0 = th.offsetWidth; rz.setPointerCapture(e.pointerId);
        const mv = e2 => { const w = Math.max(50, w0 + (x0 - e2.clientX)); th.style.width = th.style.minWidth = w + 'px'; };
        const up = () => { rz.removeEventListener('pointermove', mv); rz.removeEventListener('pointerup', up); cp.w[heads[k]] = th.offsetWidth; colSave(ck, cp); };
        rz.addEventListener('pointermove', mv); rz.addEventListener('pointerup', up); }); });
    colApply();
    if (xlsSec() && !isSA() && !can(xlsSec() + '.export')) bar.querySelector('.tt-x').remove(); else bar.querySelector('.tt-x').addEventListener('click', () => tblExport(box, heads, rows, pg));
    bar.querySelector('.tt-p').addEventListener('click', () => tblPrint(box, heads, rows, pg));
    apply(true);
  });
}
function tblData(box, heads, rows, pg) {
  const hid = new Set((colPrefs()[box.dataset.ck] || { h: [] }).h);
  const cols = heads.map((h, k) => h && !hid.has(h) ? k : -1).filter(k => k >= 0);
  const vis = rows.filter(r => !r.hidden);
  // قائمة الصفحات: التصدير والطباعة لكل النتائج، فيُضاف إجماليها وحده لا مجموع الصفحة
  const s = pg && pg.sums && pg.vis.length ? pg.sums.of(pg.vis.map(i => pg.items[i])) : null, ac = s && (cols.includes(pg.sums.col) ? cols.indexOf(pg.sums.col) : cols.length - 1);
  const foot = pg && pg.sums ? [] : [...box.querySelectorAll('tfoot tr')], sumF = s ? s.rows.map(([n, v]) => { const t = 'إجمالي النتائج' + s.note + ': ' + n, a = Array(cols.length).fill(''); if (ac) { a[0] = t; a[ac] = kd(v); } else a[0] = t + ' ' + kd(v); return a; }) : [];
  return { cols, H: cols.map(k => heads[k]), B: pg ? pg.vis.map(i => cols.map(k => pg.tx[i][k])) : vis.map(r => cols.map(k => cellTxt(r.cells[k]))), F: sumF.concat(foot.map(r => cols.map(k => cellTxt(r.cells[k])))), title: tblTitle(box) };
}
function loadXlsx() {
  if (window.XLSX) return Promise.resolve(window.XLSX);
  return new Promise((ok, ko) => { const sc = document.createElement('script'); sc.src = 'assets/vendor/xlsx-style.js?v=1.2.0'; sc.onload = () => ok(window.XLSX); sc.onerror = ko; document.head.appendChild(sc); });
}
async function tblExport(box, heads, rows, pg) {
  const d = tblData(box, heads, rows, pg), sec = xlsSec(); if (!await exportOk(sec ? [sec] : [], d.title)) return;
  let X; try { X = await loadXlsx(); } catch (e) { toast('تعذر تحميل أداة Excel، تحقق من الاتصال'); return; }
  const org = orgName(), aoa = [[d.title], [org + ' · ' + dmy(today())], [], d.H, ...[...d.B, ...d.F].map(r => r.map(v => { const n = sortVal(v); return n !== null && /^-?[\d,]+(\.\d+)?$/.test(v) && (/[.,]/.test(v) || v.length <= 6) ? n : v; }))];
  const ws = X.utils.aoa_to_sheet(aoa);
  ws['!cols'] = d.H.map((h, k) => ({ wch: Math.min(40, d.B.reduce((m, r) => Math.max(m, String(r[k]).length), h.length) + 3) }));
  ws['!merges'] = [{ s: { r: 0, c: 0 }, e: { r: 0, c: Math.max(0, d.H.length - 1) } }, { s: { r: 1, c: 0 }, e: { r: 1, c: Math.max(0, d.H.length - 1) } }];
  const bd = { style: 'thin', color: { rgb: 'BFBBAF' } }, border = { top: bd, bottom: bd, left: bd, right: bd };
  const base = { font: { name: 'Times New Roman', sz: 12 }, alignment: { horizontal: 'right', vertical: 'center', readingOrder: 2 } };
  Object.keys(ws).forEach(a => { if (a[0] === '!') return; const c = X.utils.decode_cell(a); const cell = ws[a];
    if (c.r === 0) cell.s = { ...base, font: { name: 'Times New Roman', sz: 16, bold: true } };
    else if (c.r === 1) cell.s = base;
    else if (c.r === 3) cell.s = { ...base, font: { name: 'Times New Roman', sz: 12, bold: true, color: { rgb: 'FFFFFF' } }, fill: { fgColor: { rgb: '1B2733' } }, border };
    else if (c.r >= 4) { cell.s = { ...base, border, font: { name: 'Times New Roman', sz: 12, bold: c.r >= 4 + d.B.length } }; if (/^\+\d+$/.test(cell.v)) cell.s.alignment = { ...base.alignment, readingOrder: 1 }; if (typeof cell.v === 'number' && String((d.B[c.r - 4] || d.F[c.r - 4 - d.B.length] || [])[c.c] || '').includes('.')) cell.z = '#,##0' + (DEC ? '.' + '0'.repeat(DEC) : ''); } });
  const wb = X.utils.book_new(); wb.Workbook = { Views: [{ RTL: true }] }; ws['!views'] = [{ RTL: true }];
  X.utils.book_append_sheet(wb, ws, 'البيانات');
  X.writeFile(wb, (d.title + ' - ' + dmy(today())).replace(/[\\/:*?"<>|]+/g, ' ') + '.xlsx');
}
function tblPrint(box, heads, rows, pg) {
  const d = tblData(box, heads, rows, pg), row = r => Object.fromEntries(r.map((v, k) => ['c' + k, peCell(v)]));
  pePrint({ type: 'table', title: d.title, date: today(), verify: false, blocks: [
    { type: 'table', columns: d.H.map((label, k) => ({ key: 'c' + k, label })), rows: d.B.map(row).concat(d.F.slice(0, -1).map(row)), totals: d.F.length ? row(d.F[d.F.length - 1]) : undefined },
    { type: 'note', text: `عدد السجلات: ${d.B.length} · طُبع بواسطة: ${me()?.name || ''}` }] });
}
/* التفقيط: المبلغ بالحروف (منقول من نظام الصرف) */
const tafq = (amount, cur = LOC.cur) => amountWords(amount, cur);
const tafqHtml = v => +v ? `<div class="tafq">${esc(tafq(v))}</div>` : '';
/* الفلس (الخانات بعد الفاصلة) بخط أصغر في كل مكان */
// نمط المبلغ حسب خانات العملة. عملة بلا كسور: ما كُتب بعده رمزها فقط
const reEsc = x => x.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), FILS_RX = {};
const filsRx = (cur, sym) => FILS_RX[cur + sym] || (FILS_RX[cur + sym] = new RegExp(CURS[cur][2] ? '((?<![\\d.])-?[\\d,]*\\d\\.\\d{' + CURS[cur][2] + '})(?![\\d.])' : '((?<![\\d.,])-?\\d[\\d,]*)(?= ' + reEsc(sym) + ')'));
function filsify(root) {
  if (!root || !root.ownerDocument) return;
  // مستند موقّع بعملة سابقة يحمل data-loc، فتُقرأ مبالغه بعملته
  const curOf = p => { const x = p.closest('[data-loc]'); return x && CURS[x.dataset.loc] ? x.dataset.loc : LOC.cur; }, rx = p => { const c = curOf(p); return filsRx(c, curSym(c, LOC.sy)); };
  const w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, { acceptNode: n => { const p = n.parentElement; if (!p || !/\d/.test(n.nodeValue) || !rx(p).test(n.nodeValue)) return NodeFilter.FILTER_REJECT; if (p.closest('input,textarea,select,option,script,style,.kdn,.no-fils,title')) return NodeFilter.FILTER_REJECT; return NodeFilter.FILTER_ACCEPT; } });
  const list = []; while (w.nextNode()) list.push(w.currentNode);
  list.forEach(n => { const cur = curOf(n.parentElement), parts = n.nodeValue.split(rx(n.parentElement)); if (parts.length < 2) return; const fr = document.createDocumentFragment();
    parts.forEach((t, k) => { if (k % 2) { const w = document.createElement('span'); w.className = 'kdn'; w.dir = 'ltr';
        // السالب بين قوسين بالأحمر، والتفقيط عند الوقوف (كالصرف)
        const neg = t[0] === '-', a = neg ? t.slice(1) : t, d = a.includes('.') ? a.lastIndexOf('.') : a.length, v = +a.replace(/,/g, '');
        if (neg && v) w.classList.add('neg'); if (v || v === 0) w.title = (neg && v ? 'سالب ' : '') + tafq(v, cur);
        w.appendChild(document.createTextNode((neg && v ? '(' : neg ? '-' : '') + a.slice(0, d))); const sm = document.createElement('small'); sm.className = 'fils'; sm.textContent = a.slice(d) + (neg && v ? ')' : ''); if (sm.textContent) w.appendChild(sm); fr.appendChild(w); } else if (t) fr.appendChild(document.createTextNode(t)); });
    n.parentNode.replaceChild(fr, n); });
}
// البحث رمز يفتح خانة عائمة (0.78.2): تظهر ما دام المؤشر فيها، وكلمة البحث تبقى على الرمز حتى يُعرف أن القائمة مصفّاة
const qFloat = (inp, v) => `<span class="qf${v ? ' has' : ''}"><button type="button" class="btn sm alt qf-b" title="بحث" aria-label="بحث">${svg(TI.search, 18)}<b>${esc(v || '')}</b></button><span class="qf-p">${inp}<button type="button" class="btn sm alt qf-x" title="مسح البحث وإغلاقه" aria-label="مسح البحث وإغلاقه">×</button></span></span>`;
document.addEventListener('click', e => {
  const b = e.target.closest('.qf-b,.qf-x'); if (!b) return; const q = b.closest('.qf'), i = q.querySelector('input');
  if (b.matches('.qf-b')) { i.focus(); i.select(); return; }
  if (i.value) { i.value = ''; i.dispatchEvent(new Event('input', { bubbles: true })); } i.blur(); b.blur();
});
// عرض الخانة 420 على الأكثر، ولا تخرج عن صفها من أي جهة
document.addEventListener('focusin', e => { const p = e.target.closest('.qf-p'); if (!p) return; const q = p.parentNode, c = (q.closest('.df-top') || q.parentNode).getBoundingClientRect(), x = q.getBoundingClientRect().right, w = Math.min(420, c.width); p.style.width = w + 'px'; p.style.insetInlineStart = -Math.max(0, c.left - (x - w)) + 'px'; });
document.addEventListener('input', e => { const q = e.target.closest('.qf'); if (q) { q.classList.toggle('has', !!e.target.value); q.querySelector('.qf-b b').textContent = e.target.value; } });
document.addEventListener('keydown', e => { if ((e.key === 'Enter' || e.key === 'Escape') && e.target.closest('.qf-p') && e.target.matches('input')) e.target.blur(); });
// التواريخ والهواتف داخل النص العربي (0.78.0): كل تاريخ يُغلَّف بعنصر اتجاه صريح، فلا ينقلب ولا ينكسر على سطرين. وما بقي سنة-شهر-يوم يُقلب إلى يوم-شهر-سنة
const DT_RX = /((?<![\w./-])\d{4}-\d{2}-\d{2}(?: \d{2}:\d{2})?(?![\w./-])|(?<![\d-])\d{2}-\d{2}-\d{4}(?: \d{2}:\d{2})?(?![\d-])|\+\d[\d ]{6,}\d)/;
function bdiDates(root) {
  const w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, { acceptNode: n => { const p = n.parentElement; return p && DT_RX.test(n.nodeValue) && !p.closest('bdi,input,textarea,select,option,script,style,title,#aqarAssistant,[contenteditable]') ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT; } });
  const list = []; while (w.nextNode()) list.push(w.currentNode);
  list.forEach(n => { const fr = document.createDocumentFragment(); n.nodeValue.split(DT_RX).forEach((t, k) => { if (k % 2) { const b = document.createElement('bdi'); b.dir = 'ltr'; b.className = 'dt'; b.textContent = /^\d{4}-/.test(t) ? dmy(t) + t.slice(10) : t; fr.appendChild(b); } else if (t) fr.appendChild(document.createTextNode(t)); }); n.replaceWith(fr); });
}
/* قائمة ببحث داخلها (0.78.0): أي select عليه data-pick تظهر مكانه خانة تكتب فيها فتُصفّى خياراته. الـselect نفسه يبقى مخفياً ويحمل القيمة، فتعمل مستمعات change كما هي */
function pickSetup() {
  document.querySelectorAll('select[data-pick]:not([data-pk])').forEach(s => {
    s.dataset.pk = '1'; const box = document.createElement('span'), id = 'pk-' + (s.id || s.dataset.df || ''), nm = s.getAttribute('aria-label') || s.dataset.pick; box.className = 'pk';
    box.innerHTML = `<input type="text" class="pk-i" id="${id}" role="combobox" autocomplete="off" aria-expanded="false" aria-controls="${id}-l" aria-label="${esc(nm)}" title="اكتب للبحث في القائمة"><span class="pk-l" id="${id}-l" role="listbox" hidden></span>`;
    s.before(box); s.hidden = true; s.tabIndex = -1; s.setAttribute('aria-hidden', 'true');
    const inp = box.firstChild, ls = box.lastChild, all = [...s.options].map(o => ({ v: o.value, t: o.textContent, z: nz(o.textContent.replace(/[\u2066-\u2069]/g, '')) })); let at = -1;
    const cur = () => (all.find(o => o.v === s.value) || all[0] || { t: '' }).t;
    const mark = i => { const b = ls.querySelectorAll('.pk-o'); at = Math.max(-1, Math.min(b.length - 1, i)); b.forEach((x, k) => x.classList.toggle('on', k === at)); if (b[at]) { b[at].scrollIntoView({ block: 'nearest' }); inp.setAttribute('aria-activedescendant', b[at].id); } else inp.removeAttribute('aria-activedescendant'); };
    const draw = () => { const q = nz(inp.value), qn = q.replace(/\s/g, ''), xs = all.filter(o => !q || o.z.includes(q) || /^\+?\d+$/.test(qn) && o.z.replace(/\s/g, '').includes(qn));
      ls.innerHTML = xs.map((o, i) => `<span class="pk-o${o.v === s.value ? ' sel' : ''}" id="${id}-${i}" role="option" aria-selected="${o.v === s.value}" data-v="${esc(o.v)}">${esc(o.t)}</span>`).join('') || '<span class="pk-e">لا توجد نتائج</span>'; mark(q && xs.length ? 0 : -1); };
    const open = () => { if (!ls.hidden) return; inp.placeholder = cur().replace(/[\u2066-\u2069]/g, ''); inp.value = ''; ls.hidden = false; inp.setAttribute('aria-expanded', 'true'); draw(); const on = ls.querySelector('.sel'); if (on) on.scrollIntoView({ block: 'nearest' }); };
    const shut = () => { ls.hidden = true; inp.setAttribute('aria-expanded', 'false'); inp.placeholder = ''; inp.value = cur(); };
    const pick = o => { const v = o.dataset.v, ch = v !== s.value; s.value = v; shut(); if (ch) s.dispatchEvent(new Event('change', { bubbles: true })); };
    inp.addEventListener('focus', open); inp.addEventListener('click', open); inp.addEventListener('blur', shut);
    inp.addEventListener('input', e => { e.stopPropagation(); if (ls.hidden) { const v = inp.value; open(); inp.value = v; } draw(); }); inp.addEventListener('change', e => e.stopPropagation());
    inp.addEventListener('keydown', e => { if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); open(); mark(at + (e.key === 'ArrowDown' ? 1 : -1)); } else if (e.key === 'Enter') { e.preventDefault(); const b = ls.querySelectorAll('.pk-o')[at]; if (b && !ls.hidden) pick(b); } else if (e.key === 'Escape' && !ls.hidden) { e.stopPropagation(); shut(); } });
    ls.addEventListener('mousedown', e => e.preventDefault());   // تبقى الخانة مفتوحة أثناء التمرير والاختيار
    ls.addEventListener('click', e => { e.preventDefault(); e.stopPropagation(); const o = e.target.closest('.pk-o'); if (o) pick(o); });
    shut();
  });
}
let filsQ = false;
new MutationObserver(() => { if (filsQ) return; filsQ = true; queueMicrotask(() => { filsQ = false; filsify(document.body); bdiDates(document.body); pickSetup(); docThumbs(); }); }).observe(document.documentElement, { childList: true, subtree: true, characterData: true });

/* ---------- الرئيسية ---------- */
// أول تحميل على هذا الجهاز (0.78.0): هيكل الصفحة مكان البيانات حتى تصل، في كل صفحة بيانات لا الرئيسية وحدها
const LDV = ['home', 'tenants', 'leases', 'money', 'maint', 'docs', 'statements', 'collect', 'prop', 'tenant', 'doc'];
function vLoad() {
  if (!SY.on || SY.at || !LDV.includes(view) || L('props').length) return '';
  return SY.fail ? `<h1>تعذّر تحميل البيانات</h1><p>تحقق من الاتصال ثم أعد المحاولة.</p><div class="acts"><button class="btn" data-act="syRetry">إعادة المحاولة</button></div>`
    : `<h1>جارٍ تحميل البيانات…</h1><p style="margin:0">أول فتح على هذا الجهاز قد يستغرق دقيقة، أبقِ الصفحة مفتوحة. <span id="syProg">${syProgTxt()}</span></p><div class="skel" aria-hidden="true"><div class="kpis">${'<i class="kpi"></i>'.repeat(4)}</div>${'<i class="sk-r"></i>'.repeat(6)}</div>`;
}
function vHome() {
  const ps = L('props').sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  if (!ps.length) return `<h1>ابدأ بإضافة أول عقار</h1><p class="mute">اكتب اسم العقار ونوعه وعدد أدواره ووحدات كل دور، وينشئ النظام الوحدات تلقائياً.</p>
    ${preBox()}${emptyBox('لا توجد بيانات بعد.', `<div class="acts" style="justify-content:center"><a class="btn" href="#add">إضافة عقار</a>${isOwner() ? '<label class="btn alt" style="cursor:pointer" title="اختر ملف Excel المعبأ، ثم راجع كل صف قبل الحفظ">استيراد من Excel<input type="file" class="impPick" accept=".xlsx" hidden></label>' : ''}${isOwner() && demoOk() ? '<button class="btn alt" data-act="seed">تعبئة بيانات تجريبية</button>' : ''}</div>`)}`;
  const stats = ps.map(p => ({ p, s: propStats(p) }));
  const T = k => stats.reduce((a, x) => a + x.s[k], 0);
  const n = T('n'), rented = T('rt'), due = T('due'), col = T('col'), arr = T('arr');
  const vacRent = sum(L('units').filter(u => indep(u) && uStatus(u).k === 'vac'), u => u.rent);
  const kpis = `<div class="kpis home-k">
    <div class="kpi">${st('ink', 'إجمالي الوحدات')}<b>${n}</b><small>في ${ps.length} عقار</small></div>
    <div class="kpi">${st('ok', 'مؤجرة')}<b>${rented}</b><small>إشغال ${n ? Math.round(rented / n * 100) : 0}%</small></div>
    <div class="kpi">${st('late', 'متأخرة بالإيجار')}<b>${T('late')}</b><small>متأخرات ${kdc(arr)}</small></div>
    <div class="kpi">${st('vac', 'شاغرة')}<b>${T('vac')}</b><small>${vacRent ? 'غير محصل ' + kd0(vacRent) + ' ' + CUR + '/شهر' : 'جاهزة للتأجير'}</small></div>
    <div class="kpi">${st('mnt', 'صيانة')}<b>${T('mnt')}</b><small>${L('maint').filter(m => m.status !== 'done').length} طلب مفتوح</small></div>
    ${T('dsp') ? `<div class="kpi">${st('dsp', 'نزاع')}<b>${T('dsp')}</b><small>${(() => { const h = L('units').filter(u => inDsp(u) && u.dispute.hearing >= today()).map(u => u.dispute.hearing).sort()[0]; return h ? 'أقرب جلسة ' + dmy(h) : 'وحدات عليها نزاع'; })()}</small></div>` : ''}
    ${T('held') ? `<div class="kpi">${st('held', HELD_S)}<b>${T('held')}</b><small>بانتظار تجديد أو تسليم</small></div>` : ''}
    <div class="kpi">${st('info', 'تحصيل ' + MONTHS[new Date().getMonth()])}<b>${due ? Math.round(col / due * 100) : 0}%</b><small><span class="nw">${kd0(col)}</span> <span class="nw">من ${kd0(due)} ${CUR}</span></small></div></div>`;
  const C2 = 2 * Math.PI * 46;
  const cards = isInfo()
    ? `<div class="pcards">${stats.map(({ p, s }) => { const occ = s.n ? Math.round(s.rt / s.n * 100) : 0, cp = s.due ? Math.min(100, Math.round(s.col / s.due * 100)) : 0, pt = ptype(p);
        const segs = [['ok', s.ok], ['late', s.late], ['vac', s.vac], ['mnt', s.mnt], ['dsp', s.dsp], ['held', s.held]].filter(([k, v]) => (k !== 'dsp' && k !== 'held') || v);
        return `<a class="pcard" href="#p-${esc(p.id)}" style="--hc:${pt.color}"><div class="phead"><div style="display:flex;align-items:center;gap:10px">${svg(PI[pt.icon], 30)}<div><span class="pt">${esc(p.name)}</span><span class="ps">${esc([pt.t, p.area, flTxt(p, s)].filter(Boolean).join(' · '))}</span></div></div><div class="pn"><b>${s.n}</b><small>${pt.units}</small></div></div>
        <div class="pbody"><div class="ring"><svg width="110" height="110" viewBox="0 0 110 110" role="img" aria-label="نسبة الإشغال ${occ}%"><circle cx="55" cy="55" r="46" fill="none" stroke="var(--line)" stroke-width="12"/><circle cx="55" cy="55" r="46" fill="none" stroke="var(--ok)" stroke-width="12" stroke-dasharray="${(C2 * occ / 100).toFixed(1)} ${C2.toFixed(1)}" transform="rotate(-90 55 55)"/></svg><div class="rt"><b>${occ}%</b><small>إشغال</small></div></div>
        <div class="pstats">${segs.map(([k, v]) => `<div>${st(k, { ok: 'مؤجرة', late: 'متأخرة', vac: 'شاغرة', mnt: 'صيانة', dsp: 'نزاع', held: 'منتهٍ وباقٍ' }[k])}<b>${v}</b></div>`).join('')}</div></div>
        <div class="sbar">${segs.map(([k, v]) => `<span style="width:${s.n ? v / s.n * 100 : 0}%;background:var(--${k})"></span>`).join('')}</div>
        ${s.bkP ? `<div class="pcoll"><div class="row"><b>إشغال الشهر <bdi dir="ltr">${s.occN}%</bdi></b><span class="mute">دخل الحجوزات ${kd0(s.bkInc)} ${CUR}</span></div><div class="track"><span style="width:${Math.min(100, s.occN)}%"></span></div></div>` : `<div class="pcoll"><div class="row"><b>تحصيل إيجار الشهر</b><span class="mute">${kd0(s.col)} من ${kd0(s.due)} ${CUR}</span></div><div class="track"><span style="width:${cp}%"></span></div></div>`}</a>`; }).join('')}</div>`
    : pagedBox(['العقار', 'النوع', 'الوحدات', 'مؤجرة', 'متأخرة', ...(T('held') ? ['منتهٍ وباقٍ'] : []), 'شاغرة', 'صيانة', 'المتأخرات', 'تحصيل الشهر'], stats.map(({ p, s }) => `<tr class="click" data-act="openProp" data-id="${esc(p.id)}"><td><b>${esc(p.name)}</b><div class="mute" style="font-size:var(--fs-hint)">${esc([p.area, flTxt(p, s)].filter(Boolean).join(' · '))}</div></td><td>${esc(ptype(p).t)}</td><td class="n"><b>${s.n}</b></td><td class="n">${st('ok', s.ok)}</td><td class="n">${st('late', s.late)}</td>${T('held') ? `<td class="n">${st('held', s.held)}</td>` : ''}<td class="n">${st('vac', s.vac)}</td><td class="n">${st('mnt', s.mnt)}</td><td class="n">${kd(s.arr)}</td><td class="n">${kd0(s.col)} / ${kd0(s.due)} <span class="mute">(${s.due ? Math.round(s.col / s.due * 100) : 0}%)</span></td></tr>`), x => x, '', null, null);
  const t = today();
  const lateAll = L('leases').filter(l => !lMoved(l)).map(l => ({ l, a: lateA(l) })).filter(x => x.a > EPS).sort((a, b) => b.a - a.a), late = lateAll.slice(0, 8);
  const ending = L('leases').filter(l => !isBk(l) && !lMoved(l) && !swNew(l) && l.end && l.end >= t && l.end <= addD(t, 60)).sort((a, b) => a.end.localeCompare(b.end)).slice(0, 8);
  const held = L('leases').filter(l => heldOn(l)).sort((a, b) => a.end.localeCompare(b.end));
  const lastTx = L('txns').sort((a, b) => b.date.localeCompare(a.date) || String(b.no).localeCompare(String(a.no))).slice(0, 6);
  // زر «عرض الكل» في سطر العنوان حتى لا يأخذ سطراً وحده
  const panel = (title, body, act, n) => `<section class="card pad">${act ? `<div class="ph"><h2>${title}</h2><button class="btn alt" data-act="${act}">عرض الكل (${n})</button></div>` : `<h2>${title}</h2>`}${body}</section>`;
  const txN = L('txns').length, endN = L('leases').filter(l => !isBk(l) && !lMoved(l) && !swNew(l) && l.end && l.end >= t && l.end <= addD(t, 60)).length;
  return `<div class="bar"><h1>حالة عقاراتك اليوم</h1><span class="mute">${monthName(monthKey(t))} · المبالغ ب${CURS[LOC.cur][0]}</span></div>${preBox()}${kpis}${cards}
  ${docAlertPanel(allDocs())}
  <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(320px,1fr));gap:16px">
  ${panel('متأخرون بالإيجار', late.length ? late.map(x => `<div class="irow">${whoHtml(ten(x.l.tenantId)?.name, unit(x.l.unitId))}<span class="iv c-late">${kd(x.a)}</span><button class="btn sm" data-act="collect" data-id="${esc(x.l.id)}">تحصيل</button></div>`).join('') : '<p class="mute">لا توجد متأخرات.</p>', lateAll.length > late.length && 'lateAll', lateAll.length)}
  ${held.length ? panel('عقود منتهية والمستأجر باقٍ (' + held.length + ')', held.slice(0, 8).map(l => `<div class="irow">${whoHtml(ten(l.tenantId)?.name, unit(l.unitId))}<span class="iv c-held">${esc(dmy(l.end))}</span><button class="btn sm alt" data-act="unit" data-id="${esc(l.unitId)}">فتح</button></div>`).join(''), held.length > 8 && 'heldAll', held.length) : ''}
  ${panel('عقود تنتهي خلال 60 يوماً', ending.length ? ending.map(l => `<div class="irow">${whoHtml(ten(l.tenantId)?.name, unit(l.unitId))}<span class="iv c-vac">${esc(dmy(l.end))}</span><button class="btn sm alt" data-act="renew" data-id="${esc(l.id)}">تجديد</button></div>`).join('') : '<p class="mute">لا توجد عقود تنتهي قريباً.</p>', endN > ending.length && 'endAll', endN)}
  ${panel('آخر الحركات المالية', lastTx.length ? lastTx.map(x => `<button type="button" class="irow i2 irow-b" data-act="rcpt" data-id="${esc(x.id)}" title="${esc(withNo('فتح السند', x.no))}">${whoHtml((x.kind === 'in' ? (ten(x.tenantId)?.name || 'قبض ' + x.cat) : (x.payee || 'صرف ' + x.cat)), x.unitId ? unit(x.unitId) : null, x.propId)}<span class="iv c-${x.kind === 'in' ? 'ok' : 'late'}"><span>${x.kind === 'in' ? '+ ' : '- '}${kd(x.amount)}</span><small>${esc((x.kind === 'in' ? 'قبض ' : 'صرف ') + x.cat)}</small></span></button>`).join('') : '<p class="mute">لا توجد حركات.</p>', txN > lastTx.length && 'txAll', txN)}
  </div>`;
}

/* ---------- طرق ترقيم الوحدات (0.8.4): تُختار لكل عقار وتُحفظ في p.num ---------- */
// s الطريقة، abc الحروف (ar/en)، start بداية التسلسل، pre بادئة، gnd الأرضي (own بترقيمه الخاص أ-01، in ضمن الطريقة)
const NUMS = [
  { v: 'f2', t: 'الدور ثم رقم الوحدة (خانتان)', ex: '101، 102 … 201، 202' },
  { v: 'f3', t: 'الدور ثم رقم الوحدة (ثلاث خانات)', ex: '1001، 1002 … 2001، 2002' },
  { v: 'seq', t: 'تسلسلي متصل عبر الأدوار', ex: '1 … 5 ثم 6 … 10' },
  { v: 'dash', t: 'الدور - رقم الوحدة', ex: '1-1، 1-2 … 2-1، 2-2' },
  { v: 'fl', t: 'الدور ثم حرف', ex: '1أ، 1ب … 2أ، 2ب' },
  { v: 'lf', t: 'حرف الدور ثم رقم الوحدة', ex: 'أ1، أ2 … ب1، ب2' },
  { v: 'let', t: 'حروف متصلة', ex: 'أ، ب، ج، د …' },
  { v: 'oe', t: 'فردي لجهة وزوجي للجهة الأخرى', ex: '101، 103، 105 و102، 104، 106' },
  { v: 'seqoe', t: 'تسلسلي فردي وزوجي للجهتين', ex: '1، 3، 5 و2، 4، 6 ثم 7، 9…' }];
// أمثلة الطريقة بعلامة اتجاه يمين حول الفواصل حتى لا تنقلب الأرقام في الصفحة العربية
const numEx = t => String(t).replace(/(، |… | و| ثم )/g, '\u200F$1\u200F');
const NUM0 = { s: 'f2', abc: 'ar', start: 1, pre: '', gnd: 'own' };
const ABC = { ar: 'أ ب ج د هـ و ز ح ط ي ك ل م ن س ع ف ص ق ر ش ت ث خ ذ ض ظ غ'.split(' '), en: 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('') };
const numCfg = p => ({ ...NUM0, ...((p && p.num) || {}) });
const numLetters = c => ['fl', 'lf', 'let'].includes(c.s);
const numSeq = c => ['seq', 'let', 'seqoe'].includes(c.s);
const numName = c => { const m = NUMS.find(x => x.v === c.s) || NUMS[0]; return m.t + (numLetters(c) ? (c.abc === 'en' ? ' (A B C)' : ' (أ ب ج)') : '') + (['seq', 'seqoe'].includes(c.s) && +c.start > 1 ? '، يبدأ من ' + c.start : '') + (c.pre ? '، بادئة ' + c.pre : '') + (c.gnd === 'in' ? '، والأرضي ضمنها' : ''); };
// رقم الوحدة: f رقم الدور (0 = الأرضي)، j ترتيبها في الدور، k ترتيبها في التسلسل المتصل (للتسلسلي والحروف المتصلة)
// n عدد وحدات الدور (لطريقة الفردي والزوجي: النصف الأول فردي والثاني زوجي)
function unitNo(c, f, j, k, n = 0) {
  const h = Math.ceil((n || j) / 2), oe = j <= h ? 2 * j - 1 : 2 * (j - h);
  const L = ABC[c.abc] || ABC.ar, G = f === 0, fc = G ? 'G' : String(f); let r;
  switch (c.s) {
    case 'f3': r = fc + String(j).padStart(3, '0'); break;
    case 'seq': r = String(Math.max(0, Math.floor(+c.start || 1)) - 1 + k); break;
    case 'dash': r = fc + '-' + j; break;
    case 'fl': r = fc + (L[j - 1] || ''); if (!L[j - 1]) return null; break;
    case 'lf': r = (G ? 'G' : L[f - 1]) + j; if (!G && !L[f - 1]) return null; break;
    case 'let': if (!L[k - 1]) return null; r = L[k - 1]; break;
    case 'oe': r = fc + String(oe).padStart(2, '0'); break;
    case 'seqoe': r = String(Math.max(0, Math.floor(+c.start || 1)) - 1 + (k - j) + oe); break;
    default: r = fc + String(j).padStart(2, '0');
  }
  return (c.pre || '') + r;
}
// أول خطأ في الترقيم (الحروف لا تكفي)
function numErr(c, floors, per, total) {
  const n = (ABC[c.abc] || ABC.ar).length;
  if (c.s === 'fl' && per > n) return 'الحروف تكفي ' + n + ' وحدة في الدور، اختر طريقة أخرى';
  if (c.s === 'lf' && floors > n) return 'الحروف تكفي ' + n + ' دوراً، اختر طريقة أخرى';
  if (c.s === 'let' && total > n) return 'الحروف المتصلة تكفي ' + n + ' وحدة فقط، اختر طريقة أخرى';
  return '';
}
const isGnd = f => ['الأرضي', 'أرضي'].includes(String(f ?? '').trim());
// الترقيم الجديد لوحدات عقار موجود: الأدوار المرقمة (والأرضي إن كان ضمن الطريقة)، والفرعية تتبع أمها، والباقي كما هو
function renumPlan(pid, c, pu = propUnits(pid)) {
  const byNo = (a, b) => String(a.no).localeCompare(String(b.no), 'ar', { numeric: true });
  const main = pu.filter(u => !u.parentId && (/^\d+$/.test(String(u.floor ?? '')) && +u.floor > 0 || c.gnd === 'in' && isGnd(u.floor)));
  const fk = u => isGnd(u.floor) ? 0 : +u.floor, fs = [...new Set(main.map(fk))].sort((a, b) => a - b);
  const map = new Map(); let k = 0, err = '';
  const reg = fs.filter(f => f > 0), mx = Math.max(0, ...fs.map(f => main.filter(u => fk(u) === f).length));
  err = numErr(c, reg.length ? Math.max(...reg) : 0, mx, main.length);
  if (err) return { err };
  fs.forEach(f => { const fu = main.filter(u => fk(u) === f).sort(byNo); fu.forEach((u, i) => { k++; map.set(u.id, unitNo(c, f, i + 1, k, fu.length)); }); });
  pu.filter(u => u.parentId && map.has(u.parentId)).forEach(u => { const pa = S.units[u.parentId], o = String(u.no), po = String(pa.no); map.set(u.id, o.startsWith(po) ? map.get(pa.id) + o.slice(po.length) : o); });
  const all = pu.map(u => map.has(u.id) ? map.get(u.id) : String(u.no)), seen = new Set();
  for (const x of all) { if (seen.has(x)) return { err: 'يتكرر الرقم ' + x + ' مع وحدة أخرى في ' + (pu[0] && pu[0].bld ? 'العمارة' : 'العقار') + ' (مثل الأرضي أو السرداب)، اختر بادئة أو طريقة أخرى' }; seen.add(x); }
  return { map, err: '' };
}
// أرقام وحدات دور جديد في عقار موجود حسب طريقته؛ التسلسلي والحروف المتصلة يكملان بعد آخر وحدة
function newFloorNos(pid, f, count, ex) {
  const c = numCfg(prop(pid)), out = [];
  const base = numSeq(c) ? scopeU(pid).filter(u => !u.parentId && (/^\d+$/.test(String(u.floor ?? '')) && +u.floor > 0 || c.gnd === 'in' && isGnd(u.floor))).length : 0;
  let j = 1, k = base + 1;
  while (out.length < count && j < 2000) { const no = unitNo(c, f, j, k, count); if (no == null) break; if (!ex.has(no)) { out.push(no); ex.add(no); } j++; k++; }
  return out;
}
function renumberProp(pid) {
  const p = prop(pid); if (!p) return; const c = numCfg(p);
  const leased = propUnits(pid).filter(u => L('leases').some(l => l.unitId === u.id));
  if (leased.length) { toast('على ' + leased.length + ' وحدة عقود مسجلة، فلا يُعاد ترقيم العقار. عدّل رقم أي وحدة يدوياً من «تعديل الوحدة»'); return; }
  openForm({ title: 'طريقة ترقيم الوحدات', values: c, saveText: 'معاينة الأرقام الجديدة', fields: [
    { k: 's', label: 'الطريقة', type: 'select', opts: NUMS.map(x => ({ v: x.v, t: x.t + ': ' + numEx(x.ex) })), req: 1, full: 1 },
    { k: 'abc', label: 'الحروف (للطرق التي فيها حروف)', type: 'select', opts: [{ v: 'ar', t: 'عربية: أ ب ج' }, { v: 'en', t: 'إنجليزية: A B C' }] }, { k: 'start', label: 'بداية التسلسل (للتسلسلي)', type: 'number' },
    { k: 'gnd', label: 'الدور الأرضي', type: 'select', opts: [{ v: 'own', t: 'ترقيمه الخاص (أ-01، أ-02)' }, { v: 'in', t: 'ضمن نفس الطريقة' }] }, { k: 'pre', label: 'بادئة قبل كل رقم (اختياري)' },
    { k: '_n', type: 'sep', label: 'الميزانين والسراديب والسطح والمواقف تبقى بأرقامها. الوحدات الفرعية تتبع رقم وحدتها الأم.' }],
    onSave: v => { const nc = { s: v.s, abc: v.abc || 'ar', start: Math.max(0, Math.floor(+v.start || 1)), pre: (v.pre || '').trim().slice(0, 6), gnd: v.gnd || 'own' };
      // المجمع: كل عمارة تُرقَّم وحدها بنفس الطريقة (101 في A و101 في B)
      let r; if (isCmp(p)) { const map = new Map(); for (const b of p.blds) { const rb = renumPlan(pid, nc, propUnits(pid).filter(u => u.bld === b.id)); if (rb.err) return bad(['abc', 's'], bldTitle(b.name) + ': ' + rb.err); rb.map.forEach((v2, k2) => map.set(k2, v2)); } r = { map, err: '' }; } else r = renumPlan(pid, nc); if (r.err) return bad(['abc', 's'], r.err);
      const pu = propUnits(pid), b0 = isCmp(p) ? p.blds[0].id : '', fl = [...new Set(pu.filter(u => r.map.has(u.id) && !u.parentId && (!b0 || u.bld === b0)).map(u => String(u.floor)))].sort((a, b) => floorRank(a) - floorRank(b));
      const ch = pu.filter(u => r.map.get(u.id) != null && r.map.get(u.id) !== String(u.no));
      const rows = fl.slice(0, 6).map(f => { const us = floorUnits(pid, f, b0).filter(u => r.map.has(u.id) && !u.parentId); return [floorName(f), us.slice(0, 6).map(u => r.map.get(u.id)).join('، ') + (us.length > 6 ? ' …' : '')]; });
      if (fl.length > 6) rows.push(['…', 'و' + (fl.length - 6) + ' أدوار أخرى']);
      closeForm();
      confirmOp({ op: 'renum', title: 'إعادة ترقيم ' + p.name, rows: [['الطريقة', numName(nc)], ...(b0 ? [['معاينة', bldTitle(p.blds[0].name) + '، وباقي العمارات بنفس الطريقة']] : []), ...rows, ['الوحدات التي يتغير رقمها', ch.length + ' من ' + pu.length]], okText: 'تأكيد الترقيم',
        onOk: () => { saveMany('units', ch.map(u => ({ ...u, no: r.map.get(u.id) }))); save('props', { ...S.props[pid], num: nc }); toast('أُعيد ترقيم ' + ch.length + ' وحدة'); } });
      return 'wait'; } });
}

/* ---------- إضافة عقار ---------- */
// كل دور فيه قائمة أنواع: { type نوع، desc وصف (كبيرة/صغيرة)، n العدد، rent الإيجار، det التفاصيل }
const T0 = (type, n, rent = '') => ({ type, desc: '', n, rent, det: {} });
const addS = { name: '', ptype: 'inv', gov: '', area: '', block: '', street: '', avenue: '', plot: '', paci: '', floors: 5, types: [T0('شقة', 4)],
  ground: [T0('محل', 0)], basements: [], mezz: [], roof: 'none', roofN: 1, roofTypes: [T0('ملحق', 1)], outPk: 'none', outN: 0, outRent: '', num: { ...NUM0 },
  blds: [], bldMode: 'abc', bldSame: true, bldCur: 0 };
// المجمع في نموذج الإضافة: كل عمارة لها تصميمها (cfg) إن لم تكن كل العمارات متشابهة، وaddS يحمل تصميم العمارة المفتوحة
const BSTRUCT = ['floors', 'types', 'ground', 'basements', 'mezz', 'roof', 'roofN', 'roofTypes', 'outPk', 'outN', 'outRent'];
const bldCfgNow = () => JSON.parse(JSON.stringify(Object.fromEntries(BSTRUCT.map(k => [k, addS[k]]))));
const bldLoad = cfg => { const c = JSON.parse(JSON.stringify(cfg)); BSTRUCT.forEach(k => { if (k in c) addS[k] = c[k]; }); };
const B0 = (i, mode) => ({ name: bldAuto(i, mode), auto: true, cfg: null });
function setBlds(n) { n = Math.max(1, Math.min(30, n)); const cur = addS.bldSame ? null : bldCfgNow(); addS.blds = Array.from({ length: n }, (_, i) => addS.blds[i] ?? { ...B0(i, addS.bldMode), cfg: cur }); if (addS.bldCur >= n) bldPick(n - 1); }
function bldPick(i) { if (!addS.bldSame) { addS.blds[addS.bldCur].cfg = bldCfgNow(); bldLoad(addS.blds[i].cfg || bldCfgNow()); } addS.bldCur = i; detOpen.clear(); }
// يشغّل planUnits لكل عمارة بتصميمها ثم يعيد النموذج كما كان
function planAll() {
  if (!PTYPES[addS.ptype].blds) return [{ name: '', ...planUnits() }];
  const keep = bldCfgNow(), out = addS.blds.map((b, i) => { if (!addS.bldSame && i !== addS.bldCur && b.cfg) bldLoad(b.cfg); else bldLoad(keep); return { name: b.name, i, ...planUnits(), err: addNumErr() }; });
  bldLoad(keep); return out;
}
const planTotal = () => planAll().reduce((a, b) => a + b.F.reduce((x, r) => x + r[1].length, 0), 0);
const utOpts = cur => [...new Set([cur, ...UTYPES.filter(t => !['موقف', 'غرفة حارس', 'سرداب'].includes(t))].filter(Boolean))];
// تفاصيل الوحدة: تُكتب مرة واحدة للنوع وتُنسخ لكل وحداته
const YN = ['نعم', 'لا'];
const DETS = [{ k: 'area', t: 'المساحة م²', amt: 1 }, { k: 'rooms', t: 'الغرف', num: 1 }, { k: 'master', t: 'منها غرف ماستر', num: 1 }, { k: 'halls', t: 'الصالات', num: 1 }, { k: 'baths', t: 'الحمامات', num: 1 },
  { k: 'kitchen', t: 'المطبخ', opts: ['عادي', 'أمريكي (مفتوح)', 'بدون'] }, { k: 'kitchenette', t: 'مطبخ صغير', opts: YN }, { k: 'maid', t: 'غرفة خادمة', opts: YN }, { k: 'balcony', t: 'بلكونة', opts: YN },
  { k: 'front', t: 'عرض الواجهة م', amt: 1 }, { k: 'mezzIn', t: 'ميزانين داخلي', opts: YN }, { k: 'loc', t: 'الموقع', opts: ['على الشارع', 'داخلي'] },
  { k: 'height', t: 'الارتفاع م', amt: 1 }, { k: 'truck', t: 'باب للشاحنات', opts: YN }, { k: 'power', t: 'الكهرباء', opts: ['عادي', 'صناعي'] }, { k: 'wc', t: 'حمام', opts: YN }, { k: 'labor', t: 'سكن عمال', opts: YN },
  { k: 'ac', t: 'التكييف', opts: ['مركزي', 'وحدات (سبليت)', 'شباك', 'بدون'] }, { k: 'furn', t: 'الأثاث', opts: ['غير مفروشة', 'مفروشة', 'مفروشة جزئياً'] }, { k: 'levels', t: 'عدد الأدوار', num: 1 },
  { k: 'land', t: 'طبيعة الملكية', opts: LANDS, nx: 1 }];
// ملف Excel لا يحمل طبيعة الملكية (nx)، فأعمدته كما هي
const XDETS = DETS.filter(d => !d.nx);
// التفاصيل التي تخص كل فئة وحدة
const DGRP = { res: ['area', 'rooms', 'master', 'halls', 'baths', 'kitchen', 'maid', 'balcony', 'ac', 'furn'], office: ['area', 'rooms', 'baths', 'kitchenette', 'ac', 'furn'],
  shop: ['area', 'front', 'mezzIn', 'wc', 'ac', 'loc'], store: ['area', 'height', 'truck', 'power', 'wc'], farm: ['area', 'rooms', 'baths', 'labor'], chalet: ['levels', 'land', 'area', 'rooms', 'master', 'halls', 'baths', 'kitchen', 'maid', 'ac', 'furn'], none: [] };
const ucat = t => ({ 'مكتب': 'office', 'محل': 'shop', 'معرض': 'shop', 'مخزن': 'store', 'ورشة': 'store', 'جاخور': 'farm', 'مزرعة': 'farm', 'شاليه': 'chalet', 'موقف': 'none', 'غرفة حارس': 'none', 'سرداب': 'none' })[t] || 'res';
const detsFor = t => DGRP[ucat(t)].filter(k => k !== 'land' || LOC.c === 'KW').map(k => DETS.find(d => d.k === k));
const pruneDet = (det, t) => { const ok = DGRP[ucat(t)]; Object.keys(det || {}).forEach(k => { if (!ok.includes(k)) delete det[k]; }); };
const utName = u => [u.type, u.desc].filter(Boolean).join(' ');
const BTYPES = [{ v: 'park', t: 'مواقف سيارات' }, { v: 'units', t: 'وحدات (مخازن، محلات…)' }];
const PKS = [{ v: 'assigned', t: 'مخصصة لكل وحدة (ضمن عقدها)' }, { v: 'shared', t: 'مشتركة بأسبقية الوصول' }, { v: 'rent', t: 'للإيجار منفصلة' }];
const p2 = n => String(n).padStart(2, '0');
const detOpen = new Set();
const getPath = path => path.split('.').reduce((o, k) => o[k], addS);
// يبني قائمة الأدوار والوحدات من بيانات النموذج، من الأعلى إلى الأسفل
function planUnits() {
  const pt = PTYPES[addS.ptype], F = [], shared = [], chl = addS.ptype === 'chalet';
  const mk = (floor, n, no, type, extra = {}) => { const us = []; for (let j = 1; j <= n; j++) us.push({ no: no(j), type, floor, ...extra }); return us; };
  // قائمة أنواع في دور: الترقيم متسلسل عبر الأنواع (101-104 شقق ثم 105 استديو)
  const mkT = (floor, list, no) => { const us = []; let j = 0; list.forEach((t, ti) => { for (let i = 0; i < (+t.n || 0); i++) { j++;
    const d = {}, ok = DGRP[ucat(t.type || pt.unit)]; Object.entries(t.det || {}).forEach(([k, v]) => { if (v !== '' && v != null && ok.includes(k)) d[k] = v; });
    us.push({ no: no(j), type: t.type || pt.unit, floor, rent: t.rent || '', ...(t.desc ? { desc: t.desc.trim() } : {}), ...d, ...(ti ? { alt: ti } : {}) }); } }); return us; };
  // الشاليهات (0.11.5): كل شاليه وحدة واحدة مهما كانت أدواره، وكلها في صف واحد «الشاليهات» بترقيم متسلسل 1، 2، 3
  if (chl) { const pre = String(addS.num.pre || '').trim().slice(0, 6), us = mkT('C', addS.types, j => pre + j); if (us.length) F.push(['C', us]); return { F, shared }; }
  if (addS.roof === 'guard' && addS.roofN > 0) F.push(['R', mk('R', addS.roofN, j => 'ر-' + p2(j), 'غرفة حارس', { svc: true })]);
  if (addS.roof === 'annex') { const us = mkT('R', addS.roofTypes, j => 'ر-' + p2(j)); if (us.length) F.push(['R', us]); }
  // الترقيم حسب الطريقة المختارة (addS.num)؛ التسلسل المتصل يبدأ من الأرضي إن كان ضمنها ثم الدور 1 صعوداً
  const nc = { ...NUM0, ...addS.num }, gIn = nc.gnd === 'in', gN = addS.ground.reduce((a, t) => a + (+t.n || 0), 0), kb = f => (gIn ? gN : 0) + (f - 1) * addS.per;
  for (let f = addS.floors; f >= 1; f--) F.push([String(f), mkT(String(f), addS.types, j => unitNo(nc, f, j, kb(f) + j, addS.per) ?? '؟')]);
  for (let k = addS.mezz.length; k >= 1; k--) { const us = mkT('M' + k, addS.mezz[k - 1].types, j => 'م' + k + '-' + p2(j)); if (us.length) F.push(['M' + k, us]); }
  { const us = mkT('الأرضي', addS.ground, j => gIn ? unitNo(nc, 0, j, j, gN) ?? '؟' : 'أ-' + p2(j)); if (us.length) F.push(['الأرضي', us]); }
  addS.basements.forEach((b, i) => { const k = i + 1, loc = 'B' + k;
    if (b.type !== 'park') { const us = mkT(loc, b.types, j => 'س' + k + '-' + p2(j)); if (us.length) F.push([loc, us]); return; }
    if (!(b.n > 0)) return;
    if (b.pk === 'shared') { shared.push({ loc, n: b.n }); F.push([loc, [], b.n + ' موقف مشترك بأسبقية الوصول']); return; }
    F.push([loc, mk(loc, b.n, j => 'س' + k + '-' + p2(j), 'موقف', { pk: b.pk, rent: b.pk === 'rent' ? b.rent || '' : '' })]); });
  if (addS.outPk !== 'none' && addS.outN > 0) {
    if (addS.outPk === 'shared') { shared.push({ loc: 'P', n: addS.outN }); F.push(['P', [], addS.outN + ' موقف مشترك بأسبقية الوصول']); }
    else F.push(['P', mk('P', addS.outN, j => 'خ-' + p2(j), 'موقف', { pk: addS.outPk, rent: addS.outPk === 'rent' ? addS.outRent || '' : '' })]);
  }
  return { F, shared };
}
// خطأ ترقيم نموذج الإضافة: الحروف لا تكفي أو رقم مكرر
function addNumErr() {
  if (addS.ptype === 'chalet') return '';
  const nc = { ...NUM0, ...addS.num }, gN = nc.gnd === 'in' ? addS.ground.reduce((a, t) => a + (+t.n || 0), 0) : 0;
  const e = numErr(nc, addS.floors, Math.max(addS.per, gN), addS.floors * addS.per + gN); if (e) return e;
  const seen = new Set(); for (const u of planUnits().F.flatMap(r => r[1])) { if (seen.has(u.no)) return 'يتكرر الرقم ' + u.no + '، غيّر الطريقة أو أضف بادئة'; seen.add(u.no); }
  return '';
}
function addPreview() {
  const pt = PTYPES[addS.ptype], { F } = planUnits(), cols = addS.per || 4, cmp = !!pt.blds, all = cmp ? planAll() : null;
  const total = cmp ? planTotal() : F.reduce((a, r) => a + r[1].length, 0), bErr = cmp ? all.find(b => b.err) : null;
  const bSum = cmp ? `<div class="pblds">${all.map(b => `<button type="button" class="${b.i === addS.bldCur ? 'on' : ''}" data-act="bldCur" data-id="${b.i}"><b>${esc(bldTitle(b.name))}</b><small>${b.F.reduce((x, r) => x + r[1].length, 0)} وحدة · ${b.F.filter(r => r[1].length).length} أدوار</small></button>`).join('')}</div><div class="mute" style="font-size:var(--fs-label);margin-top:10px">${esc(bldTitle(addS.blds[addS.bldCur]?.name))}${addS.bldSame && addS.blds.length > 1 ? ' (وباقي العمارات بنفس التصميم والأرقام)' : ''}:</div>` : '';
  const reg = F.filter(r => /^\d+$/.test(r[0])), shownReg = new Set(reg.slice(0, 10).map(r => r[0]));
  const rows = []; F.forEach(r => { if (/^\d+$/.test(r[0]) && !shownReg.has(r[0])) { if (!rows.some(x => x[0] === '…')) rows.push(['…', []]); return; } rows.push(r); });
  const addr = addrLine({ gov: addS.gov, area: addS.area, block: addS.block });
  return `<div class="pcard prev" style="--hc:${pt.color}"><div class="phead"><div style="display:flex;align-items:center;gap:10px">${svg(PI[pt.icon], 30)}<div><span class="pt">${esc(addS.name || 'اسم العقار')}</span><span class="ps">${esc(pt.t)}${cmp ? ' · ' + addS.blds.length + ' عمارات' : ''}${addr ? ' · ' + esc(addr) : ''}</span></div></div><div class="pn"><b>${total}</b><small>وحدة</small></div></div>
  <div class="pad"><div class="mute" style="font-size:var(--fs-label)">${addS.ptype === 'chalet' ? 'هكذا ستظهر الشاليهات بأرقامها تلقائياً، كل شاليه وحدة واحدة:' : `هكذا ستظهر ${cmp ? 'العمارات و' : ''}الأدوار والوحدات بأرقامها تلقائياً (${esc(numName({ ...NUM0, ...addS.num }))}):`}</div>${bSum}${addNumErr() ? `<div class="err" style="margin-top:6px">${esc(addNumErr())}</div>` : bErr ? `<div class="err" style="margin-top:6px">${esc(bldTitle(bErr.name) + ': ' + bErr.err)}</div>` : ''}
  ${addS.floors > 0 && addS.types.length > 1 ? `<div class="plg">${addS.types.map((t, i) => `<span class="${i ? 'alt' + Math.min(i, 3) : ''}"><i></i>${esc(utName(t))} ${t.n}</span>`).join('')}</div>` : ''}
  ${rows.map(([f, us, note]) => `<div class="prow"><span class="pl">${esc(f === '…' ? '…' : floorName(f))}</span>${note ? `<span class="mute" style="font-size:var(--fs-hint)">${esc(note)}</span>` : `<div class="pu" style="grid-template-columns:repeat(${cols},minmax(0,1fr))">${us.map(u => `<span class="${u.pk ? 'pk' : ''}${u.alt ? ' alt' + Math.min(u.alt, 3) : ''}" title="${esc(utName(u))}">${esc(u.no)}</span>`).join('')}</div>`}</div>`).join('')}
  <p style="margin:10px 0 0;font-size:var(--fs-hint)">${st('vac', 'شاغرة')} <span class="mute">كل الوحدات تبدأ شاغرة حتى تسجيل عقد عليها. المواقف المخصصة تُربط بالوحدات بالترتيب ويمكن تعديل الربط لاحقاً.</span></p></div></div>`;
}
// خانات عنوان العقار الجديد حسب الدولة، كل خانتين في سطر
function addAddr(txt) {
  const x = ctry(), a = x.ad, gs = Object.keys(x.gov), ar = x.gov[addS.gov] || [];
  const g = gs.length ? `<label class="field">${a.gov}<select id="add_gov">${opts(gs, addS.gov, '- اختر ' + a.gov + ' -')}</select></label>` : txt('gov', a.gov);
  const r = LOC.c === 'KW' ? `<label class="field">${a.area}<select id="add_area"${addS.gov ? '' : ' disabled'}>${opts(ar, addS.area, addS.gov ? '- اختر المنطقة -' : '- اختر المحافظة أولاً -')}</select></label>`
    : `<label class="field">${a.area}<input id="add_area" list="add_area_l" autocomplete="off" value="${esc(addS.area)}"><datalist id="add_area_l">${ar.map(v => `<option value="${esc(v)}"></option>`).join('')}</datalist></label>`;
  const c = [g, r, ...['block', 'street', 'avenue', 'plot'].filter(k => a[k]).map(k => txt(k, k === 'avenue' ? optL(a[k][0]) : a[k][0]))], out = [];
  for (let i = 0; i < c.length; i += 2) out.push(c[i + 1] ? `<div class="two">${c[i]}${c[i + 1]}</div>` : c[i]);
  return out.join('') + (a.paci ? txt('paci', a.paci[0]) : '');
}
function vAdd() {
  const pt = PTYPES[addS.ptype];
  const stp = (k, label, hint, max = 80) => `<div class="stepper"><div><b>${lab(label)}</b><div class="mute" style="font-size:var(--fs-hint)">${hint}</div></div><div class="ctl"><button type="button" data-act="step" data-id="${k}" data-d="1" data-max="${max}" aria-label="زيادة">+</button><input id="add_${k}" type="number" min="0" max="${max}" inputmode="numeric" value="${addS[k]}" aria-label="${label}"><button type="button" data-act="step" data-id="${k}" data-d="-1" data-max="${max}" aria-label="إنقاص">−</button></div></div>`;
  const txt = (k, label, ph) => `<label class="field">${lab(label)}<input id="add_${k}" value="${esc(addS[k])}"${ph ? ` placeholder="${esc(ph)}"` : ''}></label>`;
  const sel = (bind, list, val, label) => `<label class="field">${lab(label)}<select data-bind="${bind}">${opts(list, val)}</select></label>`;
  const nin = (bind, val, label) => `<label class="field">${lab(label)}<input type="number" min="0" inputmode="numeric" data-bind="${bind}" value="${val}"></label>`;
  const amt = (bind, val, lbl = 'الإيجار الشهري') => `<label class="field">${lab(lbl)}<input type="number" min="0" step="${STEP()}" inputmode="decimal" data-bind="${bind}" data-amt="1" value="${esc(val ?? '')}" placeholder="${lbl === 'الإيجار الشهري' ? CUR : ''}"></label>`;
  const blank = '<span class="field fx"></span>';
  const row = (lbl, cells, x = '<span class="fdel0"></span>', more = '') => `<div class="frow"><b class="fl">${lbl}</b><div class="fc">${cells}</div>${x}${more}</div>`;
  // قائمة أنواع دور: سطر لكل نوع (النوع | العدد | الإيجار) ثم الوصف وزر التفاصيل، وزر «+ نوع آخر»
  const tlist = (path, list, label, cntLbl = 'العدد') => list.map((t, i) => { const P = path + '.' + i, op = detOpen.has(P), dts = detsFor(t.type).filter(d => d.k !== 'levels' && d.k !== 'land'), nd = dts.filter(d => t.det && t.det[d.k] !== '' && t.det[d.k] != null).length;
    return row(i ? '' : label, sel(P + '.type', utOpts(t.type), t.type, i ? 'نوع آخر' : 'نوع الوحدة') + nin(P + '.n', t.n, cntLbl) + amt(P + '.rent', t.rent),
      list.length > 1 ? `<button type="button" class="fdel" data-act="delT" data-id="${path}" data-i="${i}" aria-label="حذف هذا النوع">×</button>` : undefined,
      `<div class="fsub fdesc">${ucat(t.type) === 'chalet' ? `<label class="field f-lv">${lab('أدوار الشاليه')}<input type="number" min="1" inputmode="numeric" data-bind="${P}.det.levels" value="${esc((t.det || {}).levels || 1)}"></label>${LOC.c === 'KW' ? sel(P + '.det.land', [{ v: '', t: 'غير محددة' }, ...LANDS], (t.det || {}).land || '', 'طبيعة الملكية').replace('class="field"', 'class="field f-land"') : ''}` : ''}<label class="field">${lab('الوصف (اختياري)')}<input data-bind="${P}.desc" data-txt="1" value="${esc(t.desc || '')}" placeholder="مثل: كبيرة، صغيرة، بإطلالة"></label><button type="button" class="btn alt sm${op ? ' on' : ''}" data-act="detT" data-id="${P}">${op ? 'إخفاء التفاصيل' : 'التفاصيل' + (nd ? ' (' + nd + ')' : '')}</button></div>`
      + (op ? `<div class="fsub fdet">${dts.length ? '' : '<span>لا توجد تفاصيل لهذا النوع.</span>'}${dts.map(d => d.opts ? sel(P + '.det.' + d.k, [{ v: '', t: '-' }, ...d.opts], (t.det || {})[d.k] || '', d.t) : d.amt ? amt(P + '.det.' + d.k, (t.det || {})[d.k], d.t) : `<label class="field">${lab(d.t)}<input type="number" min="0" inputmode="numeric" data-bind="${P}.det.${d.k}" data-txt="1" value="${esc((t.det || {})[d.k] ?? '')}"></label>`).join('')}</div>` : '')); }).join('')
    + `<div class="frow add"><button type="button" class="btn alt sm" data-act="addT" data-id="${path}">+ نوع آخر${label ? ' في ' + label.replace(/^كل /, '') : ''}</button></div>`;
  const chl = addS.ptype === 'chalet';
  const tRows = chl ? tlist('types', addS.types, 'الشاليهات', 'عدد الشاليهات') : addS.floors > 0 ? tlist('types', addS.types, 'كل دور متكرر') : '';
  const mRows = addS.mezz.map((m, i) => tlist('mezz.' + i + '.types', m.types, 'ميزانين ' + (i + 1))).join('');
  const gRows = tlist('ground', addS.ground, 'الدور الأرضي');
  const bRows = addS.basements.map((b, i) => row('سرداب ' + (i + 1), sel('basements.' + i + '.type', BTYPES, b.type, 'الاستخدام') + (b.type === 'park' ? nin('basements.' + i + '.n', b.n, 'عدد المواقف') + (b.pk === 'rent' ? amt('basements.' + i + '.rent', b.rent || '') : blank) + `<div class="fsub">${sel('basements.' + i + '.pk', PKS, b.pk, 'نظام المواقف')}</div>` : blank + blank))
    + (b.type !== 'park' ? tlist('basements.' + i + '.types', b.types, '') : '')).join('');
  const rRows = row('السطح', sel('roof', [{ v: 'none', t: 'لا يوجد' }, { v: 'annex', t: 'وحدات للإيجار (ملاحق)' }, { v: 'guard', t: 'غرف حارس' }], addS.roof, 'الاستخدام') + (addS.roof === 'guard' ? nin('roofN', addS.roofN, 'العدد') : blank) + blank)
    + (addS.roof === 'annex' ? tlist('roofTypes', addS.roofTypes, '') : '');
  const oRow = row('مواقف خارج العقار', sel('outPk', [{ v: 'none', t: 'لا يوجد' }, ...PKS], addS.outPk, 'النظام') + (addS.outPk !== 'none' ? nin('outN', addS.outN, 'عدد المواقف') : blank) + (addS.outPk === 'rent' ? amt('outRent', addS.outRent) : blank));
  return `<div class="bar"><h1>إضافة عقار جديد</h1><a class="btn alt" href="#home">إلغاء</a><button type="submit" form="addForm" class="btn">حفظ وإنشاء <span id="addTotal">${planTotal()}</span> ${chl ? 'شاليه' : 'وحدة'}</button></div>
  ${isOwner() ? `<section class="card pad xl-hint"><div><b>عندك عقارات كثيرة؟</b><span>أدخلها كلها مرة واحدة من ملف Excel: العقارات والوحدات والمستأجرون والعقود.</span></div><div class="acts"><button class="btn alt" data-act="impTpl">تنزيل نموذج الاستيراد</button><label class="btn alt" style="cursor:pointer" title="اختر ملف Excel المعبأ، ثم راجع كل صف قبل الحفظ">استيراد من Excel<input type="file" class="impPick" accept=".xlsx" hidden></label></div></section>` : ''}
  <div class="addwrap"><form class="card pad" id="addForm" style="display:flex;flex-direction:column;gap:14px" novalidate>
    <div><b style="font-size:var(--fs-h2)">بيانات قليلة، والوحدات تُنشأ تلقائياً</b><div class="mute" style="font-size:var(--fs-label)">نوع الوحدة يؤخذ من نوع العقار، ويمكن تغييره لوحدة بعينها لاحقاً.</div></div>
    ${txt('name', 'اسم العقار *', `مثال: ${LOC.c === 'KW' ? 'عمارة السالمية' : 'عمارة النخيل'}`)}
    <div class="field">نوع العقار<div class="ptypes">${Object.entries(PTYPES).map(([k, v]) => `<button type="button" data-act="addType" data-id="${k}" class="${addS.ptype === k ? 'on' : ''}" style="--hc:${v.color}">${svg(PI[v.icon], 22)}<b>${esc(v.t)}</b><small>${esc(v.sub)}</small></button>`).join('')}</div></div>
    <b class="sec">العنوان</b>
    ${addAddr(txt)}
    ${pt.blds ? bldSection(stp) : ''}
    ${chl ? `<b class="sec">الشاليهات <span class="itip" role="button" tabindex="0" data-tip="كل شاليه وحدة واحدة تُؤجَّر كاملة مهما كان عدد أدواره، وعدد الأدوار يُحفظ ضمن تفاصيله. الشاليهات تُرقَّم 1، 2، 3 وتظهر في صف واحد بصفحة العقار." aria-label="شرح">ⓘ</span></b>
    <div class="fgrid">${tRows}</div>` : `    <b class="sec">1. عدد الأدوار${pt.blds && !addS.bldSame ? ' في ' + esc(bldTitle(addS.blds[addS.bldCur]?.name)) : ''}</b>
    ${stp('floors', 'الأدوار المتكررة', 'الأدوار العادية فوق الأرضي والميزانين')}
    ${stp('mezzN', 'الميزانين', 'من 0 إلى 2', 2)}
    ${stp('baseN', 'السراديب', 'من 0 إلى 3', 3)}
    <b class="sec">2. الوحدات في كل دور <span style="font-weight:400;font-size:var(--fs-label)">(النوع والعدد والإيجار، والتفاصيل مرة واحدة لكل نوع)</span></b>
    <div class="fgrid">${tRows}${mRows}${gRows}${bRows}${rRows}${oRow}</div>
    <b class="sec">3. طريقة ترقيم الوحدات <span style="font-weight:400;font-size:var(--fs-label)">(كما هي مكتوبة على أبواب العقار، ويمكن تعديل رقم أي وحدة لاحقاً)</span></b>
    ${numPicker()}`}
    <div class="err" id="addErr"></div>
  </form><section id="addPrev">${addPreview()}</section></div>`;
}
// قسم العمارات في إضافة مجمع: العدد، التسمية (حروف أو أرقام)، الأسماء قابلة للتعديل، ومتشابهة أو لكل عمارة تصميمها
function bldSection(stp) {
  const B = addS.blds, rb = (on, act, id, t, sm) => `<button type="button" role="radio" aria-checked="${on}" class="${on ? 'on' : ''}" data-act="${act}" data-id="${id}"><b>${t}</b><small>${sm}</small></button>`;
  return `<b class="sec">العمارات في المجمع</b>
    ${stp('bldN', 'عدد العمارات', 'من 1 إلى 30', 30)}
    <div class="field">${lab('تسمية العمارات')}<div class="bsel" role="radiogroup" aria-label="تسمية العمارات">${rb(addS.bldMode === 'abc', 'bldMode', 'abc', 'حروف', numEx('A، B، C'))}${rb(addS.bldMode === 'num', 'bldMode', 'num', 'أرقام', numEx('1، 2، 3'))}</div></div>
    <div class="field">${lab('أسماء العمارات')}<div class="bnames">${B.map((b, i) => `<label><span>${i + 1}</span><input data-bind="blds.${i}.name" data-txt="1" maxlength="20" value="${esc(b.name)}" aria-label="اسم العمارة ${i + 1}"></label>`).join('')}</div><small class="mute bhint">تظهر «عمارة A». اكتب اسماً آخر لأي عمارة إن أردت، مثل «برج الياسمين».</small></div>
    <div class="field">${lab('تصميم العمارات')}<div class="bsel" role="radiogroup" aria-label="تصميم العمارات">${rb(addS.bldSame, 'bldSame', '1', 'كلها متشابهة', 'نفس الأدوار والوحدات')}${rb(!addS.bldSame, 'bldSame', '0', 'لكل عمارة تصميمها', 'تختلف في الأدوار أو الوحدات')}</div></div>
    ${!addS.bldSame ? `<div class="bpick"><span>${lab('تعدّل الآن')}</span><div class="bsel bsel-n" role="radiogroup" aria-label="العمارة">${B.map((b, i) => `<button type="button" role="radio" aria-checked="${i === addS.bldCur}" class="${i === addS.bldCur ? 'on' : ''}" data-act="bldCur" data-id="${i}"><b>${esc(b.name || '?')}</b></button>`).join('')}</div><button type="button" class="btn alt sm" data-act="bldCopyAll">نسخ هذا التصميم لكل العمارات</button></div>` : ''}`;
}
function numPicker() {
  const c = addS.num;
  return `<div class="numsel" role="radiogroup" aria-label="طريقة الترقيم">${NUMS.map(x => `<button type="button" role="radio" aria-checked="${c.s === x.v}" data-act="numS" data-id="${x.v}" class="${c.s === x.v ? 'on' : ''}"><b>${esc(x.t)}</b><small>${esc(numEx(c.abc === 'en' ? x.ex.replace(/[أبجد]/g, ch => ({ 'أ': 'A', 'ب': 'B', 'ج': 'C', 'د': 'D' })[ch]) : x.ex))}</small></button>`).join('')}</div>
    <div class="two">${numLetters(c) ? `<label class="field">${lab('الحروف')}<select data-bind="num.abc">${opts([{ v: 'ar', t: 'عربية: أ ب ج' }, { v: 'en', t: 'إنجليزية: A B C' }], c.abc)}</select></label>` : ''}${['seq', 'seqoe'].includes(c.s) ? `<label class="field">${lab('يبدأ التسلسل من')}<input type="number" min="0" inputmode="numeric" data-bind="num.start" data-txt="1" value="${esc(c.start)}"></label>` : ''}
    <label class="field">${lab('الدور الأرضي')}<select data-bind="num.gnd">${opts([{ v: 'own', t: 'ترقيمه الخاص (أ-01، أ-02)' }, { v: 'in', t: 'ضمن نفس الطريقة' }], c.gnd)}</select></label>
    <label class="field">${lab('بادئة قبل كل رقم (اختياري)')}<input data-bind="num.pre" data-txt="1" maxlength="6" value="${esc(c.pre)}" placeholder="مثل: ش أو A-"></label></div>`;
}
function refreshAdd() { const p = $('#addPrev'); if (p) p.innerHTML = addPreview(); const t = $('#addTotal'); if (t) t.textContent = planTotal(); }
function setCount(k, v) {
  if (k === 'mezzN') { addS.mezz = Array.from({ length: v }, (_, i) => addS.mezz[i] ?? { types: addS.types.map(t => ({ ...t, det: { ...t.det } })) }); return true; }
  if (k === 'bldN') { setBlds(v); return true; }
  if (k === 'baseN') { addS.basements = Array.from({ length: v }, (_, i) => addS.basements[i] ?? { type: 'park', pk: 'assigned', n: addS.floors * addS.per, rent: '', types: [T0('مخزن', 10)] }); return true; }
  addS[k] = v; return false;
}
Object.defineProperty(addS, 'per', { get: () => addS.types.reduce((a, t) => a + (+t.n || 0), 0), enumerable: false });
Object.defineProperty(addS, 'mezzN', { get: () => addS.mezz.length, enumerable: false });
Object.defineProperty(addS, 'baseN', { get: () => addS.basements.length, enumerable: false });
Object.defineProperty(addS, 'bldN', { get: () => addS.blds.length, enumerable: false });
let dupWait = false;
// المبلغ الغريب في إضافة عقار: إيجار كل نوع، وفي المجمع المختلف العمارات تُفحص كل عمارة وتُفتح التي فيها المبلغ
let addKept = new Map();
function addOdd() {
  const chl = addS.ptype === 'chalet', walk = () => { const out = [], T = (path, list) => (list || []).forEach((t, i) => { if (!(+t.n > 0)) return; out.push([path + '.' + i + '.rent', oddRent(t.rent, usualRent(t.type, ''), t.type), t.type]); });
    if (chl || addS.floors > 0) T('types', addS.types); if (chl) return out;
    addS.mezz.forEach((m, i) => T('mezz.' + i + '.types', m.types)); T('ground', addS.ground);
    const pk = (path, v) => out.push([path, oddRent(v, usualRent('موقف', ''), 'موقف'), 'موقف']); addS.basements.forEach((b, i) => { if (b.type !== 'park') T('basements.' + i + '.types', b.types); else if (b.pk === 'rent') pk('basements.' + i + '.rent', b.rent); });
    if (addS.roof === 'annex') T('roofTypes', addS.roofTypes); if (addS.outPk === 'rent') pk('outRent', addS.outRent); return out; };
  const cur = addS.bldCur, many = PTYPES[addS.ptype].blds && !addS.bldSame;
  for (const i of many ? addS.blds.map((_, i) => i) : [cur]) {
    if (many) bldPick(i); const x = walk().find(x => x[1] && !addKept.has(i + x[0] + x[1].t)); if (!x) continue;
    if (i !== cur) render();
    need('[data-bind="' + x[0] + '"]', x[1].t, () => { addKept.set(i + x[0] + x[1].t, { m: x[1], ty: x[2] }); createProp(); }); return true;
  }
  if (many) bldPick(cur); return false;
}
function createProp(dup) {
  const err = m => pgErr('addErr', m);
  if (!addS.name.trim()) return need('#add_name', 'اكتب اسم العقار');
  if (addS.ptype === 'chalet' ? addS.per < 1 : addS.floors > 0 && addS.per < 1) return need('[data-bind="types.0.n"]', addS.ptype === 'chalet' ? 'اكتب عدد الشاليهات' : 'اكتب عدد الوحدات في كل دور');
  { const ti = addS.types.findIndex(t => !t.type); if (ti >= 0) return need('[data-bind="types.' + ti + '.type"]', 'اختر نوع الوحدة'); }
  { const ne = addNumErr(); if (ne) return err(ne); }
  const pt = PTYPES[addS.ptype], pid = uid(), cmp = !!pt.blds;
  if (cmp) { const nm = addS.blds.map(b => String(b.name || '').trim()); const e0 = nm.findIndex(x => !x), d = nm.findIndex((x, i) => nm.indexOf(x) !== i); if (e0 >= 0) return need('[data-bind="blds.' + e0 + '.name"]', 'اكتب اسم العمارة'); if (d >= 0) return need('[data-bind="blds.' + d + '.name"]', 'اسم العمارة ' + nm[d] + ' مكرر'); }
  const plans = planAll(); { const be = plans.find(b => b.err); if (be) return err(bldTitle(be.name) + ': ' + be.err); }
  if (plans.some(b => !b.F.some(r => r[1].length))) return need('#add_floors', cmp ? 'اكتب عدد الأدوار والوحدات لكل عمارة' : 'اكتب عدد الأدوار والوحدات');
  if (plans.reduce((a, b) => a + b.F.reduce((x, r) => x + r[1].length, 0), 0) > 3000) return err('عدد الوحدات كبير جداً');
  // المشابه يُعرض قبل الإنشاء. والاسم المطابق حرفياً لا يُنشأ به عقاران: السندات والتقارير تُقرأ بالاسم
  if (!dup && addOdd()) return;
  if (!dup) { if (dupWait) return; dupWait = true; const same = L('props').some(p => p.name === addS.name.trim());
    dupGate('props', { ...addS, name: addS.name.trim() }, null, { noNew: same ? 'الاسم مستعمل حرفياً، فغيّر الاسم أولاً' : '' }).then(r => { if (!r) return; if (r.use) { go('p-' + r.use); toast('لم تُنشأ نسخة ثانية. هذا العقار الموجود', 'info'); } else createProp(r); }).finally(() => { dupWait = false; }); return; }
  const blds = cmp ? plans.map(b => ({ id: uid(), name: String(b.name).trim() })) : null, shared = [], us = []; let extra = 0;
  plans.forEach((b, bi) => {
    const bx = cmp ? { bld: blds[bi].id } : {};
    const bu = b.F.flatMap(r => r[1]).map(({ alt, ...u }) => ({ id: uid(), propId: pid, ...bx, ...u, rent: u.rent === '' || u.rent == null ? '' : +u.rent }));
    // ربط المواقف المخصصة بالوحدات المتكررة بالترتيب (داخل كل عمارة)
    const homes = bu.filter(u => /^\d+$/.test(u.floor)).sort((a, b) => +a.floor - +b.floor || String(a.no).localeCompare(String(b.no), 'ar', { numeric: true }));
    bu.filter(u => u.pk === 'assigned').forEach((u, i) => { if (homes[i]) u.link = homes[i].id; else { u.pk = 'rent'; extra++; } });
    b.shared.forEach(x => shared.push({ ...x, ...bx })); us.push(...bu); });
  const info = {}; ['ptype', 'gov', 'area', 'block', 'street', 'avenue', 'plot', 'paci'].forEach(k => info[k] = addS[k]);
  const nc = { ...NUM0, ...addS.num, start: Math.max(0, Math.floor(+addS.num.start || 1)), pre: String(addS.num.pre || '').trim().slice(0, 6) };
  S.props[pid] = { ...info, id: pid, name: addS.name.trim(), cat: pt.t, sharedParking: shared, num: nc, ...(cmp ? { blds } : {}), ...dup };
  // القرار يُكتب على أول وحدة من النوع بهذا الإيجار، ومعه عددها
  addKept.forEach(({ m, ty }) => { const h = us.filter(u => u.type === ty && num(u.rent) === num(m.a)); if (h.length) h[0].oddOk = [...(h[0].oddOk || []), { ...oddE('rent', m), ...(h.length > 1 ? { n: h.length } : {}) }]; });
  us.forEach(u => S.units[u.id] = u); C = null; { const was = structuredClone(addS); SV.form = { open: () => { Object.assign(addS, was); if (location.hash === '#add') render(); else go('add'); } }; } persist();
  Object.assign(addS, { name: '', block: '', street: '', avenue: '', plot: '', paci: '', outRent: '' }); detOpen.clear(); addKept = new Map();
  if (cmp) Object.assign(addS, { blds: [], bldSame: true, bldCur: 0 });
  toast('تم إنشاء ' + (cmp ? 'المجمع ' : 'العقار ') + S.props[pid].name + ': ' + (cmp ? blds.length + ' عمارات و' : '') + us.length + ' وحدة' + (extra ? '، و' + extra + ' موقف زائد عن الوحدات صار للإيجار' : '')); go('p-' + pid);
}

/* ---------- صفحة العقار ---------- */
const TABS = [['floors', 'الأدوار والوحدات'], ['leases', 'العقود'], ['maint', 'الصيانة'], ['docs', 'المستندات'], ['acc', 'الحسابات'], ['info', 'بيانات العقار']];
function vProp() {
  const p = S.props[propSel];
  if (p && p.void) return emptyBox('العقار مؤرشف: ' + p.void.reason, '<a class="btn" href="#home">الرئيسية</a>');
  if (!p) return emptyBox('هذا العقار غير موجود.', '<a class="btn" href="#home">الرئيسية</a>');
  const s = propStats(p); if ((p.got || {}).files) xfFiles(p.id);
  const mv = isMv(p.id), T = { hand: tabHand, docs: tabDocs, floors: tabFloors, cal: tabCal, leases: tabLeases, maint: tabMaint, acc: tabAcc, info: tabInfo };
  const hasCal = !mv && propUnits(p.id).some(bkUnit), HT = ['hand', 'التسليم'], TT = mv ? [HT, ...TABS.filter(t => ['leases', 'docs', 'acc', 'info'].includes(t[0]))] : p.moved ? [...TABS, HT] : hasCal ? [TABS[0], ['cal', 'التقويم والحجوزات'], ...TABS.slice(1)] : TABS; if (!TT.some(t => t[0] === pTab)) pTab = TT[0][0];
  return `<div class="bar"><div><h1>${esc(p.name)}</h1><div class="mute">${esc([ptype(p).t, addrLine(p), flTxt(p, s), s.n + ' وحدة', p.moved ? (mv ? 'منقول منذ ' : 'يُسلَّم في ') + dmy(p.moved.date) : ''].filter(Boolean).join(' · '))}</div></div>
</div>
  <div class="tabs pg-tabs" role="tablist">${TT.map(([k, t]) => `<button role="tab" aria-selected="${pTab === k}" class="${pTab === k ? 'on' : ''}" data-act="tab" data-id="${k}">${t}</button>`).join('')}</div>
  ${(T[pTab] || tabFloors)(p, s)}`;
}
function ucard(u, s) {
  // الشقة الأم المقسمة: مربع ملون لكل وحدة فرعية بحالتها
  const subs = u.split ? subUnits(u).sort((a, b) => String(a.no).localeCompare(String(b.no), 'ar', { numeric: true })).map(x => [x, uStatus(x)]) : null;
  // الإيجار على البطاقة شهري دائماً للمقارنة (العقد السنوي بما يعادله شهرياً)، والشاليه الشاغر بسعر يومه
  const chl = u.type === 'شاليه', nb = chl && !s.l ? L('leases').filter(x => x.unitId === u.id && isBk(x) && !bkOff(x) && x.start > today()).sort((a, b) => a.start.localeCompare(b.start))[0] : null;
  const r = s.l ? (isBk(s.l) ? '' : mRent(s.l)) : s.via || u.split ? '' : (indep(u) ? (chl && num(u.pwd) ? u.pwd : u.rent) : ''), rS = !s.l && chl && num(u.pwd) ? '/يوم' : '';
  const who = s.l ? ten(s.l.tenantId)?.name || '' : s.via ? ten(s.via.tenantId)?.name || '' : u.svc ? (u.type || '') : u.pk === 'assigned' ? 'ضمن عقد الوحدة' : subs ? 'مقسمة إلى ' + subs.length : nb ? 'القادم ' + dmy(nb.start).slice(0, 5) : (s.k === 'vac' ? 'متاحة للتأجير' : '');
  const dim = uFilter !== 'all' && uFilter !== s.k && !(subs && subs.some(x => x[1].k === uFilter)) ? ' dim' : '';
  const sq = subs ? `<span class="subsq" aria-hidden="true">${subs.map(([x, s2]) => `<i style="background:var(--${s2.k})" title="${esc(x.no + ' · ' + s2.t)}"></i>`).join('')}</span>` : '';
  return `<button class="ucard c-${s.k}${dim}${subs ? ' split' : ''}" data-act="unit" data-id="${esc(u.id)}" aria-label="الوحدة ${esc(u.no)}"><span class="top"><span class="no">${esc(u.no)}</span><span class="rent">${r ? kd0(r) + ' ' + CUR + rS : ''}</span></span>${s.a > EPS && (s.k === 'late' || s.k === 'dsp' || s.k === 'held') ? `<span class="st c-${s.k}"><i></i>${esc(s.t)}<span class="ua"> ${kd0(s.a)}</span></span>` : st(s.k, subs && !s.l ? 'مقسمة' : s.t)}${sq}<span class="who">${esc(who)}</span></button>`;
}
// تعديل أسماء عمارات مجمع موجود
function bldNames(pid) {
  const p = S.props[pid]; if (!isCmp(p)) return; const v0 = {}; p.blds.forEach((b, i) => v0['b' + i] = b.name);
  openForm({ title: 'أسماء العمارات في ' + p.name, values: v0, saveText: 'حفظ', fields: [...p.blds.map((b, i) => ({ k: 'b' + i, label: 'العمارة ' + (i + 1), req: 1 })), { k: '_n', type: 'sep', label: 'تظهر «عمارة A». اكتب اسماً آخر إن أردت، مثل «برج الياسمين».' }],
    onSave: v => { const nm = p.blds.map((b, i) => String(v['b' + i] || '').trim().slice(0, 20)); if (nm.some(x => !x)) return bad('b' + nm.findIndex(x => !x), 'اكتب اسم العمارة'); const d = nm.findIndex((x, i) => nm.indexOf(x) !== i); if (d >= 0) return bad('b' + d, 'اسم العمارة ' + nm[d] + ' مكرر');
      save('props', { ...p, blds: p.blds.map((b, i) => ({ ...b, name: nm[i] })) }); toast('تم حفظ أسماء العمارات في ' + p.name); } });
}
// إضافة عمارة لمجمع موجود: أدوار متكررة بعدد وحدات، بطريقة ترقيم المجمع
function bldAdd(pid) {
  const p = S.props[pid]; if (!isCmp(p)) return; const allN = /^\d+$/.test(p.blds[p.blds.length - 1].name), nx = bldAuto(p.blds.length, allN ? 'num' : 'abc');
  openForm({ title: 'إضافة عمارة إلى ' + p.name, values: { name: nx, floors: 4, per: 4, type: defUType(p) }, saveText: 'إنشاء العمارة', fields: [
    { k: 'name', label: 'اسم العمارة', req: 1 }, { k: 'floors', label: 'الأدوار المتكررة', type: 'number', req: 1 }, { k: 'per', label: 'الوحدات في كل دور', type: 'number', req: 1 }, { k: 'type', label: 'نوع الوحدات', type: 'select', opts: UTYPES }, { k: 'rent', label: 'الإيجار المعتاد (' + CUR + ')', type: 'number' },
    { k: '_n', type: 'sep', label: 'الأرضي والسراديب والسطح تُضاف بعدها من «إضافة دور».' }],
    onSave: v => { const name = String(v.name || '').trim().slice(0, 20); if (p.blds.some(b => b.name === name)) return bad('name', 'يوجد عمارة بنفس الاسم'); const fl = Math.floor(num(v.floors)), per = Math.floor(num(v.per));
      if (fl < 1 || fl > 80 || per < 1 || per > 60) return fl < 1 || fl > 80 ? bad('floors', 'الأدوار من 1 إلى 80') : bad('per', 'الوحدات من 1 إلى 60'); const c = numCfg(p), e = numErr(c, fl, per, fl * per); if (e) return bad('per', e);
      const b = { id: uid(), name }, us = []; for (let f = 1; f <= fl; f++) for (let j = 1; j <= per; j++) us.push({ id: uid(), propId: pid, bld: b.id, no: unitNo(c, f, j, (f - 1) * per + j, per), type: v.type, floor: String(f), rent: v.rent || '' });
      S.props[pid] = { ...p, blds: [...p.blds, b] }; bldSel[pid] = b.id; saveMany('units', us); toast('تمت إضافة ' + bldTitle(name) + ' و' + us.length + ' وحدة'); } });
}
// بطاقات العمارات أعلى صفحة المجمع: الإشغال والحالات لكل عمارة، والضغط يعرض أدوارها
function bldStrip(p, bd, ssAll) {
  const card = (id, name, us) => { const ind = us.filter(indep), c = k => ind.filter(u => ssAll.get(u.id).k === k).length, rt = ind.filter(u => ssAll.get(u.id).l).length, occ = ind.length ? Math.round(rt / ind.length * 100) : 0;
    const segs = [['ok', c('ok')], ['late', c('late')], ['vac', c('vac')], ['mnt', c('mnt')], ['dsp', c('dsp')], ['held', c('held')]];
    return `<button class="bcard${bd === id ? ' on' : ''}" data-act="bldSel" data-id="${esc(p.id)}" data-b="${esc(id)}" aria-pressed="${bd === id}"><span class="bt"><b>${esc(name)}</b><small>${ind.length} وحدة · إشغال <bdi dir="ltr">${occ}%</bdi></small></span>
      <span class="sbar">${segs.map(([k, v]) => `<span style="width:${ind.length ? v / ind.length * 100 : 0}%;background:var(--${k})"></span>`).join('')}</span>
      <span class="bs">${segs.filter(([k, v]) => v || k === 'ok' || k === 'vac').map(([k, v]) => `<span class="c-${k}"><i></i><b>${v}</b></span>`).join('')}</span></button>`; };
  const all = propUnits(p.id);
  return `<div class="bcards" role="group" aria-label="العمارات">${fEdit ? '' : card('', 'كل العمارات', all)}${p.blds.map(b => card(b.id, bldTitle(b.name), all.filter(u => u.bld === b.id))).join('')}</div>`;
}
function tabFloors(p, s) {
  const cmp = isCmp(p); if (cmp && fEdit && !curBld(p.id)) bldSel[p.id] = p.blds[0].id;
  const bd = cmp ? curBld(p.id) : '', puAll = propUnits(p.id), ssAll = new Map(puAll.map(u => [u.id, uStatus(u)]));
  const pu = (bd ? puAll.filter(u => u.bld === bd) : puAll).filter(u => !u.retired), ss = ssAll;
  // الوحدات الفرعية تظهر داخل بطاقة أمها في عرض البطاقات، وكصفوف في الجدول
  const inPar = u => !!(u.parentId && S.units[u.parentId] && S.units[u.parentId].split), occ1 = u => !!(ss.get(u.id).l || ss.get(u.id).via), cnt = us => { const ind = us.flatMap(u => u.split ? subUnits(u) : [u]).filter(indep); return [ind.length, ind.filter(occ1).length]; };
  if (bd) { const ind = pu.filter(indep), c = k => ind.filter(u => ss.get(u.id).k === k).length; s = { ...s, n: ind.length, ok: c('ok'), late: c('late'), vac: c('vac'), mnt: c('mnt'), dsp: c('dsp'), held: c('held') }; }
  const bName = id => bldTitle((p.blds || []).find(b => b.id === id)?.name);
  const g = {}; pu.filter(u => isInfo() ? !inPar(u) : true).forEach(u => { const k = String(u.floor ?? ''); (g[k] = g[k] || []).push(u); });
  const fl = Object.keys(g).sort((a, b) => floorRank(b) - floorRank(a));
  // عرض الصف = عدد وحدات الدور المعتاد (الأكثر تكراراً)، والدور الأكبر ينقسم على صفوف بنفس العرض
  const freq = {}; (fl.some(f => /^\d+$/.test(f)) ? fl.filter(f => /^\d+$/.test(f)) : fl).forEach(f => { const n = g[f].length; freq[n] = (freq[n] || 0) + 1; });
  const per = +Object.keys(freq).sort((a, b) => freq[b] - freq[a] || b - a)[0] || 1, perM = per <= 4 ? per : [4, 3, 2].find(d => per % d === 0 && per / d <= 4) || 3;
  const F = [['all', 'الكل', 'ink', s.n], ['ok', 'مؤجرة', 'ok', s.ok], ['late', 'متأخرة', 'late', s.late], ['vac', 'شاغرة', 'vac', s.vac], ['mnt', 'صيانة', 'mnt', s.mnt], ...(s.dsp ? [['dsp', 'نزاع', 'dsp', s.dsp]] : []), ...(s.held ? [['held', HELD_S, 'held', s.held]] : [])];
  if (flSel && !g[flSel]) flSel = '';
  const flPick = fl.length > 1 ? `<select id="flPick" class="fbtn fl-pick${flSel ? ' on' : ''}" aria-label="الدور"><option value="">الدور: الكل</option>${fl.map(f => `<option value="${esc(f)}"${flSel === f ? ' selected' : ''}>${esc(floorName(f))}</option>`).join('')}</select>` : '';
  const filters = `<div class="filters" role="group" aria-label="تصفية">${F.map(([k, t, c, n]) => `<button class="fbtn c-${c}${uFilter === k ? ' on' : ''}" data-act="uf" data-id="${k}">${st(c, t)} <span class="fn">${n}</span></button>`).join('')}</div>`;
  const tools = `<div class="acts foot-acts">${fEdit ? `<button class="btn alt" data-act="addFloor" data-id="${esc(p.id)}">إضافة دور</button><button class="btn alt" data-act="addUnit" data-id="${esc(p.id)}">إضافة وحدة</button><button class="btn alt" data-act="copyFloor" data-id="${esc(p.id)}">نسخ دور</button><button class="btn alt" data-act="renum" data-id="${esc(p.id)}">طريقة الترقيم</button>${cmp ? `<button class="btn alt" data-act="bldNames" data-id="${esc(p.id)}">أسماء العمارات</button><button class="btn alt" data-act="bldAdd" data-id="${esc(p.id)}">إضافة عمارة</button>` : ''}` : ''}<button class="btn ${fEdit ? '' : 'alt'}" data-act="fEdit">${fEdit ? 'إنهاء الإعدادات' : 'إعدادات الأدوار والوحدات'}</button></div>`;
  const shared = (p.sharedParking || []).filter(x => x.n > 0 && (!bd || !x.bld || x.bld === bd)), shOf = f => shared.filter(x => String(x.loc) === String(f)).reduce((a, x) => a + num(x.n), 0);
  const note = (fEdit ? '<p class="note">وضع الإعدادات' + (bd ? ' لـ' + esc(bName(bd)) : '') + ': من أزرار كل دور تعدّل وحداته دفعة واحدة أو تضيف وحدة، ومن «نسخ دور» في الشريط السفلي تنسخ دوراً لأدوار أخرى، ومن تفاصيل الوحدة تدمجها أو تحذفها.</p>' : '');
  const strip = cmp ? bldStrip(p, bd, ssAll) : '';
  if (!fl.length) return `${strip}<div class="bar fbar">${filters}<div class="frow2">${tools}</div></div>${emptyBox('لا توجد وحدات بعد. أضف دوراً وحدد عدد وحداته.')}`;
  const sortU = a => a.sort((x, y) => String(x.no).localeCompare(String(y.no), 'ar', { numeric: true }));
  let body;
  if (isInfo()) {
    const flv = flSel ? [flSel] : fl;
    // فلتر الحالة (0.9.3): تظهر الوحدات المطابقة وحدها، والدور الذي ليس فيه وحدة مطابقة يختفي
    const fOn = uFilter !== 'all', fT = fOn ? (F.find(x => x[0] === uFilter) || [])[1] || '' : '';
    const okU = u => ss.get(u.id).k === uFilter || !!(u.split && subUnits(u).some(x => uStatus(x).k === uFilter));
    const pick = us0 => fOn ? us0.filter(okU) : us0;
    const flLbl = (all, us, ni, occ) => fOn ? us.length + ' ' + esc(fT) + ' من ' + all.length : ni ? occ + ' من ' + ni + ' مؤجرة' : all.length + ' ' + esc(all[0].type || 'وحدة');
    // المجمع بكل العمارات: عنوان لكل عمارة ثم أدوارها
    const sec = (bid, f, us0) => { const all = sortU(us0.slice()), us = pick(all), [ni, occ] = cnt(all); if (!us.length) return '';
      return `<section class="floor${flCls(f)}"><div class="fl"><b>${esc(floorName(f))}</b><small>${flLbl(all, us, ni, occ)}</small></div><div class="ucards" style="--per:${per};--perm:${perM}">${us.map(u => ucard(u, ss.get(u.id))).join('')}</div></section>`; };
    if (cmp && !bd) body = `<div class="floors">${p.blds.map(b => { const bu = pu.filter(u => u.bld === b.id), gb = {}; bu.filter(u => !inPar(u)).forEach(u => { const k = String(u.floor ?? ''); (gb[k] = gb[k] || []).push(u); });
      const fs = flv.filter(f => gb[f] && pick(gb[f]).length); return fs.length ? `<h2 class="bld-h">${esc(bldTitle(b.name))}<small>${bu.filter(indep).length} وحدة</small></h2>${fs.map(f => sec(b.id, f, gb[f])).join('')}` : ''; }).join('')}</div>`;
    else body = `<div class="floors">${flv.map(f => { const all = sortU(g[f]), us = pick(all), [ni, occ] = cnt(all); if (!us.length) return '';
      return `<section class="floor${flCls(f)}"><div class="fl"><b>${esc(floorName(f))}</b><small>${flLbl(all, us, ni, occ)}</small>${shOf(f) ? `<small class="fl-sh">${shOf(f)} موقف مشترك بأسبقية الوصول</small>` : ''}${fEdit ? `<span class="fl-acts"><button class="btn sm alt" data-act="editFloor" data-id="${esc(p.id)}" data-floor="${esc(f)}" title="تعديل الدور" aria-label="تعديل الدور">${svg(ICON.pen)}</button><button class="btn sm alt" data-act="addUnitFloor" data-id="${esc(p.id)}" data-floor="${esc(f)}" title="إضافة وحدة لهذا الدور" aria-label="إضافة وحدة لهذا الدور">${svg(ICON.plus)}</button></span>` : ''}</div>
      <div class="ucards" style="--per:${per};--perm:${perM}">${us.map(u => ucard(u, ss.get(u.id))).join('')}</div></section>`; }).join('')}${flSel || fOn ? '' : shared.filter(x => !g[String(x.loc)]).map(x => `<section class="floor${flCls(x.loc)}"><div class="fl"><b>${esc(floorName(x.loc))}</b><small class="fl-sh">${x.n} موقف مشترك بأسبقية الوصول</small></div></section>`).join('')}</div>`;
    if (fOn && !body.includes('<section')) body = emptyBox('لا توجد وحدات بحالة «' + fT + '»' + (flSel ? ' في ' + floorName(flSel) : '') + '.');
  } else {
    const bi = cmp ? new Map(p.blds.map((b, i) => [b.id, i])) : null;
    const rows = (flSel ? [flSel] : fl).flatMap(f => sortU(g[f])).sort((a, b) => cmp ? (bi.get(a.bld) ?? 99) - (bi.get(b.bld) ?? 99) : 0).filter(u => uFilter === 'all' || ss.get(u.id).k === uFilter).map(u => { const s2 = ss.get(u.id), l = s2.l;
      return `<tr class="click" data-act="unit" data-id="${esc(u.id)}"><td><b>${esc(u.no)}</b></td>${cmp ? `<td>${esc(bName(u.bld))}</td>` : ''}<td>${esc(floorName(u.floor))}</td><td>${esc(u.type || '')}</td><td>${st(s2.k, s2.t)}</td><td>${l ? esc(ten(l.tenantId)?.name) : s2.via ? esc(ten(s2.via.tenantId)?.name) : '<span class="mute">-</span>'}</td><td class="n">${l ? kd(rentNow(l)) : (u.rent && !u.split && !s2.via ? kd(u.rent) : '')}</td><td class="n">${s2.a ? st('late', kd(s2.a)) : ''}</td><td class="n">${l ? esc(l.end ? dmy(l.end) : 'مفتوح') : ''}</td></tr>`; });
    body = pagedBox(['الوحدة', ...(cmp ? ['العمارة'] : []), 'الدور', 'النوع', 'الحالة', 'المستأجر', 'الإيجار', 'المتأخر', 'نهاية العقد'], rows, x => x, [p.id, flSel, uFilter].join('|'));
  }
  return `${strip}<div class="bar fbar">${filters}<div class="frow2">${flPick}${tools}</div></div>${note}${body}`;
}
/* ---------- تقويم الحجوزات (0.13.0): صفوف الوحدات وأعمدة أيام الشهر، وعلى الجوال شهر لوحدة واحدة ---------- */
let calM = '', calU = '';
const BKST = [['info', 'مؤكد'], ['vac', 'مقيم وعليه باقٍ'], ['ok', 'مدفوع'], ['late', 'متأخر']];
function tabCal(p) {
  const t = today(); if (!calM) calM = monthKey(t);
  const [y, m] = calM.split('-').map(Number), N = new Date(y, m, 0).getDate(), ms = calM + '-01', me = calM + '-' + p2(N), we = bkCfg(p).we;
  const us = propUnits(p.id).filter(canBookU).sort((a, b) => String(a.no).localeCompare(String(b.no), 'ar', { numeric: true }));
  if (!us.some(u => u.id === calU)) calU = (us[0] || {}).id || '';
  const bks = L('leases').filter(l => isBk(l) && !bkOff(l) && l.start <= me && l.end >= ms && us.some(u => u.id === l.unitId));
  const dayOf = d => +d.slice(8, 10), wd = d => pd(calM + '-' + p2(d)).getDay();
  const head = `<div class="cal-row cal-h" style="--n:${N}"><span class="cal-u"></span>${Array.from({ length: N }, (_, i) => `<span class="cal-d${we.includes(wd(i + 1)) ? ' we' : ''}${calM + '-' + p2(i + 1) === t ? ' td' : ''}" style="grid-column:${i + 2}"><b>${i + 1}</b><small>${DAYN[wd(i + 1)].replace(/^ال/, '').slice(0, 2)}</small></span>`).join('')}</div>`;
  const rows = us.map(u => { const ub = bks.filter(l => l.unitId === u.id);
    const cells = Array.from({ length: N }, (_, i) => { const d = calM + '-' + p2(i + 1); return `<button type="button" class="cal-c${we.includes(wd(i + 1)) ? ' we' : ''}" style="grid-column:${i + 2}" data-act="calDay" data-id="${esc(u.id)}" data-d="${d}" ${d < t ? 'disabled' : ''} aria-label="${esc(u.no + ' ' + dmy(d))}"></button>`; }).join('');
    const bars = ub.map(l => { const a = l.start < ms ? 1 : dayOf(l.start), b = l.end > me ? N : dayOf(l.end), [k] = bkState(l), nm = ten(l.tenantId)?.name || '';
      return `<button type="button" class="cal-b c-${k}" style="grid-column:${a + 1} / ${b + 2}" data-act="bk" data-id="${esc(l.id)}" title="${esc(nm + ' · ' + dmy(l.start) + ' إلى ' + dmy(bkOut(l)))}">${esc(b - a >= 1 ? nm.split(' ')[0] : '')}</button>`; }).join('');
    return `<div class="cal-row" style="--n:${N}"><span class="cal-u" title="${esc(unitLabel(u))}"><b>${esc(u.no)}</b></span>${cells}${bars}</div>`; }).join('');
  // الجوال: شهر لوحدة واحدة، الأسبوع يبدأ الأحد
  const off = pd(ms).getDay(), U1 = calU, mb = bks.filter(l => l.unitId === U1);
  const mcells = Array.from({ length: off }, () => '<span></span>').join('') + Array.from({ length: N }, (_, i) => { const d = calM + '-' + p2(i + 1), l = mb.find(x => x.start <= d && x.end >= d), k = l ? bkState(l)[0] : '';
    return l ? `<button type="button" class="cm-d c-${k}${d === t ? ' td' : ''}${d === l.start ? ' s' : ''}" data-act="bk" data-id="${esc(l.id)}"><b>${i + 1}</b><small>${esc(d === l.start ? (ten(l.tenantId)?.name || '').split(' ')[0] : '')}</small></button>`
      : `<button type="button" class="cm-d${we.includes(wd(i + 1)) ? ' we' : ''}${d === t ? ' td' : ''}" data-act="calDay" data-id="${esc(U1)}" data-d="${d}" ${d < t ? 'disabled' : ''}><b>${i + 1}</b></button>`; }).join('');
  const occ = s0 => { const n = bks.reduce((a, l) => a + nights(l.start < ms ? ms : l.start, addD(l.end > me ? me : l.end, 1)), 0); return us.length ? Math.round(n / (us.length * N) * 100) : 0; };
  const inc = sum(L('txns').filter(x => x.kind === 'in' && (x.cat === 'عربون حجز' || x.cat === 'باقي الحجز') && x.propId === p.id && monthKey(x.date) === calM), x => x.amount);
  const list = L('leases').filter(l => isBk(l) && us.some(u => u.id === l.unitId) && ((l.start <= me && l.end >= ms) || (!bkOff(l) && l.start > me && monthKey(calM) === monthKey(t))));
  return `<div class="bar"><span></span><div class="acts foot-acts"><button class="btn" data-act="newBk" data-id="${esc(calU)}">+ حجز جديد</button></div></div>
  <div class="cal-nav"><button type="button" class="btn alt" data-act="calNav" data-id="1" aria-label="الشهر السابق">→</button><b>${esc(monthName(calM))}</b><button type="button" class="btn alt" data-act="calNav" data-id="-1" aria-label="الشهر التالي">←</button>
  <span class="cal-k"><span class="st c-info"><i></i>إشغال الشهر <bdi dir="ltr">${occ()}%</bdi></span>${st('ok', 'دخل الحجوزات ' + kd0(inc) + ' ' + CUR)}</span></div>
  ${us.length ? `<section class="card cal-wide"><div class="cal-scroll">${head}${rows}</div></section>
  <section class="card cal-mob"><select id="calU" aria-label="الوحدة">${opts(us.map(u => ({ v: u.id, t: (u.type || '') + ' ' + u.no })), U1)}</select><div class="cm-h">${DAYN.map(d => `<span>${d.replace(/^ال/, '')}</span>`).join('')}</div><div class="cm-g">${mcells}</div></section>
  <div class="cal-leg">${BKST.map(([k, tt]) => st(k, tt)).join('')}<span class="mute">اضغط يوماً فارغاً لحجز جديد، أو حجزاً لفتحه.</span></div>` : emptyBox('لا توجد وحدات تُحجز في هذا العقار.')}
  <h2>حجوزات ${esc(monthName(calM))}${monthKey(calM) === monthKey(t) ? ' والقادمة' : ''}</h2>${bkTable(list)}`;
}
function leasesTable(ls, sig, some) {
  ls = ls.slice().sort((a, b) => b.start.localeCompare(a.start));
  return ls.length ? pagedBox(['رقم العقد', 'المستأجر', 'العقار / الوحدة', 'من', 'إلى', 'الإيجار', 'الحالة', ls[0].void ? 'سبب الإلغاء' : 'السداد', ''], ls, l => `<tr class="${l.void ? 'voided' : ''}${opNav('docs') ? ' click' : ''}"${opNav('docs') ? ` data-act="doc" data-id="${esc(leaseDocId(l.id))}"` : ''}><td><bdi>${esc(noS(l) || '-')}</bdi>${l.oldNo ? `<br><small>السابق: <bdi>${esc(l.oldNo)}</bdi></small>` : ''}<br><button type="button" class="dlink" data-act="doc" data-id="${esc(leaseDocId(l.id))}" title="مستند العقد">${docSt(docGet(leaseDocId(l.id)))}</button></td><td><b>${esc(ten(l.tenantId)?.name)}</b></td><td>${esc(unitLabel(unit(l.unitId)))}</td><td class="n">${esc(dmy(l.start))}</td><td class="n">${esc(l.end ? dmy(l.end) : 'مفتوح')}</td><td class="n">${kd(rentNow(l))}${perOf(l) !== 'm' ? ' <small>' + PER[perOf(l)].t + '</small>' : ''}</td><td>${leaseState(l).replace(HELD, HELD_S)}</td><td class="vr">${l.void ? esc([l.void.reason, l.void.by, dmy(String(l.void.at || '').slice(0, 10))].filter(Boolean).join(' · ')) : arrState(arrears(l), lateA(l), freeNow(l), depLate(l), depShort(l))}</td><td>${l.void ? '' : `<div class="acts">${swBtns(l, 'btn sm alt')}${heldEv(l, 'btn sm alt') || `<button class="btn sm alt" data-act="editLease" data-id="${esc(l.id)}">تعديل</button>`}<button class="btn sm alt" data-act="leaseDoc" data-id="${esc(l.id)}">طباعة</button></div>`}</td></tr>`, sig) : some ? noRes() : emptyBox('لا توجد عقود.');
}
// جدول الحجوزات القصيرة: الضيف، الوحدة، الدخول والخروج، الليالي، المبلغ، المتبقي، الحالة
function bkTable(ls, some) {
  ls = ls.slice().sort((a, b) => b.start.localeCompare(a.start));
  return ls.length ? pagedBox(['رقم الحجز', 'الضيف', 'العقار / الوحدة', 'الدخول', 'الخروج', 'الليالي', 'المبلغ', 'المتبقي', 'الحالة', ''], ls, l => { const r = bkOff(l) ? 0 : bkRem(l); return `<tr class="click" data-act="bk" data-id="${esc(l.id)}"><td>${esc(l.no || '-')}</td><td><b>${esc(ten(l.tenantId)?.name)}</b></td><td>${esc(unitLabel(unit(l.unitId)))}</td><td class="n">${esc(dmy(l.start))}</td><td class="n">${esc(dmy(bkOut(l)))}</td><td class="n">${nights(l.start, bkOut(l))}</td><td class="n">${kd(l.rent)}</td><td class="n">${r > EPS ? kd(r) : ''}</td><td>${st(...bkState(l))}</td><td><div class="acts">${r > EPS ? `<button class="btn sm" data-act="collect" data-id="${esc(l.id)}">تحصيل</button>` : ''}<button class="btn sm alt" data-act="bkDoc" data-id="${esc(l.id)}">تأكيد</button></div></td></tr>`; }, pSel) : some ? noRes() : emptyBox('لا توجد حجوزات.');
}
function tabLeases(p) { const mv = isMv(p.id), ls = L('leases').filter(l => !isBk(l) && unit(l.unitId)?.propId === p.id); return `<div class="bar"><span class="mute">${ls.filter(l => leaseOn(l) && !heldOn(l)).length} عقد ساري من ${ls.length}.${(n => n ? ' ' + n + ' ' + HELD + '.' : '')(ls.filter(l => heldOn(l)).length)}</span>${mv ? '' : '<button class="btn" data-act="addLease">عقد جديد</button>'}</div>${leasesTable(ls, p.id)}`; }
function maintTable(ms, showProp, some, sig = '') {
  ms = ms.slice().sort((a, b) => (a.status === 'done') - (b.status === 'done') || b.date.localeCompare(a.date));
  return ms.length ? pagedBox(['الرقم', 'التاريخ', 'العقار / الوحدة', 'الطلب', 'البند', 'المنفذ', 'التكلفة', ...(isMaint() ? [] : ['على من']), 'الحالة', ''], ms.map(m => `<tr${opAct('editMaint') ? ` class="click" data-act="editMaint" data-id="${esc(m.id)}"` : ''}><td><bdi>${esc(m.no || '-')}</bdi></td><td class="n">${esc(dmy(m.date))}</td><td>${m.unitId ? esc(unitLabel(unit(m.unitId))) : esc((prop(m.propId)?.name || '') + ' / عام')}${isMaint() ? mContact(m.unitId) : ''}</td><td>${esc(m.title)}</td><td>${esc(m.cat)}</td><td>${esc(m.vendor)}</td><td class="n">${m.cost ? kd(m.cost) : ''}</td>${isMaint() ? '' : '<td>' + maintWhoSt(m) + '</td>'}<td>${mst(m)}</td><td><div class="acts">${canCharge(m) ? `<button class="btn sm" data-act="mCharge" data-id="${esc(m.id)}">اعتماد على المستأجر</button>` : ''}<button class="btn sm alt" data-act="editMaint" data-id="${esc(m.id)}">تعديل</button><button class="btn sm del ic" data-act="delMaint" data-id="${esc(m.id)}" title="إلغاء طلب الصيانة ${esc(m.no || '')}" aria-label="إلغاء طلب الصيانة ${esc(m.no || '')}">${svg(ICON.trash)}</button></div></td></tr>`), x => x, sig, null, null) : some ? noRes() : emptyBox('لا توجد طلبات صيانة.');
}
function tabMaint(p) { const ms = L('maint').filter(m => m.propId === p.id); return `<div class="bar"><span class="mute">${ms.filter(m => m.status !== 'done').length} طلب مفتوح. عند إنجاز الطلب بتكلفة يُسجَّل سند صرف تلقائياً، وإن كانت على المستأجر تعتمدها فتُضاف لكشفه.</span><button class="btn" data-act="addMaint" data-id="${esc(p.id)}">طلب صيانة</button></div>${maintTable(ms, false)}`; }
// sig: يُمرَّر من صفحة الحركات فتُعرض صفحات حتى أقدم حركة
function txTable(tx, sig, sums, some) {
  const hd = ['السند', 'التاريخ', 'النوع', 'التصنيف', 'البيان', 'المستأجر / المستفيد', 'العقار / الوحدة', 'الطريقة', 'المبلغ', ''], row = t => `<tr class="click${t.void ? ' voided' : ''}" data-act="editTxn" data-id="${esc(t.id)}" title="${t.void ? esc('ملغى: ' + t.void.reason + ' · ' + t.void.by + ' · ' + whenTxt(t.void.at)) : ''}"><td>${esc(noS(t))}${t.void ? '<br>' + st('late', 'ملغى') : ''}${S.docs['t-' + t.id] && S.docs['t-' + t.id].signed ? '<br>' + st('ok', 'موقّع') : ''}${t.photo ? '<br>' + st('info', 'إيصال يدوي' + (t.manualNo ? ' ' + t.manualNo : '')) : ''}</td><td class="n">${esc(dmy(t.date))}</td><td>${t.kind === 'in' ? st('ok', 'قبض') : st('late', 'صرف')}</td><td>${esc(t.cat)}</td><td>${esc(t.note || '')}</td><td><b>${esc(t.tenantId ? ten(t.tenantId)?.name : (t.payee || ''))}</b></td><td>${t.unitId ? esc(unitLabel(unit(t.unitId))) : esc(prop(t.propId)?.name)}</td><td>${esc(t.method)}</td><td class="n"><b>${kd(t.amount)}</b></td><td><div class="acts"><button class="btn sm alt" data-act="editTxn" data-id="${esc(t.id)}">التفاصيل</button>${t.kind === 'out' && !t.void ? `<button class="btn sm alt" data-act="copyTxn" data-id="${esc(t.id)}">نسخ</button>` : ''}</div></td></tr>`;
  return !tx.length ? some ? noRes() : emptyBox('لا توجد حركات.') : sig === undefined ? tableBox(hd, tx.map(row).join('')) : pagedBox(hd, tx, row, sig, sums && { ...sums, col: hd.indexOf('المبلغ') });
}
/* ---------- إنهاء إدارة العقار ونقلها لجهة أخرى (0.16.0) ----------
 * النقل سجل واحد على العقار (p.moved)، والوحدات والعقود والسندات لا تُلمس، فيرجع كل شيء بالتراجع. */
const mvFind = o => { const t = today(), us = propUnits(o.id).filter(u => indep(u)), ls = L('leases').filter(l => unit(l.unitId)?.propId === o.id); return { us, ls, t }; };
// العقود التي تنتقل: القائمة يوم التسليم أو التي تبدأ بعده، مع رصيدها يومه
function mvData(p, d, m = p.moved || {}) {
  const { us, ls } = mvFind(p), paid = {};
  L('txns').forEach(x => { if (x.leaseId && x.date <= d) { if (x.kind === 'in' && PAYC.includes(x.cat)) paid[x.leaseId] = (paid[x.leaseId] || 0) + num(x.amount); else if (LED.isBack(x)) paid[x.leaseId] = (paid[x.leaseId] || 0) - num(x.amount); } });
  const live = ls.filter(l => mvLive(l, d)).map(l => { const u = unit(l.unitId); return { l, u, t: ten(l.tenantId) || {}, bal: mvBal(l, d, paid[l.id] || 0), dep: swNew(l) ? 0 : num(l.deposit) }; }).sort((a, b) => (isBk(a.l) - isBk(b.l)) || String(bldOf(a.u)?.name || '').localeCompare(String(bldOf(b.u)?.name || ''), 'ar') || String(a.u.no).localeCompare(String(b.u.no), 'ar', { numeric: true }));
  // عقود انتهت قبل التسليم وعليها مبالغ: تبقى للمسلِّم دائماً، وتُذكر في الكشف
  const old = ls.filter(l => !mvLive(l, d)).map(l => ({ l, u: unit(l.unitId), t: ten(l.tenantId) || {}, bal: arrears(l) })).filter(r => r.bal > EPS);
  const on = new Set(live.filter(r => r.l.start <= d).map(r => r.l.unitId)), busy = u => on.has(u.id) || (u.parentId && on.has(u.parentId));
  const due = num(sum(live.filter(r => r.bal > 0), r => r.bal)), pre = num(-sum(live.filter(r => r.bal < 0), r => r.bal));
  return { live, leases: live.filter(r => !isBk(r.l)), bks: live.filter(r => isBk(r.l)), us, vac: us.filter(u => !busy(u)), rented: us.filter(busy).length, due, pre, old, oldDue: num(sum(old, r => r.bal)),
    dep: { us: num(sum(live.filter(r => depAt(r.l) === 'us'), r => r.dep)), other: num(sum(live.filter(r => depAt(r.l) !== 'us'), r => r.dep)) },
    mnt: Object.values(S.maint).filter(x => !x.void && x.propId === p.id && x.status !== 'done'), dsp: propUnits(p.id).filter(inDsp),
    after: L('txns').filter(x => x.propId === p.id && x.date > d).length, m };
}
const mvUL = (p, u) => (bldOf(u) ? bldTitle(bldOf(u).name) + ' / ' : '') + u.no;
// مكان التأمين بعد التسليم كما تراه الجهة المستلمة
const mvDep = (l, m) => depAt(l) === 'us' ? (m.dep === 'new' ? 'سُلّم' : 'لدى المسلِّم') : DEPAT[depAt(l)];
function mvProp(id) {
  const p = S.props[id]; if (!p || p.moved) return;
  if (!isMgr()) { toast('إنهاء إدارة العقار يحتاج صلاحية المدير', 'info'); return; }
  const noOwn = !p.owner || /^\[/.test(p.owner);
  openForm({ title: 'إنهاء إدارة ' + p.name, values: { date: today(), arr: 'old', dep: 'keep', owner: noOwn ? '' : p.owner }, saveText: 'متابعة للمراجعة', fields: [
    { k: 'date', label: 'تاريخ التسليم', type: 'date', req: 1 }, { k: 'to', label: 'الجهة المستلمة', req: 1 }, { k: 'owner', label: 'المالك', req: 1 },
    { k: 'reason', label: 'السبب', type: 'select', opts: ['انتهاء عقد الإدارة', 'طلب المالك', 'بيع العقار', 'اتفاق الطرفين', 'أخرى'] },
    { k: 'arr', label: 'المتأخرات', type: 'select', opts: [{ v: 'old', t: 'نحصّلها نحن' }, { v: 'new', t: 'تحصّلها الجهة المستلمة' }] }, { k: 'dep', label: 'التأمينات', type: 'select', opts: [{ v: 'keep', t: 'باقية لدينا' }, { v: 'new', t: 'سُلّمت للجهة المستلمة' }] },
    { k: 'note', label: 'ملاحظات التسليم (المفاتيح، العدادات، العهدة)', type: 'textarea' }],
    onSave: v => {
      const D = mvData(p, v.date, v), n = (k, t) => k ? k + ' ' + t : 'لا يوجد';
      confirmOp({ op: 'move', rows: [['العقار', p.name], ['المالك', v.owner], ['الجهة المستلمة', v.to], ['تاريخ التسليم', dmy(v.date)], ['الوحدات', D.us.length + ' · مؤجرة ' + D.rented + ' · غير مؤجرة ' + D.vac.length], ['العقود القائمة', String(D.leases.length)],
        ['المتأخرات', D.due ? kdc(D.due) + (v.arr === 'new' ? ' · تنتقل' : ' · تبقى لنا') : 'لا يوجد'], ['متأخرات عقود منتهية', D.oldDue ? kdc(D.oldDue) + ' · تبقى لنا' : ''], ['مدفوع مقدماً', D.pre ? kdc(D.pre) + ' · يُسلَّم' : 'لا يوجد'], ['التأمينات', D.dep.us ? kdc(D.dep.us) + (v.dep === 'new' ? ' · سُلّمت' : ' · باقية لدينا') : 'لا يوجد'],
        ['صيانة مفتوحة', n(D.mnt.length, 'طلب')], ['حجوزات قادمة', n(D.bks.length, 'حجز')], ['نزاعات', n(D.dsp.length, 'وحدة')], ['سندات بعد تاريخ التسليم', D.after ? D.after + ' سند، راجعها قبل التأكيد' : ''],
        ['النتيجة', 'يخرج العقار من القوائم والأرقام من يوم التسليم، ولا يُحذف شيء، ويمكن التراجع']], okText: 'تأكيد التسليم',
        onOk: () => { closeForm(); const { owner, ...m } = v; pTab = 'hand'; save('props', { ...p, owner, moved: { ...m, ...stamp() } }); toast(v.date > today() ? 'سُجّل التسليم، ويخرج العقار من القوائم في ' + dmy(v.date) : 'تم تسليم العقار إلى ' + v.to); } });
      return 'wait';
    } });
}
function mvUndo(id) {
  const p = S.props[id]; if (!p || !p.moved) return;
  if (p.moved.acc) { toast('استلمت ' + p.moved.acc.org + ' العقار، فلا يُتراجع عن التسليم. يرجع إليك برمز نقل من عندهم', 'info'); return; }
  if (!isMgr()) { toast('التراجع عن التسليم يحتاج صلاحية المدير', 'info'); return; }
  if (L('props').some(x => x.id !== id && x.name.trim() === p.name.trim())) { toast('لا يمكن التراجع: يوجد عقار نشط بالاسم نفسه', 'err'); return; }
  confirmOp({ op: 'move', title: 'التراجع عن تسليم العقار', rows: [['العقار', p.name], ['سُلّم إلى', p.moved.to], ['تاريخ التسليم', dmy(p.moved.date)], ['النتيجة', 'يرجع العقار بوحداته وعقوده إلى القوائم، ويُحسب الإيجار كأنه لم يُسلَّم']], okText: 'تأكيد التراجع',
    onOk: () => { if (xfOn()) { delete XF[id]; SB.rpc('transfer_cancel', { p_org: SY.org, p_prop: id }).then(() => {}, () => {}); } const { moved, ...o } = p; save('props', { ...o, movedLog: [...(p.movedLog || []), { ...moved, undo: stamp() }] }); toast('تم التراجع، ورجع العقار إلى قوائمك'); } });
}
/* ---------- النقل المباشر بين منشأتين برمز (0.17.0، ملف القاعدة 017) ----------
 * المسلِّمة تنشئ رمزاً من تبويب «التسليم»، والمستلمة تكتبه من «الإعدادات ← العقارات». النسخ كله في القاعدة دفعة واحدة. */
const XF = {}; // حالة رمز كل عقار منقول: { on, at, d, err }
const xfOn = () => CLOUD && SY.on;
const XF_ERR = { currency: 'عملة الجهة المسلِّمة تختلف عن عملتكم، فلا يُنقل العقار بالرمز. استعملوا ملف Excel للعقار بعد تحويل المبالغ', 'not moved': 'أنهِ إدارة العقار أولاً', 'already accepted': 'استلمت الجهة الأخرى العقار من قبل', stale: 'تغيّرت بيانات العقار من جهاز آخر. أعد المحاولة', 'not found': 'الرمز غير صحيح. راجعه مع الجهة المسلِّمة', expired: 'انتهت مدة الرمز. اطلب رمزاً جديداً', canceled: 'أُلغي هذا الرمز. اطلب رمزاً جديداً', rejected: 'رُفض هذا الرمز من قبل. اطلب رمزاً جديداً', accepted: 'استُعمل هذا الرمز من قبل', 'same org': 'هذا الرمز من منشأتك نفسها. يكتبه مدير الجهة المستلمة', changed: 'غيّرت الجهة المسلِّمة بيانات العقار بعد إنشاء الرمز. اطلب رمزاً جديداً', 'name exists': 'عندك عقار بالاسم نفسه. اكتب اسماً آخر', demo: 'هذا عقار تجريبي، ولا يُستلم إلا في منشأة تجريبية', 'org read only': 'حساب المنشأة للقراءة فقط' };
async function xfRpc(fn, args) {
  let r; try { r = await SB.rpc(fn, { p_org: SY.org, ...args }); } catch (e) { throw new Error('تعذّر الاتصال. حاول مرة أخرى'); }
  if (!r.error) return r.data;
  const m = String(r.error.message || ''), k = (m.match(/xfer: (.+)$/) || [])[1];
  const e = new Error(XF_ERR[k] || (/PGRST202|42883/.test(r.error.code || '') ? 'القاعدة تحتاج تحديثاً: شغّل الملف 017_property_transfer.sql' : /not allowed/.test(m) ? 'هذه العملية لمدير المنشأة فقط' : r.error.code ? 'تعذّر التنفيذ: ' + m : 'تعذّر الاتصال. حاول مرة أخرى')); e.k = k || ''; throw e;
}
const xfCode = c => String(c || '').replace(/(.{4})(?=.)/g, '$1-');
// يُرسل ما لم يُحفظ ويجلب آخر البيانات، حتى تُحسب الأرصدة على ما في القاعدة
async function xfFresh() {
  clearTimeout(SY.t); while (SY.busy) await new Promise(r => setTimeout(r, 200));
  if (await syFlush() !== true || syDiff().length) throw new Error('لم يكتمل حفظ التعديلات. تأكد من الاتصال ثم حاول');
  for (let i = 0; i < 20 && !await syPull(false, true); i++) await new Promise(r => setTimeout(r, 300));
}
async function xfLoad(pid) {
  if (XF[pid] && (XF[pid].on || Date.now() - XF[pid].at < 60000)) return;
  const x = XF[pid] = { ...(XF[pid] || {}), on: true, at: Date.now() }, org = SY.org;
  try { x.d = await xfRpc('transfer_status', { p_prop: pid }); x.err = ''; } catch (e) { x.err = e.message; }
  x.on = false; if (SY.org === org && view === 'prop' && propSel === pid && pTab === 'hand' && !formOpen()) render();
}
// سطر «النقل المباشر» في تبويب التسليم
function xfLine(p) {
  const a = (p.moved || {}).acc; if (a) return st('ok', 'استلمتها ' + a.org + ' في ' + dmy(String(a.at).slice(0, 10)));
  if (!xfOn() || !isMgr()) return ''; xfLoad(p.id); const { d, err } = XF[p.id] || {}; if (err) return esc(err); if (!d) return '';
  return d.status === 'open' ? (d.stale ? st('vac', 'تغيّرت البيانات بعد الرمز. أنشئ رمزاً جديداً') : st('info', 'رمز ينتظر الاستلام حتى ' + dmy(String(d.expires).slice(0, 10)))) : d.status === 'rejected' ? st('late', 'رفضته الجهة المستلمة') : d.status === 'expired' ? st('ink', 'انتهت مدة الرمز') : '';
}
function xfShow(p, d) {
  openDrawer(`<div class="dh c-info"><div><div style="font-size:var(--fs-label)">رمز نقل ${esc(p.name)}</div><big dir="ltr" class="xf-code">${esc(xfCode(d.code))}</big><b>صالح حتى ${esc(dmy(String(d.expires).slice(0, 10)))}، ولمرة واحدة</b></div><button class="x" data-act="closeD" aria-label="إغلاق">×</button></div>
  <div class="db"><p style="margin:0">أرسل الرمز إلى مدير الجهة المستلمة وحده. يكتبه في نظامه من «الإعدادات ← العقارات ← استلام عقار برمز»، فيرى ملخصاً ثم يقبل أو يرفض.</p><p style="margin:0">إن عدّلت العقار أو عقوده بعد الآن فأنشئ رمزاً جديداً.</p>
  <div class="dacts"><button class="btn" data-act="xfCopy" data-id="${esc(p.id)}">نسخ الرمز</button><button class="btn alt" data-act="xfCancel" data-id="${esc(p.id)}">إلغاء الرمز</button></div></div>`);
}
async function xfNew(pid) {
  if (!isMgr()) { toast('رمز النقل يحتاج صلاحية المدير', 'info'); return; }
  if (!xfOn()) { toast('النقل المباشر يعمل مع قاعدة البيانات فقط', 'info'); return; }
  const p0 = S.props[pid]; if (!p0 || !p0.moved || p0.moved.acc) return;
  let cur; try { cur = await xfRpc('transfer_status', { p_prop: pid }); } catch (e) { toast(e.message, 'err'); return; }
  XF[pid] = { d: cur, at: Date.now() };
  if (cur && cur.status === 'open' && !cur.stale && new Date(cur.expires) > new Date()) { xfShow(p0, cur); return; }
  confirmOp({ op: 'move', title: 'إنشاء رمز نقل مباشر', rows: [['العقار', p0.name], ['الجهة المستلمة', p0.moved.to], ['ما ينتقل', 'العقار ووحداته، والمستأجرون وبياناتهم، والعقود والحجوزات القائمة بأرصدتها، والصيانة المفتوحة، والعقود الموقّعة'], ['ما لا ينتقل', 'السندات والمصروفات والملاحظات الداخلية'], ['مدة الرمز', '7 أيام، ولمرة واحدة']], okText: 'إنشاء الرمز',
    onOk: async () => {
      toast('جارٍ إنشاء الرمز…', 'info');
      try {
        let d; for (let i = 0; ; i++) {
          await xfFresh(); const p = S.props[pid], bal = {}; if (!p.moved || p.moved.acc) throw new Error(XF_ERR[p.moved ? 'already accepted' : 'not moved']);
          mvData(p, p.moved.date).live.forEach(r => bal[r.l.id] = r.bal);
          try { d = await xfRpc('transfer_create', { p_prop: pid, p_bal: bal, p_seen: SY.hw }); break; } catch (e) { if (e.k !== 'stale' || i) throw e; }
        }
        XF[pid] = { d, at: Date.now() }; render(); xfShow(S.props[pid], d);
      } catch (e) { toast(e.message, 'err'); }
    } });
}
function xfCancel(pid) {
  confirmOp({ op: 'move', title: 'إلغاء رمز النقل', rows: [['العقار', (S.props[pid] || {}).name], ['النتيجة', 'لا يعمل الرمز بعد الإلغاء، ويمكنك إنشاء رمز جديد']], okText: 'إلغاء الرمز',
    onOk: async () => { try { await xfRpc('transfer_cancel', { p_prop: pid }); closeDrawer(); delete XF[pid]; toast('أُلغي الرمز'); render(); } catch (e) { toast(e.message, 'err'); } } });
}
let xfIn = null; // الرمز الذي تراجعه المستلمة الآن
function xfGet() {
  if (!isMgr()) { toast('استلام العقار يحتاج صلاحية المدير', 'info'); return; }
  if (!xfOn()) { toast('استلام العقار برمز يعمل مع قاعدة البيانات فقط', 'info'); return; }
  openForm({ title: 'استلام عقار برمز', saveText: 'عرض الملخص', fields: [{ k: 'code', label: 'رمز النقل من الجهة المسلِّمة', req: 1 }, { k: 'name', label: 'اسم العقار عندك (فارغ = كما هو)' }],
    onSave: v => { formWait(true); xfRpc('transfer_preview', { p_code: v.code }).then(d => { closeForm(); xfIn = { code: v.code, name: v.name || d.name }; xfSum(d); }).catch(e => { formWait(false); srvErr(e.message); }); return 'wait'; } });
}
function xfSum(d) {
  const n = (k, t) => k ? k + ' ' + t : 'لا يوجد', m = v => num(v) > 0 ? kdc(num(v)) : 'لا يوجد';
  const rows = [['العقار', esc(xfIn.name)], ['المنطقة', esc(d.area)], ['المالك', esc(d.owner)], ['الجهة المسلِّمة', esc(d.from)], ['تاريخ التسليم', esc(dmy(d.date))], ['الوحدات', d.units], ['العقود القائمة', d.leases], ['حجوزات قائمة وقادمة', n(d.bks, 'حجز')], ['متأخرات تحصّلها أنت', m(d.due)], ['مدفوع مقدماً يُخصم من المستحق', m(d.pre)], ['تأمينات سُلّمت لك', m(d.dep)], ['صيانة مفتوحة', n(d.maint, 'طلب')], ['عقود موقّعة', n(d.docs, 'نسخة')], ['مستأجرون مسجلون عندك', d.linked ? d.linked + ' (يُربطون بسجلهم)' : '']];
  openDrawer(`<div class="dh c-info"><div><div style="font-size:var(--fs-label)">استلام عقار من ${esc(d.from)}</div><big style="font-size:var(--fs-h2)">${esc(xfIn.name)}</big><b>راجع الملخص. لا يُضاف شيء قبل القبول</b></div><button class="x" data-act="closeD" aria-label="إغلاق">×</button></div>
  <div class="db"><dl class="facts" style="margin:0">${rows.map(([k, v]) => factH(k, v)).join('')}</dl>
  <div class="dacts"><button class="btn" data-act="xfOk">قبول واستلام</button><button class="btn no" data-act="xfNo">رفض</button></div></div>`);
}
async function xfAccept(b) {
  if (!xfIn || b.disabled) return; const x = xfIn; b.disabled = true; b.textContent = 'لحظة…';
  let r; try { r = await xfRpc('transfer_accept', { p_code: x.code, p_name: x.name }); } catch (e) { b.disabled = false; b.textContent = 'قبول واستلام'; toast(e.message, 'err'); if (e.k === 'name exists') { closeDrawer(); xfGet(); } return; }
  xfIn = null; closeDrawer(); toast('استُلم العقار. جارٍ تحميل بياناته…');
  for (let i = 0; i < 20 && !S.props[r.prop]; i++) { await syPull(false, true).catch(() => {}); if (!S.props[r.prop]) await new Promise(z => setTimeout(z, 500)); }
  if (S.props[r.prop]) { pTab = 'floors'; go('p-' + r.prop); toast('أُضيف العقار إلى قوائمك' + (r.renum ? '. ' + 'عدد العقود التي أخذت رقماً جديداً لأن رقمها مستعمل عندكم: ' + r.renum + '، والقديم محفوظ باسم «الرقم السابق»' : '')); xfFiles(r.prop); }
}
function xfReject() {
  if (!xfIn) return; const x = xfIn;
  confirmOp({ op: 'move', title: 'رفض استلام العقار', rows: [['العقار', x.name], ['النتيجة', 'لا يُضاف شيء، ويظهر الرفض للجهة المسلِّمة، ولا يعمل الرمز بعدها']], okText: 'تأكيد الرفض',
    onOk: async () => { try { await xfRpc('transfer_reject', { p_code: x.code }); xfIn = null; closeDrawer(); toast('رُفض الاستلام'); } catch (e) { toast(e.message, 'err'); } } });
}
// نسخ ملفات العقود الموقّعة إلى مجلد منشأتنا. ما لم يكتمل يُعاد عند فتح صفحة العقار
const xfBusy = new Set();
async function xfFiles(pid) {
  if (!xfOn() || SY.ro || !isMgr() || xfBusy.has(pid)) return; xfBusy.add(pid);
  try {
    const fs = await xfRpc('transfer_files', { p_prop: pid }) || [], B = SB.storage.from('docs'), done = []; let bad = 0;
    for (const f of fs) {
      // 0.62.0: يُقرأ المحتوى قبل نسخه، وما ليس صورة أو PDF لا يُنسخ ولا تُعاد محاولته
      const type = await signedUrl(f.path_from).then(urlType).catch(() => null);
      if (type === '') { bad++; done.push(f.path_to); continue; }
      let { error } = await B.copy(f.path_from, f.path_to);
      if (error && !/exist|duplicate/i.test(error.message || '')) { const g = await B.download(f.path_from); error = g.error || (await B.upload(f.path_to, g.data, { contentType: type || g.data.type, upsert: false })).error; }
      if (!error || /exist|duplicate/i.test(error.message || '')) done.push(f.path_to);
    }
    await xfRpc('transfer_files_done', { p_prop: pid, p_paths: done }); syPull(false, true).catch(() => {});
    if (bad) toast('لم يُنقل ' + bad + ' من الملفات: محتواه ليس صورة ولا PDF', 'err');
    if (done.length < fs.length) toast('لم يُنسخ ' + (fs.length - done.length) + ' من ملفات العقود الموقّعة. يُعاد عند فتح العقار مرة أخرى', 'err');
  } catch (e) { toast('تعذّر نسخ ملفات العقود الموقّعة: ' + e.message, 'err'); }
}
// تاريخ إدارة العقار: من أداره ومتى انتقل
function mgHist(p) {
  const rows = [...(p.hist || []).map(h => [h.org, h.from, h.to, st('ink', 'سابقة')])], m = p.moved, mv = isMv(p.id);
  (p.movedLog || []).forEach(x => rows.push([orgName(), '', x.date, st('vac', 'سُلّم إلى ' + x.to + ' ثم أُلغي التسليم')]));
  if (!rows.length && !m) return '';
  rows.push([orgName(), (p.got || {}).date, m ? m.date : '', mv ? st('ink', 'سُلّم إلى ' + m.to) : m ? st('vac', 'يُسلَّم إلى ' + m.to) : st('ok', 'الإدارة الحالية')]);
  if (mv) rows.push([m.acc ? m.acc.org : m.to, m.date, '', st('ok', 'الإدارة الحالية')]);
  return `<h2>تاريخ الإدارة</h2>${tableBox(['الجهة', 'من', 'إلى', 'الحالة'], rows.map(([o, a, b, x]) => `<tr><td><b>${esc(o || '-')}</b></td><td class="n">${esc(a ? dmy(a) : '')}</td><td class="n">${esc(b ? dmy(b) : '')}</td><td>${x}</td></tr>`).join(''))}`;
}
let handDoc = null; // كشف التسليم المعروض بشكل مستند محرك الطباعة
function tabHand(p) {
  const m = p.moved; if (!m) return ''; const D = mvData(p, m.date), mv = isMv(p.id);
  const bal = b => b > EPS ? 'متأخر ' + kdTxt(b) : b < -EPS ? 'مقدّم ' + kdTxt(-b) : 'مسدد';
  const info = [['العقار', p.name], ['المالك', p.owner], ['الجهة المسلِّمة', orgName()], ['الجهة المستلمة', m.to], ['تاريخ التسليم', m.date, 'date'], ['السبب', m.reason]];
  const sums = [['الوحدات', D.us.length + ' (مؤجرة ' + D.rented + ')'], ['المتأخرات', D.due, 'money'], ['مدفوع مقدماً', D.pre, 'money'], ['التأمينات حسب العقد لدى المسلِّم', D.dep.us, 'money'], ...(D.dep.other ? [['تأمينات حسب العقد لدى غيره', D.dep.other, 'money']] : [])];
  const notes = [['تحصيل المتأخرات', !D.due ? '' : m.arr === 'new' ? 'انتقلت، وتحصّلها الجهة المستلمة' : 'تبقى للجهة المسلِّمة وتحصّلها'], ['متأخرات عقود منتهية (تبقى للمسلِّم)', D.old.map(r => mvUL(p, r.u) + ' ' + (r.t.name || '') + ' ' + kdTxt(r.bal)).join('، ')], ['مكان التأمينات', !D.dep.us ? '' : m.dep === 'new' ? 'سُلّمت للجهة المستلمة' : 'باقية لدى الجهة المسلِّمة'], ['وحدات غير مؤجرة', D.vac.map(u => mvUL(p, u)).join('، ')], ['صيانة مفتوحة', D.mnt.map(x => x.title + (x.unitId ? ' (' + (unit(x.unitId)?.no || '') + ')' : '')).join('، ')], ['نزاعات', D.dsp.map(u => mvUL(p, u) + (u.dispute.stage ? ' (' + u.dispute.stage + ')' : '')).join('، ')], ['ملاحظات', m.note]].filter(r => r[1]);
  const H = ['الوحدة', 'المستأجر', 'الهاتف', 'العقد', 'من', 'إلى', 'الإيجار', 'الرصيد يوم التسليم', 'التأمين حسب العقد', 'مكان التأمين'];
  handDoc = { title: 'كشف تسليم إدارة عقار', blocks: [{ type: 'fields', cols: 2, items: peF(info) }, { type: 'fields', cols: peCols(), items: peF(sums) },
    ...(D.live.length ? [{ type: 'heading', text: 'المستأجرون والعقود' }, { type: 'table', columns: [{ key: 'u', label: 'الوحدة' }, { key: 't', label: 'المستأجر', main: 1 }, { key: 'n', label: 'العقد' }, { key: 'a', label: 'من', kind: 'date' }, { key: 'b', label: 'إلى', kind: 'date' }, { key: 'r', label: 'الإيجار', kind: 'money' }, { key: 'x', label: 'متأخر', kind: 'money' }, { key: 'y', label: 'مقدّم', kind: 'money' }, { key: 'd', label: 'التأمين', kind: 'money' }],
      rows: D.live.map(r => ({ u: mvUL(p, r.u), t: r.t.name, n: r.l.no, a: r.l.start, b: r.l.end, r: rentNow(r.l), x: r.bal > 0 ? r.bal : '', y: r.bal < 0 ? num(-r.bal) : '', d: r.dep || '' })), totals: { u: 'الإجمالي', x: D.due, y: D.pre, d: num(D.dep.us + D.dep.other) } }] : []),
    ...(notes.length ? [{ type: 'fields', cols: 1, items: notes.map(([label, value]) => ({ label, value: bidiD(value), wide: true })) }] : []),
    { type: 'signatures', stamp: false, items: [{ label: 'المسلِّم', name: orgName(), org: true }, { label: 'المستلم', name: m.to }, { label: 'المالك', name: p.owner }] }] };
  const f = ([k, v, kind]) => factH(k, kind === 'money' ? kdc(v) : esc(kind === 'date' ? dmy(v) : v));
  const rows = D.live.map(r => { const a = mv ? arrears(r.l) : 0; return `<tr><td><b>${esc(mvUL(p, r.u))}</b></td><td><b>${esc(r.t.name || '')}</b></td><td class="n"><bdi dir="ltr">${esc(r.t.phone || '')}</bdi></td><td><bdi>${esc(r.l.no || '')}</bdi></td><td class="n">${esc(dmy(r.l.start))}</td><td class="n">${esc(r.l.end ? dmy(r.l.end) : 'مفتوح')}</td><td class="n">${kd(r.l.rent)}</td><td>${st(r.bal > EPS ? 'late' : r.bal < -EPS ? 'info' : 'ok', bal(r.bal))}</td><td class="n">${r.dep ? kd(r.dep) : ''}</td><td>${r.dep ? esc(mvDep(r.l, m)) : ''}</td><td>${a > EPS ? `<button class="btn sm" data-act="collect" data-id="${esc(r.l.id)}">تحصيل</button>` : ''}</td></tr>`; }).join('');
  return `<div class="bar"><span></span><button class="btn" data-act="print">طباعة كشف التسليم</button>${mgBtn(p)}<button class="btn alt" data-act="mvXls" data-id="${esc(p.id)}">ملف Excel للعقار</button><button class="btn alt" data-act="mvUndo" data-id="${esc(p.id)}">التراجع عن التسليم</button>${CLOUD && !m.acc ? `<button class="btn alt" data-act="xfNew" data-id="${esc(p.id)}">رمز نقل مباشر</button>` : ''}</div>
  <dl class="facts card pad" style="margin:0 0 12px">${info.slice(1).map(f).join('')}${sums.map(f).join('')}${notes.map(f).join('')}${factH('النقل المباشر', xfLine(p))}${factH('سجّله', esc((m.by || '') + ' · ' + whenTxt(m.at)))}</dl>
  ${D.live.length ? tableBox([...H, ''], rows, null, 'hand') : emptyBox('لا توجد عقود قائمة يوم التسليم.')}`;
}
// أزرار التعديل على عقار منقول: تُرفض برسالة واحدة. القراءة والكشوف والطباعة وتحصيل المتأخرات تبقى
const MV_LOCK = { l: ['renew', 'renewHeld', 'newLease', 'editLease', 'evict', 'pkgForm', 'feeAdd', 'editBk', 'bkCancel'], u: ['leaseUnit', 'leaseUnitM', 'newBk', 'newTenant', 'calDay', 'maintUnit', 'editUnit', 'splitUnit', 'unsplitUnit', 'distUtil', 'dspEdit', 'dspEnd', 'mergeUnit'], p: ['addUnit', 'addFloor', 'copyFloor', 'editFloor', 'addUnitFloor', 'renum', 'bldNames', 'bldAdd', 'addMaint', 'editProp', 'addIn'], m: ['editMaint', 'mCharge', 'delMaint'] };
function mvLocked(act, id) {
  if (!id) return false; const k = Object.keys(MV_LOCK).find(x => MV_LOCK[x].includes(act)); if (!k) return false;
  const pid = k === 'p' ? id : k === 'u' ? (S.units[id] || {}).propId : k === 'm' ? (S.maint[id] || {}).propId : (S.units[(S.leases[id] || {}).unitId] || {}).propId;
  if (!isMv(pid)) return false;
  toast(act === 'addIn' ? 'العقار منقول. المتأخرات السابقة تُحصَّل من «تحصيل سريع»' : 'العقار منقول إلى إدارة أخرى، فلا يُعدَّل. للتعديل تراجع عن التسليم من صفحته', 'info'); return true;
}
function tabAcc(p) {
  const y = today().slice(0, 4), tx = L('txns').filter(t => t.propId === p.id), ty = tx.filter(t => t.date.startsWith(y));
  const F = LED.flow(ty, '', '9999'), D = depOf(L('leases').filter(l => (unit(l.unitId) || {}).propId === p.id), tx), kp = (c, k, v) => `<div class="kpi">${st(c, k)}<b>${kd(v)}</b><small>${CUR}</small></div>`;
  return `<div class="bar"><div class="acts">${isMv(p.id) ? '' : `<button class="btn" data-act="addIn" data-id="${esc(p.id)}">سند قبض</button>`}<button class="btn alt" data-act="addOutProp" data-id="${esc(p.id)}">سند صرف</button></div><button class="btn alt" data-act="stmtProp" data-id="${esc(p.id)}">كشف حساب العقار</button></div>
  <div class="kpis">${kp('ok', 'الوارد ' + y, F.plus)}${kp('late', 'المنصرف ' + y, F.minus)}${kp('info', 'صافي ' + y, F.net)}${kp('vac', 'التأمين المحتفظ به', D.held)}</div>
  <h2>الحركات</h2>${txTable(tx.sort((a, b) => b.date.localeCompare(a.date) || String(b.no).localeCompare(String(a.no))), p.id)}`;
}
function tabInfo(p) {
  const rows = [['اسم العقار', p.name], ['النوع', ptype(p).t + ' (' + ptype(p).sub + ')'], ...((a, K) => [[a.gov, p.gov], [a.area, p.area], ...['block', 'street', 'avenue', 'plot'].map(k => [(a[k] || K[k])[0], p[k]])])(propCx(p).ad, CXS.KW.ad), [paciL(p, 1), p.paci], ['المالك', p.owner], ...(isCmp(p) ? [['العمارات', p.blds.map(b => bldTitle(b.name)).join('، ')]] : []), ['طريقة ترقيم الوحدات', numName(numCfg(p)) + (isCmp(p) ? '، لكل عمارة وحدها' : '')], ['على من التكاليف (الافتراضي)', COST_KEYS.map(([k, , sh]) => sh + ': ' + COST_WHO[(p.costs || {})[k] || 'incl']).join('، ')], ['المواقف المشتركة', (p.sharedParking || []).filter(x => x.n > 0).map(x => x.n + ' موقف بأسبقية الوصول في ' + floorName(x.loc) + (x.bld && isCmp(p) ? ' (' + bldTitle(p.blds.find(b => b.id === x.bld)?.name) + ')' : '')).join('، ')], ['ملاحظات', p.notes], ['سُجّل رغم التشابه', dupTxt(p)]].filter(r => r[1]);
  return `<div class="bar"><span></span><button class="btn" data-act="editProp" data-id="${esc(p.id)}">تعديل بيانات العقار</button>${isMv(p.id) || !(isOwner() || opAct('expProp')) ? '' : `<button class="btn alt" data-act="expProp" data-id="${esc(p.id)}">تصدير هذا العقار</button>`}${p.moved ? '' : `<button class="btn alt" data-act="mvProp" data-id="${esc(p.id)}">إنهاء إدارة العقار</button>`}${p.moved ? '' : mgBtn(p) + mergeBtn('props', p.id)}</div><dl class="facts card pad" style="margin:0">${rows.map(r => `<div><dt>${r[0]}</dt><dd>${esc(r[1])}</dd></div>`).join('')}</dl>${mgHist(p)}`;
}

/* ---------- لوحة تفاصيل الوحدة ---------- */
let dRe = null; // 0.17.4: بطاقة مفتوحة تتحدث مع كل رسم للصفحة
function openDrawer(html, re) { dRe = re || null; const was = !$('#drawer').hidden; $('#drawer').classList.remove('wide'); $('#drawer').innerHTML = html; $('#drawer').hidden = false; $('#drawerBg').hidden = false; if (!was) zmIn($('#drawer')); enhanceTables($('#drawer')); cnPut(); }
// حركة النوافذ (0.10.7، اقتراح المستخدم): النافذة تكبر من الزر الذي فُتحت منه، وتصغر راجعة إليه عند الإغلاق
const ZM = { el: null, r: null };
const zmRect = () => { const e = ZM.el; if (e && e.isConnected && e.offsetParent) { const r = e.getBoundingClientRect(); if (r.width) return r; } return ZM.r; };
// 0.78.0 (قرار المستخدم 28-12، بدل 0.13.2): من فعّل «تقليل الحركة» في جهازه تُفتح له الصفحات والنوافذ بلا حركة
const zmOff = () => matchMedia('(prefers-reduced-motion: reduce)').matches;
document.addEventListener('pointerdown', e => { const t = e.target.closest && e.target.closest('button,a,label.btn,.ucard,tr.click,[data-act]'); if (t && !t.closest('dialog,#drawer')) { ZM.el = t; ZM.r = t.getBoundingClientRect(); ZM.t = Date.now(); } }, true);
// 0.13.4 (طلب المستخدم): ثلاث حركات حسب مكان الزر: الشريط السفلي = انزلاق مع ارتداد، بطاقات الوحدات والعقارات وصفوف الجداول والتقويم = قلب، باقي الأزرار = تمدد من الزر
const ZD = { open: 450, close: 380 };
const zmMode = () => { const e = ZM.el; if (!e || !e.closest) return 'grow'; if (e.closest('#foot,#mActs,#mtabs,#msheet')) return 'slide'; if (e.closest('.ucard')) return 'grow'; if (e.closest('.pcard,.bcards,tr.click,tr,.lrow,.urow,.mrow,[class^="cal-"],[class*=" cal-"],[class^="cm-"]')) return 'flip'; return 'grow'; };
function zmVec(box) { const o = zmRect(); if (!o) return null; const b = box.getBoundingClientRect(); if (!b.width || !b.height) return null;
  return { dx: (o.left + o.width / 2) - (b.left + b.width / 2), dy: (o.top + o.height / 2) - (b.top + b.height / 2), sx: Math.max(.02, o.width / b.width), sy: Math.max(.02, o.height / b.height) }; }
const zmT = v => `translate(${v.dx}px,${v.dy}px) scale(${v.sx},${v.sy})`;
const ZP = 'perspective(1400px) ';
const zmKF = (m, v) => m === 'slide' ? [{ transform: `translate(${v.dx * .5}px,${v.dy}px) scale(.9)`, opacity: 0 }, { transform: `translate(0,-14px) scale(1.01)`, opacity: 1, offset: .7 }, { transform: 'translate(0,4px)', offset: .87 }, { transform: 'none', opacity: 1 }]
  : m === 'flip' ? [{ transform: `translate(${v.dx}px,${v.dy}px) ${ZP}rotateY(90deg) scale(.35)`, opacity: 0 }, { transform: `${ZP}rotateY(-10deg) scale(1)`, opacity: 1, offset: .75 }, { transform: `${ZP}rotateY(0deg)`, opacity: 1 }]
  : [{ transform: zmT(v), borderRadius: '6px' }, { transform: 'none', borderRadius: '10px' }];
const zmKFOut = (m, v) => m === 'slide' ? [{ transform: 'none', opacity: 1 }, { transform: 'translate(0,-10px)', opacity: 1, offset: .2 }, { transform: `translate(${v.dx * .5}px,${v.dy}px) scale(.9)`, opacity: 0 }]
  : m === 'flip' ? [{ transform: `${ZP}rotateY(0deg)`, opacity: 1 }, { transform: `translate(${v.dx}px,${v.dy}px) ${ZP}rotateY(-90deg) scale(.35)`, opacity: 0 }]
  : [{ transform: 'none', opacity: 1 }, { transform: zmT(v), opacity: 1, offset: .85 }, { transform: zmT(v), opacity: 0 }];
function zmIn(box) { if (zmOff() || !box.animate) return; const v = zmVec(box); if (!v) return; const m = zmMode(); box.dataset.zm = m;
  box.animate(zmKF(m, v), { duration: m === 'slide' ? ZD.open + 100 : ZD.open, easing: m === 'grow' ? 'cubic-bezier(.65,0,.35,1)' : 'cubic-bezier(.2,.8,.2,1)' });
  if (m === 'grow') [...box.children].forEach(c => c.animate([{ opacity: 0 }, { opacity: 0, offset: .6 }, { opacity: 1 }], { duration: ZD.open + 120, easing: 'ease-out' })); }
function zmOut(box) { if (zmOff() || !box.animate || box.hidden) return; const v = zmVec(box); if (!v) return; const r = box.getBoundingClientRect(); if (!r.width) return; const m = box.dataset.zm || 'grow';
  const w = document.createElement('div'); w.className = 'zm-ghost'; w.style.cssText = `position:fixed;top:${r.top}px;left:${r.left}px;width:${r.width}px;height:${r.height}px;z-index:2000;pointer-events:none;border-radius:10px;background:var(--card);border:2px solid var(--line);box-shadow:0 10px 30px rgba(0,0,0,.2)`;
  document.body.appendChild(w);
  const a = w.animate(zmKFOut(m, v), { duration: ZD.close, easing: 'cubic-bezier(.65,0,.35,1)' }); a.onfinish = a.oncancel = () => w.remove(); }
['dlg', 'cdlg', 'xdlg', 'ddlg', 'idlg', 'ldlg'].forEach(id => { const d = document.getElementById(id); if (!d) return; const so = d.showModal.bind(d), co = d.close.bind(d);
  d.showModal = () => { so(); zmIn(d); };
  d.close = v => { if (d.open) zmOut(d); co(v); }; });
function closeDrawer() { if (!$('#drawer').hidden) zmOut($('#drawer')); $('#drawer').hidden = true; $('#drawerBg').hidden = true; dRe = null; }
function unitDrawer(id) {
  if (udUnit !== id || $('#drawer').hidden) { udUnit = id; udTab = 'info'; dF = ''; dFl = DF0(); }
  const u = unit(id); if (!u) return; const s = uStatus(u), l = s.l, t = l && ten(l.tenantId), p = prop(u.propId), om = openMaint(u.id);
  const fact = factT;
  const parks = L('units').filter(x => x.link === u.id), linkU = u.link && unit(u.link);
  const parkInfo = (parks.length ? fact('المواقف', parks.map(x => x.no + (x.pk === 'assigned' ? ' (ضمن العقد)' : ' (للإيجار)')).join('، ')) : '') + (linkU ? fact(u.pk === 'assigned' ? 'مخصص للوحدة' : 'مربوط بالوحدة', linkU.no) : '');
  const pays = l ? L('txns').filter(x => x.leaseId === l.id && x.kind === 'in').sort((a, b) => b.date.localeCompare(a.date)).slice(0, 4) : [];
  // الوحدة الشاغرة: منذ متى، وآخر مستأجر، وآخر المصروفات بدل الفراغ
  const lastL = !l && indep(u) ? L('leases').filter(x => x.unitId === u.id).sort((a, b) => String(lEnd(b)).localeCompare(String(lEnd(a))))[0] : null, lastE = lastL ? lEnd(lastL) : '';
  const vacDays = lastE && lastE < today() ? Math.round((new Date(today()) - new Date(lastE)) / 864e5) : 0;
  const outs = L('txns').filter(x => x.unitId === u.id && x.kind === 'out').sort((a, b) => b.date.localeCompare(a.date)).slice(0, 4);
  const dd = inDsp(u) ? u.dispute : null, pa = parentOf(u), canLease = !l && rentable(u) && !leaseClash(u.id, today(), '9999'), bl = isBk(l), chl = u.type === 'شاليه';
  const nextBk = L('leases').filter(x => x.unitId === u.id && isBk(x) && !bkOff(x) && x.end >= today() && x !== l).sort((a, b) => a.start.localeCompare(b.start)).slice(0, 5);
  const canBk = canBookU(u) && !(l && !bl) && !(!l && leaseClash(u.id, today(), today()));
  const subs = u.split ? subUnits(u).sort((a, b) => String(a.no).localeCompare(String(b.no), 'ar', { numeric: true })) : [];
  const subHtml = subs.length ? `<div class="split-box"><b>الوحدات الفرعية (${subs.length})</b>${subs.map(x => { const s2 = uStatus(x), xl = s2.l || s2.via, xt = xl && ten(xl.tenantId); return `<button type="button" class="subrow" data-act="unit" data-id="${esc(x.id)}"><span><b>${esc(x.no)} · ${esc(x.type || '')}</b><span class="sr2">${esc(xt ? xt.name : s2.k === 'vac' ? 'متاحة للتأجير' : '')}${s2.l ? ' · ' + kd(rentNow(s2.l)) : ''}</span></span>${st(s2.k, s2.t + (s2.a ? ' ' + kd(s2.a) : ''))}</button>`; }).join('')}</div>` : '';
  const dspHtml = dd ? `<div class="dsp-box"><b>${st('dsp', 'نزاع: ' + (dd.stage || ''))}</b><dl class="facts" style="margin:8px 0 0">${fact('بداية النزاع', dd.since)}${fact('رقم القضية', dd.caseNo)}${fact('المحكمة', dd.court)}${fact('المحامي', dd.lawyer)}${fact('الجلسة القادمة', dd.hearing ? dmy(dd.hearing) : '')}${fact('ملاحظات', dd.notes)}</dl>
    ${(dd.log || []).length ? `<div class="dsp-log">${dd.log.slice().reverse().map(g => `<div class="lrow"><span>${esc(dmy(g.d))} · ${esc(g.stage)}</span><small>${esc(g.by || '')}</small></div>`).join('')}</div>` : ''}
    <div class="dsp-acts"><button class="btn alt" data-act="dspEdit" data-id="${esc(u.id)}">تحديث النزاع</button><button class="btn warn" data-act="dspEnd" data-id="${esc(u.id)}">إنهاء النزاع</button></div></div>` : '';
  openDrawer(`<div class="dh c-${s.k}"><div><div style="font-size:var(--fs-label)">${esc(utName(u))} · ${esc(floorName(u.floor))}</div><div class="dh-u"><b>${esc([p?.name, bldOf(u) && bldTitle(bldOf(u).name)].filter(Boolean).join(' / '))}</b><big>${esc(u.no)}</big></div><b>${esc(s.t)}${s.bt ? ' · ' + esc(s.bt) : ''}${s.a ? ' · ' + kdc(s.a) : ''}</b></div><div class="dh-acts">${pa ? `<button class="bk-up" data-act="unit" data-id="${esc(pa.id)}" title="الرجوع إلى الشقة الأم ${esc(pa.no)}">رجوع</button>` : ''}<button class="x" data-act="closeD" aria-label="إغلاق">×</button></div></div>
  <div class="tabs d-tabs" role="tablist">${[['info', 'التفاصيل'], ['docs', 'المستندات (' + docVisible(unitDocs(u.id)).filter(d => !d.hidden).length + ')']].map(([k, n]) => `<button role="tab" aria-selected="${udTab === k}" class="${udTab === k ? 'on' : ''}" data-act="udTab" data-id="${k}" data-u="${esc(u.id)}">${n}</button>`).join('')}</div>
  <div class="db">${udTab === 'docs' ? docsPanel(unitDocs(u.id), { unitId: u.id }, true) : `
  <dl class="facts" style="margin:0">${pa ? fact('الشقة الأم', pa.no + (LOC.c === 'KW' ? ' (الرقم الآلي والعداد لها)' : ' (العداد لها)')) : ''}${bl ? fact('الضيف', t?.name) + fact('الهاتف', t?.phone) + fact('الحجز', (l.no || '') + ' · ' + perName(l)) + fact('الدخول', dmy(l.start) + (l.bk.inT ? ' · ' + l.bk.inT : '')) + fact('الخروج', dmy(bkOut(l)) + (l.bk.outT ? ' · ' + l.bk.outT : '')) + fact('مبلغ الحجز', kdc(l.rent)) + fact('المتبقي', bkRem(l) > EPS ? kdc(bkRem(l)) : 'لا يوجد', bkRem(l) > EPS ? 'vac' : 'ok')
    : l ? fact('المستأجر', t?.name) + fact('الهاتف', t?.phone) + fact('نوع الإيجار', PER[perOf(l)].t) + fact(rentLbl(l), kdc(rentNow(l))) + depFacts(l, fact) + [...taxInfo(l), ...adjInfo(l), ...rentInfo(l)].map(([k, v]) => fact(esc(k), esc(v))).join('') + (dueA(l) > EPS ? fact('مستحق في مهلته', kdc(dueA(l)), 'vac') : '') + fact('المتأخر', s.a ? kdc(s.a) : 'لا يوجد', s.a ? 'late' : 'ok') + payInfo(l).map(([k, v]) => fact(k, v)).join('') + fact('بداية العقد', l.start + hjS(l.start)) + fact('نهاية العقد', l.end ? l.end + hjS(l.end) : 'مفتوح') + (heldOn(l) ? fact('بعد نهاية العقد', heldTxt(l), 'held') : '') + fact('رقم العقد', noS(l)) + fact('التأمين', l.deposit ? kdc(l.deposit) : '') + mgInfo(l).map(([k, v]) => fact(k, v)).join('') + fact('على المستأجر', costTen(l).join('، ') || 'لا شيء (شامل في الإيجار)') : u.split ? fact('الحالة', s.t, s.k) + fact('توزيع الكهرباء والماء', u.util ? (u.util.mode === 'pct' ? 'بنسبة لكل وحدة' : 'بالتساوي') : 'لم يُوزَّع بعد') : s.via ? fact('المستأجر', ten(s.via.tenantId)?.name) + fact('الإيجار', 'ضمن عقد الشقة كاملة ' + (pa?.no || '')) : !indep(u) ? (u.svc ? fact('الاستخدام', u.type || 'خدمات') : fact('المستأجر', s.via ? ten(s.via.tenantId)?.name : 'الوحدة المرتبطة شاغرة', s.via ? '' : 'vac') + fact('الإيجار', 'ضمن عقد الوحدة')) : fact('الإيجار المطلوب', u.rent ? kdc(u.rent) : 'غير محدد') + fact('الحالة', chl ? 'شاغر اليوم' : 'متاحة للتأجير', 'vac')}${num(u.pwd) || num(u.pwe) || num(u.pwk) ? fact('أسعار الإيجار القصير', [num(u.pwd) && 'اليوم ' + kd(u.pwd), num(u.pwe) && 'نهاية الأسبوع ' + kd(u.pwe), num(u.pwk) && 'الأسبوع ' + kd(u.pwk)].filter(Boolean).join(' · ')) : ''}
  ${lastL && !s.via ? fact('شاغرة منذ', lastE ? lastE + (vacDays ? ' (' + vacDays + ' يوماً)' : '') : '') + fact('آخر مستأجر', ten(lastL.tenantId)?.name) : !l && indep(u) && !s.via ? fact('الحالة السابقة', 'لم تؤجَّر من قبل') : ''}${parkInfo}${fact('الوصف', u.desc)}${detsFor(u.type).map(d => fact(d.t.replace(/ م²?$/, ''), u[d.k] == null || u[d.k] === '' ? '' : u[d.k] + (d.k === 'area' ? ' م²' : d.amt ? ' م' : ''))).join('')}${(d => fact('ترخيص الشاليه', d && (d < today() ? 'انتهى ' : 'ينتهي ') + dmy(d), d && d < today() ? 'late' : licDue(d) ? 'vac' : ''))(licOf(u))}${fact('عداد الكهرباء', u.elec)}</dl>
  ${nextBk.length ? `<div><b>الحجوزات القادمة</b>${nextBk.map(x => `<button type="button" class="lrow" data-act="bk" data-id="${esc(x.id)}"><span>${esc(DAYN[pd(x.start).getDay()] + ' ' + dmy(x.start))} · ${nights(x.start, bkOut(x))} ليلة · ${esc(ten(x.tenantId)?.name || '')}</span>${st(...bkState(x))}</button>`).join('')}</div>` : ''}
  ${l ? `<div><b>آخر الدفعات</b>${pays.length ? pays.map(x => `<div class="lrow"><span>${esc(dmy(x.date))} · ${esc(x.no)}</span>${st('ok', kd(x.amount))}</div>`).join('') : '<p class="mute">لا توجد دفعات مسجلة.</p>'}</div>` : ''}
  ${subHtml}${dspHtml}
  ${outs.length ? `<div><b>آخر المصروفات على الوحدة</b>${outs.map(x => `<div class="lrow"><span>${esc(dmy(x.date))} · ${esc(x.cat || '')}${x.note ? ' · ' + esc(x.note) : ''}</span>${st('late', kd(x.amount))}</div>`).join('')}</div>` : ''}
  ${om.length ? `<div><b>صيانة مفتوحة</b>${om.map(m => `<div class="lrow"><span>${esc(m.title)}</span>${mst(m)}</div>`).join('')}</div>` : ''}
  ${(() => { const A = [l && (!bl || bkRem(l) > EPS) ? `<button class="btn" data-act="collect" data-id="${esc(l.id)}">${bl ? 'تحصيل' : 'تحصيل إيجار'}</button>` : '', l && heldOn(l) && !l.moved && !l.evicted ? swBtns(l, 'btn alt') + heldEv(l, 'btn alt') : '', bl ? `<button class="btn alt" data-act="bk" data-id="${esc(l.id)}">تفاصيل الحجز</button>` : '', chl && canBk ? `<button class="btn" data-act="newBk" data-id="${esc(u.id)}">+ حجز جديد</button>` : '',
    canLease && !chl ? `<button class="btn" data-act="newTenant" data-id="${esc(u.id)}">${u.split ? '+ تأجير الشقة كاملة' : '+ مستأجر جديد'}</button>` : '', canLease ? `<button class="btn alt" data-act="leaseUnitM" data-id="${esc(u.id)}">${chl ? 'عقد شهري أو سنوي' : 'تأجير لمستأجر مسجّل'}</button>` : '', !chl && canBk ? `<button class="btn alt" data-act="newBk" data-id="${esc(u.id)}">حجز يومي أو أسبوعي</button>` : '',
    u.split ? `<button class="btn alt" data-act="distUtil" data-id="${esc(u.id)}">توزيع فاتورة الكهرباء والماء</button>` : '', pa ? `<button class="btn alt" data-act="unit" data-id="${esc(pa.id)}">فتح الشقة الأم ${esc(pa.no)}</button>` : '', !l && !indep(u) && linkU ? `<button class="btn" data-act="unit" data-id="${esc(linkU.id)}">فتح الوحدة ${esc(linkU.no)}</button>` : '',
    `<button class="btn alt" data-act="stmtUnit" data-id="${esc(u.id)}">${allSubs(u).length ? 'كشف مجمّع للشقة' : 'كشف حساب الوحدة'}</button>`, t ? `<button class="btn alt" data-act="tenant" data-id="${esc(t.id)}">بطاقة المستأجر</button>` : '',
    `<button class="btn alt" data-act="maintUnit" data-id="${esc(u.id)}">طلب صيانة</button>`, l ? extraBtn(l) : '', l ? feeBtn(l) : '', l ? pkgBtn(l, 'btn alt') : lastL ? pkgBtn(lastL, 'btn alt', 'حزمة إخلاء آخر مستأجر') : '', !l && lastL ? finBtn(lastL, 'btn alt') : '', l && canSwap(l) ? `<button class="btn alt" data-act="newLease" data-id="${esc(l.id)}">عقد جديد</button>` : '', l && !bl ? `<button class="btn alt" data-act="editLease" data-id="${esc(l.id)}">تعديل العقد</button>` : '', l ? `<button class="btn alt" data-act="${bl ? 'bkDoc' : 'leaseDoc'}" data-id="${esc(l.id)}">${bl ? 'تأكيد الحجز' : 'طباعة العقد'}</button>` : '', l && !bl && !heldOn(l) ? `<button class="btn no" data-act="evict" data-id="${esc(l.id)}">إخلاء الوحدة</button>` : '',
    indep(u) && !dd ? `<button class="btn alt" data-act="dspEdit" data-id="${esc(u.id)}">تسجيل نزاع</button>` : '',
    `<button class="btn alt" data-act="editUnit" data-id="${esc(u.id)}">تعديل الوحدة</button>`, indep(u) && !u.parentId && !u.pk && u.type !== 'موقف' && !liveLease(u.id) ? `<button class="btn alt" data-act="splitUnit" data-id="${esc(u.id)}">تقسيم الوحدة</button>` : '', u.split ? `<button class="btn alt" data-act="unsplitUnit" data-id="${esc(u.id)}">إلغاء التقسيم</button>` : '',
    fEdit && !unitUsed(u.id) && !u.split && !u.parentId ? `<button class="btn alt" data-act="mergeUnit" data-id="${esc(u.id)}">دمج مع وحدة أخرى</button>` : ''].filter(Boolean);
    return `<div class="dacts">${dActs(A)}</div>`; })()}`}</div>`, () => unitDrawer(id));
}


/* ---------- المساعد الذكي (0.8.7، كما في نظام الصرف) ----------
   الصفحة لا تحمل مفتاح الذكاء الاصطناعي: ترسل السؤال إلى مسار n8n على خادم الشركة (CFG.assistant.webhook)،
   وهو يحمل المفتاح ويقرأ ملف المعرفة «دليل-المساعد.md» ويعيد الجواب. المكتبة محلية في assets/vendor/n8n-chat
   حتى تبقى ترويسة الحماية تمنع أي سكربت من خارج الموقع. */
const AST = CFG.assistant || {}, AST_DIR = 'assets/vendor/n8n-chat/', AST_IDLE = 120000;
let astKey = '', astMounted = false, astChat = null, astAct = Date.now();
const astOn = () => !!(AST.webhook && me());
// هوية السائل: تبدّل المستخدم أو المنشأة يمسح المحادثة حتى لا تظهر لغير صاحبها
const astWho = () => me() ? (AU.user?.id || U.cur) + '|' + (AU.org?.id || '') + '|' + U.cur : '';
function astReset() {
  try { Object.keys(localStorage).filter(k => k.indexOf('n8n-chat') >= 0).forEach(k => localStorage.removeItem(k)); } catch (e) {}
  try { Object.keys(sessionStorage).filter(k => k.indexOf('n8n-chat') >= 0).forEach(k => sessionStorage.removeItem(k)); } catch (e) {}
  try { if (astChat && astChat.unmount) astChat.unmount(); } catch (e) {}
  astChat = null; astMounted = false;
  const r = $('#aqarAssistant'); if (r && r.parentNode) { const f = r.cloneNode(false); r.parentNode.replaceChild(f, r); }
}
// يُستدعى مع كل رسم للأشرطة: يركّب الفقاعة بعد الدخول ويمسحها عند الخروج أو تبديل الحساب
function syncAssistant() {
  if (!AST.webhook) return;
  const k = astWho(); if (k === astKey) return;
  if (astKey) astReset(); astKey = k;
  if (k) mountAssistant();
}
const astDraftKey = () => LS0 + '-chat-draft-' + (U.cur || '');
function astDraftRestore() {
  const ta = document.querySelector('#aqarAssistant textarea'); if (!ta || ta.dataset.dr) return; ta.dataset.dr = '1';
  let v = ''; try { v = localStorage.getItem(astDraftKey()) || ''; } catch (e) {}
  if (v && !ta.value) { ta.value = v; ta.dispatchEvent(new Event('input', { bubbles: true })); }
}
async function mountAssistant() {
  if (astMounted || !astOn()) return; astMounted = true;
  try {
    if (!$('#n8nChatCss')) { const l = document.createElement('link'); l.id = 'n8nChatCss'; l.rel = 'stylesheet'; l.href = AST_DIR + 'style.css?v=1.36.4'; document.head.appendChild(l); }
    const { createChat } = await import('./vendor/n8n-chat/chat.bundle.es.js');
    if (!astOn() || astWho() !== astKey) { astMounted = false; return; }
    const u = me();
    const sig = sigReview(docVisible(allDocs())).filter(g => g.ls.length);
    astChat = createChat({
      webhookUrl: AST.webhook,
      webhookConfig: { method: 'POST', headers: { 'Content-Type': 'application/json', 'x-qayam-token': AST.token || '' } },
      target: '#aqarAssistant', mode: 'window', loadPreviousSession: true, showWelcomeScreen: false,
      // هوية السائل مع كل رسالة: يسجّلها المسار، ويقيّد بها البحث في البيانات حين يأتي دور أسئلة البيانات
      metadata: { app: 'aqar', version: CFG.version, userId: AU.user?.id || U.cur, userName: u.name || '', phone: u.phone || AU.prof?.phone || '', role: u.role, roleName: ROLES[u.role] || '', orgId: AU.org?.id || '', orgName: AU.org?.name || '' },
      initialMessages: ['مرحباً 👋', ...(sig.length ? ['عندك ' + sig.map(g => g.t + ': ' + g.ls.length).join('، ') + '. تجدها كلها في «الكشوف ← المراجعة».'] : []), 'أنا مساعد النظام الذكي. اسألني عن أي خطوة لا تعرف كيف تتمّها.', 'لإرسال ملاحظة أو اقتراح عن النظام، ابدأ رسالتك بكلمة «ملاحظة» وسأسجّلها لصاحب النظام.'],
      i18n: { en: { title: 'مساعد النظام الذكي', subtitle: 'اسأل عن أي شيء في النظام.', footer: '', getStarted: 'محادثة جديدة', inputPlaceholder: 'اكتب سؤالك…', closeButtonTooltip: 'إغلاق' } }
    });
    const root = $('#aqarAssistant');
    if (root) { astDraftRestore(); new MutationObserver(astDraftRestore).observe(root, { childList: true, subtree: true }); }
  } catch (e) { astMounted = false; console.error('تعذّر تحميل المساعد:', e); }
}
// حفظ ما كُتب ولم يُرسل باسم المستخدم على هذا الجهاز، ومسحه عند الإرسال
document.addEventListener('input', e => { const t = e.target; if (!t || t.tagName !== 'TEXTAREA' || !t.closest('#aqarAssistant')) return; try { if (t.value) localStorage.setItem(astDraftKey(), t.value); else localStorage.removeItem(astDraftKey()); } catch (x) {} }, true);
document.addEventListener('keydown', e => { const t = e.target; if (t && t.tagName === 'TEXTAREA' && t.closest('#aqarAssistant') && e.key === 'Enter' && !e.shiftKey) try { localStorage.removeItem(astDraftKey()); } catch (x) {} }, true);
['input', 'keydown', 'click', 'pointerdown'].forEach(ev => document.addEventListener(ev, e => { if (e.target && e.target.closest && e.target.closest('#aqarAssistant')) { astAct = Date.now(); if (ev === 'click' && e.target.closest('button') && e.target.closest('[class*="input"],[class*="footer"]')) try { localStorage.removeItem(astDraftKey()); } catch (x) {} } }, true));
function astParts() {
  const root = $('#aqarAssistant'); if (!root) return {};
  const tgl = root.querySelector('[class*="chat-window-toggle"]'), win = root.querySelector('[class*="chat-window"]:not([class*="wrapper"]):not([class*="toggle"])');
  return { root, tgl, open: !!(win && win.getBoundingClientRect().height > 60) };
}
const astUsed = () => { const { root } = astParts(); const ta = root && root.querySelector('textarea'); return !!(root && (root.querySelector('[class*="from-user"]') || (ta && ta.value.trim()))); };
// بند «المساعد الذكي» في القائمة مفتاح: يفتح ثم يغلق. ويُغلق تلقائياً إن لم يُكتب فيه شيء بعد دقيقتين أو عند الانتقال لصفحة أخرى
async function openAssistant() {
  if (!astOn()) return; if (!astMounted) await mountAssistant();
  let p = astParts(); for (let i = 0; i < 30 && !p.tgl; i++) { await new Promise(r => setTimeout(r, 100)); p = astParts(); }
  if (!p.tgl) { toast('المساعد غير متاح الآن، حاول بعد قليل'); return; }
  astAct = Date.now(); p.tgl.click();
}
// فقاعة المساعد على الجوال (0.78.0): تصغر عند التمرير لأسفل وتعود عند الصعود، وترتفع فوق شريط الصفحات حين يكون في مكانها. ومساحة أسفل كل صفحة تُبقي آخر سطر فوقها
let fabY = 0, fabQ = false;
function fabPos() {
  fabQ = false; const b = document.body, y = scrollY, r = $('#aqarAssistant'); if (!r) return;
  if (!matchMedia('(max-width:900px)').matches || astParts().open) { b.classList.remove('fab-s'); b.style.removeProperty('--fab-up'); fabY = y; return; }
  if (y < 20 || y < fabY - 6) { b.classList.remove('fab-s'); fabY = y; } else if (y > fabY + 6) { b.classList.add('fab-s'); fabY = y; }
  const foot = parseFloat(getComputedStyle(b).paddingBottom) - 16, bot = innerHeight - foot - 8, top = bot - 48; let up = 0;
  document.querySelectorAll('.pgb:not([hidden])').forEach(p => { const q = p.getBoundingClientRect(); if (q.height && q.top < bot && q.bottom > top) up = Math.max(up, bot - q.top); });
  b.style.setProperty('--fab-up', Math.round(up) + 'px');
}
const fabAsk = () => { if (!fabQ) { fabQ = true; requestAnimationFrame(fabPos); } };
addEventListener('scroll', fabAsk, { passive: true }); addEventListener('resize', fabAsk); document.addEventListener('click', () => setTimeout(fabAsk, 50));
function astAutoClose() { const p = astParts(); if (p.open && p.tgl && !astUsed()) p.tgl.click(); }
setInterval(() => { if (Date.now() - astAct > AST_IDLE) astAutoClose(); }, 10000);
addEventListener('hashchange', astAutoClose);

/* ---------- الصفحات العامة ---------- */
// الضيوف (حجوزات قصيرة) في قائمة منفصلة حتى لا تمتلئ قائمة المستأجرين بهم (0.13.0)
let tKind = 'ten';
function vTenants() {
  const hasG = L('tenants').some(t => t.guest); if (!hasG) tKind = 'ten'; const g = tKind === 'guest', nm = g ? 'ضيف' : 'مستأجر';
  const tIn = pid => L('tenants').filter(t => !!t.guest === g && (!pid || tenantLeases(t.id).some(l => inProp(l, pid))));
  const ts = tIn(pSel).sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  return `<div class="bar"><div><h1>${g ? 'الضيوف' : 'المستأجرون'}</h1><span class="mute">${ts.length} ${nm}${pSel ? ' في ' + esc(prop(pSel)?.name) : ''}</span></div>${g ? '<button class="btn" data-act="newBk">+ حجز جديد</button>' : '<button class="btn" data-act="addTenant">+ مستأجر جديد</button>'}</div>
  ${propPicker(nm, pid => tIn(pid).length, hasG ? `<select id="tKind" aria-label="القائمة" title="القائمة: المستأجرون أو الضيوف">${opts([{ v: 'ten', t: 'المستأجرون (عقود)' }, { v: 'guest', t: 'الضيوف (حجوزات قصيرة)' }], tKind)}</select>` : '')}
  ${ts.length ? pagedBox(['المستأجر', ctry().id[0], 'الهاتف', 'العقار / الوحدة', 'الإيجار', 'السداد', ''], ts, t => { const ls = tenantLeases(t.id).filter(l => leaseOn(l)); return `<tr class="click" data-act="tenant" data-id="${esc(t.id)}"><td><b>${esc(t.name)}</b>${t.kind === 'شركة' ? ' <span class="mute">(شركة)</span>' : ''}</td><td class="n">${esc(idT(t.civil))}</td><td class="n"><bdi dir="ltr">${esc(t.phone)}</bdi></td><td>${ls.length ? ls.map(l => esc(unitLabel(unit(l.unitId)))).join('<br>') : '<span class="mute">' + (t.guest ? 'لا يقيم الآن' : 'بلا عقد ساري') + '</span>'}</td><td class="n">${kd(sum(ls, l => isBk(l) ? l.rent : mRent(l)))}</td><td>${arrState(tenantArrears(t.id), tenantLate(t.id), ls.length && ls.every(freeNow), sum(tenantLeases(t.id), depLate), sum(tenantLeases(t.id), depShort))}</td><td><div class="acts">${ls[0] ? `<button class="btn sm" data-act="collect" data-id="${esc(ls[0].id)}">تحصيل</button>` : ''}<button class="btn sm alt" data-act="stmtTen" data-id="${esc(t.id)}">كشف</button><button class="btn sm alt" data-act="editTenant" data-id="${esc(t.id)}">تعديل</button></div></td></tr>`; }, tKind + '|' + pSel) : pSel && tIn('').length ? noRes() : emptyBox('لا يوجد مستأجرون. اضغط «مستأجر جديد» لتسجيل المستأجر وتأجيره الوحدة وتحصيل التأمين في شاشة واحدة.')}`;
}
let lF = 'on', flSel = '';
/* ---------- عقد الإيجار (0.27.0): نص العقد الورقي ببنوده، والبنود يعدّلها كل عميل (print_cfg.clauses) ---------- */
const CL_DEF = [
  'يستأجر الطرف الثاني ({الوحدة}) الكائنة في {العنوان}، و{نوع_الإيجار} {الإيجار} ({الإيجار_كتابة})، وذلك لاستخدامها لغرض: {الغرض}.',
  'يتعهد الطرف الثاني بدفع إيجار العين في أول كل {الفترة} مقدماً، ومقداره {الإيجار}.{الموعد}{الضريبة}{التأمين}',
  '{المدة}، ويقوم المستأجر بتسليم العين المؤجرة وعقد الإيجار في تاريخ انتهاء العقد من غير مماطلة أو تأخير عن التاريخ المحدد لتسليم العقد.',
  'يقر الطرف الثاني أنه استلم العين المؤجرة خالية تماماً من العيوب وصالحة للاستعمال، ويتعهد بتسليم العين عند إخلائها بحالتها الأصلية، وإلا قام الطرف الأول بالإصلاحات اللازمة على حساب الطرف الثاني.',
  'يتعهد الطرف الثاني بأن يراعي عدم إجراء أي تعديلات أو تغييرات في العين المؤجرة، ولا يقيم أعمالاً صحية مهما كانت بسيطة، كما لا يجوز له وضع لافتات أو إنشاءات إعلانية أو تمديدات كهربائية إلا بتصريح كتابي من الطرف الأول، ويكون الطرف الثاني ملزماً عند انتهاء العقد بإعادة العين إلى ما كانت عليه عند التوقيع على هذا العقد، ويحق للطرف الأول استبقاء أي إضافة في العين دون أن يدفع عنها أي تعويض للطرف الثاني.',
  'لا يجوز للطرف الثاني استخدام العين المؤجرة في أعمال تخالف القانون أو النظام العام أو الآداب، أو في أي تصرف يضر بالعين أو بالجيران، وإلا حق للطرف الأول طلب إلغاء هذا العقد وإخلاء الطرف الثاني من العين.',
  'لا يجوز للطرف الثاني التنازل عن العقد أو تأجير العين للغير كلها أو بعضها، أو السماح للغير باستخدامها، إلا بموافقة كتابية من الطرف الأول.',
  'لا يجوز للطرف الثاني استخدام العين في غير الغرض المنصوص عليه في البند رقم (1)، وفي حالة رغبته تغيير نوع الغرض عليه أن يحصل على موافقة كتابية من الطرف الأول.',
  'يلتزم الطرف الثاني بجميع الرسوم الحكومية. {التكاليف}',
  'يلتزم الطرف الثاني في حالة حدوث خلل بالعين بإخطار الطرف الأول خلال ثلاثة أيام، ويلتزم بقيمة الترميمات إذا كان هو المتسبب في هذا الخلل، كما يلتزم بكافة الأضرار التي تنجم عن تأخره في الإبلاغ عن الخلل، وبالمحافظة على سلامة العين ونظافتها.',
  'التأخير في الدفع: في حالة التأخير في دفع الأجرة في ميعاد استحقاقها يُفسخ هذا العقد فوراً من تلقاء نفسه بدون حاجة إلى تنبيه أو إعذار أو إنذار، ويحق للمؤجر رفع دعوى بالإخلاء بمجرد التثبت من التأخير في الدفع، مع إلزامه بتعويض مناسب عن باقي مدة العقد.',
  'لا يجوز للمستأجر أن يضع في المكان المؤجر مواد ملتهبة أو مضرة بالصحة أو من شأنها تهديد سلامة العقار، والمستأجر مسؤول قِبَل المؤجر عن كل حريق يحدث في المكان المؤجر مهما كانت الأسباب، ولا يحق للمستأجر اعتبار المالك مسؤولاً عن تسرب المياه ولا عن تعدي الغير لمنعه من الانتفاع بالمكان المؤجر، وله أن يرجع على المعتدي مباشرة وباسمه الخاص وتحت مسؤوليته.',
  'يلتزم ويتعهد الطرف الثاني بإخلاء العين المؤجرة في حالة طلب الطرف الأول منه ذلك.',
  'كل ما لم يرد به نص في هذا العقد يخضع لأحكام وقوانين {الدولة}.',
  'يقر الطرف الثاني بأنه اطلع على كافة بنود وشروط هذا العقد، وبالتالي أصبح ملتزماً بها بعد التوقيع.',
  'حُرر هذا العقد من نسختين، بيد كل طرف نسخة.',
];
const CL_KEYS = ['الوحدة', 'العنوان', 'الإيجار', 'الإيجار_كتابة', 'نوع_الإيجار', 'الفترة', 'الموعد', 'حالات', 'الضريبة', 'التأمين', 'الغرض', 'المدة', 'التكاليف', 'الدولة'];
const clTpl = () => { const c = peRaw().clauses; return Array.isArray(c) && c.length ? c.map(String) : CL_DEF; };
function clValues(l) {
  const u = unit(l.unitId) || {}, p = prop(u.propId) || {}, subs = u.split ? subUnits(u) : [], pa = parentOf(u);
  const where = [utName(u), 'رقم ' + (u.no || ''), floorName(u.floor)].filter(Boolean).join(' ')
    + (pa ? '، جزء من الشقة ' + pa.no : '') + (subs.length ? '، بكل وحداتها: ' + subs.map(x => x.no).join('، ') : '');
  const months = l.end ? (() => { const a = pd(l.start), b = pd(addD(l.end, 1)); return a.getDate() === b.getDate() ? (b.getFullYear() - a.getFullYear()) * 12 + b.getMonth() - a.getMonth() : 0; })() : 0;
  const len = months === 12 ? 'سنة واحدة' : months === 24 ? 'سنتان' : months === 1 ? 'شهر واحد' : months === 2 ? 'شهران' : months > 2 && months < 11 ? months + ' أشهر' : months ? months + ' شهراً' : l.end ? nights(l.start, addD(l.end, 1)) + ' يوماً' : '';
  const by = who => COST_KEYS.filter(([k]) => costWho(l, k) === who).map(([, full]) => full).join('، ');
  const costs = [['tenant', 'وعلى الطرف الثاني أيضاً'], ['incl', 'ويشمل الإيجار'], ['owner', 'وعلى المالك']].map(([w, t]) => by(w) ? t + ': ' + by(w) + '.' : '').filter(Boolean).join(' ');
  return {
    'الوحدة': where, 'العنوان': [p.name, addrLine(p), p.paci ? paciL(p, 1) + ' ' + p.paci : ''].filter(Boolean).join('، '),
    'الإيجار': kdc(rent0(l)), 'الإيجار_كتابة': tafq(rent0(l)), 'نوع_الإيجار': PER[perOf(l)].l, 'الفترة': PER[perOf(l)].u,
    'الموعد': clPay(l),
    'حالات': clCases(l),
    'الضريبة': !(l.tax && +l.tax.r > 0) ? '' : (t => ' وتُضاف إليه ' + taxLbl(+l.tax.r) + (l.tax.from > l.start ? ' اعتباراً من ' + dmy(l.tax.from) : '') + ' وقدرها ' + kdc(t) + '، فيصبح المستحق كل ' + PER[perOf(l)].u + ' ' + kdc(num(rent0(l) + t)) + ' (' + tafq(num(rent0(l) + t)) + ').')(taxOf(rent0(l), +l.tax.r)),
    'التأمين': !num(l.deposit) ? '' : (l.depPlan || []).length ? ' ومقدار التأمين ' + kdc(l.deposit) + ' يُسدَّد على أقساط: ' + l.depPlan.map(x => kdc(x.a) + ' في ' + dmy(x.d)).join('، و') + '، ويُرد عند الإخلاء بعد خصم ما عليه.' : ' وقد دفع تأميناً قدره ' + kdc(l.deposit) + ' يُرد عند الإخلاء بعد خصم ما عليه.',
    'الغرض': l.purpose || '............', 'المدة': l.end ? 'مدة الإيجار ' + len + ' تبدأ من ' + dmy(l.start) + hjP(l.start) + ' وتنتهي في ' + dmy(l.end) + hjP(l.end) : 'مدة الإيجار مفتوحة تبدأ من ' + dmy(l.start) + hjP(l.start),
    'التكاليف': costs, 'الدولة': LOC.c === 'KW' ? 'دولة الكويت' : LOC.c === 'XX' ? 'البلد الذي يقع فيه العقار' : CTRY[LOC.c][0]
  };
}
const hjP = d => HJ() ? ' (' + hj(d) + ')' : '';
// بنود عدّلها المكتب قبل 0.48.0 ليس فيها {الضريبة}: تُلحق بآخر بند فيه مبلغ الإيجار حتى لا يُطبع عقد بلا ضريبته
const clTax = (a, key = '{الضريبة}') => { if (a.some(c => c.includes(key))) return a; let i = -1; a.forEach((c, k) => { if (c.includes('{الإيجار}')) i = k; }); return i < 0 ? [...a, 'إيجار العين {الإيجار}.' + key] : a.map((c, k) => k === i ? c + key : c); };
// موعد الدفع في نص العقد (0.83.0): لا يُكتب إلا لعقد يحمل موعده وفيه يوم محدد أو مهلة، فلا يتغير نص عقد مسجل قبل ذلك
const clPay = l => { const p = DUE.pay(l.pay); return !l.pay || !(p.d || p.g) ? '' : ' ويستحق الإيجار ' + (p.d ? 'يوم ' + p.d + ' من الشهر' : 'في اليوم المقابل لبداية العقد') + (p.g ? '، ' + gTxt(p.g).replace('ومهلة', 'وللطرف الثاني مهلة') + ' بعده' : '') + '، وآخر موعد لأول دفعة ' + dmy(lastDay(l, l.start)) + '.'; };
// نص الحالات الخاصة: لا يُكتب إلا لعقد فيه شيء منها
function clCases(l) {
  const free = RENT.live(l.free), steps = RENT.live(l.steps).filter(x => stepDay(l, x) > l.start).sort((a, b) => a.from.localeCompare(b.from)), first = RENT.part(l, 0, cutEnd(l)), last = l.end ? RENT.part(l, dueK(l, l.end), cutEnd(l)) : {};
  return (free.length ? ' ويُعفى الطرف الثاني من الإيجار مدة ' + free.map(freeTxt).join('، ومدة ') + '.' : '')
    + (steps.length ? ' ويكون الإيجار ' + steps.map(x => kdc(x.rent) + ' اعتباراً من ' + dmy(stepDay(l, x))).join('، ثم ') + '.' : '')
    + (l.cal && RENT.stubs(l) ? ' وتُسدَّد الأجرة عن الأيام المتبقية من الشهر الأول، ثم تستحق الدفعات في أول كل فترة تبدأ مع أول الشهر.' : '')
    + (first.days || last.days ? ' ويُحسب الشهر المكسور بعدد أيامه: إيجار الشهر × الأيام ÷ أيام ذلك الشهر.' : '')
    + (l.ntc ? ' وعلى الطرف الثاني إذا رغب في الإخلاء قبل نهاية العقد أن يبلغ الطرف الأول كتابةً في موعد أقصاه يوم ' + l.ntc + ' من الشهر الذي يخلي فيه، وإلا استحق عليه إيجار الشهر التالي.' : '');
}
const clFill = l => { const v = clValues(l); let a = clTpl(); if (v['الضريبة']) a = clTax(a); if (v['الموعد']) a = clTax(a, '{الموعد}'); if (v['حالات']) a = clTax(a, '{حالات}'); if (DUE.pay(l.pay).d) a = a.map(c => c.replace('في أول كل {الفترة} مقدماً', 'مقدماً عن كل {الفترة}')); return a.map(c => c.replace(/\{([^{}]+)\}/g, (m, k) => k in v ? v[k] : m)); };
// نص العقد كما يُعرض ويُطبع. المعتمَد بتوقيع يبقى ببنوده المحفوظة يوم اعتماده
function leaseText(l) {
  const u = unit(l.unitId) || {}, p = prop(u.propId) || {}, t = ten(l.tenantId) || {}, pa = parentOf(u), d = S.docs[leaseDocId(l.id)];
  const day = String((l.created || {}).at || l.start).slice(0, 10), own = p.owner || orgName(), co = t.kind === 'شركة';
  const parties = [
    'إنه في يوم ' + DAYN[pd(day).getDay()] + ' الموافق ' + dmy(day) + hjP(day) + '، تم الاتفاق بين كل من:',
    'أولاً: الطرف الأول (المؤجر): ' + own + (p.owner && orgName() && orgName() !== p.owner ? '، ويمثله ' + orgName() : '') + '.',
    'ثانياً: الطرف الثاني (المستأجر): ' + [t.name || '', co ? 'شركة' : t.civil ? idL(t.civil) + ' ' + idT(t.civil) : '', t.nat ? 'الجنسية ' + t.nat : '', t.phone ? 'هاتف \u2066' + t.phone + '\u2069' : ''].filter(Boolean).join('، ') + '.',
  ];
  const meter = (pa || u).elec;
  return { day, own, parties, clauses: d && d.signed && (d.snap || {}).clauses || (d && d.clauses) || clFill(l), meter: meter ? 'رقم عداد الكهرباء: ' + meter : '' };
}
const leaseSignedOld = d => !!(d && d.signed && !(d.snap || {}).clauses);
function clausesSection() {
  const row = t => `<div class="cl-row"><b></b><textarea class="cl-t" rows="3">${esc(t)}</textarea><button type="button" class="btn sm alt" data-act="clDel">حذف</button></div>`;
  return `<section class="card pad"><div class="bar to-foot"><h2 style="margin:0">بنود العقد</h2><button class="btn" data-act="clSave">حفظ البنود</button><button class="btn alt" data-act="clAdd">إضافة بند</button><button class="btn alt" data-act="clReset">البنود الأصلية</button></div>
    <p class="cl-keys">تُملأ تلقائياً من العقد: ${CL_KEYS.map(k => `<bdi>{${k}}</bdi>`).join(' ')}</p><div class="cl-list" id="clList">${clTpl().map(row).join('')}</div></section>`;
}
async function saveClauses(list) {
  if (SY.ro) { toast('للمشاهدة فقط'); return; }
  const a = list || [...document.querySelectorAll('#clList .cl-t')].map(x => x.value.trim()).filter(Boolean);
  if (!a.length) { need('#clList .cl-t', 'اكتب بنداً واحداً على الأقل'); return; }
  const pr = { ...peRaw(), clauses: a }; if (JSON.stringify(a) === JSON.stringify(CL_DEF)) delete pr.clauses;
  if (JSON.stringify(pr).length > 18000) { toast('البنود أطول من المسموح، اختصرها', 'err'); return; }
  try { await officePut({ pr }); } catch (e) { toast('تعذّر الحفظ: ' + e.message, 'err'); return; }
  toast(list ? 'تم الرجوع إلى البنود الأصلية' : 'تم حفظ بنود العقد (' + a.length + ')'); render();
}

/* ---------- طباعة عقد الإيجار ---------- */
let ldId = '';
function vLeaseDoc() {
  const l = S.leases[ldId]; if (!l) return emptyBox('اختر العقد من بطاقة المستأجر أو الوحدة ثم «طباعة العقد».', '<a class="btn" href="#leases">العقود</a>');
  const u = unit(l.unitId), t = ten(l.tenantId) || {}, x = leaseText(l);
  return `<div class="bar no-print"><div><h1>${esc(noW('عقد إيجار', l))}</h1><span class="mute">${esc(t.name || '')} · ${esc(unitLabel(u))}</span></div><div class="acts"><button class="btn" data-act="print">طباعة</button><button class="btn alt" data-act="doc" data-id="${esc(leaseDocId(l.id))}">المستند</button></div></div>
  <div class="stmt ldoc"><div class="head"><div><h2>عقد إيجار</h2><div class="mute">رقم العقد <b>${esc(noS(l))}</b> · تاريخ التحرير ${esc(dmy(x.day) + hjS(x.day))}</div></div><div class="mute">${esc(orgName())}</div></div>
  ${x.parties.map(p => `<p>${esc(p)}</p>`).join('')}<h3>على ما يأتي</h3>
  <ol class="cl">${x.clauses.map(c => `<li>${esc(bidiD(c))}</li>`).join('')}</ol>
  ${x.meter ? `<p>${esc(x.meter)}</p>` : ''}${l.notes ? `<h3>شروط خاصة</h3><p>${esc(l.notes)}</p>` : ''}
  <div class="sig"><div>الطرف الأول (المؤجر)<br>الاسم والتوقيع والختم</div><div>الطرف الثاني (المستأجر)<br>الاسم والتوقيع</div></div>${docMark(leaseDocId(l.id))}</div>`;
}
// تأكيد الحجز على الشاشة (0.13.0). المطبوع يبنيه peDoc
let bkdId = '';
function vBkDoc() {
  const l = S.leases[bkdId]; if (!l || !isBk(l)) return emptyBox('اختر الحجز من التقويم أو بطاقة الضيف ثم «تأكيد الحجز».', '<a class="btn" href="#home">الرئيسية</a>');
  const u = unit(l.unitId), t = ten(l.tenantId) || {}, r = bkRem(l), paid = num(idx().paid[l.id] || 0), f = factH;
  const wa = 'https://wa.me/' + (t.phone ? waNum(t.phone) : '') + '?text=' + encodeURIComponent(bkText(l));
  return `<div class="bar no-print"><div><h1>${esc(withNo('تأكيد الحجز', l.no))}</h1><span class="mute">${esc(t.name || '')} · ${esc(unitLabel(u))}</span></div><div class="acts"><button class="btn" data-act="bkPrint">طباعة</button><button class="btn alt" data-act="doc" data-id="${esc(leaseDocId(l.id))}">المستند</button><a class="btn wa" href="${esc(wa)}" target="_blank" rel="noopener">${WA_ICON}إرسال واتساب</a></div></div>
  <div class="qc"><div class="rcpt-wrap"><div class="stmt rcpt"><div class="head rcpt-hd"><div><h2>${bkOff(l) ? 'إلغاء حجز' : 'تأكيد حجز'}</h2><div class="mute">رقم الحجز <b>${esc(l.no || '')}</b> · تاريخ الإصدار ${esc(dmy(today()))}</div><div class="mute">${esc(orgName())}</div></div>
  <div class="rcpt-amt">${kdc(l.rent)}${tafqHtml(l.rent)}</div></div>
  <dl class="facts">${f('الضيف', '<b>' + esc(t.name || '') + '</b>')}${f('الهاتف', t.phone ? `<bdi dir="ltr">${esc(t.phone)}</bdi>` : '')}${f('المكان', esc(unitLabel(u)))}${f('نوع الإيجار', esc(perName(l)))}
  ${f('الدخول', esc(DAYN[pd(l.start).getDay()] + ' ' + dmy(l.start) + hjP(l.start) + (l.bk.inT ? ' الساعة ' + l.bk.inT : '')))}${f('الخروج', esc(DAYN[pd(bkOut(l)).getDay()] + ' ' + dmy(bkOut(l)) + hjP(bkOut(l)) + (l.bk.outT ? ' الساعة ' + l.bk.outT : '')))}${f('عدد الليالي', String(nights(l.start, bkOut(l))))}
  ${f('المدفوع', kdc(paid))}${bkOff(l) ? f('أُلغي في', esc(dmy(l.bk.cancel.date))) : f('المتبقي', r > EPS ? kdc(r) + ' يُدفع يوم الدخول' : 'لا يوجد، مدفوع بالكامل', r > EPS ? 'late' : 'ok')}${f('التأمين المسترد', l.deposit ? kdc(l.deposit) + ' يُرد بعد الخروج وفحص المكان' : '')}${l.notes ? f('ملاحظات', esc(l.notes)) : ''}</dl>
  <div class="rcpt-sign"><span>توقيع الضيف: ............................</span><span>الختم</span></div>${docMark(leaseDocId(l.id))}</div></div></div>`;
}
function vLeases() {
  const all = L('leases').filter(l => inProp(l, pSel)); let ls = all.filter(l => !isBk(l)); const t = today();
  if (lF === 'on') ls = ls.filter(l => leaseOn(l) && !heldOn(l)); else if (lF === 'held') ls = ls.filter(l => heldOn(l)); else if (lF === 'soon') ls = ls.filter(l => !lMoved(l) && !swNew(l) && l.end && l.end >= t && l.end <= addD(t, 60)); else if (lF === 'late') ls = ls.filter(l => lateA(l) > EPS);
  const bks = Object.values(S.leases).filter(l => isBk(l) && !inArch(l) && inProp(l, pSel)), off = Object.values(S.leases).filter(l => !isBk(l) && l.void && !inArch(l) && inProp(l, pSel)); if (lF === 'void') ls = off;
  return `<div class="bar"><div><h1>العقود</h1><span class="mute">${L('leases').filter(l => !isBk(l) && leaseOn(l) && !heldOn(l) && inProp(l, pSel)).length} عقد ساري${pSel ? ' في ' + esc(prop(pSel)?.name) : ''}</span></div><button class="btn" data-act="addLease">عقد جديد</button></div>
  ${propPicker(lF === 'held' ? 'عقد منتهٍ' : 'عقد ساري', pid => L('leases').filter(l => !isBk(l) && leaseOn(l) && heldOn(l) === (lF === 'held') && inProp(l, pid)).length)}
  <div class="tabs pg-tabs" role="tablist">${[['on', 'السارية'], ...(lF === 'held' || all.some(l => heldOn(l)) ? [['held', HELD]] : []), ['soon', 'تنتهي خلال 60 يوماً'], ['late', 'عليها متأخرات'], ['all', 'الكل'], ...(bks.length ? [['bk', 'الحجوزات القصيرة']] : []), ...(off.length || lF === 'void' ? [['void', 'الملغاة']] : [])].map(([k, tt]) => `<button role="tab" class="${lF === k ? 'on' : ''}" data-act="lf" data-id="${k}">${tt}</button>`).join('')}</div>${lF === 'bk' ? bkTable(bks, pSel && L('leases').some(isBk)) : leasesTable(ls, lF + '|' + pSel, L('leases').some(l => !isBk(l)))}`;
}
let fmKind = '', fmProp = '', fmMonth = '', fmVoid = '';
// مجاميع الحركات من مكان واحد للبطاقات والصفوف والتصدير والطباعة. الملغى لا يدخل في أي مجموع وإن كان معروضاً
function txSums(xs) {
  const by = k => num(sum(xs.filter(t => t.kind === k && !t.void), t => t.amount)), i = by('in'), o = by('out');
  return { i, o, note: xs.some(t => t.void) ? ' (بلا الملغاة)' : '', rows: [...(fmKind !== 'out' ? [['المقبوضات', i, 'ok']] : []), ...(fmKind !== 'in' ? [['المصروفات', o, 'late']] : []), ...(fmKind ? [] : [['الصافي', num(i - o), 'info']])] };
}
function txKpis(xs) { const s = txSums(xs), c = (k, t, v) => `<div class="kpi">${st(k, t)}<b>${kd(v)}</b><small>${CUR} · إجمالي النتائج</small></div>`; return c('ok', 'المقبوضات', s.i) + c('late', 'المصروفات', s.o) + c('info', 'الصافي', num(s.i - s.o)); }
function vMoney() {
  let tx = fmVoid && isMgr() ? allTx().filter(x => !inArch(x)) : L('txns'); if (fmKind) tx = tx.filter(t => t.kind === fmKind); if (fmProp) tx = tx.filter(t => t.propId === fmProp); if (fmMonth) tx = tx.filter(t => monthKey(t.date) === fmMonth);
  tx.sort((a, b) => b.date.localeCompare(a.date) || String(b.no).localeCompare(String(a.no)));
  const mks = [...new Set(L('txns').map(t => monthKey(t.date)))].sort().reverse().map(k => ({ v: k, t: monthName(k) }));
  return `<div class="bar"><div><h1>المقبوضات والمصروفات</h1></div><div class="acts"><button class="btn" data-act="addIn">سند قبض</button><button class="btn alt" data-act="addOut">سند صرف</button></div></div>
  <div class="tabs pg-tabs" role="tablist">${[['', 'الكل'], ['in', 'المقبوضات'], ['out', 'المصروفات']].map(([k, n]) => `<button role="tab" aria-selected="${fmKind === k}" class="${fmKind === k ? 'on' : ''}" data-act="fmK" data-id="${k}">${n}</button>`).join('')}</div>
  <div class="fsel">${isMgr() ? `<label>الملغاة<select id="fmVoid">${opts([{ v: '1', t: 'تُعرض' }], fmVoid, 'مخفية')}</select></label>` : ''}<label>العقار<select id="fmProp">${opts(propOptsA(), fmProp, 'كل العقارات')}</select></label><label>الشهر<select id="fmMonth">${opts(mks, fmMonth, 'كل الأشهر')}</select></label></div>
  <div class="kpis" id="fmKpis">${txKpis(tx)}</div>
  ${txTable(tx, [fmKind, fmProp, fmMonth, fmVoid].join('|'), { of: txSums, cards: xs => { const k = $('#fmKpis'); if (k) k.innerHTML = txKpis(xs); } }, L('txns').length)}`;
}
let fMs = 'openish';
function vMaint() {
  let ms = L('maint'); if (fMs) ms = ms.filter(m => fMs === 'openish' ? m.status !== 'done' : m.status === fMs);
  return `<div class="bar"><div><h1>الصيانة</h1><span class="mute">${L('maint').filter(m => m.status !== 'done').length} طلب مفتوح في كل العقارات</span></div><button class="btn" data-act="addMaint">طلب صيانة</button></div>
  <div class="fsel"><label>الحالة<select id="fMs">${opts([{ v: 'openish', t: 'المفتوحة فقط' }, { v: 'open', t: 'جديد' }, { v: 'prog', t: 'قيد التنفيذ' }, { v: 'done', t: 'منجز' }], fMs, 'الكل')}</select></label></div>${maintTable(ms, true, L('maint').length, fMs)}`;
}
let stK = 'tenant', stId = '', stFrom = '', stTo = '';
function vStatements() {
  const y = today().slice(0, 4); if (!stFrom) stFrom = y + '-01-01'; if (!stTo) stTo = today();
  const ents = stK === 'tenant' ? tenOpts() : stK === 'unit' ? unitOptsA() : propOptsA(); if (!ents.some(e => e.v === stId)) stId = ents[0]?.v || '';
  return `<div class="bar"><h1>كشوف الحساب</h1><button class="btn alt no-print" data-act="print">طباعة</button></div>
  <div class="tabs pg-tabs" role="tablist">${[['tenant', 'كشف مستأجر'], ['unit', 'كشف وحدة'], ['prop', 'كشف عقار'], ['rev', 'المراجعة'], ...(hasTax() || stK === 'tax' ? [['tax', 'الضريبة']] : [])].map(([k, n]) => `<button role="tab" aria-selected="${stK === k}" class="${stK === k ? 'on' : ''}" data-act="stKt" data-id="${k}">${n}</button>`).join('')}</div>
  ${stK === 'rev' ? reviewReport() : stK === 'tax' ? taxReport() : `<div class="fsel"><label>${stK === 'tenant' ? 'المستأجر' : stK === 'unit' ? 'الوحدة' : 'العقار'}<select id="stId"${stK === 'tenant' ? ' data-pick="المستأجر"' : ''}>${opts(ents, stId)}</select></label><label>من<input type="date" id="stFrom" value="${esc(stFrom)}"></label><label>إلى<input type="date" id="stTo" value="${esc(stTo)}"></label></div>
  ${stId ? statement() : emptyBox('لا توجد بيانات لإصدار كشف.')}`}`;
}
// تقرير المراجعة (بند 22): كل ما تأخر توقيعه عن المهلة، بعدده لكل نوع وقائمته
let rvProp = '';
function reviewReport() {
  const gs = sigReview(docVisible(allDocs()).filter(d => !rvProp || d.propId === rvProp)), c = sigCfg();
  const from = (g, d) => String(g.k === 'resign' ? (d.created || {}).at || d.date : d.printedAt).slice(0, 10);
  const rows = gs.flatMap(g => g.ls.map(d => ({ g, d, day: from(g, d) }))).sort((a, b) => a.day.localeCompare(b.day));
  const cards = gs.filter(g => g.ls.length || ['c', 'voucher', 'resign'].includes(g.k));
  const note = `المهلة بعد الطباعة: ${c.c} يوم للعقود، و${c.v} يوم للسندات. وما عُدّل بعد توقيعه يظهر فوراً.`;
  stDoc = { title: 'تقرير المراجعة: مستندات تحتاج توقيعاً', blocks: [
    { type: 'fields', cols: 2, items: peF([['العقار', rvProp ? prop(rvProp)?.name : 'كل العقارات', '', 1]]) },
    { type: 'fields', cols: peCols(), items: cards.map(g => ({ label: g.t, value: String(g.ls.length) })) },
    ...(rows.length ? [{ type: 'table', columns: [{ key: 's', label: 'المطلوب' }, { key: 'n', label: 'المستند', main: 1 }, { key: 'p', label: 'المستأجر / الطرف' }, { key: 'w', label: 'العقار / الوحدة' }, { key: 'd', label: 'التاريخ', kind: 'date' }, { key: 'a', label: 'مضى (يوم)' }],
      rows: rows.map(({ g, d, day }) => ({ s: g.one, n: d.title + ' ' + (d.no || ''), p: docParty(d), w: docWhere(d), d: day, a: String(daysFrom(day)) })) }] : []),
    { type: 'note', text: note + ' عدد المستندات: ' + rows.length }] };
  return `<div class="rv"><div class="kpis">${cards.map(g => `<div class="kpi">${st(g.ls.length ? 'vac' : 'ok', g.t)}<b>${g.ls.length}</b></div>`).join('')}</div>
  <h2>مستندات تحتاج توقيعاً</h2>
  <div class="fsel"><label>العقار<select id="rvProp">${opts(propOpts(), rvProp, 'الكل')}</select></label></div>
  ${rows.length ? pagedBox(['المطلوب', 'المستند', 'المستأجر / الطرف', 'العقار / الوحدة', 'التاريخ', 'مضى (يوم)'], rows.map(({ g, d, day }) => `<tr class="click" data-act="doc" data-id="${esc(d.id)}"><td>${st('vac', g.one)}</td><td><b>${esc(d.title)} <bdi>${esc(d.no || '')}</bdi></b></td><td>${esc(docParty(d))}</td><td>${esc(docWhere(d))}</td><td class="n">${esc(dmy(day))}</td><td class="n">${daysFrom(day)}</td></tr>`), x => x, rvProp, null, 'review') : emptyBox('لا توجد مستندات متأخرة عن التوقيع.')}</div>`;
}
// تقرير الضريبة المحصّلة (0.50.0): نصيب الضريبة من كل سند قبض إيجار في الفترة، بالسند أو مجمّعاً بالشهر أو العقار
const hasTax = () => taxCfg().on || L('leases').some(l => l.tax) || L('txns').some(x => x.vat);
let txProp = '', txBy = 'v', txPer = 'q', txFrom = '', txTo = '';
const TXPER = [['m', 'هذا الشهر'], ['m1', 'الشهر الماضي'], ['q', 'هذا الربع'], ['q1', 'الربع الماضي'], ['y', 'هذه السنة'], ['y1', 'السنة الماضية'], ['', 'فترة أخرى']];
function txSpan(k) {
  const t = today(), n = { m: 1, q: 3, y: 12 }[k[0]], m0 = Math.floor((+t.slice(5, 7) - 1) / n) * n + 1, a = addM(t.slice(0, 5) + String(m0).padStart(2, '0') + '-01', k[1] ? -n : 0);
  txFrom = a; txTo = addD(addM(a, n), -1);
}
function taxRows(from, to, pid) {
  const by = {}; L('txns').forEach(x => { if (x.kind === 'in' && x.leaseId) (by[x.leaseId] = by[x.leaseId] || []).push(x); });
  return Object.values(by).flatMap(txs => txs.filter(x => x.date >= from && x.date <= to && (!pid || (unit(x.unitId) || {}).propId === pid || x.propId === pid)).map(x => ({ x, v: voucherTax(x, txs) })).filter(r => r.v))
    .sort((a, b) => b.x.date.localeCompare(a.x.date) || String(b.x.no).localeCompare(String(a.x.no), 'ar', { numeric: true }));
}
function taxReport() {
  if (!txFrom || !txTo) txSpan(txPer || 'q');
  const bad = txFrom > txTo, rows = bad ? [] : taxRows(txFrom, txTo, txProp), S3 = rs => { const g = num(sum(rs, r => r.x.amount)), t = num(sum(rs, r => r.v.a)); return { g, t, n: num(g - t) }; }, T = S3(rows);
  const due = bad ? 0 : num(sum(L('leases').filter(l => l.tax && inProp(l, txProp)), l => sum(charges(l, txTo).filter(c => c.date >= txFrom), c => c.tax || 0)));
  const pn = r => (prop((unit(r.x.unitId) || {}).propId || r.x.propId) || {}).name || '', key = txBy === 'm' ? r => monthKey(r.x.date) : pn, grp = {};
  if (txBy !== 'v') rows.forEach(r => (grp[key(r)] = grp[key(r)] || []).push(r));
  const G = Object.entries(grp).sort((a, b) => txBy === 'm' ? b[0].localeCompare(a[0]) : a[0].localeCompare(b[0], 'ar')).map(([k, rs]) => ({ k: txBy === 'm' ? monthName(k) : k, c: rs.length, ...S3(rs) }));
  const cards = [['المحصّل مع الضريبة', T.g, 'ink'], ['قبل الضريبة', T.n, 'ink'], ['الضريبة المحصّلة', T.t, 'ok'], ['الضريبة المستحقة', due, 'info']];
  const note = 'المحصّلة: نصيب الضريبة من سندات القبض المؤرخة في الفترة. المستحقة: ضريبة الإيجارات التي حلّ موعدها فيها، دُفعت أو لم تُدفع.', gh = txBy === 'm' ? 'الشهر' : 'العقار';
  const mc = [{ key: 'n', label: 'قبل الضريبة', kind: 'money' }, { key: 't', label: 'الضريبة', kind: 'money' }, { key: 'g', label: 'المحصّل', kind: 'money' }];
  stDoc = { title: 'تقرير ضريبة الإيجار المحصّلة', period: { from: txFrom, to: txTo }, blocks: [
    { type: 'fields', cols: 2, items: peF([['العقار', txProp ? prop(txProp)?.name : 'كل العقارات', '', 1]]) },
    { type: 'fields', cols: peCols(), items: cards.map(([label, value]) => ({ label, value, kind: 'money' })) },
    ...(!rows.length ? [] : [txBy === 'v'
      ? { type: 'table', columns: [{ key: 'd', label: 'التاريخ', kind: 'date' }, { key: 'no', label: 'السند' }, { key: 'p', label: 'المستأجر', main: 1 }, { key: 'w', label: 'العقار / الوحدة' }, { key: 'r', label: 'النسبة' }, ...mc],
        rows: rows.map(({ x, v }) => ({ d: x.date, no: x.no || '', p: ten(x.tenantId)?.name || '', w: unitLabel(unit(x.unitId)), r: v.r + '%', n: num(x.amount - v.a), t: v.a, g: num(x.amount) })), totals: { w: 'الإجمالي', n: T.n, t: T.t, g: T.g } }
      : { type: 'table', columns: [{ key: 'k', label: gh, main: 1 }, { key: 'c', label: 'عدد السندات' }, ...mc], rows: G.map(r => ({ ...r, c: String(r.c) })), totals: { k: 'الإجمالي', c: String(rows.length), n: T.n, t: T.t, g: T.g } }]),
    { type: 'note', text: note }] };
  const m3 = r => [r.n, r.t, r.g].map((v, i) => `<td class="n">${i === 1 ? '<b>' + kd(v) + '</b>' : kd(v)}</td>`).join(''), mh = ['قبل الضريبة', 'الضريبة', 'المحصّل'];
  return `<div class="rv tx-r"><div class="fsel"><label>الفترة<select id="txPer">${TXPER.map(([v, t]) => `<option value="${v}"${v === txPer ? ' selected' : ''}>${t}</option>`).join('')}</select></label><label>العرض<select id="txBy">${[['v', 'بالسند'], ['m', 'بالشهر'], ['p', 'بالعقار']].map(([v, t]) => `<option value="${v}"${v === txBy ? ' selected' : ''}>${t}</option>`).join('')}</select></label><label>من<input type="date" id="txFrom" value="${esc(txFrom)}"></label><label>إلى<input type="date" id="txTo" value="${esc(txTo)}"></label></div>
  <div class="kpis">${cards.map(([k, v, c]) => `<div class="kpi">${st(c, k)}<b>${kdc(v)}</b></div>`).join('')}</div><p class="tax-n">${note}</p>
  <h2>تقرير ضريبة الإيجار المحصّلة</h2>
  <div class="fsel"><label>العقار<select id="txProp">${opts(propOptsA(), txProp, 'الكل')}</select></label></div>
  ${bad ? emptyBox('تاريخ البداية بعد النهاية.') : !rows.length ? emptyBox('لا توجد ضريبة محصّلة في هذه الفترة.') : txBy === 'v'
    ? pagedBox(['التاريخ', 'السند', 'المستأجر', 'العقار / الوحدة', 'النسبة', ...mh], rows.map(({ x, v }) => `<tr class="click" data-act="doc" data-id="t-${esc(x.id)}"><td class="n">${esc(dmy(x.date))}</td><td><bdi>${esc(x.no || '')}</bdi></td><td>${esc(ten(x.tenantId)?.name || '')}</td><td>${esc(unitLabel(unit(x.unitId)))}</td><td class="n">${v.r}%</td>${m3({ n: num(x.amount - v.a), t: v.a, g: num(x.amount) })}</tr>`), x => x, [txFrom, txTo, txProp].join('|'), null, 'taxv')
    : tableBox([gh, 'عدد السندات', ...mh], G.map(r => `<tr><td><b>${esc(r.k)}</b></td><td class="n">${r.c}</td>${m3(r)}</tr>`).join(''), null, 'taxg')}</div>`;
}
let stDoc = null; // نفس بيانات الكشف المعروض، بشكل مستند محرك الطباعة
/* التأمين في كل كشف من هنا (0.76.0)، والقاعدة في assets/ledger.js. ls عقود النطاق وtxs سنداته */
function depOf(ls, txs, from = '', to = '9999-12-31') {
  const base = l => ({ tenantId: l.tenantId, unitId: l.unitId, no: '' }), carry = [], cuts = [];
  ls.forEach(l => {
    const own = () => L('txns').filter(x => x.leaseId === l.id && LED.isDep(x)), t0 = own(), c0 = [], k0 = [];
    // عقد استلمنا إدارته وتأمينه عندنا بلا سند. ما حلّ محل عقد آخر تأمينه محسوب على الأول
    if (l.mgFrom && !isBk(l) && num(l.deposit) > 0 && depAt(l) === 'us' && !t0.some(x => x.kind === 'in') && !swOld(l)) c0.push({ ...base(l), date: l.mgFrom, amount: num(l.deposit), desc: 'مستلم مع العقد ' + (l.no || '') + ' بلا سند' });
    const k = isBk(l) && l.bk.secCut; if (k && num(k.amount) > 0) k0.push({ ...base(l), date: t0.filter(x => x.kind === 'out').map(x => x.date).sort().pop() || (bkOut(l) < today() ? bkOut(l) : today()), amount: num(k.amount), desc: 'خصم من التأمين: ' + (k.note || '') });
    // عقار سُلّمت تأميناته للجهة المستلمة
    const m = (S.props[(unit(l.unitId) || {}).propId] || {}).moved; if (m && m.dep === 'new' && leaseOn(l, addD(m.date, -1))) { const h = LED.deposit(t0, '', addD(m.date, -1), c0, k0).held; if (h > 0) k0.push({ ...base(l), date: m.date, amount: h, desc: 'سُلّم إلى ' + (m.to || '') }); }
    carry.push(...c0); cuts.push(...k0);
  });
  return LED.deposit(txs, from, to, carry, cuts);
}
// عقد سند «رد تأمين»: صاحب الاسم المكتوب، ثم أحدث عقد منتهٍ ما زال تأمينه عندنا، ثم الساري
function depLease(uId, d, payee) {
  const ls = L('leases').filter(l => l.unitId === uId && l.start <= d).sort((a, b) => b.start.localeCompare(a.start)), n = String(payee || '').trim(), h = l => depOf([l], L('txns').filter(x => x.leaseId === l.id)).held > 0;
  return (n && ls.find(l => (ten(l.tenantId) || {}).name === n)) || ls.find(l => !leaseOn(l, d) && h(l)) || ls.find(h) || ls[0] || null;
}
function depRows(r) {
  const ids = L('leases').filter(l => l.tenantId === r.tenantId && l.unitId === r.unitId), h = depOf(ids, L('txns').filter(x => ids.some(l => l.id === x.leaseId))).held;
  return [['المستأجر', ten(r.tenantId)?.name], ['التأمين المحتفظ به', kdc(h)], ['تنبيه', num(r.amount) > h + EPS ? 'المبلغ أكبر من التأمين المحتفظ به' : '']];
}
// قسم التأمين: للشاشة (html) وللطباعة (blocks). party للوحدة والعقار، وagreed سطر التأمين المكتوب في العقود السارية
function depPart(D, sig, party, agreed) {
  const has = D.rows.length || Math.abs(D.open) > EPS; if (!has && !agreed) return { html: '', blocks: [] };
  const desc = r => r.how === 'tx' ? (r.x.cat || '') + (r.x.note ? ' - ' + r.x.note : '') : r.x.desc, M = (key, label) => ({ key, label, kind: 'money' }), td = v => `<td class="n">${v}</td>`, gap = party ? '<td></td>' : '';
  const row = r => `<tr><td class="n">${esc(dmy(r.date))}</td><td>${esc(r.x.no || '')}</td><td>${esc(desc(r))}</td>${party ? `<td>${esc(party(r.x))}</td>` : ''}${td(r.plus ? kd(r.plus) : '')}${td(r.minus ? kd(r.minus) : '')}${td(kd(r.bal))}</tr>`;
  const H = ['التاريخ', 'السند', 'البيان', ...(party ? ['الطرف'] : []), 'محصّل', 'مردود أو مخصوم', 'المحتفظ به'];
  return { html: `<div class="st-sec"><h2>التأمين</h2>${has ? pagedBox(H, [`<tr><td></td><td></td><td>رصيد أول المدة</td>${gap}<td></td><td></td>${td(kd(D.open))}</tr>`, ...D.rows.map(row)], x => x, sig, null, 'stmtdep', `<tfoot><tr><td></td><td></td><td>الإجمالي</td>${gap}${td(kd(D.plus))}${td(kd(D.minus))}${td(kd(D.held))}</tr></tfoot>`) : ''}${agreed ? `<p class="tafq-l">${esc(agreed)}</p>` : ''}</div>`,
    blocks: [{ type: 'heading', text: 'التأمين' }, ...(has ? [{ type: 'table', columns: [{ key: 'd', label: 'التاريخ', kind: 'date' }, { key: 'n', label: 'السند', kind: 'ref' }, { key: 't', label: 'البيان', main: 1 }, ...(party ? [{ key: 'p', label: 'الطرف' }] : []), M('a', 'محصّل'), M('b', 'مردود أو مخصوم'), M('c', 'المحتفظ به')],
      rows: [{ t: 'رصيد أول المدة', c: D.open }, ...D.rows.map(r => ({ d: r.date, n: r.x.no || '', t: bidiD(desc(r)), p: party ? party(r.x) : '', a: r.plus || '', b: r.minus || '', c: r.bal }))], totals: { t: 'الإجمالي', a: D.plus, b: D.minus, c: D.held } }] : []), ...(agreed ? [{ type: 'note', text: agreed }] : [])] };
}
// التأمين المكتوب في العقود السارية، وما لم يُحصَّل منه
function depAgreed(ls) {
  return ls.filter(l => leaseOn(l) && !swNew(l) && num(l.deposit) > 0).map(l => { const o = swOld(l), g = o ? [o, l] : [l], got = depOf(g, L('txns').filter(x => g.some(q => q.id === x.leaseId) && x.kind === 'in')).plus, left = num(l.deposit - got);
    return 'التأمين في العقد ' + (l.no || '') + ': ' + kdTxt(l.deposit) + (depAt(l) !== 'us' ? ' لدى ' + DEPAT[depAt(l)] : left > EPS ? '، لم يُحصَّل منه ' + kdTxt(left) : ''); }).join(' · ');
}
function statement() {
  const brand = `<div class="mute">${esc(orgName())} · تاريخ الإصدار ${dmy(today())}</div>`;
  const kN = n => n < 6 ? n : n === 6 ? 3 : 4; // صفوف بطاقات متوازنة على الكمبيوتر
  const kp = (k, v) => `<div class="kpi">${st('ink', k)}<b style="font-size:var(--fs-h1)">${kdc(v)}</b></div>`;
  if (stK === 'tenant') {
    const t = ten(stId), ls = tenantLeases(stId), rows = [];
    // سطر لكل فترة: «إيجار ديسمبر» للشهري، «إيجار الربع من … إلى …» للدوري، وسطر واحد للحجز
    const cDesc = (l, c) => isBk(l) ? (c.off ? 'محتفظ به من حجز ملغى ' : 'حجز ' + nights(l.start, bkOut(l)) + ' ليلة ') + (l.no || '') + ' من ' + dmy(l.start) + ' إلى ' + dmy(bkOut(l)) : perOf(l) === 'm' || c.h ? 'إيجار ' + monthName(c.date.slice(0, 7)) + (c.h ? ' (بعد نهاية العقد)' : '') : PER[perOf(l)].l.replace(/ \(.*\)$/, '') + ' من ' + dmy(c.date) + ' إلى ' + dmy(perEnd(l, c.date, c.h, c.till));
    const tDesc = c => c.tax ? ' (منه ضريبة ' + kdc(c.tax) + ')' : '';
    ls.forEach(l => { charges(l, stTo).forEach(c => rows.push({ date: c.date, desc: cDesc(l, c) + rTxt(c) + adjTxt(c) + tDesc(c) + ' - ' + unitLabel(unit(l.unitId)), dr: c.amount, cr: 0 }));
      extras(l, stTo).forEach(x => rows.push({ date: x.date, desc: x.desc + ' - ' + unitLabel(unit(x.unitId || l.unitId)), ...(x.amount < 0 ? { dr: 0, cr: num(-x.amount) } : { dr: num(x.amount), cr: 0, ex: 1 }) })); });
    L('txns').filter(x => x.tenantId === stId && LED.isBack(x) && x.date <= stTo).forEach(x => rows.push({ date: x.date, desc: x.cat + ' - سند ' + (x.no || ''), dr: num(x.amount), cr: 0 }));
    const tx = L('txns').filter(x => x.tenantId === stId);
    tx.filter(LED.isPay).forEach(x => rows.push({ date: x.date, desc: x.cat + ' - سند ' + (x.no || '') + (x.note ? ' - ' + x.note : ''), dr: 0, cr: num(x.amount) }));
    const F = LED.run(rows.map(r => ({ ...r, plus: r.dr, minus: r.cr })), stFrom, stTo), shown = F.rows, open = F.open, dr = F.plus, cr = F.minus, bal = F.bal;
    const body = shown.map(r => `<tr><td class="n">${esc(dmy(r.date))}</td><td>${esc(r.desc)}</td><td class="n">${r.plus ? kd(r.plus) : ''}</td><td class="n">${r.minus ? kd(r.minus) : ''}</td><td class="n">${kd(r.bal)}</td></tr>`);
    // خارج الرصيد: التأمين في قسمه، والرسوم وغيرها في قسم وحدها، فيساوي كل إجمالي مجموع صفوفه
    const sig = [stK, stId, stFrom, stTo].join('|'), D = depOf(ls, tx, stFrom, stTo), dp = depPart(D, sig, null, depAgreed(ls)), ds = depSec(ls), O = LED.other(tx, stFrom, stTo), oDesc = x => (x.cat || '') + (x.note ? ' - ' + x.note : '');
    const oth = O.rows.length ? `<div class="st-sec"><h2>مبالغ خارج الرصيد</h2>${pagedBox(['التاريخ', 'السند', 'البيان', 'المبلغ'], O.rows.map(r => `<tr><td class="n">${esc(dmy(r.date))}</td><td>${esc(r.x.no || '')}</td><td>${esc(oDesc(r.x))}</td><td class="n">${kd(r.plus)}</td></tr>`), x => x, sig, null, 'stmtoth', `<tfoot><tr><td></td><td></td><td>الإجمالي</td><td class="n">${kd(O.plus)}</td></tr></tfoot>`)}</div>` : '';
    const dK = D.rows.length || D.open ? [['التأمين المحتفظ به', D.held]] : [];
    stDoc = { title: 'كشف حساب مستأجر', total: num(bal), blocks: [
      { type: 'fields', cols: 2, items: peF([['المستأجر', t?.name], [idL(t?.civil), idT(t?.civil), 'ref'], ['العقار / الوحدة', [...new Set(ls.filter(l => leaseOn(l)).map(l => unitLabel(unit(l.unitId))))].join('، ')]]) },
      { type: 'fields', cols: peCols(), items: peF([['رصيد أول المدة', num(open), 'money'], [shown.some(r => r.ex) ? 'المستحق (إيجار وإضافي)' : 'إيجارات مستحقة', num(dr), 'money'], ['المدفوع', num(cr), 'money'], ['الرصيد المستحق', num(bal), 'money'], ...dK.map(([k, v]) => [k, v, 'money'])]) },
      { type: 'table', columns: [{ key: 'd', label: 'التاريخ', kind: 'date' }, { key: 't', label: 'البيان' }, { key: 'a', label: 'مستحق', kind: 'money' }, { key: 'b', label: 'مدفوع', kind: 'money' }, { key: 'c', label: 'الرصيد', kind: 'money' }],
        rows: [{ t: 'رصيد أول المدة', c: num(open) }, ...shown.map(r => ({ d: r.date, t: bidiD(r.desc), a: r.plus || '', b: r.minus || '', c: r.bal }))], totals: { t: 'الإجمالي', a: num(dr), b: num(cr), c: num(bal) } },
      { type: 'note', text: 'الرصيد: ' + tafq(bal) + (bal < 0 ? ' (لصالح المستأجر)' : '') + '. الموجب مستحق على المستأجر.' }, ...dp.blocks, ...ds.blocks,
      ...(O.rows.length ? [{ type: 'heading', text: 'مبالغ خارج الرصيد' }, { type: 'table', columns: [{ key: 'd', label: 'التاريخ', kind: 'date' }, { key: 'n', label: 'السند', kind: 'ref' }, { key: 't', label: 'البيان', main: 1 }, { key: 'a', label: 'المبلغ', kind: 'money' }], rows: O.rows.map(r => ({ d: r.date, n: r.x.no || '', t: bidiD(oDesc(r.x)), a: r.plus })), totals: { t: 'الإجمالي', a: O.plus } }] : [])] };
    return `<div class="stmt st-t"><div class="head"><div><h2>كشف حساب مستأجر: ${esc(t?.name)}</h2><div class="mute">${t?.civil ? idL(t.civil) + ' ' + esc(idT(t.civil)) + ' · ' : ''}الفترة من ${esc(dmy(stFrom))} إلى ${esc(dmy(stTo))}</div></div>${brand}</div>
    <div class="kpis k${kN(4 + dK.length)}">${kp('رصيد أول المدة', open)}${kp(shown.some(r => r.ex) ? 'المستحق (إيجار وإضافي)' : 'إيجارات مستحقة', dr)}${kp('المدفوع', cr)}${kp('الرصيد المستحق', bal)}${dK.map(([k, v]) => kp(k, v)).join('')}</div><br>
    <div class="st-sec">${pagedBox(['التاريخ', 'البيان', 'مستحق', 'مدفوع', 'الرصيد'], [`<tr><td></td><td>رصيد أول المدة</td><td></td><td></td><td class="n">${kd(open)}</td></tr>`, ...body], x => x, [stK, stId, stFrom, stTo].join('|'), null, 'stmt', `<tfoot><tr><td></td><td>الإجمالي</td><td class="n">${kd(dr)}</td><td class="n">${kd(cr)}</td><td class="n">${kd(bal)}</td></tr></tfoot>`)}<p class="tafq-l">الرصيد: ${esc(tafq(bal))}${bal < 0 ? ' (لصالح المستأجر)' : ''}</p></div>
    ${dp.html}${ds.html}${oth}</div>`;
  }
  const isU = stK === 'unit', U0 = isU ? unit(stId) : null, subs = U0 ? allSubs(U0) : [], grp = subs.length > 0, ids = new Set([stId, ...subs.map(x => x.id)]), name = isU ? unitLabel(U0) : prop(stId)?.name;
  const txA = L('txns').filter(x => isU ? ids.has(x.unitId) : x.propId === stId), F = LED.flow(txA, stFrom, stTo), shown = F.rows.map(r => r.x), open = F.open, inT = F.plus, outT = F.minus, bal = F.bal;
  const dLs = L('leases').filter(l => isU ? ids.has(l.unitId) : (unit(l.unitId) || {}).propId === stId), D = depOf(dLs, txA, stFrom, stTo), inOf = id => sum(shown.filter(t => t.unitId === id && t.kind === 'in'), t => t.amount);
  // الكشف المجمّع للشقة الأم: ملخص لكل وحدة فرعية (المستأجر، الإيجار، المتأخر) ثم حركات الشقة وفرعياتها معاً
  const subTbl = grp ? (() => { const rs = [U0, ...subs].map(x => { const l = unitLease(x.id), s2 = uStatus(x); return { x, l, s2, a: l ? lateA(l) : 0 }; });
    return `<h2 style="margin-top:16px">الوحدات الفرعية</h2>${tableBox(['الوحدة', 'المستأجر', 'الحالة', 'الإيجار', 'المتأخر', 'وارد الفترة'], rs.map(r => `<tr><td><b>${esc(r.x === U0 ? r.x.no + ' (كاملة)' : r.x.no)}</b></td><td>${r.l ? esc(ten(r.l.tenantId)?.name) : ''}</td><td>${r.x.retired ? st('ink', 'أُلغيت') : st(r.s2.k, r.s2.t)}</td><td class="n">${r.l ? kd(rentNow(r.l)) : ''}</td><td class="n">${r.a > EPS ? kd(r.a) : ''}</td><td class="n">${kd(inOf(r.x.id))}</td></tr>`).join(''), `<tfoot><tr><td>الإجمالي</td><td></td><td></td><td class="n">${kd(sum(rs.filter(r => r.l), r => rentNow(r.l)))}</td><td class="n">${kd(sum(rs, r => Math.max(r.a, 0)))}</td><td class="n">${kd(inT)}</td></tr></tfoot>`)}`; })() : '';
  // ما في الوارد من مبالغ إضافية وإكرامية (0.59.0)
  const sps = new Map(shown.filter(x => x.kind === 'in').map(x => [x.id, splitTx(x)])), addT = num(sum([...sps.values()], v => v.add)), tipT = num(sum([...sps.values()], v => v.tip));
  const spTxt = x => { const v = sps.get(x.id); return v && (v.add || v.tip) ? ' (منه' + (v.add ? ' إضافي ' + kd(v.add) : '') + (v.tip ? ' إكرامية للمكتب ' + kd(v.tip) : '') + ')' : ''; };
  const spK = [...(addT || tipT ? [['دخل الإيجار دون الإضافي', num(sum(shown.filter(x => x.kind === 'in' && RENTC.includes(x.cat)), x => x.amount) - addT - tipT)]] : []), ...(addT ? [['مبالغ إضافية', addT]] : []), ...(tipT ? [['إكرامية للمكتب', tipT]] : []), ...(D.rows.length || D.open ? [['التأمين المحتفظ به', D.held]] : []), ...(D.rows.some(r => r.how === 'tx') ? [['النقد الفعلي شامل التأمين', num(F.net + D.cash)]] : [])];
  const body = F.rows.map(r => { const x = r.x, v = num(x.amount); return `<tr><td class="n">${esc(dmy(x.date))}</td><td>${esc(x.no)}</td><td>${esc(x.cat)}${x.note ? ' - ' + esc(x.note) : ''}${esc(spTxt(x))}</td><td>${esc(x.tenantId ? ten(x.tenantId)?.name : (x.payee || (isU ? '' : (x.unitId ? unitLabel(unit(x.unitId)) : ''))))}${grp && x.unitId ? ' · ' + esc(unit(x.unitId)?.no || '') : ''}</td><td class="n">${x.kind === 'in' ? kd(v) : ''}</td><td class="n">${x.kind === 'out' ? kd(v) : ''}</td><td class="n">${kd(r.bal)}</td></tr>`; });
  const cats = {}; shown.filter(x => x.kind === 'out').forEach(x => cats[x.cat] = (cats[x.cat] || 0) + num(x.amount)); const cm = Math.max(1, ...Object.values(cats));
  const party = x => (x.tenantId ? ten(x.tenantId)?.name || '' : (x.payee || (isU ? '' : (x.unitId ? unitLabel(unit(x.unitId)) : '')))) + (grp && x.unitId ? ' · ' + (unit(x.unitId)?.no || '') : '');
  const dp = depPart(D, [stK, stId, stFrom, stTo].join('|'), party);
  const M = (key, label) => ({ key, label, kind: 'money' });
  stDoc = { title: grp ? 'كشف مجمّع للشقة المقسمة' : 'كشف حساب ' + (isU ? 'وحدة' : 'عقار'), total: num(bal), blocks: [
    { type: 'fields', cols: 2, items: peF([[isU ? 'العقار / الوحدة' : 'العقار', name, '', 1]]) },
    { type: 'fields', cols: peCols(), items: peF([['رصيد أول المدة', num(open), 'money'], ['الوارد', num(inT), 'money'], ['المنصرف', num(outT), 'money'], ['صافي الفترة', num(inT - outT), 'money'], ...spK.map(([k, v]) => [k, v, 'money'])]) },
    ...(grp ? [{ type: 'heading', text: 'الوحدات الفرعية' }, { type: 'table', columns: [{ key: 'u', label: 'الوحدة' }, { key: 't', label: 'المستأجر' }, { key: 's', label: 'الحالة' }, M('r', 'الإيجار'), M('a', 'المتأخر'), M('i', 'وارد الفترة')],
      rows: [U0, ...subs].map(x => { const l = unitLease(x.id), a = l ? lateA(l) : 0; return { u: x === U0 ? x.no + ' (كاملة)' : x.no, t: l ? ten(l.tenantId)?.name : '', s: x.retired ? 'أُلغيت' : uStatus(x).t, r: l ? rentNow(l) : '', a: a > EPS ? a : '', i: num(inOf(x.id)) }; }) }] : []),
    ...(Object.keys(cats).length ? [{ type: 'heading', text: 'المصروفات حسب البند' }, { type: 'fields', cols: peCols(), items: Object.entries(cats).sort((a, b) => b[1] - a[1]).map(([k, v]) => ({ label: k, value: num(v), kind: 'money' })) }] : []),
    { type: 'table', columns: [{ key: 'd', label: 'التاريخ', kind: 'date' }, { key: 'n', label: 'السند', kind: 'ref' }, { key: 't', label: 'البيان', main: 1 }, { key: 'p', label: 'الطرف' }, M('a', 'وارد'), M('b', 'منصرف'), M('c', 'الرصيد')],
      rows: [{ t: 'رصيد أول المدة', c: num(open) }, ...F.rows.map(r => { const x = r.x, v = num(x.amount), i = x.kind === 'in'; return { d: x.date, n: x.no, t: bidiD((x.cat || '') + (x.note ? ' - ' + x.note : '') + spTxt(x)), p: party(x), a: i ? v : '', b: i ? '' : v, c: r.bal }; })], totals: { t: 'الإجمالي', a: num(inT), b: num(outT), c: num(bal) } },
    { type: 'note', text: 'الرصيد: ' + (bal < 0 ? 'سالب ' : '') + tafq(bal) }, ...dp.blocks] };
  return `<div class="stmt"><div class="head"><div><h2>${grp ? 'كشف مجمّع للشقة المقسمة' : 'كشف حساب ' + (isU ? 'وحدة' : 'عقار')}: ${esc(name)}</h2><div class="mute">الفترة من ${esc(dmy(stFrom))} إلى ${esc(dmy(stTo))}</div></div>${brand}</div>
  <div class="kpis k${kN(4 + spK.length)}">${kp('رصيد أول المدة', open)}${kp('الوارد', inT)}${kp('المنصرف', outT)}${kp('صافي الفترة', inT - outT)}${spK.map(([k, v]) => kp(k, v)).join('')}</div>${subTbl}
  ${Object.keys(cats).length ? `<h2 style="margin-top:16px">المصروفات حسب البند</h2>${Object.entries(cats).sort((a, b) => b[1] - a[1]).map(([k, v]) => `<div class="rowbar"><span>${esc(k)}</span><div class="track"><span style="width:${v / cm * 100}%"></span></div><span class="mute n">${kd(v)}</span></div>`).join('')}` : ''}<br>
  <div class="st-sec">${pagedBox(['التاريخ', 'السند', 'البيان', 'الطرف', 'وارد', 'منصرف', 'الرصيد'], [`<tr><td></td><td></td><td>رصيد أول المدة</td><td></td><td></td><td></td><td class="n">${kd(open)}</td></tr>`, ...body], x => x, [stK, stId, stFrom, stTo].join('|'), null, 'stmt', `<tfoot><tr><td></td><td></td><td>الإجمالي</td><td></td><td class="n">${kd(inT)}</td><td class="n">${kd(outT)}</td><td class="n">${kd(bal)}</td></tr></tfoot>`)}<p class="tafq-l">الرصيد: ${bal < 0 ? 'سالب ' : ''}${esc(tafq(bal))}</p></div>${dp.html}</div>`;
}
let sTab = '';  // فارغ = أول تبويب
const sLast = {};  // آخر قسم فُتح في كل مجموعة، فيرجع إليه الضغط على المجموعة
function vSettings() {
  const counts = COLS.map(c => L(c).length);
  const ps = L('props').sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  // الإعدادات بتبويبات في الشريط الداكن (كصفحة العقار)، وزر كل قسم في الشريط السفلي
  // ثلاث مجموعات في الشريط الداكن وأقسام المفتوحة في صف تحته (0.38.0). «عامة» تصلح لأي نظام وتُضبط مرة في البداية
  const own = isOwner(), usr = own && !AU.sup, cfg = can('settings.edit'), arc = can(UV) || can('people.void'), bak = opAct('export') || canRest();
  const G = [
    ['props', 'العقارات', [['props', 'العقارات'], ...(cfg ? [['clauses', 'العقد والتوقيع'], ['due', 'مواعيد الدفع']] : []), ...(arc ? [['arch', 'المؤرشفات']] : [])]],
    ...(usr ? [['users', 'المستخدمون والدعم', [['users', 'المستخدمون'], ...(CLOUD && AU.org ? [['support', 'إذن الدعم الفني']] : []), ['about', 'عن الموقع']]]] : []),
    ['gen', 'عامة', [...(cfg ? [['office', 'الشركة والشعار'], ['loc', 'الدولة والعملة والضريبة'], ['print', 'الطباعة'], ['letters', 'حروف الأرقام']] : []), ...(bak ? [['backup', 'النسخ الاحتياطي']] : []), ...(own && CLOUD && AU.org ? [['issues', 'سجل المخالفات']] : []), ...(usr ? [] : [['about', 'عن الموقع']])]]
  ];
  const T = G.flatMap(g => g[2]), hasG = own || cfg;  // من لا يضبط الإعدادات يرى أقساماً قليلة، فتبقى في صف واحد
  if (!T.some(t => t[0] === sTab)) sTab = T[0][0];
  const cg = G.find(g => g[2].some(t => t[0] === sTab)); sLast[cg[0]] = sTab;
  const tb = (on, id, t) => `<button role="tab" aria-selected="${on}" class="${on ? 'on' : ''}" data-act="stab" data-id="${id}">${t}</button>`;
  const secTabs = a => a.map(([k, t]) => tb(sTab === k, k, t)).join('');
  const tf = h => String(h).replace(/<div class="bar"><h2/g, '<div class="bar to-foot"><h2');
  const sec = {
    arch: () => archSection(),
    props: () => tf(`
  <section class="card pad"><div class="bar"><h2 style="margin:0">العقارات</h2><a class="btn gold" href="#add">+ إضافة عقار</a></div>
    ${ps.length ? `<div class="slist pr-g">${ps.map(p => `<div class="lrow"><a href="#p-${esc(p.id)}"><b>${esc(p.name)}</b> <span>· ${esc(ptype(p).t)} · ${propUnits(p.id).filter(indep).length} وحدة</span></a><button class="btn sm alt" data-act="editProp" data-id="${esc(p.id)}">بيانات العقار</button></div>`).join('')}</div>` : '<p style="margin:8px 0 0">لا توجد عقارات بعد.</p>'}
    ${isOwner() || opAct('expProps') ? `<h3 class="fsep">ملفات Excel</h3><div class="xl-acts foot-acts">${isOwner() ? `
      <div><button class="btn alt" data-act="impTpl">تنزيل نموذج الاستيراد</button><small>ملف Excel فارغ بأوراق العقارات والوحدات والمستأجرين والعقود، وفيه التعليمات.</small></div>
      <div><label class="btn alt" style="cursor:pointer" title="اختر ملف Excel المعبأ، ثم راجع كل صف قبل الحفظ">استيراد من Excel<input type="file" class="impPick" accept=".xlsx" hidden></label><small>نزّل النموذج واقرأ ورقة «تعليمات» فيه، وعبّئ أوراقه الثلاث (العقارات، الوحدات، المستأجرون والعقود)، ثم اختره هنا. تظهر مراجعة لكل صف قبل الحفظ، ولا يُحفظ شيء قبل التأكيد.</small></div>
` : ''}
      <div><button class="btn alt" data-act="expProps">تصدير العقارات Excel</button><small>كل عقاراتك ووحداتها والعقود السارية، بنفس شكل النموذج.</small></div>${CLOUD && isOwner() ? `
      <div><button class="btn alt" data-act="xfGet">استلام عقار برمز</button><small>عقار سلّمته لك إدارة أخرى على هذا النظام: اكتب رمزها، وراجع الملخص، ثم اقبل أو ارفض.</small></div>` : ''}</div>` : ''}</section>
  ${mvProps().length ? `<section class="card pad"><h2 style="margin:0">عقارات منقولة إلى إدارة أخرى</h2><div class="slist pr-g">${mvProps().map(p => `<div class="lrow"><a href="#p-${esc(p.id)}"><b>${esc(p.name)}</b> <span>· إلى ${esc(p.moved.to)} · ${esc(dmy(p.moved.date))}</span></a>${st('ink', 'منقول')}</div>`).join('')}</div></section>` : ''}
`),
    office: () => officeSection(),
    loc: () => locSection(),
    letters: () => lettersSection(),
    clauses: () => clausesSection() + sigSection(),
    due: () => dueSection(),
    print: () => peSettingsHtml(),
    users: () => tf(`  ${CLOUD && isOwner() ? cloudUsersSection() : ''}
  ${!CLOUD && isOwner() ? `<section class="card pad"><div class="bar"><h2 style="margin:0">المستخدمون والصلاحيات</h2><button class="btn" data-act="addUser">+ مستخدم</button></div>
    <p class="mute" style="margin:6px 0 10px">مالك النظام يرى كل شيء. الموظف يرى كل شيء عدا المستخدمين وحذف البيانات. الحارس أو المندوب يرى شاشة التحصيل السريع فقط، ولعقاراته المخصصة له فقط.</p>
    ${pagedBox(['الاسم', 'الدور', 'العقارات المخصصة', 'الهاتف', ''], U.list.map(u => `<tr><td><b>${esc(u.name)}</b>${u.id === U.cur ? ' ' + st('ok', 'أنت') : ''}</td><td>${esc(ROLES[u.role] || '')}</td><td>${u.role === 'guard' ? esc((u.propIds || []).map(id => prop(id)?.name).filter(Boolean).join('، ') || '-') : '<span class="mute">كل العقارات</span>'}</td><td class="n"><bdi dir="ltr">${esc(u.phone || '')}</bdi></td><td><div class="acts"><button class="btn sm alt" data-act="editUser" data-id="${esc(u.id)}">تعديل</button>${u.id !== U.cur ? `<button class="btn sm alt" data-act="loginAs" data-id="${esc(u.id)}">الدخول باسمه</button>` : ''}</div></td></tr>`), x => x, '', null, null)}</section>` : ''}
`),
    support: () => tf(`  ${CLOUD && isOwner() && AU.org ? supportSection() : ''}
`),
    backup: () => `${preBox()}  <section class="card pad"><h2>النسخ الاحتياطي</h2>
    <p style="margin-top:0">${CLOUD ? 'بياناتك محفوظة في قاعدة البيانات وتظهر من أي جهاز تدخل منه، ومعها نسخة على هذا الجهاز تُعرض فوراً وتُرسل تعديلاتها تلقائياً إن انقطع الإنترنت. النسخة الاحتياطية ملف إضافي للاحتياط.' : 'وضع محلي: البيانات محفوظة في هذا المتصفح فقط. احفظ نسخة احتياطية بانتظام.'}</p>
    <p style="margin:0 0 10px;font-weight:700">العقارات ${counts[0]} · الوحدات ${counts[1]} · المستأجرون ${counts[2]} · العقود ${counts[3]} · الحركات ${counts[4]}</p>
    <div class="xl-acts foot-acts">
      <div><button class="btn" data-act="export">حفظ نسخة احتياطية</button><small>ينزّل ملفاً فيه كل بياناتك (العقارات والوحدات والمستأجرين والعقود والحركات والصيانة). احفظه في مكان آمن.</small></div>
      ${canRest() ? `<div><label class="btn alt" style="cursor:pointer" title="أو اسحب الملف وأفلته هنا">استرجاع نسخة احتياطية<input type="file" id="importFile" accept="application/json" hidden></label><small class="dz-h">أو اسحب الملف وأفلته هنا</small><small>يضيف من الملف ما ليس عندك فقط، ولا يغيّر الموجود.</small></div>` : ''}
      ${isOwner() && demoOk() && !hasDemo() ? '<div><button class="btn alt" data-act="seed">تعبئة بيانات تجريبية</button><small>للتجربة فقط: مثال لكل نوع عقار (9 عقارات، وعاشر سُلّم لإدارة أخرى) بوحداتها ومستأجرين وعقود وحركات وهمية، كلها معلَّمة كتجريبية فتُحذف وحدها لاحقاً.</small></div>' : ''}
      ${isOwner() && hasDemo() ? '<div><button class="btn del" data-act="purgeDemo">حذف البيانات التجريبية</button><small>يحذف البيانات التجريبية وحدها، وما سُجل عليها من عقود وسندات وصيانة. بياناتك الحقيقية تبقى كما هي.</small></div>' : ''}
      </div></section>
`,
    issues: () => tf(issuesSection()),
    about: () => `  <section class="card pad"><h2>عن الموقع</h2><p style="margin:0">الإصدار <b>${esc(CFG.version)}</b> · البيئة ${CFG.env === 'production' ? st('ok', 'إنتاج') : st('vac', 'تجربة')}</p></section>  ${showHours() ? `<section class="card pad"><h2>ساعات العمل على النظام</h2><p class="mute" style="margin:0 0 8px">تظهر لك وحدك بجانب رقم الإصدار. ${esc(workTip())}</p>
    <div class="acts"><label class="field" style="flex-direction:row;align-items:center;gap:8px">تعديل يدوي (ساعات)<input id="workBase" type="text" inputmode="numeric" value="${workAdj() || ''}" style="width:100px"></label><button class="btn" data-act="saveWork">حفظ</button></div></section>` : ''}
`
  };
  return `<h1>الإعدادات</h1>
  <div class="tabs pg-tabs" role="tablist">${hasG ? G.map(g => tb(g === cg, g[2].some(t => t[0] === sLast[g[0]]) ? sLast[g[0]] : g[2][0][0], g[1])).join('') : secTabs(T)}</div>
  ${hasG ? `<div class="tabs pg-sub" role="tablist" aria-label="أقسام ${esc(cg[1])}">${secTabs(cg[2])}</div>` : ''}
  ${sec[sTab]()}`;
}

/* ---------- الاستيراد والتصدير بـ Excel: العقارات والوحدات والمستأجرون والعقود ---------- */
const IMPS0 = [
  { k: 'props', n: 'العقارات', h: ['اسم العقار *', 'نوع العقار *', 'المحافظة', 'المنطقة', 'القطعة', 'الشارع', 'الجادة', 'رقم العقار', 'الرقم الآلي (PACI)', 'عدد العمارات (للمجمع)', 'تسمية العمارات', 'الأدوار المتكررة', 'الوحدات في كل دور', 'نوع الوحدة', 'الإيجار الشهري'],
    ex: ['مثال: عمارة السالمية', 'استثماري', 'حولي', 'السالمية', '5', 'عمر بن الخطاب', '', '112', '', '', '', '5', '4', 'شقة', '260'],
    ex2: ['مثال: مجمع الياسمين', 'مجمع', 'الأحمدي', 'المنقف', '2', '', '', '40', '', '3', 'حروف A B C', '4', '4', 'شقة', '300'] },
  { k: 'units', n: 'الوحدات', h: ['اسم العقار *', 'العمارة (للمجمع)', 'رقم الوحدة *', 'الدور *', 'نوع الوحدة', 'الوصف', 'الإيجار الشهري', ...XDETS.map(d => d.t), 'الوحدة الأم (للشقة المقسمة)', 'سعر اليوم العادي', 'سعر يوم نهاية الأسبوع', 'سعر الأسبوع'],
    ex: ['مثال: عمارة السالمية', '', '101', '1', 'شقة', 'كبيرة', '260', ...XDETS.map(d => ({ area: '140', rooms: '3', master: '1', halls: '1', baths: '3', kitchen: 'عادي', maid: 'نعم', balcony: 'نعم', ac: 'وحدات (سبليت)', furn: 'غير مفروشة' })[d.k] || ''), '', '', '', ''] },
  { k: 'leases', n: 'المستأجرون والعقود', h: ['اسم العقار *', 'العمارة (للمجمع)', 'رقم الوحدة *', 'اسم المستأجر *', 'فرد أو شركة', 'الرقم المدني', 'الهاتف', 'الجنسية', 'رقم العقد', 'بداية العقد *', 'نهاية العقد', 'مبلغ الإيجار *', 'التأمين', 'الغرض', 'نوع الإيجار', 'تاريخ استلام الإدارة', 'متأخرات سابقة', 'مدفوع مقدماً', 'التأمين عند', 'نسبة ضريبة الإيجار %', 'الضريبة من تاريخ', 'الخصم', 'بيان الخصم', 'المبلغ الإضافي', 'بيان المبلغ الإضافي'],
    ex: ['مثال: عمارة السالمية', '', '101', 'محمد أحمد العنزي', 'فرد', '285010112345', '+965 50000000', 'كويتي', '', '01-01-2026', '31-12-2026', '260', '260', 'سكن عائلي', 'شهري', '', '', '', 'لدينا', '', '', '', '', '', ''] }
];
// أسماء خانات العنوان والهوية في الملف حسب الدولة c (المفاتيح أسماؤها في IMPS0)
const IMP_AD = [['المحافظة', 'gov'], ['المنطقة', 'area'], ['القطعة', 'block'], ['الشارع', 'street'], ['الجادة', 'avenue'], ['رقم العقار', 'plot'], ['الرقم الآلي (PACI)', 'paci']];
const impH = (h, c) => { if (h === 'الرقم المدني') return CXS[c].id[0]; const x = IMP_AD.find(y => y[0] === h), v = x && CXS[c].ad[x[1]]; return !v ? h : x[1] === 'paci' ? v[1] : Array.isArray(v) ? v[0] : v; };
// عمود لا تستعمله الدولة يبقى في مكانه مخفياً حتى لا يختلف ترتيب الأعمدة
const impHid = h => { const x = IMP_AD.find(y => y[0] === h); return !!x && !ctry().ad[x[1]]; };
const demoId = (i = 0) => { const re = ctry().id[1], n = LOC.c === 'KW' ? 12 : [14, 15, 11, 10, 9, 8].find(k => re && re.test('2'.padEnd(k, '0'))) || 10; return (LOC.c === 'KW' ? '28' : '2').padEnd(n - 6, '0') + String(100000 + i * 137).slice(-6); };
const demoTel = d => { const c = CCS.find(x => x[0] === ctry().cc) || CCS[0]; return '+' + c[0] + ' ' + (c[0] === '20' ? '10' : '5') + String(d).padStart(12, '0').slice(-(c[4] - (c[0] === '20' ? 2 : 1))); };
// أمثلة النموذج بعنوان من الدولة
const IMPS = () => { if (LOC.c === 'KW') return IMPS0; const g = Object.keys(ctry().gov), at = k => [g[k] || '', (ctry().gov[g[k]] || [])[0] || ''];
  return IMPS0.map(x => { const o = { ...x, h: x.h.map(h => impH(h, LOC.c)) };
    if (x.k === 'props') { o.ex = [...x.ex]; o.ex2 = [...x.ex2]; o.ex.splice(2, 5, ...at(0), '', '', ''); o.ex2.splice(2, 5, ...at(1), '', '', ''); }
    if (x.k === 'leases') { o.ex = [...x.ex]; o.ex.splice(5, 3, demoId(), demoTel(0), ''); }
    ['ex', 'ex2'].forEach(k => { if (o[k]) o[k][0] = o[k][0].replace('السالمية', 'النخيل'); }); return o; }); };
const IMP_HELP = [
  ['كيف تعبئ هذا الملف'],
  ['1. الملف فيه ثلاث أوراق: العقارات، ثم الوحدات، ثم المستأجرون والعقود. عبّئ ما عندك منها فقط، والأوراق الفارغة تُتجاهل.'],
  ['2. الأعمدة التي عليها * مطلوبة. لا تغيّر عناوين الأعمدة ولا أسماء الأوراق.'],
  ['3. الصف الذي يبدأ بكلمة «مثال:» يُتجاهل تلقائياً، ويمكنك حذفه.'],
  ['4. اسم العقار في ورقتي الوحدات والعقود يكتب كما هو في ورقة العقارات، أو كما هو في النظام إن كان العقار موجوداً. وإن كان العقار مسجَّلاً من قبل يسألك النظام: تحديث الموجود، أو عقار جديد بنفس الاسم، أو باسم جديد.'],
  ['5. نوع العقار واحد من: ' + Object.values(PTYPES).map(p => p.t).join('، ') + '.'],
  ['6. المحافظة'],
  ['7. الدور: رقم (1، 2، 3…) أو: أرضي، ميزانين 1، ميزانين 2، سرداب 1، سرداب 2، سرداب 3، السطح، مواقف خارج العقار.'],
  ['8. الخانات التي لها قائمة منسدلة (نوع العقار، العنوان، الدور، نوع الوحدة، المطبخ، غرفة خادمة، بلكونة، التكييف، الأثاث، فرد أو شركة) اختر منها ولا تكتب. إن تركت نوع الوحدة فارغاً يؤخذ من نوع العقار.'],
  ['8ب. «الوصف» يميّز نوعين من نفس الوحدة، مثل شقة كبيرة وشقة صغيرة. التفاصيل اختيارية، واكتب منها ما يخص نوع الوحدة فقط:'],
  ['    السكني (شقة، استديو، دوبلكس، بنتهاوس، دور، ملحق): المساحة، الغرف، منها غرف ماستر، الصالات، الحمامات، المطبخ، غرفة خادمة، بلكونة، التكييف، الأثاث.'],
  ['    المكتب: المساحة، الغرف، الحمامات، مطبخ صغير، التكييف، الأثاث.  المحل والمعرض: المساحة، عرض الواجهة، ميزانين داخلي، حمام، التكييف، الموقع.'],
  ['    المخزن والورشة: المساحة، الارتفاع، باب للشاحنات، الكهرباء، حمام.  الجاخور والمزرعة: المساحة، الغرف، الحمامات، سكن عمال.'],
  ['    الشاليه: عدد الأدوار (الشاليه وحدة واحدة مهما كانت أدواره)، المساحة، الغرف، منها غرف ماستر، الصالات، الحمامات، المطبخ، غرفة خادمة، التكييف، الأثاث.'],
  ['8ج. إدراج الوحدات تلقائياً: في ورقة العقارات اكتب «الأدوار المتكررة» و«الوحدات في كل دور» (ونوع الوحدة والإيجار إن أردت)، واترك ورقة الوحدات بلا صفوف لهذا العقار، فيُدرج النظام الوحدات بأرقامها (101، 102 … 201) عند الرفع. وفي شاشة المراجعة زر «تنزيل الملف بعد إدراج الوحدات» لتكمل تفاصيلها وعقودها في الملف.'],
  ['8د. المجمع (عدة عمارات): نوع العقار «مجمع»، واكتب «عدد العمارات» و«تسمية العمارات» (حروف A B C أو أرقام 1 2 3)، وكل عمارة تأخذ نفس الأدوار والوحدات. في ورقتي الوحدات والعقود اكتب «العمارة» (A أو 1 أو اسمها) لكل وحدة في مجمع، والأرقام تتكرر بين العمارات (101 في A و101 في B).'],
  ['8هـ. الشقة المقسمة (شقة قُسّمت لوحدات أصغر خلف باب واحد برقم آلي واحد): اكتب الشقة نفسها في صف، ثم كل وحدة فرعية في صف، وفي عمود «الوحدة الأم» رقم الشقة الأصلية (مثل 5). الشقة الأم لا تُحسب في العدد، وكل وحدة فرعية تُؤجَّر وحدها، ويمكن تأجير الشقة كاملة لمستأجر واحد.'],
  ['9. التواريخ بصيغة يوم-شهر-سنة مثل 01-01-2026. إن تركت نهاية العقد فارغة تكون سنة من بدايته.'],
  ['9ج. عقد بدأ قبل استلامكم إدارة العقار: اكتب «بداية العقد» كما في الورق، واكتب «تاريخ استلام الإدارة»، فيُحسب الإيجار من أول دفعة تستحق فيه أو بعده. وإن كان على المستأجر مبلغ قديم فاكتبه في «متأخرات سابقة»، أو دفع مقدماً فاكتبه في «مدفوع مقدماً». و«التأمين عند»: لدينا، أو المالك، أو الإدارة السابقة.'],
  ['9د. عقد عليه ضريبة: اكتب «مبلغ الإيجار» قبل الضريبة، و«نسبة ضريبة الإيجار %» رقماً مثل 5 أو 15، و«الضريبة من تاريخ» إن بدأت بعد بداية العقد (الفارغ = من بدايته). اترك النسبة فارغة إن لم تكن عليه ضريبة.'],
  ['9ب. «نوع الإيجار» في ورقة العقود: شهري أو ربع سنوي أو نصف سنوي أو سنوي (الفارغ = شهري)، و«مبلغ الإيجار» هو مبلغ الفترة كلها، فالعقد السنوي يُكتب مبلغ السنة. الحجوزات اليومية والأسبوعية تُسجل من النظام، وأسعارها في آخر ورقة الوحدات.'],
  ['10. المبالغ'],
  ['11. بعد رفع الملف يعرض النظام كل صف وحالته، ولا يُحفظ أي شيء حتى تضغط «تأكيد الاستيراد». الصفوف التي فيها خطأ تظهر بالأحمر مع سبب الخطأ.']
];
function loadExcelJS() {
  if (window.ExcelJS) return Promise.resolve(window.ExcelJS);
  return new Promise((ok, ko) => { const sc = document.createElement('script'); sc.src = 'assets/vendor/exceljs.min.js?v=4.4.0'; sc.onload = () => ok(window.ExcelJS); sc.onerror = ko; document.head.appendChild(sc); });
}
// القوائم المنسدلة: ورقة «القوائم» مخفية، وكل عمود له قائمة يُختار منها
const IMP_FLOORS = ['أرضي', 'ميزانين 1', 'ميزانين 2', 'سرداب 1', 'سرداب 2', 'سرداب 3', 'السطح', 'مواقف خارج العقار', ...Array.from({ length: 80 }, (_, i) => String(i + 1))];
async function impBook(rows, title) {
  let EJ; try { EJ = await loadExcelJS(); } catch (e) { toast('تعذر تحميل أداة Excel، تحقق من الاتصال'); return; }
  const wb = new EJ.Workbook(); wb.creator = CFG.brandName || ''; wb.views = [{ activeTab: 0, firstSheet: 0 }];
  const F = (o = {}) => ({ name: 'Times New Roman', size: 12, ...o }), AL = { horizontal: 'right', vertical: 'middle', readingOrder: 'rtl', wrapText: true };
  const thin = { style: 'thin', color: { argb: 'FFBFBBAF' } }, BR = { top: thin, bottom: thin, left: thin, right: thin };
  const LISTS = { ptype: Object.values(PTYPES).map(p => p.t), gov: Object.keys(ctry().gov), area: allAreas(ctry()), floor: IMP_FLOORS,
    utype: UTYPES, kind: ['فرد', 'شركة'], per: Object.values(PER).map(x => x.t), depAt: Object.values(DEPAT), bmode: ['حروف A B C', 'أرقام 1 2 3'], ...Object.fromEntries(XDETS.filter(d => d.opts).map(d => [d.k, d.opts])) };
  const ref = {}; Object.entries(LISTS).forEach(([k, arr], c) => { const L2 = String.fromCharCode(65 + c); ref[k] = `'القوائم'!$${L2}$2:$${L2}$${arr.length + 1}`; });
  // عمود → قائمته، ونوع الخطأ (stop يمنع غير القائمة، warning ينبّه)
  const DV = { props: { 2: ['ptype', 'stop'], 3: ['gov', 'stop'], 4: ['area', 'warning'], 11: ['bmode', 'stop'], 14: ['utype', 'stop'] }, units: { 4: ['floor', 'warning'], 5: ['utype', 'stop'], ...Object.fromEntries(XDETS.map((d, i) => [8 + i, d.opts ? [d.k, 'stop'] : null]).filter(x => x[1])) }, leases: { 5: ['kind', 'stop'], 15: ['per', 'stop'], 19: ['depAt', 'stop'] } };
  IMPS().forEach(sh => {
    const ws = wb.addWorksheet(sh.n, { views: [{ rightToLeft: true, state: 'frozen', ySplit: 1 }] });
    const data = [sh.h, ...rows[sh.k]];
    ws.columns = sh.h.map((h, k) => ({ width: Math.min(34, Math.max(String(h).length + 5, ...data.map(r => String(r[k] ?? '').length + 3))) }));
    data.forEach((r, i) => { const row = ws.addRow(r.map(v => v === '' || v == null ? null : String(v)));
      row.eachCell({ includeEmpty: true }, c => { c.alignment = AL; c.border = BR; c.numFmt = '@';
        c.font = i ? F(String(r[0] ?? '').startsWith('مثال') ? { italic: true, color: { argb: 'FF6B5A2E' } } : {}) : F({ bold: true, color: { argb: 'FFFFFFFF' } });
        if (!i) c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF1B2733' } }; }); });
    ws.getRow(1).height = 24;
    IMPS0.find(x => x.k === sh.k).h.forEach((h, k) => { if (impHid(h) && !rows[sh.k].some(r => r[k])) ws.getColumn(k + 1).hidden = true; });
    const last = Math.max(1000, data.length + 500);
    for (let c = 1; c <= sh.h.length; c++) ws.getColumn(c).numFmt = '@';
    Object.entries(DV[sh.k] || {}).forEach(([c, [lk, sty]]) => { if (!LISTS[lk].length) return; const L2 = ws.getColumn(+c).letter;
      ws.dataValidations.add(`${L2}2:${L2}${last}`, { type: 'list', allowBlank: true, formulae: [ref[lk]], showErrorMessage: true, errorStyle: sty, errorTitle: 'قيمة غير موجودة في القائمة', error: 'اختر من القائمة المنسدلة' }); });
  });
  const hs = wb.addWorksheet('تعليمات', { views: [{ rightToLeft: true }] }); hs.getColumn(1).width = 120;
  const gs = Object.keys(ctry().gov), hx = { '6. المحافظة': '6. ' + (gs.length ? ctry().ad.gov + ' واحدة من: ' + gs.join('، ') + '.' : 'اكتب ' + ctry().ad.gov + ' و' + ctry().ad.area + ' كما هي عندكم.') };
  IMP_HELP.forEach((r, i) => { const c = hs.addRow(hx[r[0]] ? [hx[r[0]]] : r[0] === '10. المبالغ' ? ['10. المبالغ ب' + CURS[LOC.cur][0] + (DEC ? '، ويمكن كتابة الكسور مثل ' + (260.5).toFixed(DEC) : ' بلا كسور') + '. ' + ctry().id[0] + (ctry().id[2] ? ' ' + ctry().id[2] : ' أرقام') + '، أو رقم جواز السفر.'] : r).getCell(1); c.alignment = AL; c.font = F(i ? {} : { size: 16, bold: true }); });
  // ورقة القوائم المخفية آخر الأوراق
  const ls = wb.addWorksheet('القوائم', { state: 'hidden' }); Object.entries(LISTS).forEach(([k, arr], c) => { ls.getColumn(c + 1).values = [k, ...arr]; });
  const buf = await wb.xlsx.writeBuffer(), blob = new Blob([buf], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
  const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = (title + ' - ' + dmy(today())).replace(/[\\/:*?"<>|]+/g, ' ') + '.xlsx'; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 3000);
}
function impTemplate() { const I = IMPS(); impBook({ ex: 1, props: [I[0].ex, I[0].ex2], units: [I[1].ex], leases: [I[2].ex] }, 'نموذج استيراد العقارات'); }
const flCode = f => { const s = String(f ?? ''); return /^\d+$/.test(s) ? s : (FLNAME[s] || (s === 'الأرضي' ? 'أرضي' : s)); };
// pid: ملف عقار واحد للجهة المستلمة (0.16.0): عقوده يوم التسليم، والحساب يبدأ منه، ومعه الرصيد المنقول ومكان التأمين
// one: عقار واحد من صفحته بنفس شكل النموذج (0.70.0)
async function exportProps(pid, one) {
  const hp = pid && S.props[pid], hm = !one && hp && hp.moved, D = hm ? mvData(hp, hm.date) : null; if (pid && !(hm || one && hp)) return;
  const ps = hp ? [hp] : L('props').sort((a, b) => a.name.localeCompare(b.name, 'ar'));
  const mgCells = l => { if (!D) return [dmy(l.mgFrom), l.prevDue || '', l.prevPaid || '', num(l.deposit) > 0 ? DEPAT[depAt(l)] : '']; const r = D.leases.find(x => x.l === l);
    return [l.start < hm.date ? dmy(hm.date) : '', r.bal > EPS && hm.arr === 'new' ? r.bal : '', r.bal < -EPS ? num(-r.bal) : '', num(l.deposit) > 0 ? DEPAT[depAt(l) === 'us' ? (hm.dep === 'new' ? 'us' : 'prev') : depAt(l)] : '']; };
  if (!ps.length) { toast('لا توجد عقارات للتصدير'); return; }
  if (!await exportOk(['props', 'people'], 'العقارات')) return;
  // المجمع: عدد العمارات وتسميتها للعلم فقط، والعمارات تُقرأ عند الرفع من عمود «العمارة» في الوحدات
  const props = ps.map(p => [p.name, ptype(p).t, p.gov || '', p.area || '', p.block || '', p.street || '', p.avenue || '', p.plot || '', p.paci || '', isCmp(p) ? p.blds.length : '', isCmp(p) ? (p.blds.every(b => /^\d+$/.test(b.name)) ? 'أرقام 1 2 3' : 'حروف A B C') : '', '', '', '', '']);
  const units = [], leases = [];
  ps.forEach(p => { const bi = isCmp(p) ? new Map(p.blds.map((b, i) => [b.id, i])) : null; propUnits(p.id).filter(u => !u.retired).sort((a, b) => (bi ? (bi.get(a.bld) ?? 99) - (bi.get(b.bld) ?? 99) : 0) || floorRank(a.floor) - floorRank(b.floor) || String(a.no).localeCompare(String(b.no), 'ar', { numeric: true })).forEach(u => { const bn = bldOf(u)?.name || '';
    units.push([p.name, bn, u.no, flCode(u.floor), u.type || '', u.desc || '', u.rent || '', ...XDETS.map(d => u[d.k] ?? ''), u.parentId ? parentOf(u)?.no || '' : '', u.pwd || '', u.pwe || '', u.pwk || '']);
    (D ? D.leases.map(x => x.l).filter(l => l.unitId === u.id) : L('leases').filter(l => !isBk(l) && l.unitId === u.id && lLive(l) && !l.ended)).forEach(l => { const t = ten(l.tenantId) || {};
      leases.push([p.name, bn, u.no, t.name || '', t.kind || '', t.civil || '', t.phone || '', t.nat || '', l.no || '', dmy(l.start), dmy(l.end), l.rent || '', l.deposit || '', l.purpose || '', PER[perOf(l)].t, ...mgCells(l), l.tax ? l.tax.r : '', l.tax ? dmy(l.tax.from || l.start) : '', ...[-1, 1].flatMap(n => { const ls = adjOn(l).filter(x => x.sign === n && !x.to); return [ls.length ? num(sum(ls, x => x.a)) : '', ls.map(x => x.desc).join(' + ')]; })]); });
  }); });
  impBook({ props, units, leases }, hp ? (one ? '' : 'تسليم ') + hp.name : 'العقارات والوحدات والعقود');
}
// قراءة الملف
let IMP = null;
const arNum = v => String(v ?? '').replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/[۰-۹]/g, d => '۰۱۲۳۴۵۶۷۸۹'.indexOf(d)).trim();
const impDate = v => {
  if (v instanceof Date && !isNaN(v)) return ds(new Date(v.getTime() + 12 * 3600e3));
  const s = arNum(v); let m;
  if ((m = s.match(/^(\d{1,2})[-\/.](\d{1,2})[-\/.](\d{4})$/))) return m[3] + '-' + m[2].padStart(2, '0') + '-' + m[1].padStart(2, '0');
  if ((m = s.match(/^(\d{4})[-\/.](\d{1,2})[-\/.](\d{1,2})$/))) return m[1] + '-' + m[2].padStart(2, '0') + '-' + m[3].padStart(2, '0');
  return null;
};
const impDateOk = v => { const d = impDate(v); if (!d) return null; const [y, m, dd] = d.split('-').map(Number), t = new Date(Date.UTC(y, m - 1, dd)); return t.getUTCFullYear() === y && t.getUTCMonth() === m - 1 && t.getUTCDate() === dd && y > 1990 && y < 2100 ? d : null; };
const impAmt = v => { const s = arNum(v).replace(/,/g, '').replace(/[^\d.\-]/g, ''); if (s === '') return ''; const n = +s; return isNaN(n) || n < 0 ? null : mny(n); };
const impFloor = v => { const s = arNum(v).replace(/^الدور\s*/, ''); if (/^\d+$/.test(s)) return String(+s);
  const M = { 'أرضي': 'الأرضي', 'الأرضي': 'الأرضي', 'ميزانين': 'M1', 'ميزانين 1': 'M1', 'ميزانين 2': 'M2', 'سرداب': 'B1', 'سرداب 1': 'B1', 'سرداب 2': 'B2', 'سرداب 3': 'B3', 'السطح': 'R', 'سطح': 'R', 'مواقف خارج العقار': 'P' };
  return M[s] || (/^(R|M[12]|B[123]|P)$/i.test(s) ? s.toUpperCase() : s); };
const impPtype = v => { const s = String(v || '').trim(); if (!s) return ''; return Object.keys(PTYPES).find(k => PTYPES[k].t === s || PTYPES[k].sub === s || k === s) || Object.keys(PTYPES).find(k => PTYPES[k].t.includes(s) || s.includes(PTYPES[k].t)) || null; };
// صفوف الورقة كمصفوفة: نص أو رقم أو تاريخ (من الصيغ والروابط والنص المنسق تؤخذ القيمة الظاهرة)
const xlVal = v => v == null ? '' : v instanceof Date || typeof v !== 'object' ? v : v.richText ? v.richText.map(t => t.text).join('') : 'result' in v ? xlVal(v.result) : 'text' in v ? xlVal(v.text) : '';
function xlRows(ws) { const out = []; for (let r = 1; r <= Math.min(ws.rowCount, 5000); r++) { const row = ws.getRow(r), a = []; for (let c = 1; c <= Math.min(ws.columnCount, 100); c++) a.push(xlVal(row.getCell(c).value)); out.push(a); } return out; }
async function impRead(file) {
  if (!file) return;
  // S8: القراءة بمكتبة ExcelJS (كانت xlsx القديمة وفيها ثغرتان)
  if (!/\.xlsx$/i.test(file.name || '')) { toast('استخدم ملف Excel بصيغة xlsx. ملف xls القديم: افتحه واحفظه بصيغة xlsx'); return; }
  let EJ; try { EJ = await loadExcelJS(); } catch (e) { toast('تعذر تحميل أداة Excel، تحقق من الاتصال'); return; }
  let wb; try { wb = new EJ.Workbook(); await wb.xlsx.load(await file.arrayBuffer()); } catch (e) { toast('تعذّرت قراءة الملف. استخدم ملف Excel بصيغة xlsx'); return; }
  const norm = t => String(t ?? '').replace(/\*/g, '').replace(/\s+/g, ' ').trim();
  const get = s => {
    const ws = wb.worksheets.find(w => norm(w.name) === s.n); if (!ws) return [];
    const aoa = xlRows(ws);
    const hi = aoa.findIndex(r => r.some(c => norm(c) === 'اسم العقار')); if (hi < 0) return [];
    const heads = aoa[hi].map(norm).map(h => ({ 'عدد الغرف': 'الغرف', 'عدد الصالات': 'الصالات', 'عدد الحمامات': 'الحمامات', ...(s.k === 'leases' ? { 'الإيجار الشهري': 'مبلغ الإيجار' } : {}) })[h] || h);
    // العناوين بأسماء دولة المنشأة، أو دولة أخرى إن صُدّر الملف منها: تؤخذ الدولة الأكثر مطابقة
    const by = c => s.h.map(h => heads.indexOf(norm(impH(h, c)))), hit = a => a.filter(j => j >= 0).length;
    const idx = [LOC.c, 'KW', ...Object.keys(CXS)].map(by).reduce((a, b) => hit(b) > hit(a) ? b : a);
    return aoa.slice(hi + 1).map((r, i) => ({ row: hi + i + 2, v: idx.map(j => j < 0 ? '' : (r[j] instanceof Date ? r[j] : String(r[j] ?? '').trim())) }))
      .filter(r => r.v.some(x => x !== '') && !String(r.v[0]).startsWith('مثال'));
  };
  const raw = { props: get(IMPS0[0]), units: get(IMPS0[1]), leases: get(IMPS0[2]) };
  if (!raw.props.length && !raw.units.length && !raw.leases.length) { toast('لم أجد بيانات في الملف. استخدم «نموذج الاستيراد» واترك أسماء الأوراق والأعمدة كما هي'); return; }
  await impStart(raw, file.name);
}
/* ---------- استيراد عقار موجود (0.70.0، النقطة 13) ----------
 * قبل أي مراجعة يُقارن كل عقار في الملف بالموجود بقاعدة التشابه نفسها (assets/match.js عبر dupFind). إن وُجد مشابه يُسأل المستخدم عنه وحده:
 * dec[اسم العقار في الملف] = { act: 'upd', id } تحديث الموجود، أو { act: 'same' } جديد بنفس الاسم، أو { act: 'new', name } جديد باسم آخر، أو { act: 'skip' } استُبعد.
 * ولا يُحفظ شيء قبل «تأكيد الاستيراد». */
let impBusy = false;
async function impStart(raw, file) {
  if (impBusy) return; impBusy = true; IMP = null; if (view === 'imp') render();
  try {
    const gs = {}, add = (k, r) => { const n = String(r.v[0]); if (!n) return; const g = gs[n] = gs[n] || { n, row: null, units: 0, leases: 0 }; if (k === 'props') g.row = g.row || r; else g[k]++; };
    ['props', 'units', 'leases'].forEach(k => raw[k].forEach(r => add(k, r)));
    const G = Object.values(gs); toast('جارٍ مقارنة عقارات الملف بالموجود…', 'info');
    for (let i = 0; i < G.length; i += 6) await Promise.all(G.slice(i, i + 6).map(async g => { const v = g.row ? g.row.v.map(String) : []; g.rec = { name: g.n, area: v[3] || '', block: v[4] || '', plot: v[7] || '', paci: v[8] || '' }; g.ms = await dupFind('props', g.rec); }));
    $('#toast').style.display = 'none';
    const ask = G.filter(g => g.ms.length), dec = {}, used = new Set();
    for (let i = 0; i < ask.length; i++) { const g = ask[i], d = await impAsk(g, i, ask.length, used, G, dec) || { act: 'skip' }; dec[g.n] = { ...d, of: g.ms.map(m => m.id || '?') }; if (d.act === 'upd') used.add(d.id); }
    const skip = Object.keys(dec).filter(n => dec[n].act === 'skip'), keep = Object.fromEntries(['props', 'units', 'leases'].map(k => [k, raw[k].filter(r => !skip.includes(String(r.v[0])))]));
    if (!keep.props.length && !keep.units.length && !keep.leases.length) { toast('أُلغي الاستيراد، ولم يتغير شيء', 'info'); return; }
    IMP = impCheck(keep, dec); Object.assign(IMP, { file, raw: keep, dec, skip });
    if (view === 'imp') render(); else go('imp');
  } finally { impBusy = false; if (view === 'imp' && !IMP) render(); }
}
let IQ = null;
function impAsk(g, i, n, used, G, dec) { return new Promise(done => { IQ = { g, i, n, used, G, dec, done, sel: Math.max(0, g.ms.findIndex(m => m.id && S.props[m.id] && !used.has(m.id))), nm: null }; impDraw(); $('#idlg').showModal(); $('#ibox .btn:not([disabled])').focus(); }); }
function impDraw(err) {
  const { g, i, n, sel, used, nm } = IQ, m = g.ms[sel], o = m.id && S.props[m.id], sure = g.ms[0].lvl > 2, st0 = y => st(y.lvl > 2 ? 'late' : 'vac', (y.lvl > 2 ? 'تطابق مؤكد: ' : 'تشابه محتمل: ') + AM.whyT(y.why)), nmO = y => y.id && S.props[y.id] ? S.props[y.id].name : 'مسجَّل خارج نطاق عقاراتك';
  const noU = !o ? 'العقار خارج نطاقك' : used.has(m.id) ? 'اخترته لعقار آخر في الملف' : '', noN = g.row ? '' : 'لا صف له في ورقة العقارات، فلا تُعرف بياناته';
  const inF = [cntT(g.units, 'وحدة', 'وحدتان', 'وحدات', 'وحدة'), cntT(g.leases, 'عقد', 'عقدان', 'عقود', 'عقداً')].filter((x, k) => [g.units, g.leases][k]).join(' و') || 'بيانات العقار فقط';
  const rows = [...(o ? [['الموجود', o.name + ' · ' + cntT(propUnits(o.id).filter(u => !u.retired).length, 'وحدة', 'وحدتان', 'وحدات', 'وحدة')], ['العنوان', addrLine(o)], [paciL(o, 1), o.paci]] : []), ['في الملف', inF]].filter(x => x[1] !== '' && x[1] != null);
  const opt = (k, t, h, no) => `<div class="iq-o"><button type="button" class="btn${k === 'upd' ? '' : ' alt'}" data-iact="${k}"${no ? ' disabled' : ''}>${t}</button><small>${esc(no ? 'غير متاح: ' + no : h)}</small></div>`;
  $('#ibox').innerHTML = `<div class="cf-h c-${sure ? 'late' : 'vac'}"><b>${sure ? 'العقار موجود بالفعل' : 'يوجد عقار مشابه'}</b><span>«${esc(g.n)}»${n > 1 ? ' · ' + (i + 1) + ' من ' + n : ''}</span></div>
  <div class="xb">${g.ms.length > 1 ? `<div class="du-ls" role="radiogroup" aria-label="العقارات المشابهة">${g.ms.map((y, j) => `<label class="chk"><input type="radio" name="iq" value="${j}"${j === sel ? ' checked' : ''}><span><b>${esc(nmO(y))}</b>${st0(y)}</span></label>`).join('')}</div>` : `<p class="du-w">${st0(m)}</p>`}
  <dl class="cf-rows">${rows.map(([k, v]) => `<div><dt>${esc(k)}</dt><dd>${esc(v)}</dd></div>`).join('')}</dl>
  ${nm === null ? `<div class="iq">${opt('upd', 'تحديث الموجود', 'ما كُتب في الملف فقط، دون العقود والمدفوعات', noU)}${opt('same', 'إضافة عقار جديد بنفس الاسم', 'نسخة ثانية بوحداتها، والأصل يبقى كما هو', noN)}${opt('new', 'إضافة عقار باسم جديد', 'تكتب الاسم الجديد، والأصل يبقى كما هو', noN)}</div>`
    : `<label class="du-r">الاسم الجديد للعقار<input id="iqN" type="text" maxlength="120" value="${esc(nm)}"${err ? ' class="bad" aria-invalid="true"' : ''}></label><div class="err f-err" role="alert">${esc(err || '')}</div>`}</div>
  <div class="cf-acts">${nm === null ? '<button type="button" class="btn alt" data-iact="no">إغلاق دون استيراد هذا العقار</button>' : '<button type="button" class="btn" data-iact="ok">إضافة بهذا الاسم</button><button type="button" class="btn alt" data-iact="back">رجوع</button>'}</div>`;
  if (nm !== null) { const e = $('#iqN'); e.focus(); e.select(); }
}
function impEnd(r) { const d = IQ; IQ = null; if ($('#idlg').open) $('#idlg').close(); if (d) d.done(r); }
// الاسم الجديد: لا يحمله عقار في النظام ولا عقار آخر في الملف
async function impName() {
  const q = IQ, v = $('#iqN').value.trim().replace(/\s+/g, ' ');
  const say = t => { if (IQ === q) { q.nm = v; impDraw(t); } };
  if (!AM.nameKey(v)) return say('اكتب الاسم الجديد');
  if (q.G.some(x => (x !== q.g || AM.nameKey(v) === AM.nameKey(x.n)) && [x.n, (q.dec[x.n] || {}).name].some(y => y && AM.nameKey(y) === AM.nameKey(v)))) return say('هذا الاسم مكتوب في الملف. اكتب اسماً آخر');
  const b = $('#ibox [data-iact=ok]'); b.disabled = true; b.textContent = 'جارٍ الفحص…';
  const ms = await dupFind('props', { ...q.g.rec, name: v }); if (IQ !== q) return;
  if (ms.some(m => m.why.includes('name'))) return say('يوجد عقار بهذا الاسم. اكتب اسماً آخر');
  impEnd({ act: 'new', name: v });
}
$('#idlg').addEventListener('cancel', e => { e.preventDefault(); if (IQ && IQ.nm !== null) { IQ.nm = null; impDraw(); } else impEnd(null); });
$('#idlg').addEventListener('change', e => { if (IQ && e.target.name === 'iq') { IQ.sel = +e.target.value; impDraw(); } });
$('#idlg').addEventListener('keydown', e => { if (e.key === 'Enter' && e.target.id === 'iqN') { e.preventDefault(); impName(); } });
$('#idlg').addEventListener('click', e => { const a = e.target.closest('[data-iact]'); if (!a || !IQ) return; const k = a.dataset.iact;
  if (k === 'no') impEnd(null); else if (k === 'upd') impEnd({ act: 'upd', id: IQ.g.ms[IQ.sel].id }); else if (k === 'same') impEnd({ act: 'same' }); else if (k === 'ok') impName(); else { IQ.nm = k === 'new' ? IQ.g.n : null; impDraw(); } });
// المستأجرون المشابهون من قائمة كبيرة: فهرس بالهوية والاسم وآخر الهاتف، ثم القاعدة نفسها
function tenIdx(list) {
  const M = new Map(), ks = t => [['i', AM.idKey(t.civil)], ['n', AM.nameKey(t.name)], ['t', AM.telKey(t.phone).slice(-7)]].filter(x => x[1]).map(x => x[0] + x[1]);
  const add = t => ks(t).forEach(k => M.has(k) ? M.get(k).push(t) : M.set(k, [t])); list.forEach(add);
  return { add, find: (t, min) => AM.find('tenants', [...new Set(ks(t).flatMap(k => M.get(k) || []))], t, min) };
}
// خانة تغيّرت: يُكتب الفرق بلفظ «من … إلى …». القيمة القديمة والجديدة بين علامتين خفيتين تلوّنهما impNote (أحمر وأخضر)
const impDf = (l, a, b) => l + ': ' + (a === '' || a == null ? 'كان فارغاً ويصير ' : 'من \uE000' + a + '\uE002 إلى ') + '\uE001' + b + '\uE002';
const impNote = t => esc(t).replace(/\uE000/g, '<b class="c-late imp-v">').replace(/\uE001/g, '<b class="c-ok imp-v">').replace(/\uE002/g, '</b>');
function impCheck(raw, dec = {}) {
  const sysP = {}; Object.entries(dec).forEach(([n, d]) => { const p = d.act === 'upd' && S.props[d.id]; if (p && !p.void && !isMv(p.id)) sysP[n] = p; });
  const gone = n => (dec[n] || {}).act === 'upd' && !sysP[n], finN = n => (dec[n] || {}).name || n;
  const R = { props: [], units: [], leases: [] }, newP = {}, unitKey = {}, seenP = {};
  const row = (k, r, cells, errs, warns, data, x) => R[k].push({ row: r.row, cells, errs, warns, data, ...x });
  const posInt = v => { const x = arNum(v); return x === '' ? '' : /^\d+$/.test(x) ? +x : null; };
  raw.props.forEach(r => { const [name, ty, gov, area, block, street, avenue, plot, paci, nb0, bm0, fl0, per0, ut0, rent0] = r.v.map(String); const e = [], w = [];
    let pt = impPtype(ty);
    if (!name) e.push('اسم العقار فارغ');
    else if (newP[name]) e.push('الاسم مكرر في الملف (صف ' + newP[name].row + ')');
    else if (gone(name)) e.push('العقار الموجود أُرشف أو نُقل بعد اختيارك. ارفع الملف من جديد');
    if (sysP[name]) return impPropUp(name, sysP[name], r, { ty, pt, gov, area, block, street, avenue, plot, paci: arNum(paci) }, e, w, fl0, per0, seenP, row);
    if (pt === null) e.push('نوع العقار غير معروف: ' + ty); else if (!pt) { pt = 'inv'; w.push('نوع العقار فارغ، سيكون «استثماري»'); }
    const G = ctry().gov; if (gov && Object.keys(G).length && !G[gov]) e.push('«' + gov + '» ليست في قائمة ' + ctry().ad.gov);
    else if (gov && area && (G[gov] || []).length && !G[gov].includes(area)) w.push('«' + area + '» ليست في قائمة ' + gov + '، ستُحفظ كما كُتبت');
    // المجمع وإدراج الوحدات تلقائياً من عدد الأدوار والوحدات
    const nb = posInt(nb0), fl = posInt(fl0), per = posInt(per0), grent = impAmt(rent0), cmp = pt === 'cmp', bm = /رقم|أرقام|1/.test(bm0) ? 'num' : 'abc';
    if (nb === null || nb > 30 || nb === 0) e.push('عدد العمارات من 1 إلى 30'); if (fl === null || fl > 80) e.push('الأدوار المتكررة رقم من 1 إلى 80'); if (per === null || per > 60) e.push('الوحدات في كل دور رقم من 1 إلى 60'); if (grent === null) e.push('الإيجار ليس رقماً');
    if (ut0 && !UTYPES.includes(ut0)) e.push('نوع الوحدة: اختر من القائمة');
    if (!cmp && (nb || bm0)) w.push('عدد العمارات وتسميتها للمجمع فقط، ستُتجاهل');
    if ((fl || per) && !(fl && per)) e.push('اكتب الأدوار المتكررة والوحدات في كل دور معاً');
    const gen = fl && per ? { fl, per, type: ut0 || (pt ? PTYPES[pt].unit : 'شقة'), rent: grent || '' } : null;
    const d = { name: finN(name), key: name, ptype: pt, gov, area, block, street, avenue, plot, paci, row: r.row, cmp, nb: cmp ? nb || '' : '', bm, gen };
    const like = !e.length && Object.values(newP).find(x => AM.prop(d, x).lvl > 2); if (like) e.push('العقار نفسه في صف ' + like.row + ': ' + AM.whyT(AM.prop(d, like).why));
    const dc = dec[name]; if (dc) { d.dupOk = { of: dc.of, reason: 'استيراد من Excel: ' + (dc.act === 'new' ? 'إضافة باسم جديد بدل «' + name + '»' : 'إضافة عقار جديد بنفس الاسم') }; w.push(dc.act === 'new' ? 'عقار جديد بدل الاسم «' + name + '»، والأصل يبقى كما هو' : 'نسخة ثانية بنفس الاسم بقرارك، والأصل يبقى كما هو'); }
    if (name && !newP[name] && !e.length) newP[name] = d;
    const ex = [cmp ? (nb ? nb + ' عمارات' : 'العمارات من ورقة الوحدات') : '', gen ? gen.fl + ' أدوار × ' + gen.per + ' وحدات' : ''].filter(Boolean).join(' · ');
    row('props', r, [d.name, pt ? PTYPES[pt].t : ty, [gov, area].filter(Boolean).join(' · '), ex], e, w, e.length ? null : d); });
  const propOk = n => newP[n] || sysP[n];
  // العمارة: في المجمع الجديد تُقرأ من الملف، وفي المجمع الموجود يجب أن تكون من عماراته
  const pCmp = P => P && (P.id ? isCmp(P) : P.cmp), sysB = (P, bl) => P && P.id && isCmp(P) ? P.blds.find(b => b.name === bl) || null : null;
  const sysU = (P, sb, no) => { const a = propUnits(P.id).filter(u => arNum(u.no) === no && (!sb || u.bld === sb.id)); return a.find(u => !u.retired) || a[0] || null; };
  const unitsOf = {}; raw.units.forEach(r => { const n = String(r.v[0]); unitsOf[n] = (unitsOf[n] || 0) + 1; });
  raw.units.forEach(r => { const [pn, bl0, no0, fl, ty, desc, rent, ...dv] = r.v.map(String); const e = [], w = [], no = arNum(no0); let bl = arNum(bl0).replace(/^(عمارة|العمارة)\s+/, '');
    const det = {}; XDETS.forEach((d, i) => { const v = (dv[i] || '').trim(); if (!v) return; if (d.opts) { if (d.opts.includes(v)) det[d.k] = v; else e.push(d.t + ': اختر من القائمة'); } else { const x = arNum(v); if (isNaN(+x) || +x < 0) e.push(d.t + ' ليس رقماً'); else det[d.k] = x; } });
    const P = propOk(pn), floor = impFloor(fl), am = impAmt(rent);
    if (!pn) e.push('اسم العقار فارغ'); else if (gone(pn)) e.push('العقار الموجود أُرشف أو نُقل'); else if (!P) e.push('العقار غير موجود في الملف ولا في النظام');
    if (P && pCmp(P)) { if (!bl) e.push('اكتب العمارة (المجمع فيه عدة عمارات)'); else if (P.id && !sysB(P, bl)) e.push('العمارة ' + bl + ' غير موجودة في المجمع، أضفها من «إضافة عمارة»'); }
    else if (bl) { w.push('العقار ليس مجمعاً، ستُتجاهل العمارة'); bl = ''; }
    if (!no) e.push('رقم الوحدة فارغ');
    if (am === null) e.push('الإيجار ليس رقماً');
    const key = pn + '|' + bl + '|' + no, sb = sysB(P, bl);
    if (no && unitKey[key]) e.push('رقم الوحدة مكرر في ' + (bl ? 'العمارة' : 'الملف') + ' (صف ' + unitKey[key].row + ')');
    const U1 = no && P && P.id && !(pCmp(P) && !sb) ? sysU(P, sb, no) : null; if (!floor && !U1) e.push('الدور فارغ');
    const utp = ty || (U1 && U1.type) || (P ? ptype(P).unit : ''), okD = DGRP[ucat(utp)], extra = Object.keys(det).filter(k => !okD.includes(k));
    if (extra.length) { w.push('تفاصيل لا تخص ' + utp + ' ستُتجاهل: ' + extra.map(k => XDETS.find(x => x.k === k).t).join('، ')); extra.forEach(k => delete det[k]); }
    const par = arNum(dv[XDETS.length] || ''); if (par && par === no) e.push('الوحدة الأم هي نفس الوحدة');
    ['pwd', 'pwe', 'pwk'].forEach((k, i) => { const x = impAmt(dv[XDETS.length + 1 + i] || ''); if (x === null) e.push(['سعر اليوم', 'سعر نهاية الأسبوع', 'سعر الأسبوع'][i] + ' ليس رقماً'); else if (x) det[k] = x; });
    if (U1) { if (no && !unitKey[key] && !e.length) unitKey[key] = { id: U1.id, no, row: r.row, up: 1 }; return impUnitUp(U1, r, { pn, bl, no, floor, ty, desc: desc.trim(), am, det, par }, e, w, row); }
    const d = { pn, bl, no, floor, type: utp, desc: desc.trim(), rent: am || '', det, row: r.row, par };
    if (no && !unitKey[key] && !e.length) unitKey[key] = d;
    row('units', r, [finN(pn) + (bl ? ' / ' + bldTitle(bl) : ''), no, floor ? floorName(floor) : '', [d.type, d.desc].filter(Boolean).join(' '), am ? kdTxt(am) : ''], e, w, e.length ? null : d); });
  // الوحدة الأم: موجودة في الملف أو في النظام، وليست هي نفسها وحدة فرعية
  R.units.forEach(x => { const d = x.data; if (!d || !d.par) return; if (d.upd) return; const P = propOk(d.pn), sb = sysB(P, d.bl), fk0 = unitKey[d.pn + '|' + d.bl + '|' + d.par], fk = fk0 && !fk0.up ? fk0 : null;
    const su = !fk && P && P.id ? sysU(P, sb, d.par) : null;
    if (!fk && !su) { x.errs.push('الوحدة الأم ' + d.par + ' غير موجودة في الملف ولا في النظام'); x.data = null; return; }
    if ((fk && fk.par) || (su && su.parentId)) { x.errs.push('الوحدة الأم ' + d.par + ' هي نفسها وحدة فرعية'); x.data = null; return; }
    if (su && liveLease(su.id)) x.warns.push('الشقة الأم ' + d.par + ' مؤجرة كاملة الآن');
    x.warns.push('وحدة فرعية من الشقة ' + d.par); });
  // إدراج تلقائي: عقار جديد له أدوار ووحدات ولا صفوف له في ورقة الوحدات
  R.gen = [];
  Object.values(newP).forEach(P => { if (!P.gen) return; if (unitsOf[P.key]) { R.props.find(x => x.data === P)?.warns.push('له صفوف في ورقة الوحدات، فلم تُدرج وحدات تلقائياً'); return; }
    const bs = P.cmp ? Array.from({ length: P.nb || 1 }, (_, i) => bldAuto(i, P.bm)) : [''];
    if (P.cmp && !P.nb) R.props.find(x => x.data === P)?.warns.push('عدد العمارات فارغ، ستكون عمارة واحدة');
    bs.forEach(bl => { for (let f = 1; f <= P.gen.fl; f++) for (let j = 1; j <= P.gen.per; j++) { const no = unitNo(NUM0, f, j, (f - 1) * P.gen.per + j, P.gen.per), d = { pn: P.key, bl, no, floor: String(f), type: P.gen.type, desc: '', rent: P.gen.rent, det: {}, row: 'تلقائي', auto: 1 };
      unitKey[P.key + '|' + bl + '|' + no] = d; R.gen.push([P.key, bl, no, String(f), P.gen.type, '', P.gen.rent, ...XDETS.map(() => '')]);
      R.units.push({ row: 'تلقائي', cells: [P.name + (bl ? ' / ' + bldTitle(bl) : ''), no, floorName(String(f)), P.gen.type, P.gen.rent ? kdTxt(P.gen.rent) : ''], errs: [], warns: ['أُدرجت تلقائياً'], data: d }); } }); });
  const leaseU = {}, noK = {}, tNew = tenIdx([]), tOld = tenIdx(L('tenants')), tUp = {}; let tn0 = 0;
  raw.leases.forEach(r => { const v = r.v.slice(); const bl0 = v.splice(1, 1)[0]; const [pn, no0, tn, kind, civil0, phone, nat, lno] = v.map(x => x instanceof Date ? '' : String(x)); const e = [], w = [], no = arNum(no0), civil = idFix(civil0);
    const P = propOk(pn), start = impDateOk(v[8]), end0 = v[9] === '' ? '' : impDateOk(v[9]), rent = impAmt(v[10]), dep = impAmt(v[11]);
    let U0 = null, bl = arNum(bl0).replace(/^(عمارة|العمارة)\s+/, '');
    if (!pn) e.push('اسم العقار فارغ'); else if (gone(pn)) e.push('العقار الموجود أُرشف أو نُقل'); else if (!P) e.push('العقار غير موجود');
    if (P && pCmp(P)) { if (!bl) e.push('اكتب العمارة (المجمع فيه عدة عمارات)'); } else bl = '';
    if (!no) e.push('رقم الوحدة فارغ');
    else if (P && (!pCmp(P) || bl)) { const sb = sysB(P, bl); U0 = unitKey[pn + '|' + bl + '|' + no] || (P.id && (!pCmp(P) || sb) ? sysU(P, sb, no) : null); if (!U0) e.push('الوحدة غير موجودة في ورقة الوحدات ولا في النظام'); }
    // الهاتف في الملف محلي بمفتاح دولة المنشأة، أو دولي يبدأ بـ +. ما لا يُقرأ يُحفظ كما كُتب
    const ph = phone ? parsePhone(orgCC(), phone) : null, phn = ph ? telStore(ph) : arNum(phone), T0 = { name: tn, phone: phn, civil };
    // عقد مسجَّل من قبل لا يتغير ولا يتكرر: عند التحديث لا يُمس إلا بيانات مستأجره، وعند إضافة نسخة لا يُنسخ إليها
    const cells = [tn, finN(pn) + (bl ? ' / ' + bldTitle(bl) : '') + ' / ' + no, start ? dmy(start) : String(v[8]), end0 ? dmy(end0) : '', rent ? kdTxt(rent) : ''];
    if (pn && P && no && U0 && !e.length) { const hit = impLease({ dc: dec[pn], P, U0, no, bl, lno, start, T0 });
      if (hit) { if (!hit.own) return row('leases', r, cells, e, ['مسجَّل على العقار الأصل برقم ' + (hit.l.no || '-') + '، فلا يُنسخ'], null, { act: 'same' });
        const df = [[PER[perOf(hit.l)].l || 'الإيجار', kdTxt(hit.l.rent), rent !== '' && rent !== null && num(rent) !== num(hit.l.rent) && kdTxt(rent)], ['التأمين', kdTxt(num(hit.l.deposit)), dep && num(dep) !== num(hit.l.deposit) && kdTxt(dep)], ['البداية', dmy(hit.l.start), start && start !== hit.l.start && dmy(start)], ['النهاية', dmy(hit.l.end), end0 && end0 !== hit.l.end && dmy(end0)]].filter(x => x[2]).map(x => x[0] + ' في الملف ' + x[2] + ' وفي النظام ' + x[1]);
        w.push(hit.l.void ? 'العقد ملغي في النظام، فلن يُضاف' : df.length ? 'العقد مسجَّل ولن يتغير: ' + df.join('، ') : 'العقد مسجَّل ولن يتغير');
        const t = !hit.l.void && ten(hit.l.tenantId), d = t && impTenUp(t, { ...T0, kind, nat, bad: phone && !ph }, w, tUp, tOld, r.row); return row('leases', r, cells, e, w, d || null, { act: d ? 'upd' : 'same' }); }
      if (P.id && L('leases').some(l => l.unitId === U0.id && !l.ended && lLive(l, start || today()))) return row('leases', r, cells, e, ['للوحدة عقد ساري آخر في النظام، فلن يُضاف هذا العقد'], null, { act: 'skip' }); }
    if (!tn) e.push('اسم المستأجر فارغ');
    const ie = idErr(civil); if (ie) e.push(ie);
    if (kind && !['فرد', 'شركة'].includes(kind)) e.push('النوع فرد أو شركة');
    if (!start) e.push(v[8] === '' ? 'بداية العقد فارغة' : 'تاريخ البداية غير صحيح');
    if (end0 === null) e.push('تاريخ النهاية غير صحيح');
    const end = end0 || (start ? addD(addM(start, 12), -1) : '');
    if (!end0 && start) w.push('نهاية العقد فارغة، ستكون ' + dmy(end));
    if (start && end && end < start) e.push('النهاية قبل البداية');
    if (rent === null || rent === '' || !rent) e.push('مبلغ الإيجار مطلوب ورقم');
    const perT = String(v[13] || '').trim(), per = perT ? Object.keys(PER).find(k => PER[k].t === perT) : 'm';
    if (!per) e.push(SHORT.d === perT || SHORT.w === perT ? 'الإيجار اليومي والأسبوعي يُسجل حجزاً من النظام' : 'نوع الإيجار: شهري أو ربع سنوي أو نصف سنوي أو سنوي');
    if (dep === null) e.push('التأمين ليس رقماً');
    // عقد قائم قبل استلام الإدارة
    const mf = v[14] === '' || v[14] == null ? '' : impDateOk(v[14]), pd0 = impAmt(v[15] ?? ''), pp0 = impAmt(v[16] ?? ''), daT = String(v[17] || '').trim(), da = daT ? Object.keys(DEPAT).find(k => DEPAT[k] === daT) : 'us';
    if (mf === null) e.push('تاريخ استلام الإدارة غير صحيح'); if (pd0 === null) e.push('المتأخرات السابقة ليست رقماً'); if (pp0 === null) e.push('المدفوع مقدماً ليس رقماً'); if (!da) e.push('التأمين عند: لدينا أو المالك أو الإدارة السابقة');
    if (start && !e.length) { const me0 = mgErr({ start, end, mgFrom: mf, prevDue: pd0, prevPaid: pp0 }); if (me0) e.push(me0.m); }
    if (start && !mf && start < addM(today(), -1) && !(end && end < today())) w.push('العقد بدأ قبل اليوم بلا «تاريخ استلام الإدارة»، فستُحسب عليه كل دفعاته من بدايته');
    // ضريبة الإيجار: النسبة رقم أو رقم معه %، وتبدأ من بداية العقد ما لم يُكتب تاريخ بعدها
    const tr = +(arNum(v[18]).replace('٫', '.').replace(/[%٪\s]/g, '') || 0), tf = v[19] === '' || v[19] == null ? '' : impDateOk(v[19]);
    if (!(tr >= 0 && tr <= 100)) e.push('نسبة الضريبة من 0 إلى 100'); if (tf === null) e.push('تاريخ بداية الضريبة غير صحيح');
    if (tr > 0 && tr < 1) w.push('النسبة ' + tr + '% أقل من واحد، تأكد منها (15 تعني 15%)'); if (tf && !tr) w.push('تاريخ الضريبة بلا نسبة، سيُتجاهل'); if (tr && !taxCfg().on) w.push('ضريبة الإيجار متوقفة في الإعدادات، وسيُحفظ العقد بضريبته');
    // الخصم والمبلغ الإضافي: من بداية العقد (أو استلام الإدارة) ودائمان
    const adj = [];
    [[-1, 20, 'الخصم'], [1, 22, 'المبلغ الإضافي']].forEach(([sign, i, nm]) => { const a = impAmt(v[i] ?? ''), desc = String(v[i + 1] || '').trim(); if (a === null) e.push(nm + ' ليس رقماً'); else if (a) adj.push({ id: uid(), sign, a: num(a), desc: desc || nm, from: mf || start, ...stamp() }); });
    if (adj.some(x => x.sign < 0 && x.a > num(rent))) e.push('الخصم أكبر من الإيجار');
    const uk = pn + '|' + bl + '|' + no;
    const lu = U0 && start && (leaseU[uk] = leaseU[uk] || []), cl = lu && lu.find(x => x.s <= end && start <= x.e);
    if (cl) e.push('للوحدة عقد آخر في الملف في المدة نفسها (صف ' + cl.row + ')'); if (lu && !e.length) lu.push({ s: start, e: end, row: r.row });
    if (end && end < today() && !e.length) w.push('العقد منتهٍ، وتُسأل عند التأكيد: هل المستأجر ما زال في الوحدة؟');
    if (noKey(lno)) { const du = noUsed(lno, ''); if (du) e.push(du.split('. ')[0]); else if (noK[noKey(lno)]) e.push('رقم العقد مكرر في صف ' + noK[noKey(lno)]); else noK[noKey(lno)] = r.row; }
    // المستأجر: التطابق المؤكد في قاعدة التشابه = مستأجر واحد، والمحتمل يُسجَّل جديداً مع تنبيه
    if (phone && !ph) w.push('رقم الهاتف غير مكتمل أو ينقصه مفتاح الدولة، سيُحفظ كما كُتب');
    const fo = tOld.find(T0, 2), old = fo[0] && fo[0].lvl > 2 ? fo[0].o : null, fn = !old && tNew.find(T0, 3)[0]; let tk = '';
    if (old) w.push('المستأجر موجود في النظام، سيُربط به العقد' + (old.name === tn ? '' : ': ' + old.name));
    else if (fn) { tk = fn.o.id; w.push('نفس المستأجر في صف ' + fn.o.row); }
    else { tk = 'n' + (++tn0); if (!e.length) tNew.add({ ...T0, id: tk, row: r.row }); if (fo[0]) w.push('يشبه المستأجر «' + fo[0].o.name + '» (' + AM.whyT(fo[0].why) + ')، وسيُسجَّل مستأجراً جديداً'); }
    const d = e.length ? null : { pn, bl, no, U0, tk, old: old ? old.id : '', t: { name: tn, kind: kind || (P && isCom(P) ? 'شركة' : 'فرد'), civil, phone: phn, nat }, l: { no: lno, start, end, per: per || 'm', rent, deposit: dep || 0, purpose: String(v[12] || ''), mgFrom: mf, prevDue: pd0, prevPaid: pp0, depAt: da, ...(adj.length ? { adj } : {}), ...(tr ? { tax: { r: tr, from: tf && tf > start ? tf : start } } : {}) } };
    row('leases', r, [tn, finN(pn) + (bl ? ' / ' + bldTitle(bl) : '') + ' / ' + no, start ? dmy(start) : String(v[8]), end ? dmy(end) : '', rent ? kdTxt(rent) + (tr > 0 ? ' + ' + tr + '%' : '') : ''], e, w, d); });
  R.err = ['props', 'units', 'leases'].reduce((a, k) => a + R[k].filter(x => x.errs.length).length, 0);
  return R;
}
const kdTxt = kd;
/* تحديث الموجود (0.70.0): الخانة المكتوبة المختلفة وحدها تتغير، والفارغة لا تمسح شيئاً */
const impSame = (a, b) => String(a ?? '').trim().replace(/\s+/g, ' ') === String(b ?? '').trim().replace(/\s+/g, ' ');
function impPropUp(name, p, r, v, e, w, fl0, per0, seen, row) {
  const ad = propCx(p).ad, K = CXS.KW.ad, set = {}, df = [], G = ctry().gov;
  if (seen[name]) e.push('الاسم مكرر في الملف (صف ' + seen[name] + ')'); else seen[name] = r.row;
  if (v.ty && v.pt === null) e.push('نوع العقار غير معروف: ' + v.ty);
  if (v.gov && Object.keys(G).length && !G[v.gov] && v.gov !== p.gov) e.push('«' + v.gov + '» ليست في قائمة ' + ctry().ad.gov);
  if (!impSame(name, p.name)) { set.name = name; df.push(impDf('الاسم', p.name, name)); }
  if (v.pt && v.pt !== ptypeKey(p)) { if ((v.pt === 'cmp') !== isCmp(p)) w.push('نوع العقار لا يتحول بين مجمع وعقار واحد، فلن يتغير'); else { set.ptype = v.pt; set.cat = PTYPES[v.pt].t; df.push(impDf('النوع', ptype(p).t, PTYPES[v.pt].t)); } }
  ['gov', 'area', 'block', 'street', 'avenue', 'plot', 'paci'].forEach(k => { if (!v[k] || impSame(v[k], p[k]) || (k === 'paci' && AM.idKey(v[k]) === AM.idKey(p[k]))) return; const a = ad[k] || K[k]; set[k] = v[k]; df.push(impDf(k === 'gov' || k === 'area' ? a : k === 'paci' ? a[1] : a[0], p[k], v[k])); });
  if (fl0 || per0) w.push('العقار موجود، فلن تُدرج له وحدات تلقائياً');
  const n = { ...p, ...set }, ch = !!df.length, ot = ch && DUP_K.props.some(k => k in set) ? AM.find('props', L('props'), n, 3).map(x => x.id).filter(x => !((p.dupOk || {}).of || []).includes(x)) : [];
  if (ot.length) { set.dupOk = { of: [...((p.dupOk || {}).of || []), ...ot], reason: 'تحديث من ملف Excel مع بقاء عقار مشابه' }; w.push('بعد التحديث يطابق «' + S.props[ot[0]].name + '» أيضاً، ويبقى كل منهما وحده'); }
  row('props', r, [n.name, ptype(n).t, [n.gov, n.area].filter(Boolean).join(' · '), propUnits(p.id).filter(u => !u.retired).length + ' وحدة مسجلة'], e, [...(ch ? df : ['لا فرق في بيانات العقار']), ...w], e.length || !ch ? null : { upd: p.id, set }, { act: ch ? 'upd' : 'same' });
}
function impUnitUp(u, r, v, e, w, row) {
  const set = {}, df = [], put = (k, l, x, o = u[k], t = y => y) => { if (x === '' || x == null || impSame(x, o)) return; set[k] = x; df.push(impDf(l, o === '' || o == null ? '' : t(o), t(x))); };
  if (u.retired) w.push('الوحدة ملغاة التقسيم وتبقى للكشوف فقط، فلن تتغير');
  else {
    const F = impFloor(flCode(u.floor)); if (v.floor && v.floor !== F) { set.floor = v.floor; df.push(impDf('الدور', floorName(u.floor), floorName(v.floor))); }
    if (v.ty && v.ty !== u.type && (/موقف|حارس/.test(v.ty) || /موقف|حارس/.test(u.type || ''))) w.push('نوع الموقف وغرفة الحارس لا يتغير من الملف'); else put('type', 'النوع', v.ty);
    put('desc', 'الوصف', v.desc); if (v.am && num(v.am) !== num(u.rent)) { set.rent = v.am; df.push(impDf('الإيجار المعروض', u.rent ? kdTxt(u.rent) : '', kdTxt(v.am))); }
    Object.entries(v.det).forEach(([k, x]) => { const d = DETS.find(y => y.k === k), l = d ? d.t : { pwd: 'سعر اليوم العادي', pwe: 'سعر يوم نهاية الأسبوع', pwk: 'سعر الأسبوع' }[k]; if (d ? d.opts || +x !== +(u[k] ?? '') || (u[k] ?? '') === '' : num(x) !== num(u[k])) put(k, l, x, u[k], d ? undefined : kdTxt); });
    if (v.par && arNum((parentOf(u) || {}).no || '') !== v.par) w.push('الوحدة الأم لا تتغير من الملف. استعمل «تقسيم الوحدة»');
  }
  const ch = !!df.length, n = { ...u, ...set };
  row('units', r, [(S.props[u.propId] || {}).name + (v.bl ? ' / ' + bldTitle(v.bl) : ''), u.no, floorName(n.floor), [n.type, n.desc].filter(Boolean).join(' '), n.rent ? kdTxt(n.rent) : ''], e, [...(ch ? df : ['لا فرق']), ...w], e.length || !ch ? null : { upd: u.id, set }, { act: ch ? 'upd' : 'same' });
}
// العقد المكتوب في الملف مسجَّل من قبل؟ own = على العقار الذي يُحدَّث، وغيرها = على الأصل الذي تُنشأ له نسخة
function impLease({ dc, P, U0, no, bl, lno, start, T0 }) {
  if (!dc) return null; const own = !!P.id, ps = own ? [P.id] : dc.of, k = noKey(lno);
  const same = (l, u) => { const n = k && noKey(l.no) === k && !l.noTmp, s0 = !!start && l.start === start, pl = own ? u.id === U0.id : arNum(u.no) === no && (bldOf(u) ? bldOf(u).name : '') === (bl || ''); return n && pl && s0 || (n || pl && s0) && AM.tenant(T0, ten(l.tenantId) || {}).lvl > 0; };
  const ls = Object.values(S.leases).filter(l => { const u = !isBk(l) && S.units[l.unitId]; return u && ps.includes(u.propId) && same(l, u); }).sort((a, b) => !!a.void - !!b.void);
  return ls.length ? { l: ls[0], own } : null;
}
// بيانات مستأجر العقد المسجَّل: التطابق المؤكد، أو الاسم نفسه على العقد نفسه. والمحتمل لا يُحدَّث
function impTenUp(t, v, w, tUp, tOld, rw) {
  const m = AM.tenant(v, t); if (m.lvl !== 3 && m.lvl !== 1) { w.push('المستأجر في الملف «' + v.name + '» لا يطابق «' + t.name + '» تطابقاً مؤكداً، فلن تتغير بياناته'); return null; }
  let set = {}, df = []; const put = (k, l, x) => { if (!x || impSame(x, t[k])) return; set[k] = x; df.push(impDf(l, t[k], x)); };
  put('name', 'اسم المستأجر', v.name); if (v.bad) w.push('رقم الهاتف غير مكتمل، فلن يتغير'); else if (!AM.sameTel(v.phone, t.phone)) put('phone', 'الهاتف', v.phone);
  if (v.civil && !idHid(v.civil) && !t.civil) { const er = idErr(v.civil); if (er) w.push(er); else put('civil', idL(v.civil), v.civil); }
  if (['فرد', 'شركة'].includes(v.kind)) put('kind', 'النوع', v.kind); put('nat', 'الجنسية', v.nat);
  if (DUP_K.tenants.some(k => k in set)) { const o = tOld.find({ ...t, ...set }, 3)[0]; if (o) { w.push('التعديل يجعله مطابقاً للمستأجر «' + o.o.name + '»، فلن تتغير بياناته. راجعهما من «دمج مكرر»'); return null; } }
  const was = tUp[t.id]; if (was && Object.keys(set).some(k => k in was.set && was.set[k] !== set[k])) { w.push('بيانات المستأجر مختلفة في صف ' + was.row + '، ويُؤخذ بها'); return null; }
  if (!was) tUp[t.id] = { set, row: rw }; if (!df.length) return null; w.push(...df); return { updT: t.id, set };
}
// الملف كما رُفع مع الوحدات المُدرجة تلقائياً في ورقة الوحدات
function impGenDl() {
  if (!IMP || !IMP.raw) return; const cv = v => v instanceof Date ? dmy(impDate(v)) : v;
  const rows = k => IMP.raw[k].map(r => r.v.map(cv));
  impBook({ props: rows('props'), units: [...rows('units'), ...IMP.gen], leases: rows('leases') }, 'العقارات مع الوحدات المدرجة');
}
function impSave() {
  if (!IMP || IMP.err) return;
  // تغيّرت البيانات (من جهاز آخر) بعد عرض المراجعة: تُعرض من جديد قبل الحفظ
  const N = impCheck(IMP.raw, IMP.dec), vw = x => JSON.stringify(['props', 'units', 'leases'].map(k => x[k].map(y => [y.cells, y.errs, y.warns, y.act])));
  if (vw(N) !== vw(IMP)) { IMP = Object.assign(N, { file: IMP.file, raw: IMP.raw, dec: IMP.dec, skip: IMP.skip }); render(); toast('تغيّرت البيانات بعد المراجعة. راجع الصفوف ثم أكّد', 'info'); return; }
  // العقود المنتهية في الملف (0.80.0): من ما زال في الوحدة يستمر إيجاره، وغيره يُسجَّل خارجاً بتاريخ النهاية. وما بعده عقد على وحدته لا يُسأل عنه
  const xl = IMP.leases.filter(r => r.data && r.data.l && r.data.l.end < today()), key = d => d.pn + '|' + d.bl + '|' + d.no;
  const xa = xl.filter(({ data: d }) => !IMP.leases.some(q => q.data && q.data.l && key(q.data) === key(d) && q.data.l.start > d.l.end) && !(d.U0.id && L('leases').some(l => l.unitId === d.U0.id && l.start > d.l.end)));
  if (xa.length && !IMP.inn) {
    openForm({ title: 'عقود منتهية في الملف', values: { inn: [] }, still: 1, saveText: 'متابعة الاستيراد', fields: [{ k: '_x', type: 'sep', label: 'حدد من ما زال في الوحدة، فيستمر إيجاره شهرياً حتى التسليم أو التجديد. ومن لا تحدده يُسجَّل خارجاً بتاريخ نهاية عقده.' },
      { k: 'inn', label: 'ما زال في الوحدة', type: 'checks', all: 1, opts: xa.map(r => ({ v: String(r.row), t: r.cells[0] + ' · ' + r.cells[1] + ' · انتهى ' + dmy(r.data.l.end) })) }],
      onSave: v => { IMP.inn = new Set(v.inn); closeForm(); impSave(); return 'wait'; } });
    return;
  }
  const ld = IMP.leases.filter(r => r.data && r.data.l && r.data.U0.id && landOf(unit(r.data.U0.id)) === LAND_S);
  if (ld.length && !IMP.land) { const M = IMP; landAsk('عقود في الملف على شاليهات «' + LAND_S + '»: ' + ld.length + '. لم يُحفظ شيء بعد.').then(ok => { if (!ok || IMP !== M) return; IMP.land = 1; ld.forEach(r => { r.data.l.landOk = [landE(unit(r.data.U0.id), r.data.l.start, r.data.l.end)]; }); impSave(); }); return; }
  xl.forEach(r => { if (!(IMP.inn && IMP.inn.has(String(r.row)))) r.data.l.evicted = { date: r.data.l.end, note: 'خرج قبل الاستيراد', ...stamp() }; });
  const up = { p: 0, u: 0, t: new Set() }; ['props', 'units', 'leases'].forEach(k => { IMP[k] = IMP[k].filter(({ data: d }) => { if (!d || !(d.upd || d.updT)) return true; const c = k === 'leases' ? 'tenants' : k, id = d.upd || d.updT, o = S[c][id];
    if (o) { S[c][id] = { ...o, ...d.set, ...(d.set.dupOk ? { dupOk: { ...d.set.dupOk, ...stamp() } } : {}) }; if (c === 'props') up.p++; else if (c === 'units') up.u++; else up.t.add(id); } return false; }); });
  const pid = {}, uidm = {}, tid = {}; let np = 0, nu = 0, nt = 0, nl = 0;
  // مفتاح العقار اسمه في الملف. والموجود من قرار المستخدم. وعمارات المجمع الجديد بترتيب ظهورها في الوحدات؛ والموجود من عماراته
  const bmap = {}; Object.entries(IMP.dec).forEach(([n, d]) => { const p = d.act === 'upd' && S.props[d.id]; if (!p) return; pid[n] = p.id; if (isCmp(p)) p.blds.forEach(b => bmap[n + '|' + b.name] = b.id); });
  IMP.props.forEach(r => { const d = r.data; if (!d) return; const id = uid(); pid[d.key] = id; np++;
    const blds = []; if (d.cmp) IMP.units.forEach(x => { const u = x.data; if (u && u.pn === d.key && u.bl && !blds.some(b => b.name === u.bl)) { const b = { id: uid(), name: u.bl }; blds.push(b); bmap[d.key + '|' + u.bl] = b.id; } });
    S.props[id] = { id, name: d.name, ptype: d.ptype, cat: PTYPES[d.ptype].t, gov: d.gov, area: d.area, block: d.block, street: d.street, avenue: d.avenue, plot: d.plot, paci: d.paci, sharedParking: [], num: { ...NUM0 }, ...(blds.length ? { blds } : {}), ...(d.dupOk ? { dupOk: { ...d.dupOk, ...stamp() } } : {}), created: stamp(), imported: 1 }; });
  IMP.units.forEach(r => { const d = r.data; if (!d) return; const id = uid(); uidm[d.pn + '|' + d.bl + '|' + d.no] = id; nu++;
    const u = { id, propId: pid[d.pn], ...(d.bl && bmap[d.pn + '|' + d.bl] ? { bld: bmap[d.pn + '|' + d.bl] } : {}), no: d.no, floor: d.floor, type: d.type, rent: d.rent, ...(d.desc ? { desc: d.desc } : {}), ...d.det };
    if (/موقف/.test(d.type)) u.pk = 'rent'; if (/حارس/.test(d.type)) u.svc = true; S.units[id] = u; });
  // ربط الوحدات الفرعية بأمها، والأم تصير مقسمة
  IMP.units.forEach(r => { const d = r.data; if (!d || !d.par) return; const me0 = uidm[d.pn + '|' + d.bl + '|' + d.no], P = S.props[pid[d.pn]], bid = d.bl ? bmap[d.pn + '|' + d.bl] : '';
    const paId = uidm[d.pn + '|' + d.bl + '|' + d.par] || (L('units').find(u => u.propId === pid[d.pn] && String(u.no) === d.par && (!bid || u.bld === bid)) || {}).id;
    if (!paId || !me0 || !P) return; S.units[me0].parentId = paId; if (!S.units[paId].split) S.units[paId] = { ...S.units[paId], split: { at: today(), by: me()?.name || '', imported: 1 } }; });
  let ln = Object.values(S.leases).length;
  IMP.leases.forEach(r => { const d = r.data; if (!d) return;
    let t = d.old || tid[d.tk]; if (!t) { t = uid(); tid[d.tk] = t; S.tenants[t] = { id: t, ...d.t, imported: 1 }; nt++; }
    const u = d.U0.id || uidm[d.pn + '|' + d.bl + '|' + d.no]; const id = uid(); nl++;
    S.leases[id] = mgClean({ id, unitId: u, tenantId: t, ...d.l, created: stamp() }); if (!d.l.no) noAuto(S.leases[id], leaseNo()); });
  C = null; persist(); IMP = null;
  const T = [[np, 'عقار'], [nu, 'وحدة'], [nt, 'مستأجر'], [nl, 'عقد']], T2 = [[up.p, 'عقار'], [up.u, 'وحدة'], [up.t.size, 'مستأجر']], tx = a => a.filter(x => x[0]).map(x => x[0] + ' ' + x[1]).join('، ');
  toast('تم الاستيراد. ' + [tx(T) && 'أُضيف: ' + tx(T), tx(T2) && 'حُدّث: ' + tx(T2)].filter(Boolean).join('. '));
  sTab = 'props'; go('settings');
}
/* دليل الاستخدام (مثل نظام الصرف): أقسام قابلة للطي وأسئلة شائعة، مع بحث */
const GUIDE = [
  ['البداية', [
    ['أين أجد كل إعداد؟', '«الإعدادات» ثلاثة تبويبات، وأقسام كل تبويب في الصف الذي تحته. «العقارات»: العقارات وملفات Excel، العقد والتوقيع، المؤرشفات. «المستخدمون والدعم»: المستخدمون، إذن الدعم، عن الموقع. «عامة»، وتُضبط مرة في البداية: الشركة والشعار، الدولة والعملة والضريبة، الطباعة، حروف الأرقام، النسخ الاحتياطي.'],
    ['شاشة الإعداد الأول', 'تظهر لمدير المنشأة عند أول دخول: اكتب اسم الشركة، ارفع الشعار، واضبط حروف أرقام المستندات، وكل خطوة تُحفظ عند «التالي». «تخطي الآن» يؤجلها، وتفتحها متى شئت من «الإعدادات ← عامة ← الشركة والشعار» بزر «إعادة شاشة الإعداد»، وتجد فيها ما كتبته.'],
    ['أول خطوة', 'من «الإعدادات» أضف عقارك بزر «إضافة عقار»: اكتب الاسم والنوع والعنوان، ثم عدد الأدوار ووحدات كل دور وأنواعها وإيجارها. تُنشأ الوحدات وأرقامها تلقائياً.'],
    ['عندك بيانات كثيرة؟', 'من «الإعدادات ← العقارات» نزّل النموذج، وعبّئ العقارات والوحدات والمستأجرين والعقود، ثم ارفعه وراجع كل صف قبل الحفظ. الخانات فيها قوائم منسدلة حتى لا يُكتب نوع خطأ.'],
    ['استيراد عقار موجود', 'إن كان في الملف عقار مسجَّل من قبل تظهر رسالة «العقار موجود بالفعل» لكل عقار وحده. «تحديث الموجود» يغيّر ما كُتب في الملف فقط، والخانة الفارغة لا تمسح شيئاً، والعقود والمدفوعات القائمة لا تتغير. «إضافة عقار جديد بنفس الاسم» أو «باسم جديد» تنشئ نسخة بوحداتها دون العقود المسجَّلة على الأصل. وإغلاق الرسالة يستبعد هذا العقار وحده. ولتعديل عقار في Excel: من صفحته ← «بيانات العقار» ← «تصدير هذا العقار»، ثم عدّل الملف وارفعه.'],
    ['شعار المكتب ورأس المطبوعات', 'من «الإعدادات ← عامة ← الشركة والشعار» ارفع الشعار. ومن «الإعدادات ← عامة ← الطباعة»: وصف المكتب ونص التذييل من «العناصر» (بيانات الشركة، ونص التذييل)، والختم والتوقيع من «كل المقاسات ← الختم». المعاينة تتغير أمامك، ثم «حفظ».'],
    ['مقاس الورق والطباعة الحرارية', 'من «الإعدادات ← عامة ← الطباعة ← كل المقاسات ← المستندات» اختر مقاس العقود والسندات والحجوزات والكشوف والجداول: A4 أو A5 بالطول أو بالعرض، أو رول حراري 80 أو 58 مم. ولكل مقاس تبويب لخطه وأبعاده.']]],
  ['العقارات والوحدات', [
    ['صفحة العقار', 'اضغط بطاقة العقار في الرئيسية. ترى الأدوار وفي كل دور بطاقات الوحدات بلون حالتها: أخضر مؤجرة، أحمر متأخرة، برتقالي شاغرة، أزرق صيانة، بنفسجي نزاع، وردي عقد منتهٍ والمستأجر باقٍ.'],
    ['تفاصيل الوحدة', 'اضغط الوحدة لفتح تفاصيلها: المستأجر والعقد والرصيد، وأزرار التحصيل والتأجير والكشف. التفاصيل (غرف، حمامات، مطبخ...) تتغير حسب نوع الوحدة.'],
    ['الشقة المقسمة', 'شقة قُسّمت لوحدات أصغر خلف باب واحد: افتح الوحدة ← «المزيد» ← «تقسيم الوحدة» واختر العدد والنوع والأسماء. تؤجر كل وحدة وحدها أو الشقة كاملة لمستأجر واحد، وبطاقتها في الدور فيها مربع ملون لكل وحدة. ومنها «توزيع فاتورة الكهرباء والماء» و«كشف مجمّع للشقة» و«إلغاء التقسيم».'],
    ['على من التكاليف', 'في كل عقد قسم «على من التكاليف»: الكهرباء، الماء، صيانة المكيف، الصيانة العامة، المشتركات، ولكل بند: شامل في الإيجار أو على المستأجر أو على المالك. والافتراضي لكل عقار من «تعديل بيانات العقار». ما على المستأجر يُضاف لكشفه: حصة الفاتورة الموزعة، وتكلفة الصيانة بعد «اعتماد على المستأجر».'],
    ['طباعة العقد', 'من نافذة الوحدة المؤجرة أو بطاقة المستأجر ← «طباعة العقد»: العقد بترويسة المكتب وفيه فقرة «على من التكاليف» ومكان التوقيعين.'],
    ['إنهاء إدارة عقار وتسليمه', 'من صفحة العقار ← «بيانات العقار» ← «إنهاء إدارة العقار»: التاريخ والجهة المستلمة ومن يحصّل المتأخرات، ثم راجع وأكّد. يخرج العقار من القوائم ولا يُحذف شيء، وتطبع كشف التسليم وتنزّل ملف Excel من تبويب «التسليم»، ويمكن التراجع.'],
    ['المستأجر بعد استلام عقار من إدارة سابقة', 'عقده يستمر كما هو بلا أي إجراء. وإن أراد عقداً باسم إدارتكم: بطاقة المستأجر ← «عقد جديد»، فينتهي القديم في اليوم السابق ويرتبط بالجديد. ولإبلاغ المستأجرين: صفحة العقار ← «بيانات العقار» ← «إشعار المستأجرين»، ورقة لكل مستأجر بالإدارة الجديدة وطريقة الدفع.'],
    ['نقل عقار مباشرة برمز', 'المسلِّم: من تبويب «التسليم» ← «رمز نقل مباشر»، وأرسل الرمز لمدير الجهة المستلمة. المستلم: «الإعدادات ← العقارات» ← «استلام عقار برمز»، راجع الملخص ثم اقبل أو ارفض. تنتقل العقود بأرصدتها، ولا تنتقل السندات ولا الملاحظات الداخلية.'],
    ['تعديل دور كامل', 'من «إعدادات الأدوار والوحدات» داخل صفحة العقار تعدّل دوراً كاملاً دفعة واحدة أو تنسخه أو تحذفه.'],
    ['طريقة ترقيم الوحدات', 'عند إضافة العقار تختار الطريقة كما هي على أبواب العقار: الدور ثم رقم الوحدة (101 أو 1001)، أو تسلسلي متصل عبر الأدوار (1-5 ثم 6-10)، أو الدور - الوحدة (1-1)، أو الدور ثم حرف (1أ)، أو حرف الدور ثم رقم (أ1)، أو حروف متصلة (أ، ب)، مع بادئة اختيارية والأرضي ضمنها أو بترقيمه. لإعادة ترقيم عقار بلا عقود: «إعدادات الأدوار والوحدات» ثم «طريقة الترقيم». ورقم أي وحدة يُعدَّل يدوياً من «تعديل الوحدة».']]],
  ['المستأجرون والعقود', [
    ['مستأجر جديد', 'زر «+ مستأجر جديد» يجمع كل شيء في شاشة واحدة: بياناته، الوحدة، شروط العقد، وتحصيل التأمين وأول إيجار إن أردت. لو أغلقت النموذج قبل الحفظ تبقى مسودتك وتعود عند فتحه.'],
    ['بطاقة المستأجر', 'فيها كل إجراءاته: تحصيل، تجديد، كشف، إخلاء، تعديل.'],
    ['متى يظهر المستأجر متأخراً؟', 'آخر موعد للدفع = يوم الاستحقاق + مهلة السماح، والتأخير من اليوم التالي له، وقبله يظهر «مستحق». مثال: يوم 5 ومهلة 5 أيام، فالمتأخر من يوم 11. اضبطهما للمكتب من «الإعدادات ← العقارات ← مواعيد الدفع»، أو لعقد واحد من نموذجه. الشهر القصير يُؤخذ آخر يوم فيه، ولا يتغير مبلغ ولا رصيد. وغرامة التأخير مقفولة حتى يفتحها المدير.'],
    ['حزمة الإخلاء', 'من بطاقة المستأجر أو الوحدة ← «حزمة الإخلاء»: تسليم الوحدة عند السكن، واستلامها عند الخروج بفرق العدادات والمفاتيح، وبراءة الكهرباء والماء، والمخالصة النهائية. الناقص مكتوب أعلاها، ونقصها لا يمنع الإخلاء. «طباعة الحزمة» تطبع الأربع معاً، والتأمين يُسوّى بسند مستقل.'],
    ['انتهى العقد والمستأجر ما زال في الوحدة', 'تظهر الوحدة والعقد بحالة «منتهٍ والمستأجر باقٍ» في الرئيسية والإشعارات وصفحة العقود، ولا تُعد شاغرة. يستمر الإيجار شهرياً في يوم الدفع نفسه، والعقد السنوي أو الربعي يُقسم على شهوره. كل شهر يبدأ يُحسب كاملاً. وتخرج منها بأحد زرين في بطاقة الوحدة أو المستأجر: «تجديد» عقد جديد من اليوم التالي للنهاية وينتقل إليه ما دُفع زيادة، أو «إنهاء وتسليم» بتاريخ التسليم الفعلي فيتوقف الإيجار وتصير الوحدة شاغرة.'],
    ['أرقام العقود', 'العقود الجديدة ترقّم بالسنة مثل «ع 7/2026»، ويبدأ العد من 1 مع كل سنة. العقود القديمة تحتفظ بأرقامها.'],
    ['نوع الإيجار', 'في كل عقد قائمة «نوع الإيجار»: يومي، أسبوعي، شهري، ربع سنوي، نصف سنوي، سنوي. الشهري وما بعده عقد بدفعات مقدّمة في أول كل فترة، ومبلغ الإيجار هو مبلغ الفترة كلها (العقد السنوي يُكتب مبلغ السنة). اليومي والأسبوعي يفتحان نموذج الحجز القصير بما كتبته.'],
    ['الحجز اليومي والأسبوعي', 'من الوحدة ← «حجز جديد» أو من تبويب «التقويم والحجوزات» بالضغط على يوم فارغ: اسم الضيف وهاتفه، يوم الدخول والخروج، ويُحسب المبلغ من أسعار الوحدة (اليوم العادي، نهاية الأسبوع، الأسبوع) ويمكن تعديله. سجّل العربون والتأمين إن وُجد. لا يُحجز المكان مرتين في نفس الليلة، ويوم خروج ضيف يصلح لدخول آخر.'],
    ['شاليه أملاك الدولة', 'في الكويت، لكل وحدة من نوع «شاليه» خانة «طبيعة الملكية»: ملك خاص، أو أملاك دولة، أو غير محددة. اضبطها من «تعديل الوحدة»، أو لكل الشاليهات مرة واحدة من «إعدادات الأدوار والوحدات»، أو عند إضافة العقار. عند حجز شاليه «أملاك دولة» أو تأجيره أو تجديد عقده تظهر نافذة تنبيه بحظر وزارة المالية تأجيره للغير. «رجوع» لا يحفظ شيئاً، و«أكمل رغم التنبيه» يكمل ويُحفظ قرارك باسمك ووقته على الحجز أو العقد. ولشاليه أملاك الدولة خانة اختيارية «تاريخ انتهاء الترخيص»: يظهر تذكير بتجديده في الإشعارات قبل 30 يوماً وبعد الانتهاء، والتنبيه يبقى كما هو ولو كان الترخيص سارياً.'],
    ['أسعار الحجز وأيام نهاية الأسبوع', 'أسعار كل وحدة من «تعديل الوحدة». أيام نهاية الأسبوع وساعة الدخول والخروج لكل عقار من «تعديل بيانات العقار» (الافتراضي الخميس والجمعة والسبت، دخول 4 العصر وخروج 12 الظهر).'],
    ['إلغاء الحجز ورد التأمين', 'من تفاصيل الحجز ← «إلغاء الحجز»: اكتب ما تحتفظ به من المدفوع ويُرد الباقي بسند صرف «رد عربون». والتأمين يُرد بعد الخروج من «رد التأمين»، ومع الخصم يُكتب السبب.'],
    ['متى يُعد الحجز متأخراً؟', 'باقي مبلغ الحجز يُستحق يوم الدخول. ما دام الضيف مقيماً يظهر «عليه باقٍ» بالبرتقالي، وإن خرج ولم يدفع يظهر متأخراً بالأحمر في الإشعارات والتحصيل السريع.']]],
  ['المال', [
    ['التحصيل السريع', 'الزر الذهبي في الشريط العلوي: ابحث عن المستأجر أو الوحدة، اكتب المبلغ، أكّد. يصدر سند قبض وإيصال يُطبع أو يُرسل واتساب، أو صوّر الإيصال اليدوي.'],
    ['ما الذي ينقصه توقيع؟', '«الكشوف ← المراجعة» تعدّ العقود وسندات الصرف التي طُبعت ومضت مهلتها بلا نسخة موقّعة، وما يحتاج توقيعاً جديداً، ولكل العقارات أو لعقار واحد. اضغط أي سطر لفتح مستنده ورفع نسخته، و«طباعة» تطبع التقرير. المهلة من «الإعدادات ← العقارات ← العقد والتوقيع».'],
    ['المستندات والأرشفة', 'صفحة «المستندات» فيها كل عقد وسند وحجز. اطبع، وقّع، ثم ارفع النسخة الموقّعة بالكاميرا أو PDF واضغط «اعتماد النسخة الموقّعة» فيُقفل المستند. سجّل مكان الأصل من «مكان الأصل». لا يُحذف شيء: يُلغى بسبب أو يُؤرشف.'],
    ['المستأجر أو العقار مسجَّل من قبل', 'إن شابه ما تكتبه سجلاً موجوداً تظهر نافذة فيها الموجود وسبب التشابه. «استخدام الموجود» يكمل العقد باسمه، ومنه المستأجر نفسه الذي يأخذ وحدة ثانية. و«إنشاء رغم التشابه» يحتاج سبباً مكتوباً. وإن كان السجل مكرراً فعلاً فالمدير يدمجه بزر «دمج مكرر» في بطاقة المستأجر أو في «بيانات العقار»: يرى ما سينتقل قبل التأكيد، ويتراجع من الإعدادات ← العقارات ← المؤرشفات.'],
    ['كيف أعرف أن الحفظ تم؟', 'تظهر رسالة خضراء باسم ما حُفظ بعد وصوله إلى قاعدة البيانات. بلا إنترنت تظهر «محفوظ على جهازك» ويُرسل تلقائياً عند عودة الاتصال. وإن رُفض الحفظ تظهر رسالة حمراء بالسبب، ومعها «فتح ما كتبته» لتصحيحه.'],
    ['سجل أُدخل بالخطأ', 'افتح «تعديل» العقار أو الوحدة أو المستأجر واضغط «أرشفة». إن كانت عليه عقود أو سندات فالزر «أرشفة قسرية» وهو للمدير وحده: راجع ما سيختفي واكتب السبب ثم أكّد. تبقى العقود والسندات محفوظة ومؤرشفة معه، ويرجع كل شيء كما كان من الإعدادات ← العقارات ← المؤرشفات.'],
    ['السندات', 'سند القبض يرقّم «ق 52/2026» وسند الصرف «ص 14/2026». السند لا يُحذف، يُلغى مع ذكر السبب، والإلغاء بعد يومه للمالك فقط. زر «نسخ» في سند الصرف يفتح سنداً جديداً بنفس بياناته.'],
    ['المبلغ بالحروف', 'قف بالمؤشر على أي مبلغ (أو اضغطه في الجوال) يظهر مكتوباً بالحروف. والمبالغ السالبة تظهر بالأحمر بين قوسين.']]],
  ['الجداول والطباعة', [
    ['البحث والترتيب', 'كل جدول فيه بحث، وترتيب بالضغط على عنوان العمود. البحث يتجاهل الهمزات والتشكيل والأرقام الهندية، فـ«احمد» تجد «أحمد».'],
    ['الأعمدة', 'زر «الأعمدة» يخفي ما لا تحتاجه من أعمدة، وعلى الكمبيوتر اسحب حافة عنوان العمود لتغيير عرضه. يُحفظ اختيارك لكل جدول، والأعمدة المخفية لا تظهر في التصدير والطباعة.'],
    ['التصدير والطباعة', 'زر «Excel» يصدّر الجدول كما تراه بعد البحث والفلتر، وزر «طباعة» يطبعه بشكل رسمي بالترويسة.']]],
  ['الحساب والأمان', [
    ['المستخدمون', 'المدير يضيف موظفيه من «الإعدادات ← المستخدمون والدعم» ويختار لكل واحد دوره: مدير، محاسب، صيانة، حارس أو مندوب (يرى تحصيل عقاراته فقط)، مشاهد.'],
    ['إذن الدعم', 'فريق الدعم لا يرى بياناتك إلا إذا منحته إذناً من «الإعدادات ← المستخدمون والدعم»، وأنت تختار مستواه ومدته، ويمكنك سحبه في أي وقت، وكل اطلاع مسجل.'],
    ['النسخ الاحتياطي', 'من «الإعدادات ← عامة ← النسخ الاحتياطي» اضغط «حفظ نسخة احتياطية» لتنزيل كل بياناتك في ملف، واسترجعها عند الحاجة بـ«استرجاع نسخة احتياطية».']]]
];
const FAQ = [
  ['كيف أطبع إيصالاً لمستأجر دفع سابقاً؟', 'افتح «المستأجرون»، اضغط المستأجر، ثم «الإيصال» بجانب الدفعة في «آخر الدفعات»، ثم «طباعة الإيصال». للدفعات الأقدم اطبع «كشف حساب».'],
  ['هل يوجد من يساعدني داخل النظام؟', 'نعم، «المساعد الذكي» في القائمة الجانبية أو الفقاعة الداكنة أسفل يسار الشاشة. اسأله عن أي خطوة، ولإرسال اقتراح ابدأ رسالتك بكلمة «ملاحظة».'],
  ['سجلت مبلغاً خطأ، كيف أصححه؟', 'ألغِ السند واكتب السبب، ثم سجّل سنداً صحيحاً. الإلغاء يبقى ظاهراً في السجل حفاظاً على الشفافية.'],
  ['مستأجر ساكن من قبل ومسدد، لماذا يظهر متأخراً؟', 'لأن الحساب يبدأ من بداية العقد. افتح «تعديل العقد» واكتب «تاريخ استلام الإدارة»، فيُحسب الإيجار من أول دفعة بعده. وإن كان عليه مبلغ قديم فاكتبه في «متأخرات سابقة».'],
  ['لماذا لا أرى زر «تحصيل» عند بعض المستأجرين؟', 'لأن رصيدهم مسدد أو لا يوجد لهم عقد ساري.'],
  ['هل يعمل النظام على الجوال؟', 'نعم، وصُمم للجوال أولاً. يمكنك تثبيته كتطبيق من «حسابي» ثم «تثبيت التطبيق».'],
  ['أين أجد رقم الإصدار؟', 'أسفل القائمة الجانبية، ومعه تاريخ آخر تحديث.']
];
let guideQ = '';
function vGuide() {
  const q = nz(guideQ.trim()), hit = (...t) => !q || t.some(x => nz(x).includes(q));
  const secs = GUIDE.map(([h, items]) => { const it = items.filter(([a, b]) => hit(h, a, b)); return it.length ? `<section class="card pad gd-sec"><h2>${esc(h)}</h2>${it.map(([a, b]) => `<details class="gd-i"${q ? ' open' : ''}><summary>${esc(a)}</summary><p>${esc(b)}</p></details>`).join('')}</section>` : ''; }).join('');
  const fq = FAQ.filter(([a, b]) => hit(a, b));
  return `<div class="bar"><h1>دليل الاستخدام</h1></div>
  <div class="gd-search"><input id="guideQ" type="search" placeholder="ابحث في الدليل: سند، عقد، ترويسة..." value="${esc(guideQ)}" aria-label="بحث في الدليل"></div>
  <div class="gd-grid">${secs}${fq.length ? `<section class="card pad gd-sec gd-faq"><h2>أسئلة شائعة</h2>${fq.map(([a, b]) => `<details class="gd-i"${q ? ' open' : ''}><summary>${esc(a)}</summary><p>${esc(b)}</p></details>`).join('')}</section>` : ''}
  ${!secs && !fq.length ? emptyBox('لا توجد نتيجة لـ«' + guideQ + '»') : ''}</div>
  <p class="gd-help">لم تجد ما تبحث عنه؟ تواصل مع الدعم الفني من الأرقام أسفل الشاشة.</p>`;
}
function vImp() {
  const pick = `<label class="btn" style="cursor:pointer">اختيار ملف Excel<input type="file" id="impFile" accept=".xlsx" hidden></label>`;
  // صفحة الاستيراد المنفصلة أُلغيت (0.10.2): الاستيراد من زر الإعدادات مباشرة، وهذه الصفحة للمراجعة فقط
  if (!IMP) { sTab = 'props'; view = 'settings'; history.replaceState(null, '', '#settings'); return vSettings(); }
  const sec = (k, title, heads) => { const rs = IMP[k]; if (!rs.length) return '';
    const e = rs.filter(x => x.errs.length).length;
    return `<section class="card pad imp-sec"><h2>${title} <small>${rs.length} صف${e ? ' · ' + st('late', e + ' فيها خطأ') : ''}</small></h2>
    ${pagedBox(['الصف', 'الحالة', ...heads, 'الملاحظة'], rs.map(x => `<tr class="${x.errs.length ? 'r-err' : x.warns.length && !x.act ? 'r-warn' : ''}"><td class="n">${x.row}</td><td>${x.errs.length ? st('late', 'خطأ') : x.act ? st(...{ upd: ['info', 'تحديث'], same: ['ink', 'بلا تغيير'], skip: ['vac', 'لن يُضاف'] }[x.act]) : x.warns.length ? st('vac', 'تنبيه') : st('ok', 'سليم')}</td>${x.cells.map(c => `<td class="nw">${esc(c)}</td>`).join('')}<td class="imp-note">${impNote((x.errs.length ? x.errs : x.warns).join('، ') || '-')}</td></tr>`), x => x, '', null, 'imp-' + k)}</section>`; };
  const n = k => IMP[k].filter(x => x.data && !x.act).length, all = ['props', 'units', 'leases'].flatMap(k => IMP[k]), nU = all.filter(x => x.act === 'upd' && x.data).length, hasU = all.some(x => x.act), none = !all.some(x => x.data), KP = [[hasU ? 'عقار جديد' : 'عقار', n('props')], [hasU ? 'وحدة جديدة' : 'وحدة', n('units')], [hasU ? 'عقد جديد' : 'عقد', n('leases')], ...(hasU ? [['تحديث', nU]] : []), ['صف فيه خطأ', IMP.err]];
  return `<div class="bar"><h1>مراجعة الاستيراد</h1><div class="mute">${esc(IMP.file)}</div></div>
  <section class="card pad imp-sum"><div class="imp-k${hasU ? ' k5' : ''}">${KP.map(([t, v], i) => `<div class="${i === KP.length - 1 && v ? 'c-late' : ''}"><b>${v}</b><span>${t}</span></div>`).join('')}</div>
    <p class="${IMP.err ? 'c-late' : 'c-ok'}" style="font-weight:700;margin:10px 0">${IMP.err ? 'صحّح الصفوف الحمراء في الملف ثم ارفعه مرة أخرى. لم يُحفظ أي شيء.' : none ? 'ما في الملف مطابق للموجود، فلا شيء يُستورد أو يتغير.' : hasU ? 'راجع ما سيُضاف وما سيتغير. لا يُحفظ شيء قبل «تأكيد الاستيراد»، والعقود والمدفوعات القائمة لا تتغير.' : 'كل الصفوف سليمة. راجعها ثم اضغط «تأكيد الاستيراد».'}</p>${IMP.skip && IMP.skip.length ? `<p style="margin:0 0 10px">استُبعد بقرارك: <b>${esc(IMP.skip.join('، '))}</b></p>` : ''}
    <div class="acts foot-acts"><button class="btn" data-act="impSave"${IMP.err || none ? ' disabled' : ''}>تأكيد الاستيراد</button>${IMP.gen && IMP.gen.length ? '<button class="btn alt" data-act="impGenDl">تنزيل الملف بعد إدراج الوحدات</button>' : ''}${pick.replace('اختيار ملف Excel', 'رفع ملف آخر').replace('class="btn"', 'class="btn alt"')}<button class="btn alt" data-act="impCancel">إلغاء</button></div>${IMP.gen && IMP.gen.length ? `<p class="mute" style="font-size:var(--fs-hint);margin:8px 0 0">أُدرجت ${IMP.gen.length} وحدة تلقائياً من عدد الأدوار والوحدات. نزّل الملف لتكمل تفاصيلها وعقودها ثم ارفعه، أو أكّد الاستيراد مباشرة.</p>` : ''}</section>
  ${sec('props', 'العقارات', ['اسم العقار', 'النوع', 'العنوان', 'العمارات والأدوار'])}${sec('units', 'الوحدات', ['العقار', 'الوحدة', 'الدور', 'النوع', 'الإيجار'])}${sec('leases', 'المستأجرون والعقود', ['المستأجر', 'العقار / الوحدة', 'البداية', 'النهاية', 'الإيجار'])}`;
}

/* ---------- إذن الدعم الفني لصاحب النظام ---------- */
const SUP_LV = { view: ['اطلاع فقط', 'يرى بياناتك ولا يغيّر شيئاً'], edit: ['اطلاع وتعديل', 'يرى ويصحّح البيانات، ولا يحذف ولا يغيّر المستخدمين'], full: ['تحكم كامل', 'كأنه مدير المنشأة، لتجهيز الحساب أو نقل البيانات'] };
const SUP_DUR = [{ v: '1', t: '24 ساعة' }, { v: '7', t: 'أسبوع' }, { v: '30', t: 'شهر' }, { v: '0', t: 'دائم حتى ألغيه' }, { v: 'x', t: 'عدد أيام محدد' }];
let SUPG = null;
async function loadSupport() {
  SUPG = SUPG || { list: [], at: 0 };
  const { data, error } = await SB.from('support_grants').select('id,level,starts_at,ends_at,revoked_at,created_at,granted_by').eq('org_id', AU.org.id).order('created_at', { ascending: false }).limit(20);
  const { data: lg } = await SB.from('audit_log').select('at,after').eq('org_id', AU.org.id).eq('action', 'support_open').order('at', { ascending: false }).limit(50);
  SUPG = { list: error ? [] : data || [], log: lg || [], at: Date.now(), err: !!error }; render();
}
const supLive = g => !g.revoked_at && (!g.ends_at || new Date(g.ends_at) > new Date());
const dtTxt = s => { const d = new Date(s); return isNaN(d) ? '' : dmy(ds(d)) + ' ' + String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0'); };
/* ---- سجل المخالفات (039): ما خالف مخطط السجلات. للمدير وحده. والحفظ يُرفض للأنواع المفعَّلة فقط (040) ---- */
let ISS = null, ISS_P = 0;   // { org, list, missing, err }
const IS_COL = { props: 'عقار', units: 'وحدة', tenants: 'مستأجر', leases: 'عقد', txns: 'سند', maint: 'صيانة', docs: 'مستند' };
const IS_RULE = { unknown: 'خانة غير معروفة', type: 'نوع خاطئ', empty: 'رقم فارغ محفوظ كنص', value: 'قيمة غير معروفة', range: 'خارج الحدود', date: 'تاريخ خاطئ', order: 'النهاية قبل البداية', missing: 'خانة مطلوبة ناقصة', link: 'رابط مقطوع', match: 'لا يطابق السجل المرتبط', len: 'نص أطول من المسموح', size: 'حجم كبير', disc: 'الخصم أكبر من الإيجار', state: 'حالة السجل' };
async function loadIssues(scan) {
  if (ISS_P || !CLOUD || !AU.org) return; ISS_P = 1; if (!RM.l) await rmLoad();
  const org = AU.org.id, list = []; let err = null;
  try {
    if (scan) err = (await SB.rpc('check_records', { p_org: org })).error;
    for (let from = 0; !err; from += 1000) {
      const r = await SB.from('record_issues').select('*').eq('org_id', org).order('at', { ascending: false }).order('col').order('rec_id').order('field').order('rule').range(from, from + 999);
      if (r.error) { err = r.error; break; }
      list.push(...r.data); if (r.data.length < 1000 || list.length >= 5000) break;
    }
  } catch (e) { err = e; }
  ISS_P = 0;
  const missing = !!err && /42P01|PGRST20[25]|record_issues|check_records/.test((err.code || '') + ' ' + (err.message || ''));
  ISS = { org, list, missing, err: !!err };
  if (scan) toast(err ? 'تعذّر الفحص' : 'اكتمل الفحص', err ? 'err' : undefined);
  if (view === 'settings' && sTab === 'issues') render();
}
function issueName(x) {
  const o = (S[x.col] || {})[x.rec_id]; if (!o) return x.rec_id.slice(0, 8);
  if (x.col === 'units') return unitLabel(o);
  if (x.col === 'leases') return [o.no, (ten(o.tenantId) || {}).name, o.unitId && unit(o.unitId) ? unitLabel(unit(o.unitId)) : ''].filter(Boolean).join(' · ');
  if (x.col === 'txns') return [o.no, o.date && dmy(o.date)].filter(Boolean).join(' · ') || x.rec_id.slice(0, 8);
  return o.name || o.title || o.no || x.rec_id.slice(0, 8);
}
function issuesSection() {
  if (!ISS || ISS.org !== AU.org.id) { loadIssues(); return `<section class="card pad"><h2>سجل المخالفات</h2><p>جارٍ التحميل…</p></section>`; }
  if (ISS.missing) return `<section class="card pad"><h2>سجل المخالفات</h2><p>${st('info', 'لم يُفعَّل بعد')} ملف القاعدة 039 لم يُطبَّق.</p></section>`;
  const open = ISS.list.filter(x => !x.fixed_at);
  return `<section class="card pad"><div class="bar"><h2 style="margin:0">سجل المخالفات</h2><button class="btn" data-act="issScan">فحص الآن</button></div>
    <p class="mute">${rmTxt()} «فحص الآن» يمر على كل السجلات ولا يغيّرها.</p>
    ${ISS.err ? `<p>${st('late', 'تعذّر التحميل')} اضغط «سجل المخالفات» مرة أخرى.</p>` : `<p style="margin:0 0 8px;font-weight:700">قائمة ${open.length} · صُحّحت ${ISS.list.length - open.length}</p>`}
    ${ISS.list.length ? pagedBox(['الوقت', 'النوع', 'السجل', 'الخانة', 'المخالفة', 'البيان', 'البيانات', 'الحالة'], ISS.list.map(x => `<tr><td class="n">${esc(dtTxt(x.at))}</td><td>${IS_COL[x.col] || esc(x.col)}</td><td><b>${esc(issueName(x))}</b></td><td>${esc(x.title || x.field)}</td><td>${IS_RULE[x.rule] || esc(x.rule)}</td><td>${esc(x.detail)}</td><td>${x.demo ? st('info', 'تجريبي') : st('ink', 'غير تجريبي')}</td><td>${x.fixed_at ? st('ok', 'صُحّحت') : st('late', 'قائمة')}</td></tr>`), x => x, '', null, 'issues') : ISS.err ? '' : `<p>${st('ok', 'لا توجد مخالفات')}</p>`}</section>`;
}
/* فرض المخطط نوعاً بنوع (040): لكل نوع سجل مفتاح «تسجيل فقط» أو «رفض»، يبدّله صاحب النظام وحده ويسري فوراً بلا إصدار جديد */
let RM = { l: null, miss: false };
async function rmLoad() {
  const [{ data, error }, g, d] = await Promise.all([SB.rpc('rec_modes'), SB.rpc('edit_guard'), SB.rpc('dup_guard')]);
  RM = { l: error ? [] : data || [], miss: !!error && /PGRST202|42883|rec_modes/.test((error.code || '') + ' ' + (error.message || '')), err: !!error, g: g.error ? null : g.data, d: d.error ? null : d.data };
}
function egSet() {
  if (!isSA()) return; const on = !RM.g;
  confirmOp({ op: 'sec', title: (on ? 'تفعيل' : 'إيقاف') + ' حماية التعديل المتزامن', rows: [['النتيجة', on ? 'يُرفض حفظ من عدّل على نسخة قديمة، ويرى من عدّل ومتى، في كل المنشآت فوراً' : 'يعود الحفظ الأخير ليغلب، وقد يُمسح تعديل موظف آخر دون تنبيه'], ['السجلات الموجودة', 'لا تتغير']], okText: on ? 'تفعيل' : 'إيقاف',
    onOk: async () => { const { error } = await SB.rpc('set_edit_guard', { p_on: on }); if (error) { toast('تعذّر التبديل', 'err'); return; } toast(on ? 'تعمل حماية التعديل المتزامن' : 'توقفت حماية التعديل المتزامن'); await rmLoad(); render(); } });
}
function dgSet() {
  if (!isSA()) return; const on = !RM.d;
  confirmOp({ op: 'sec', title: (on ? 'تفعيل' : 'إيقاف') + ' منع التكرار', rows: [['النتيجة', on ? 'يرفض الخادم مستأجراً أو عقاراً مطابقاً لموجود إلا بقرار وسبب مكتوب، في كل المنشآت فوراً' : 'يبقى التنبيه في النماذج، والخادم يسجّل المطابق ولا يرفضه'], ['السجلات الموجودة', 'لا تتغير']], okText: on ? 'تفعيل' : 'إيقاف',
    onOk: async () => { const { error } = await SB.rpc('set_dup_guard', { p_on: on }); if (error) { toast('تعذّر التبديل', 'err'); return; } toast(on ? 'يعمل منع التكرار في الخادم' : 'توقف منع التكرار في الخادم'); await rmLoad(); render(); } });
}
const rmTxt = () => { const on = (RM.l || []).filter(x => x.mode === 'reject'); return !on.length ? 'كل سجل يخالف مخطط نوعه يُكتب هنا، والحفظ يتم ولا يُرفض.' : on.length === RM.l.length ? 'كل حفظ يخالف المخطط يُرفض برسالة توضح السبب، وما هنا مخالفات قديمة.' : 'يُرفض الحفظ المخالف في: ' + on.map(x => x.title).join('، ') + '. وباقي الأنواع يُكتب هنا ولا يُرفض.'; };
function rmSection() {
  if (!RM.l) { rmLoad().then(() => { if (view === 'admin' && aTb === 'rec') render(); }); return '<section class="card pad"><h2>فرض مخطط السجلات</h2><p>جارٍ التحميل…</p></section>'; }
  if (RM.err) return `<section class="card pad"><h2>فرض مخطط السجلات</h2><p>${RM.miss ? st('info', 'لم يُفعَّل بعد') + ' ملف القاعدة 040 لم يُطبَّق.' : st('late', 'تعذّر التحميل') + ' افتح التبويب مرة أخرى.'}</p></section>`;
  const nx = RM.l.find(x => x.mode !== 'reject');
  return `<section class="card pad"><h2>فرض مخطط السجلات</h2><p class="mute">فعّل نوعاً واحداً ثم جرّب العمل عليه قبل التالي. المخالفات القديمة لا توقف تعديل سجلاتها، والإيقاف يرجع النوع إلى التسجيل فقط فوراً.</p>
    ${tableBox(['الترتيب', 'النوع', 'الوضع', 'مخالفات قائمة', 'آخر تبديل', ''], RM.l.map(x => `<tr><td class="n">${x.ord}</td><td><b>${esc(x.title)}</b></td><td>${x.mode === 'reject' ? st('ok', 'يرفض المخالف') : st('vac', 'تسجيل فقط')}</td><td class="n">${x.open ?? '-'}</td><td class="n">${esc(dtTxt(x.at))}</td><td><button type="button" class="btn sm${x.mode === 'reject' ? ' del' : x === nx ? '' : ' alt'}" data-act="rmSet" data-id="${esc(x.col)}">${x.mode === 'reject' ? 'إيقاف' : 'تفعيل'}</button></td></tr>`).join(''), '', 'recmodes')}</section>${RM.g == null ? '' : `<section class="card pad"><div class="lrow"><span><b>حماية التعديل المتزامن</b> ${RM.g ? st('ok', 'تعمل') : st('late', 'موقوفة')}<span class="itip" role="button" tabindex="0" aria-label="شرح" data-tip="إن عدّل موظفان السجل نفسه معاً يُرفض حفظ الثاني ويرى من عدّل ومتى. عند الإيقاف يغلب الأخير كما كان قبل 0.67.0.">ⓘ</span></span><button type="button" class="btn sm${RM.g ? ' del' : ''}" data-act="egSet">${RM.g ? 'إيقاف' : 'تفعيل'}</button></div>${RM.d == null ? '' : `<div class="lrow"><span><b>منع التكرار</b> ${RM.d ? st('ok', 'يعمل') : st('vac', 'تسجيل فقط')}<span class="itip" role="button" tabindex="0" aria-label="شرح" data-tip="مستأجر بالهوية نفسها أو بالاسم والهاتف معاً، وعقار بالرقم الآلي نفسه أو بالاسم والمنطقة معاً: يرفضه الخادم إلا بقرار وسبب مكتوب. عند الإيقاف يبقى التنبيه في النماذج، ويُسجَّل المطابق في سجل التدقيق.">ⓘ</span></span><button type="button" class="btn sm${RM.d ? ' del' : ''}" data-act="dgSet">${RM.d ? 'إيقاف' : 'تفعيل'}</button></div>`}</section>`}`;
}
function rmSet(col) {
  const x = (RM.l || []).find(r => r.col === col); if (!x || !isSA()) return; const on = x.mode !== 'reject';
  confirmOp({ op: 'sec', title: (on ? 'تفعيل رفض المخالف: ' : 'إيقاف الرفض: ') + x.title, rows: [['النتيجة', on ? 'أي حفظ جديد يخالف مخطط هذا النوع يُرفض برسالة، في كل المنشآت فوراً' : 'يرجع النوع إلى التسجيل فقط فوراً، ولا يُرفض حفظ'], ['السجلات الموجودة', 'لا تتغير'], ...(on && x.open ? [['مخالفات قديمة', x.open + '، ولا توقف تعديل سجلاتها']] : [])], okText: on ? 'تفعيل' : 'إيقاف',
    onOk: async () => { const { error } = await SB.rpc('set_rec_mode', { p_col: col, p_mode: on ? 'reject' : 'log' }); if (error) { toast('تعذّر التبديل', 'err'); return; } toast(on ? 'صار الحفظ المخالف مرفوضاً' : 'رجع النوع إلى التسجيل فقط'); await rmLoad(); render(); } });
}
function supportSection() {
  if (!SUPG) { loadSupport(); return `<section class="card pad"><h2>إذن الدعم الفني</h2><p>جارٍ التحميل…</p></section>`; }
  const live = SUPG.list.filter(supLive), who = n => (U.list.find(u => u.id === n) || {}).name || '';
  return `<section class="card pad"><div class="bar"><h2 style="margin:0">إذن الدعم الفني</h2><button class="btn" data-act="supGrant">+ منح إذن</button></div>
    <p class="mute">صاحب النظام لا يرى بياناتك التفصيلية إلا بإذن منك، بالمستوى والمدة التي تختارها. الإذن يُقفل تلقائياً عند انتهاء مدته، وتلغيه متى شئت بضغطة. كل إذن وكل مرة فتح فيها صاحب النظام بياناتك مسجلة هنا.</p>
    ${live.length ? live.map(g => `<div class="lrow sup-live"><span>${st('ok', 'ساري')} <b>${esc(SUP_LV[g.level || 'view'][0])}</b> · ${g.ends_at ? 'حتى ' + esc(dtTxt(g.ends_at)) : 'دائم حتى تلغيه'}</span><button class="btn sm del" data-act="supRevoke" data-id="${esc(g.id)}">إلغاء الإذن</button></div>`).join('') : `<p>${st('info', 'لا يوجد إذن ساري')} صاحب النظام يرى الأرقام العامة فقط (عدد الوحدات والمستخدمين).</p>`}
    ${SUPG.list.length ? `<h3 class="fsep">سجل الأذونات</h3>${tableBox(['المنح', 'المستوى', 'الانتهاء', 'الحالة', 'بواسطة'], SUPG.list.map(g => `<tr><td class="n">${esc(dtTxt(g.created_at))}</td><td>${esc(SUP_LV[g.level || 'view'][0])}</td><td class="n">${g.ends_at ? esc(dtTxt(g.ends_at)) : 'دائم'}</td><td>${g.revoked_at ? st('late', 'أُلغي ' + dtTxt(g.revoked_at)) : supLive(g) ? st('ok', 'ساري') : st('info', 'انتهى')}</td><td>${esc(who(g.granted_by))}</td></tr>`).join(''), '', 'support')}` : ''}
    ${SUPG.log && SUPG.log.length ? `<h3 class="fsep">سجل اطلاع الدعم الفني</h3>${tableBox(['وقت الفتح', 'المستوى'], SUPG.log.map(r => `<tr><td class="n">${esc(dtTxt(r.at))}</td><td>${esc((SUP_LV[(r.after || {}).level] || SUP_LV.view)[0])}</td></tr>`).join(''), '', 'suplog')}` : ''}</section>`;
}
function supGrant() {
  openForm({ title: 'منح إذن الدعم الفني', values: { level: 'view', dur: '1', days: '' }, saveText: 'منح الإذن', fields: [
    { k: 'level', label: 'نوع الإذن', type: 'select', opts: Object.entries(SUP_LV).map(([v, x]) => ({ v, t: x[0] + ': ' + x[1] })), full: 1 },
    { k: 'dur', label: 'المدة', type: 'select', opts: SUP_DUR }, { k: 'days', label: 'عدد الأيام (عند اختيار عدد أيام محدد)', type: 'number' }],
    onSave: v => {
      let d = v.dur === 'x' ? parseInt(arNum(v.days), 10) : +v.dur;
      if (v.dur === 'x' && !(d >= 1 && d <= 3650)) return bad('days', 'اكتب عدد الأيام من 1 إلى 3650');
      formWait(true);
      SB.from('support_grants').insert({ org_id: AU.org.id, level: v.level, ends_at: d ? new Date(Date.now() + d * 864e5).toISOString() : null })
        .then(({ error }) => { if (error) { formWait(false); $('#ferr').textContent = 'تعذّر منح الإذن'; return; } closeForm(); toast('تم منح الإذن'); loadSupport(); });
      return 'wait';
    } });
  const tg = () => daysTgl('#f_dur', 'x');
  tg(); $('#f_dur').addEventListener('change', tg);
}
function supRevoke(id) {
  const g = ((SUPG || {}).list || []).find(x => x.id === id); if (!g) return;
  confirmOp({ op: 'del', title: 'إلغاء إذن الدعم الفني', okText: 'إلغاء الإذن', rows: [['الإذن', SUP_LV[g.level || 'view'][0]], ['مُنح في', dtTxt(g.created_at)], ['ينتهي', g.ends_at ? dtTxt(g.ends_at) : 'دائم حتى تلغيه'], ['النتيجة', 'لا يستطيع الدعم فتح بياناتك فوراً']], onOk: () => supEnd(id) });
}
async function supEnd(id) {
  const { error } = await SB.from('support_grants').update({ revoked_at: new Date().toISOString() }).eq('id', id);
  if (error) { toast('تعذّر إلغاء الإذن. تأكد من الاتصال ثم أعد المحاولة', 'err'); return; } toast('تم إلغاء إذن الدعم الفني'); loadSupport();
}

// صاحب النظام يفتح بيانات عميل منحه إذن دعم ساري: يُسجَّل الفتح في القاعدة ويراه العميل، وصلاحيته بمستوى الإذن
async function openClient(id) {
  const c = (AU.clients || []).find(x => x.id === id); if (!c) return;
  const { data: lv, error } = await SB.rpc('log_support_open', { p_org: id });
  if (error || !lv) { toast('تعذّر فتح بيانات العميل: لا يوجد إذن دعم ساري'); AU.clients = null; render(); return; }
  const role = lv === 'view' ? 'viewer' : 'manager';
  AU.sup = { id, name: c.name, level: lv }; AX = AX0();
  AU.org = { id, name: c.name, kind: c.kind, status: c.status, trial_ends_at: c.trial_ends_at, demo: c.demo, role, propIds: [], logo_url: '', letterhead: '', letterhead_a5: '', print_cfg: null };
  SB.from('organizations').select('logo_url,letterhead,letterhead_a5,print_cfg').eq('id', id).maybeSingle().then(r => r.error ? SB.from('organizations').select('logo_url,letterhead').eq('id', id).maybeSingle() : r).then(({ data }) => { if (data && AU.sup && AU.sup.id === id) { Object.assign(AU.org, data); render(); } });
  LS = LS0 + '-sup-' + id; UK = LS + '-users';
  U = { list: [{ id: AU.user.id, name: AU.prof.full_name || 'صاحب النظام', role, phone: AU.prof.phone || '' }], cur: AU.user.id };
  COLS.forEach(k => S[k] = {}); C = null; try { localStorage.removeItem(LS); localStorage.removeItem(SNK()); } catch (e) {}
  syStart(AU.org, { ro: lv === 'view', sup: true });
  qc = { ...QC0 }; closePanels(); toast('فُتحت بيانات «' + c.name + '» بإذن ' + SUP_LV[lv][0] + '، وسُجّل الاطلاع', 'info');
  if (location.hash === '#home') route(); else location.hash = 'home';
}
// لا تبقى بيانات العميل على جهاز صاحب النظام بعد الإغلاق
function supForget() { if (!AU || !AU.sup) return; try { locKeys(LS0 + '-sup-' + AU.sup.id).forEach(k => localStorage.removeItem(k)); } catch (e) {} }
async function closeClient() {
  for (let i = 0; SY.busy && i < 20; i++) await new Promise(r => setTimeout(r, 250));
  supForget(); syStop(); AU.sup = null; COLS.forEach(k => S[k] = {}); C = null;
  if (location.hash !== '#clients') history.replaceState(null, '', '#clients');
  await afterLogin(AU.user);
}
/* ---------- العرض والتنقل ---------- */
// سطر التعريف بكل صفحة (الصف الفاتح) حين لا تكتب الصفحة سطرها
const VNOTE = { guide: '', security: '', home: '', tenants: 'كل مستأجريك. اضغط أي مستأجر لفتح بطاقته وكل إجراءاته.', leases: 'عقود الإيجار وحالة سدادها. اختر من الأقسام أعلاه.', money: '', maint: 'طلبات الصيانة وحالتها. عند إنجاز الطلب بتكلفة يُسجَّل سند صرف تلقائياً.', statements: '', settings: '', collect: '', add: '', imp: 'استيراد العقارات والوحدات والمستأجرين والعقود من ملف Excel، بمراجعة كل صف قبل الحفظ.', admin: '', clients: 'كل العملاء. اضغط «تعديل» لتغيير بيانات العميل أو حالته.' };
const vTenant = () => S.tenants[tenSel] && S.tenants[tenSel].void ? emptyBox('المستأجر مؤرشف: ' + S.tenants[tenSel].void.reason, '<a class="btn" href="#tenants">المستأجرون</a>') : tenantHtml(tenSel) || emptyBox('المستأجر غير موجود.');
/* ---------- المستندات والأرشفة (0.14.0) ----------
 * كل معاملة ورقية لها «مستند» في S.docs: الحالة، وعدد مرات الطباعة، والنسخة الموقّعة، ومكان الأصل، وسجل الحركات.
 * العقود والسندات والحجوزات تظهر مستندات تلقائياً (l-<العقد> و t-<السند>) ولا يُنشأ لها سجل إلا عند أول حركة.
 * لا حذف نهائياً: أرشفة (arch) أو إلغاء (void) أو استبدال بنسخة أحدث (next). والقاعدة تفرض ذلك أيضاً (012). */
const DTYPES = { contract: 'عقد إيجار', booking: 'تأكيد حجز', receipt: 'سند قبض', voucher: 'سند صرف', addendum: 'ملحق', handover: 'محضر استلام', evict: 'محضر إخلاء', cheque: 'شيك ضمان', id: 'بطاقة مدنية / هوية', poa: 'وكالة قانونية', license: 'رخصة تجارية', insurance: 'وثيقة تأمين', mcontract: 'عقد صيانة', municipal: 'ترخيص / محضر بلدية', other: 'مستند آخر' };
const DUPLOAD = ['handover', 'evict', 'cheque', 'id', 'poa', 'license', 'insurance', 'mcontract', 'municipal', 'other'];
const DSTAT = { draft: ['ink', 'مسودة'], printed: ['vac', 'مطبوع بانتظار التوقيع'], signed: ['ok', 'موقّع ومؤرشف'], superseded: ['dsp', 'مستبدَل'], cancelled: ['late', 'ملغي'], archived: ['info', 'مؤرشف'] };
const WHERE = { office: 'في أرشيف المكتب', tenant: 'سُلّم للمستأجر / العميل', digital: 'نسخة رقمية فقط', lost: 'مفقود / تالف' };
const PDF_MAX = 5 * 1024 * 1024;
const DF0 = () => ({ type: '', prop: '', unit: '', tenant: '', period: '', from: '', to: '', where: '', exp: '', q: '' });
let dF = '', dFl = DF0(), dOpen = false, alOpen = false, dTab = 'list', dqT = 0, tnTab = 'card', tnTabId = '', udTab = 'info', udUnit = '';
const isMgr = () => isOwner();
const canDocEdit = () => !!me() && (isGuard() ? canAny('txns.create', 'txns.edit') : canAny('docs.create', 'docs.edit'));
// مستند العقد أو السند لا سجل له قبل أول حركة، فأول حركة إنشاء وما بعدها تعديل
const canDocRec = id => !SY.ro && (isGuard() ? canDocEdit() : can(S.docs[id] ? 'docs.edit' : 'docs.create'));
const DID = /^([lt])-(.+?)(?:-v(\d+))?$/;
const dCode = id => 'VRF-' + hsh('vrf:' + id).replace(/:.*$/, '').toUpperCase().slice(0, 6);
// الأساس المحسوب لمستند عقد أو سند لا سجل له بعد
function docVirtual(id) {
  const m = DID.exec(id); if (!m) return null;
  const src = m[1], ref = m[2], o = src === 'l' ? S.leases[ref] : S.txns[ref]; if (!o) return null;
  return { id, src, ref, ver: +(m[3] || 1), type: src === 'l' ? (isBk(o) ? 'booking' : 'contract') : (o.kind === 'in' ? 'receipt' : 'voucher'), files: [], log: [] };
}
// المستند كما يُعرض: السجل المحفوظ مع بيانات مصدره الحية (أو لقطته إن استُبدل)
function docGet(id) {
  const d = S.docs[id] || docVirtual(id); if (!d) return null;
  const o = d.src === 'l' ? S.leases[d.ref] : d.src === 't' ? S.txns[d.ref] : null, v = { ...d, o, stored: !!S.docs[id] };
  if (o) {
    const live = d.next && d.snap ? d.snap : d.src === 'l'
      ? { no: o.no || '', date: String((o.created || {}).at || o.start).slice(0, 10), tenantId: o.tenantId, unitId: o.unitId, propId: unit(o.unitId)?.propId || '' }
      : { no: o.no || '', date: o.date, tenantId: o.tenantId || (o.leaseId && S.leases[o.leaseId]?.tenantId) || '', unitId: o.unitId || '', propId: o.propId || unit(o.unitId)?.propId || '', payee: o.payee || o.payer || '', amount: o.amount };
    Object.assign(v, live);
    if (d.src === 'l' && d.ver > 1) v.no = live.no + ' · نسخة ' + d.ver;
    v.files = v.files || [];
    if (d.src === 't' && (o.photoPath || (o.photo && safeImg(o.photo)))) v.files = [{ id: 'photo', name: 'صورة الإيصال اليدوي' + (o.manualNo ? ' ' + o.manualNo : ''), type: 'image/jpeg', ...(o.photoPath ? { path: o.photoPath } : { data: o.photo }), at: (o.photoAt || {}).at, by: (o.photoAt || {}).by, legacy: 1 }, ...v.files];
    v.printedN = (d.printed || {}).n || (d.src === 't' && o.printed ? 1 : 0);
    v.printedAt = (d.printed || {}).first || (d.src === 't' && o.printed ? o.printed.at : '');
  } else { v.printedN = (d.printed || {}).n || 0; v.printedAt = (d.printed || {}).first || ''; }
  v.code = d.code || dCode(id);
  v.title = d.title || DTYPES[d.type] || 'مستند';
  v.status = (d.void || (o && o.void && !o.void.arch)) ? 'cancelled' : d.next ? 'superseded' : d.signed ? 'signed' : v.printedN ? 'printed' : 'draft';
  // المستند المستقل (بلا عقد أو سند) يُخفى مع عقاره أو وحدته أو مستأجره المؤرشف قسراً
  v.fa = o ? o.void && o.void.arch ? o.void : null : (['props', d.propId, 'units', d.unitId, 'tenants', d.tenantId].reduce((a, k, i, l) => a || (i % 2 && k && inArch(S[l[i - 1]][k]) ? S[l[i - 1]][k].void : null), null));
  v.hidden = v.status === 'cancelled' || v.status === 'superseded' || !!d.arch || !!v.fa || !!(o && o.void);
  // نسخة خلفت نسخة موقّعة ولم توقَّع بعد (تعديل أو استبدال)
  v.resign = !!(d.redo && !d.signed && (v.status === 'draft' || v.status === 'printed'));
  return v;
}
function allDocs() {
  const out = Object.keys(S.docs).map(docGet), has = id => !!S.docs[id];
  Object.values(S.leases).forEach(l => { if (!has('l-' + l.id)) out.push(docGet('l-' + l.id)); });
  Object.values(S.txns).forEach(x => { if (!has('t-' + x.id)) out.push(docGet('t-' + x.id)); });
  return out.filter(Boolean);
}
// من يرفع ويستبعد (بند 35): المشاهد لا يرفع، والحارس سندات عقاراته فقط، والصيانة لا ترى العقود
// 0.64.0: من يفتح ملف المستند (القاعدة تفرض الشيء نفسه في private.doc_file_read): الموقّع والعقود والهويات للمدير ومن مُنحها
const DOPEN = ['receipt', 'voucher', 'license', 'insurance', 'mcontract', 'municipal'];
const canFile = (d, x) => !CLOUD || !SY.on || isMgr() || !!AU.sup || !!x.legacy || !!x.data || (!d.signed && x.by && x.by === (me() || {}).name)
  || ((d.type !== 'id' || AX.ids) && (AX.docs || !d.signed && (DOPEN.includes(d.type) || d.type === 'other' && (d.created || {}).byId === (AU.user || {}).id)));
const canDocOn = d => canDocRec(d.id) && !(isGuard() && !(d.src === 't' && (me().propIds || []).includes(d.propId))) && !(isMaint() && (d.src === 'l' || d.type === 'contract'));
const docVisible = list => (can(DV_) ? list : list.filter(d => !d.hidden)).filter(d => !(isMaint() && (d.src === 'l' || d.type === 'contract')) && !(isGuard() && !(me().propIds || []).includes(d.propId)));
// آخر نسخة من أي مستند، وآخر نسخة من مستند العقد
const lastDoc = id => { let n = 0; while (S.docs[id] && S.docs[id].next && n++ < 50) id = S.docs[id].next; return id; };
function leaseDocId(lid) { let id = 'l-' + lid, n = 0; while (S.docs[id] && S.docs[id].next && n++ < 50) id = S.docs[id].next; return id; }
const docSt = d => st(...(d.resign ? ['vac', 'بحاجة لتوقيع جديد'] : DSTAT[d.status])) + ((d.arch || d.fa) && d.status !== 'cancelled' ? ' ' + st(...DSTAT.archived) : '');
const custTxt = c => !c ? '' : WHERE[c.where] + (c.where === 'office' ? [c.file && ' · ملف ' + c.file, c.drawer && ' · درج ' + c.drawer, c.shelf && ' · رف ' + c.shelf].filter(Boolean).join('') : c.where === 'tenant' && c.to ? ' · ' + c.to : '');
// كل تغيير على المستند يمر من هنا: يثبّت السجل ويضيف سطر تدقيق (لا يُحذف منه سطر)
function docEdit(...a) { const d = docRec(...a); if (d) save('docs', d); }
function docRec(id, patch, act, note) {
  const d = S.docs[id] || docVirtual(id); if (!d) return null;
  const v = docGet(id), s = stamp();
  const base = S.docs[id] ? d : { ...d, code: v.code, no: v.no || '', unitId: v.unitId || '', propId: v.propId || '', tenantId: v.tenantId || '', created: s, ...(v.o && v.o.demo ? { demo: 1 } : {}) };
  return { ...base, ...patch, log: [...(base.log || []), { t: act, n: note || '', by: s.by, at: s.at }] };
}
function docPrinted(...ids) {
  saveMany('docs', ids.map(id => {
    const v = docGet(id); if (!v || v.status === 'superseded') return null;
    const n = v.printedN + 1, now = stamp();
    return docRec(id, { printed: { n, first: v.printedAt || now.at, last: now.at } }, n === 1 ? 'طباعة' : 'إعادة طباعة', 'رقم ' + n);
  }).filter(Boolean));
}
// المستند المعروض الآن على شاشة الطباعة (عقد، حجز، سند)
const curDocId = () => view === 'leasedoc' && S.leases[ldId] ? leaseDocId(ldId) : view === 'bkdoc' && S.leases[bkdId] ? leaseDocId(bkdId) : view === 'collect' && S.txns[qc.rcpt] ? 't-' + qc.rcpt : '';
// خانة أسفل المطبوع: QR ورقم المستند ورمز التحقق، وتنبيه إعادة الطباعة والإلغاء
function docMark(id) {
  const v = docGet(id); if (!v) return '';
  const q = window.PrintEngine && window.PrintEngine.qrSvg([v.code, v.no, v.date].filter(Boolean).join(' '), 16);
  return `<div class="doc-mark">${q ? q.svg : ''}<div><b><bdi>${esc(v.no)}</bdi></b><span>كود التحقق <bdi dir="ltr">${esc(v.code)}</bdi></span>${v.printedN > 1 ? `<span><b>نسخة معاد طباعتها <bdi dir="ltr">#${v.printedN}</bdi></b></span>` : ''}${v.status === 'cancelled' ? '<span><b>ملغي</b></span>' : ''}</div></div>`;
}
// المستند الموقّع يُقفل: لا تعديل لبنوده إلا بنسخة أحدث (للمدير)
const leaseLocked = lid => { const d = S.docs[leaseDocId(lid)]; return !!(d && d.signed); };

/* ---- الملفات: تُرفع إلى مخزن خاص في القاعدة (bucket docs)، وفي الوضع المحلي تبقى على الجهاز ---- */
const readURL = f => new Promise((res, rej) => { const r = new FileReader(); r.onload = () => res(r.result); r.onerror = rej; r.readAsDataURL(f); });
const docUp = new Set(); // رفع واحد لكل مستند في الوقت نفسه
async function docAddFiles(id, list) {
  if (!(list || []).length) return; if (docUp.has(id)) { toast('ملف هذا المستند قيد الرفع، انتظر حتى يكتمل', 'info'); return; }
  docUp.add(id); try { await docPutFiles(id, list); } finally { docUp.delete(id); }
}
async function docPutFiles(id, list) {
  const files = [...list];
  const v = docGet(id); if (!v || v.signed || v.status === 'cancelled') { toast('لا يُضاف ملف: المستند مقفل أو ملغي', 'err'); return; }
  if (!canDocOn(v)) { toast('لا تملك صلاحية الرفع على هذا المستند', 'err'); return; }
  // 0.62.0: مع قاعدة البيانات مكان الملف المخزن فقط، ولا يُحفظ محتواه داخل السجل
  if (CLOUD && !SY.on) { toast('لا يمكن رفع الملف قبل اكتمال الاتصال بقاعدة البيانات', 'err'); return; }
  const out = []; toast('جارٍ تجهيز الملف…', 'info');
  for (const f of files) {
    // الصيغة من محتوى الملف نفسه لا من اسمه. والصورة يُعاد رسمها قبل الرفع فلا يبقى فيها غير الصورة
    const pdf = sniff(await f.slice(0, 1024).arrayBuffer().catch(() => new ArrayBuffer(0))) === 'application/pdf';
    if (!pdf && f.type === 'application/pdf') { toast('الملف ' + f.name + ' ليس PDF سليماً، فلم يُرفع', 'err'); continue; }
    if (!pdf && (!/^image\//.test(f.type) || /svg/i.test(f.type))) { toast('نوع الملف غير مقبول: ' + f.name + ' (صور أو PDF فقط)', 'err'); continue; }
    if (pdf && f.size > PDF_MAX) { toast('تعذّر رفع ' + f.name + ': حجم PDF أكبر من 5 ميجا', 'err'); continue; }
    try {
      const data = pdf ? await readURL(f) : await compressImg(f, 1800, 0.72);
      const rec = { id: uid(), name: f.name || (pdf ? 'ملف.pdf' : 'صورة.jpg'), type: pdf ? 'application/pdf' : 'image/jpeg', size: Math.round((data.length - data.indexOf(',')) * 0.75), ...(({ by, at }) => ({ by, at }))(stamp()) };
      if (SY.on) {
        const raw = fetchData(data), blob = raw.slice(0, raw.size, rec.type);
        rec.path = [SY.org, (v.propId || '_'), id, rec.id + (pdf ? '.pdf' : '.jpg')].join('/');
        const { error } = await SB.storage.from('docs').upload(rec.path, blob, { contentType: rec.type, upsert: false });
        if (error) throw error;
      } else rec.data = data;
      out.push(rec);
    } catch (e) { toast('تعذّر رفع الملف ' + (f.name || '') + '. تأكد من الاتصال وصلاحيتك', 'err'); }
  }
  if (!out.length) return;
  docEdit(id, { files: [...((S.docs[id] || {}).files || []), ...out] }, 'رفع مرفق', out.map(x => x.name).join('، '));
  toast('حُفظ ' + (out.length > 1 ? out.length + ' ملفات' : 'الملف') + '. اضغط «اعتماد النسخة الموقّعة» بعد التأكد من وضوحها');
}
// تحويل data URL إلى Blob دون fetch (ترويسة الحماية تمنع fetch على data:)
function fetchData(u) { const [h, b] = u.split(','), bin = atob(b), a = new Uint8Array(bin.length); for (let i = 0; i < bin.length; i++) a[i] = bin.charCodeAt(i); return new Blob([a], { type: h.slice(5, h.indexOf(';')) }); }
/* 0.62.0: لا يُعرض ملف إلا بعد قراءة أول محتواه: صورة أو PDF. وغير ذلك (مثل صفحة أو SVG) لا يُفتح، ويُنزَّل فقط */
const DOC_EXT = { 'image/jpeg': '.jpg', 'image/png': '.png', 'image/webp': '.webp', 'application/pdf': '.pdf' };
function sniff(buf) {
  const a = new Uint8Array(buf).subarray(0, 1024), s = String.fromCharCode(...a);
  return s.startsWith('\xFF\xD8\xFF') ? 'image/jpeg' : s.startsWith('\x89PNG\r\n\x1A\n') ? 'image/png' : s.startsWith('RIFF') && s.slice(8, 12) === 'WEBP' ? 'image/webp' : s.includes('%PDF-') ? 'application/pdf' : '';
}
// اسم التنزيل بامتداد المحتوى الحقيقي، وما لم يُعرف محتواه بامتداد لا يفتحه المتصفح
function dlName(name, type) {
  const n = String(name || 'ملف').replace(/[\\/:*?"<>|\u0000-\u001f]+/g, ' ').trim(), ext = DOC_EXT[type] || '.bin';
  return (type === 'image/jpeg' && /\.jpe?g$/i.test(n)) || n.toLowerCase().endsWith(ext) ? n : (type ? n.replace(/\.[A-Za-z0-9]{1,5}$/, '') : n) + ext;
}
async function signedUrl(path, dl) {
  const { data, error } = await SB.storage.from('docs').createSignedUrl(path, 300); if (error) throw error;
  return data.signedUrl + (dl ? '&download=' + encodeURIComponent(dl) : '');
}
// أول المحتوى فقط ثم يُقطع التنزيل
async function urlType(url) {
  const res = await fetch(url); if (!res.ok) throw new Error('HTTP ' + res.status);
  const rd = res.body.getReader(); let a = new Uint8Array(0);
  while (a.length < 1024) { const { done, value } = await rd.read(); if (done) break; const b = new Uint8Array(a.length + value.length); b.set(a); b.set(value, a.length); a = b; }
  rd.cancel().catch(() => {}); return sniff(a);
}
// يرجع نوع المحتوى الحقيقي (فارغ لغير المقبول) ورابط العرض ورابط التنزيل القسري، أو null إن تعذّر الوصول إليه
async function docFile(f) {
  try {
    if (f.data) {
      const raw = fetchData(f.data), type = sniff(await raw.slice(0, 1024).arrayBuffer()), url = URL.createObjectURL(new Blob([raw], { type: type || 'application/octet-stream' }));
      return { type, url: type ? url : '', dl: url, name: dlName(f.name, type) };
    }
    if (!SY.on || !f.path) return null;
    const url = await signedUrl(f.path), type = await urlType(url), name = dlName(f.name, type);
    return { type, url: type ? url : '', dl: await signedUrl(f.path, name), name };
  } catch (e) { return null; }
}
// رابط المعاينة المصغّرة داخل وسم صورة
async function docFileUrl(f) {
  if (f.data) { const x = await docFile(f); return x && /^image\//.test(x.type) ? x.url : ''; }
  if (!SY.on) return '';
  try { return await signedUrl(f.path); } catch (e) { return ''; }
}
const BAD_FILE = 'محتوى هذا الملف ليس صورة ولا PDF، فلا يُعرض حمايةً لحسابك.';
async function docView(id, fid) {
  const v = docGet(id), f = v && v.files.find(x => x.id === fid); if (!f) return;
  if (!canFile(v, f)) { toast('فتح هذا الملف للمدير ولمن يمنحه «المستندات الموقّعة»', 'err'); return; }
  const x = await docFile(f); if (!x) { toast('تعذّر فتح الملف. تأكد من الاتصال', 'err'); return; }
  openDrawer(`<div class="dh c-ok"><div><big style="font-size:var(--fs-h2)">${esc(f.name)}</big><b>${esc(v.title + ' ' + (v.no || ''))}</b></div><button class="x" data-act="closeD" aria-label="إغلاق">×</button></div>
  <div class="db">${!x.type ? `<p style="margin:0">${BAD_FILE}</p>` : x.type === 'application/pdf' ? '<p style="margin:0">ملف PDF يُفتح في صفحة مستقلة.</p>' : `<div class="doc-zoom"><img src="${esc(x.url)}" alt="${esc(f.name)}" data-act="docZoom"></div>`}
  <div class="dacts">${x.type ? `<a class="btn" href="${esc(x.url)}" target="_blank" rel="noopener">فتح بالحجم الكامل</a>` : ''}<a class="btn alt" href="${esc(x.dl)}" download="${esc(x.name)}">تنزيل</a></div></div>`);
}
// معاينة مصغّرة تُحمَّل بعد العرض
function docThumbs() {
  document.querySelectorAll('img[data-spath]').forEach(async im => { const path = im.dataset.spath; im.removeAttribute('data-spath'); const u = await docFileUrl({ path }); if (u) im.src = u; });
  document.querySelectorAll('img[data-thumb]').forEach(async im => {
    const [id, fid] = im.dataset.thumb.split('|'), v = docGet(id), f = v && v.files.find(x => x.id === fid); im.removeAttribute('data-thumb');
    if (f) { const u = await docFileUrl(f); if (u) im.src = u; }
  });
}

/* ---- القوائم والتبويبات ---- */
const docParty = d => d.src === 't' && d.type === 'voucher' ? (d.payee || '-') : ten(d.tenantId)?.name || d.payee || '';
const docWhere = d => d.unitId && unit(d.unitId) ? unitLabel(unit(d.unitId)) : (prop(d.propId)?.name || '');
const DFILT = () => [['pf', 'المطبوع والمرفوع'], ['all', 'الكل'], ['on', 'النشط'], ['wait', 'بانتظار التوقيع'], ...(can(DV_) ? [['off', 'المؤرشف والملغي']] : [])];
// العرض الافتراضي: صفحة «المستندات» على المطبوع والمرفوع، وتبويبات المستأجر والعقار والوحدة على النشط
const dfKey = () => dF || (view === 'docs' ? 'pf' : 'on');
const dfCount = () => Object.entries(dFl).filter(([k, v]) => v && k !== 'from' && k !== 'to').length;
function docMatch(d) {
  const f = dFl, day = String(d.date || '').slice(0, 10), t = today();
  if ((f.type && d.type !== f.type) || (f.prop && d.propId !== f.prop) || (f.unit && d.unitId !== f.unit) || (f.tenant && d.tenantId !== f.tenant)) return false;
  if (f.period === 'month' && day.slice(0, 7) !== t.slice(0, 7)) return false;
  if (f.period === 'q3' && (day < addD(t, -90) || day > t)) return false;
  if (f.period === 'year' && day.slice(0, 4) !== t.slice(0, 4)) return false;
  if (f.period === 'range' && ((f.from && day < f.from) || (f.to && day > f.to))) return false;
  if (f.where && (f.where === 'none' ? d.cust : (d.cust || {}).where !== f.where)) return false;
  if (f.exp === 'late' && !(d.exp && d.exp < t)) return false;
  if (f.exp === 'soon' && !(d.exp && d.exp >= t && d.exp <= addD(t, 30))) return false;
  return !f.q || nz([d.no, d.title, d.code, docParty(d), docWhere(d), ten(d.tenantId)?.name].join(' ')).includes(nz(f.q));
}
function docApply(list) {
  const k = dfKey(); let ls = docVisible(list);
  if (k === 'pf') ls = ls.filter(d => !d.hidden && (d.printedN || d.signed || d.files.length || !d.src));
  else if (k === 'on') ls = ls.filter(d => !d.hidden); else if (k === 'wait') ls = ls.filter(d => !d.hidden && (d.status === 'printed' || d.resign)); else if (k === 'off') ls = ls.filter(d => d.hidden);
  return ls.filter(docMatch);
}
// إعادة رسم القائمة بعد تغيير فلتر مع إبقاء المؤشر في خانته
function docRefresh(k) {
  const inDrawer = !$('#drawer').hidden && udTab === 'docs';
  if (inDrawer) unitDrawer(udUnit); else render();
  const el = k && document.querySelector(`[data-df="${k}"]`);
  if (el) { el.focus(); if (k === 'q') el.setSelectionRange(el.value.length, el.value.length); }
}
document.addEventListener('input', e => { if (e.target.dataset && e.target.dataset.df === 'q') { dFl.q = e.target.value; clearTimeout(dqT); dqT = setTimeout(() => docRefresh('q'), 350); } });
const docSort = ls => ls.sort((a, b) => String(b.date || '').localeCompare(String(a.date || '')) || String(b.no || '').localeCompare(String(a.no || ''), 'ar', { numeric: true }));
// «مسح الفلاتر» في حالة «لا توجد نتائج»: يمسح بحث الجدول وفلاتره وفلاتر الشاشة، فترجع القائمة كاملة
function clearFilters(el) {
  const inD = !!el.closest('#drawer'), wrap = el.closest('.docs-tbl');
  Object.keys(TBS).forEach(k => { if (k.startsWith(view + ':') || k === 'docs') Object.assign(TBS[k], { q: '', f: {}, p: 0 }); });
  const box = el.closest('.tt-none') && el.closest('.tt-none').previousElementSibling, own = box && box.dataset.key && TBS[box.dataset.key]; if (own) Object.assign(own, { q: '', f: {}, p: 0 });
  if (wrap) { dF = 'all'; dFl = DF0(); }
  else if (view === 'money') fmKind = fmProp = fmMonth = fmVoid = '';
  else if (view === 'leases') { if (lF !== 'bk') lF = 'all'; pSel = ''; }
  else if (view === 'tenants') pSel = '';
  else if (view === 'maint') fMs = '';
  else if (view === 'clients') clF = '';
  else if (view === 'prop') { uFilter = 'all'; flSel = ''; }
  if (inD) unitDrawer(udUnit); else render();
}
// preset: ما يُملأ به نموذج «مستند جديد» من هذا التبويب
function docsPanel(list, preset, compact, al) {
  const base = docVisible(list), fx = preset || {}, key = dfKey();
  const uniq = f => [...new Set(base.map(f).filter(Boolean))];
  const byName = (a, b) => String(a[1]).localeCompare(String(b[1]), 'ar', { numeric: true });
  const sel = (k, name, opts) => `<select data-df="${k}"${k === 'tenant' ? ' data-pick="1"' : ''} aria-label="${name}"><option value="">${name}: الكل</option>${opts.map(([v, t]) => `<option value="${esc(v)}"${dFl[k] === v ? ' selected' : ''}>${esc(bidiD(t))}</option>`).join('')}</select>`;
  const typeSel = sel('type', 'النوع', uniq(d => d.type).map(t => [t, DTYPES[t] || t]));
  let ls = docApply(list); docSort(ls);
  const chips = `<div class="dfbar" role="tablist">${DFILT().map(([k, t]) => `<button type="button" class="btn sm${key === k ? '' : ' alt'}" data-act="docF" data-id="${k}" aria-pressed="${key === k}">${t}</button>`).join('')}${compact ? typeSel : ''}</div>`;
  let more = '';
  if (!compact) {
    const props = uniq(d => d.propId).filter(id => prop(id)).map(id => [id, prop(id).name]).sort(byName);
    const units = dFl.prop || fx.propId ? [...new Set(base.filter(d => d.propId === (dFl.prop || fx.propId)).map(d => d.unitId).filter(id => id && unit(id)))].map(id => [id, unit(id).no]).sort(byName) : [];
    const tens = [...new Set(base.filter(d => !dFl.prop || d.propId === dFl.prop).map(d => d.tenantId).filter(id => id && ten(id)))].map(id => [id, ten(id).name]).sort(byName), tenL = optUniq(tens.map(([v, t]) => ({ v, t })), tenMark).map(o => [o.v, o.t]);
    const date = (k, name) => `<label>${name}<input type="date" data-df="${k}" value="${esc(dFl[k])}"></label>`;
    const n = dfCount();
    more = `<div class="dfbar"><button type="button" class="btn sm alt df-tog" data-act="docFTog" aria-expanded="${dOpen}">فلترة${n ? ' (' + n + ')' : ''}</button>${al && al.n ? `<button type="button" class="btn sm alt df-al${alOpen ? ' on' : ''}" data-act="docAlTog" aria-expanded="${alOpen}">التنبيهات (${al.n})</button>` : ''}${qFloat(`<input type="search" data-df="q" value="${esc(dFl.q)}" placeholder="بحث بالرقم أو الاسم" aria-label="بحث بالرقم أو الاسم">`, dFl.q)}<b class="df-n">${ls.length} نتيجة</b>${n || dF ? '<button type="button" class="btn sm alt" data-act="docFClr">مسح الفلاتر</button>' : ''}</div>
    <div class="dfbar dfx${dOpen ? ' open' : ''}">${typeSel}${fx.propId ? '' : sel('prop', 'العقار', props)}${fx.unitId ? '' : sel('unit', 'الوحدة', units)}${fx.tenantId || !tens.length ? '' : sel('tenant', 'المستأجر', tenL)}${sel('period', 'الفترة', [['month', 'هذا الشهر'], ['q3', 'آخر 3 أشهر'], ['year', 'هذه السنة'], ['range', 'من تاريخ إلى تاريخ']])}${dFl.period === 'range' ? date('from', 'من') + date('to', 'إلى') : ''}${sel('where', 'مكان الأصل', [...Object.entries(WHERE), ['none', 'غير محدد']])}${sel('exp', 'الصلاحية', [['late', 'منتهي'], ['soon', 'ينتهي خلال 30 يوماً']])}</div>${al && al.n && alOpen ? `<div class="al-mob">${al.html}</div>` : ''}`;
  }
  const add = canDocEdit() ? `<button type="button" class="btn gold" data-act="docNew" data-preset="${esc(JSON.stringify(preset || {}))}">+ مستند</button>`
    + (compact ? '' : `<button type="button" class="btn alt" data-act="formNew" data-preset="${esc(JSON.stringify(preset || {}))}">+ نموذج ورقي</button><label class="btn alt" for="sigUp">رفع مستند موقّع</label>`) : '';
  const zipBtn = !compact && (fx.tenantId || fx.propId) && base.some(d => d.files.length) ? `<button type="button" class="btn alt" data-act="docZip" data-preset="${esc(JSON.stringify(preset))}">تنزيل كل المرفقات</button>` : '';
  const body = !ls.length ? base.length ? noRes() : emptyBox('لا توجد مستندات.')
    : compact ? `<div class="slist">${ls.map(d => `<button type="button" class="lrow" data-act="doc" data-id="${esc(d.id)}"><span><b>${esc(d.title)} <bdi>${esc(d.no || '')}</bdi></b><br><small>${esc([dmy(d.date), docParty(d)].filter(Boolean).join(' · '))}</small></span>${docSt(d)}</button>`).join('')}</div>`
    : pagedBox(['الرقم', 'المستند', 'الطرف', 'العقار / الوحدة', 'التاريخ', 'الحالة', 'مكان الأصل'], ls.map(d => `<tr class="click${d.hidden ? ' voided' : ''}" data-act="doc" data-id="${esc(d.id)}"><td class="n"><bdi>${esc(d.no || '')}</bdi></td><td><b>${esc(d.title)}</b></td><td>${esc(docParty(d))}</td><td>${esc(docWhere(d))}</td><td class="n">${esc(dmy(d.date))}</td><td>${docSt(d)}</td><td>${esc(custTxt(d.cust))}</td></tr>`), x => x, key + JSON.stringify([dFl, fx]), null, 'docs');
  return `${compact ? chips : `<div class="df-top">${chips}${more}</div>`}${add || zipBtn ? `<div class="bar">${add}${zipBtn}</div>` : ''}${!compact && add ? '<input id="sigUp" type="file" accept="image/*,application/pdf" multiple hidden>' : ''}<div class="docs-tbl">${body}</div>`;
}
// ما يخص العقار نفسه: التراخيص وعقود الصيانة والتأمين ومحاضر البلدية وغيرها مما ليس لمستأجر
const propDocs = pid => allDocs().filter(d => d.propId === pid && !d.src && !d.tenantId);
const tenantDocs = tid => allDocs().filter(d => d.tenantId === tid);
const unitDocs = uid_ => allDocs().filter(d => d.unitId === uid_);
function tabDocs(p) { return docsPanel(propDocs(p.id), { propId: p.id }); }

/* ---- التنبيهات ---- */
const daysFrom = d => Math.round((pd(today()) - pd(String(d).slice(0, 10))) / 864e5);
// مهلة التنبيه لكل منشأة (print_cfg.sig): أيام بعد الطباعة قبل أن يُنبَّه. الإيصالات لا تُطلب لها نسخة موقّعة إلا باختيار
const sigCfg = () => ({ v: 3, c: 7, rc: 0, ...(peRaw().sig || {}) });
const SIG_G = [['c', 'عقود بلا نسخة موقّعة', ['contract', 'booking', 'addendum']], ['voucher', 'سندات صرف بلا توقيع', ['voucher']], ['receipt', 'إيصالات بلا توقيع', ['receipt']]];
const sigKind = d => (SIG_G.find(g => g[2].includes(d.type)) || ['o'])[0];
function sigDue(d) {
  const c = sigCfg(), k = sigKind(d);
  return !d.resign && d.form !== 'mgmt' && d.status === 'printed' && !(k === 'receipt' && !c.rc) && daysFrom(d.printedAt) >= (k === 'voucher' || k === 'receipt' ? c.v : c.c);
}
function docAlerts(list) {
  const ls = list.filter(d => !d.hidden && !isMv(d.propId));
  return {
    resign: ls.filter(d => d.resign),
    unsigned: ls.filter(sigDue).sort((a, b) => String(a.printedAt).localeCompare(String(b.printedAt))),
    expiry: ls.filter(d => d.exp && d.exp <= addD(today(), 30)).sort((a, b) => a.exp.localeCompare(b.exp)),
    nowhere: ls.filter(d => !d.cust && d.form !== 'mgmt' && (d.status === 'signed' || d.status === 'printed'))
  };
}
// ما يحتاج توقيعاً مجموعاً حسب نوعه: يقرؤه تقرير المراجعة وترحيب المساعد فيتطابق العددان
function sigReview(list) {
  const a = docAlerts(list), of = k => a.unsigned.filter(d => sigKind(d) === k);
  const one = { c: 'عقد بلا نسخة موقّعة', voucher: 'سند صرف بلا توقيع', receipt: 'إيصال بلا توقيع' };
  return [...SIG_G.map(([k, t]) => ({ k, t, one: one[k], ls: of(k) })), { k: 'o', t: 'مستندات أخرى بلا توقيع', one: 'مستند بلا توقيع', ls: of('o') }, { k: 'resign', t: 'بحاجة لتوقيع جديد', one: 'بحاجة لتوقيع جديد', ls: a.resign }];
}
function alertRows(a) {
  const row = (d, right) => `<button type="button" class="irow i2 irow-b" data-act="doc" data-id="${esc(d.id)}"><span class="who2"><b>${esc(d.title)} <bdi>${esc(d.no || '')}</bdi></b><small>${esc([docParty(d), docWhere(d)].filter(Boolean).join(' · '))}</small></span>${right}</button>`;
  const sec = (title, ls, right, list) => ls.length ? `<div class="doc-al"><h3>${title} (${ls.length})</h3>${ls.slice(0, 5).map(d => row(d, right(d))).join('')}${list ? `<button type="button" class="btn sm alt" data-act="docWait" data-id="${new Set(ls.map(d => d.type)).size === 1 ? ls[0].type : 'all'}">عرض القائمة</button>` : ''}</div>` : '';
  const waited = d => st('vac', 'منذ ' + daysFrom(d.printedAt) + ' يوم');
  return sec('بحاجة لتوقيع جديد', a.resign, () => st('vac', 'بعد تعديل أو استبدال')) + SIG_G.map(([k, t]) => sec(t, a.unsigned.filter(d => sigKind(d) === k), waited, 1)).join('')
    + sec('مستندات أخرى بلا توقيع', a.unsigned.filter(d => sigKind(d) === 'o'), waited)
    + sec('انتهت صلاحيتها أو تنتهي خلال 30 يوماً', a.expiry, d => d.exp < today() ? st('late', 'منتهي ' + dmy(d.exp)) : st('vac', 'ينتهي ' + dmy(d.exp)))
    + sec('لم يُحدَّد مكان أصلها', a.nowhere, () => st('info', 'حدّد المكان'));
}
let docPre = ''; // فلتر «بانتظار التوقيع» يُطبَّق بعد الانتقال لصفحة المستندات
function sigSection() {
  const c = sigCfg(), num_ = (id, t, v) => `<label class="field">${t}<input id="${id}" type="number" min="0" max="90" value="${v}"></label>`;
  return `<section class="card pad"><div class="bar"><h2 style="margin:0">التنبيه على غير الموقّع</h2><button class="btn" data-act="sigSave">حفظ المهلة</button></div>
    <div class="let-g">${num_('sig_c', 'العقود: بعد كم يوم', c.c)}${num_('sig_v', 'السندات: بعد كم يوم', c.v)}<label class="field">نسخة موقّعة لإيصالات القبض<select id="sig_rc">${opts([{ v: '0', t: 'لا تُطلب' }, { v: '1', t: 'تُطلب' }], c.rc ? '1' : '0')}</select></label></div></section>`;
}
async function saveSig() {
  if (SY.ro) { toast('للمشاهدة فقط'); return; }
  const d = id => Math.min(90, Math.max(0, Math.round(+($('#' + id) || {}).value || 0)));
  try { await officePut({ pr: { ...peRaw(), sig: { c: d('sig_c'), v: d('sig_v'), rc: +$('#sig_rc').value } } }); } catch (e) { toast('تعذّر الحفظ: ' + e.message, 'err'); return; }
  toast('تم حفظ مهلة التنبيه على غير الموقّع'); render();
}
function docAlertPanel(list) {
  const h = alertRows(docAlerts(list));
  return h ? `<section class="card pad doc-alerts"><h2>تنبيهات المستندات</h2><div class="doc-al-g">${h}</div></section>` : '';
}

/* ---- النماذج الورقية (0.30.0، نصوصها في assets/forms.js): يُحفظ نص النموذج مع المستند يوم إنشائه، ثم يُطبع ويُوقَّع ويُرفع كغيره ---- */
const FORMS = () => window.AQAR_FORMS || {};
function formDoc(key, v, ref, id = uid(), extra = {}, cx = {}) {
  const F = FORMS()[key], l = F.lease ? S.leases[ref] : null, u = l ? unit(l.unitId) || {} : {}, p = prop(l ? u.propId : ref) || {}, t = l ? ten(l.tenantId) || {} : {};
  const d = v.date || today(), D = '............';
  const c = { day: DAYN[pd(d).getDay()], date: dmy(d), fmt: dmy, tenant: t.name || D, civil: idT(t.civil) || D, idLabel: idL(t.civil), nat: t.nat || D,
    unit: l ? [utName(u), 'رقم ' + (u.no || ''), floorName(u.floor)].filter(Boolean).join(' ') : '', prop: p.name || D, area: p.area || D, block: p.block || D, plot: p.plot || D, street: p.street || D,
    owner: p.owner || orgName() || D, manager: orgName() || p.owner || D, leaseNo: (l && l.no) || D, leaseDate: l ? dmy(String((l.created || {}).at || l.start).slice(0, 10)) : D,
    rent: l ? kdc(l.rent) + ' (' + tafq(l.rent) + ')' : D, exit: l && l.evicted ? '\u2066' + dmy(l.evicted.date).replace(/-/g, '-\u2060') + '\u2069' : '', amount: v.amount ? kdc(v.amount) + ' (' + tafq(v.amount) + ')' : D, out: v.out ? dmy(v.out) : D, fine: v.fine ? kdc(v.fine) + ' (' + tafq(v.fine) + ')' : D, ...cx };
  const s = stamp();
  return { id, src: '', ver: 1, type: F.type, form: key, title: F.t, date: d, paras: F.body(c, v), signs: F.sign(c, v), tenantId: l ? l.tenantId : '', unitId: l ? l.unitId : '', propId: p.id || '', ...(l ? { leaseId: l.id } : {}),
    no: docNo(letter('doc'), Object.values(S.docs)), code: dCode(id), files: [], created: s, log: [{ t: 'إنشاء', by: s.by, at: s.at, n: F.t }], ...extra };
}
function formNew(preset = {}) {
  const leases = L('leases').filter(l => !isBk(l) && (leaseOn(l) || l.evicted)).sort((a, b) => leaseOn(b) - leaseOn(a));
  openForm({ title: 'نموذج ورقي', values: { key: preset.leaseId ? 'vacate' : 'book', leaseId: preset.leaseId || '', propId: preset.propId || pSel || '' }, saveText: 'التالي', fields: [
    { k: 'key', label: 'النموذج', type: 'select', opts: Object.entries(FORMS()).filter(([, F]) => !preset.leaseId || (F.lease && !F.pkg)).map(([k, F]) => ({ v: k, t: F.t })), req: 1, full: 1 },
    ...(preset.leaseId ? [] : [{ k: 'leaseId', label: 'العقد (لنماذج المستأجر)', type: 'select', opts: leases.map(l => ({ v: l.id, t: (ten(l.tenantId)?.name || '') + ' · ' + unitLabel(unit(l.unitId)) + (leaseOn(l) ? '' : ' (أُخليت)') })), blank: '- اختر -', full: 1 },
      { k: 'propId', label: 'العقار (لدفتر الوصولات والكتب)', type: 'select', opts: propOpts(), blank: '- اختر -', full: 1 }])],
    onSave: v => {
      const F = FORMS()[v.key], ref = F.lease ? preset.leaseId || v.leaseId : v.propId;
      if (!ref) return F.lease ? bad('leaseId', 'اختر العقد') : bad('propId', 'اختر العقار');
      closeForm(); if (F.pkg) pkgForm(ref, F.pkg); else if (v.key === 'mgmt') mgNotice(unit(S.leases[ref].unitId).propId, ref); else formFill(v.key, ref); return 'wait';
    } });
}
/* إشعار المستأجرين بتغيير إدارة العقار (0.49.0): ورقة لكل مستأجر بكل وحداته، من المسلِّمة (p.moved) أو من المستلمة.
 * المتأخرات والتأمين من بيانات كل عقد، وطريقة الدفع تُحفظ مع الإشعار (d.mg) فتُملأ في المرة التالية */
const mgDocs = pid => Object.values(S.docs).filter(d => d.form === 'mgmt' && d.propId === pid && !d.void && !d.arch).sort((a, b) => String(b.created.at).localeCompare(String(a.created.at)));
const mgBtn = p => canDocEdit() && (p.moved || p.got || L('leases').some(l => l.mgFrom && unit(l.unitId)?.propId === p.id)) ? `<button class="btn alt" data-act="mgNotice" data-id="${esc(p.id)}" title="ورقة لكل مستأجر بالإدارة الجديدة وطريقة الدفع">إشعار المستأجرين</button>` : '';
function mgCx(p, ls, v) {
  const m = p.moved, last = (p.hist || [])[(p.hist || []).length - 1] || {}, older = (p.got || {}).from || last.org || 'الإدارة السابقة';
  const at = l => { const k = depAt(l); return k === 'owner' ? 'المالك' + (p.owner ? ' (' + p.owner + ')' : '') : m ? (k === 'prev' ? older : m.dep === 'new' ? v.next : v.prev) : k === 'prev' ? v.prev : v.next; };
  return { from: v.prev, to: v.next, eff: '\u2066' + dmy(v.eff).replace(/-/g, '-\u2060') + '\u2069', meth: v.meth, dear: ls[0] && (ten(ls[0].tenantId) || {}).kind === 'شركة' ? 'السادة' : 'السيد', many: ls.length > 1, due: m ? (m.arr === 'new' ? v.next : v.prev) : ls.some(l => num(l.prevDue) > 0) ? v.next : '',
    rows: ls.map(l => ({ a: unitLabel(unit(l.unitId)).split(' / ').slice(1).join(' / '), b: l.no || '', c: kdc(l.rent) + ' ' + PER[perOf(l)].t + (taxR(l, l.end || '9999') ? ' + ضريبة ' + taxR(l, l.end || '9999') + '%' : ''), d: num(l.deposit) > 0 ? kdc(l.deposit) + ' لدى ' + at(l) : 'لا يوجد' })) };
}
function mgNotice(pid, lid) {
  const p = prop(pid); if (!p) return; const m = p.moved, t = today(), old = mgDocs(pid), by = {};
  L('leases').filter(l => !isBk(l) && unit(l.unitId)?.propId === pid && (m ? mvLive(l, m.date) : lLive(l, t)) && !swNew(l)).forEach(l => (by[l.tenantId] = by[l.tenantId] || []).push(l));
  const ids = Object.keys(by).sort((a, b) => unitLabel(unit(by[a][0].unitId)).localeCompare(unitLabel(unit(by[b][0].unitId)), 'ar', { numeric: true }));
  if (!ids.length) { toast('لا يوجد مستأجرون في هذا العقار', 'info'); return; }
  const inn = L('leases').find(l => l.mgFrom && unit(l.unitId)?.propId === pid), last = old[0] || Object.values(S.docs).filter(d => d.mg && !m === !d.mg.out).sort((a, b) => String(b.created.at).localeCompare(String(a.created.at)))[0], mg = (last || {}).mg || {}, same = old[0] ? mg : {};
  const eff = same.eff || (m ? m.date : (p.got || {}).date || (inn || {}).mgFrom || t), done = new Set(old.filter(d => d.mg && d.mg.eff === eff && !d.mg.out === !m).map(d => d.tenantId)), one = lid && S.leases[lid].tenantId;
  const again = old.filter((d, i) => by[d.tenantId] && old.findIndex(x => x.tenantId === d.tenantId) === i);
  openForm({ title: 'إشعار بتغيير إدارة ' + p.name, saveText: 'إنشاء وطباعة', values: { eff, prev: same.prev || (m ? orgName() : (p.got || {}).from || ((p.hist || []).slice(-1)[0] || {}).org || ''), next: same.next || (m ? m.to : orgName()), meth: mg.meth || (m ? [] : METH().slice()), pay: mg.pay || '', tel: mg.tel || '', who: one ? [one] : ids.filter(x => !done.has(x)) }, fields: [
    { k: 'eff', label: 'تاريخ تغيير الإدارة', type: 'date', req: 1 }, { k: 'prev', label: 'الإدارة السابقة', req: 1 }, { k: 'next', label: 'الإدارة الجديدة', req: 1 }, { k: 'tel', label: 'هاتف الإدارة الجديدة', ltr: 1 },
    { k: 'pay', label: 'بيانات الدفع (اسم الحساب، البنك، رقم الآيبان، مكان المكتب)', type: 'textarea' }, { k: 'meth', label: 'طرق الدفع المقبولة', type: 'checks', opts: METH().map(x => ({ v: x, t: x })) },
    { k: 'who', label: 'المستأجرون', type: 'checks', all: 1, opts: ids.map(x => ({ v: x, t: (ten(x)?.name || '-') + ' · ' + by[x].map(l => unit(l.unitId)?.no).join('، ') + (done.has(x) ? ' (صدر له إشعار)' : '') })) }],
    ...(again.length ? { extra: { text: 'طباعة السابقة (' + again.length + ')', fn: () => peDocsPrint(again.map(d => d.id)) } } : {}),
    onSave: v => {
      if (SY.ro) return 'للمشاهدة فقط';
      if (!v.who.length) return bad('who', 'اختر مستأجراً واحداً على الأقل'); if (!v.meth.length && !v.pay) return bad('pay', 'اختر طريقة دفع أو اكتب بيانات الدفع');
      const { who, ...keep } = v; keep.out = m ? 1 : 0;
      const made = who.map(x => { const d = formDoc('mgmt', v, by[x][0].id, uid(), { mg: keep }, mgCx(p, by[x], v)); S.docs[d.id] = d; return d; });
      closeForm(); saveMany('docs', made); toast(made.length === 1 ? 'تم إنشاء الإشعار ' + made[0].no : 'تم إنشاء ' + made.length + ' إشعاراً، وهي محفوظة في «المستندات»'); peDocsPrint(made.map(d => d.id)); return 'wait';
    } });
}
function formFill(key, ref) {
  const F = FORMS()[key];
  openForm({ title: F.t, values: { date: today() }, saveText: 'إنشاء النموذج', fields: [{ k: 'date', label: 'تاريخ النموذج', type: 'date', req: 1 }, ...F.fields],
    onSave: v => {
      const d = formDoc(key, v, ref); save('docs', d);
      toast('تم إنشاء النموذج ' + d.no + '. اطبعه ووقّعه ثم ارفعه'); closeDrawer(); go('d-' + d.id);
    } });
}
/* ---------- حزمة الإخلاء (0.83.0): أربعة أجزاء على العقد l.ho = { in, out, util, rel }، ولكل جزء مستنده (doc) من forms.js ----------
 * القراءات تُحفظ أرقاماً على العقد، والمستند صورتها للتوقيع. إعادة التسجيل تعدّل المستند نفسه ما لم يُوقَّع.
 * النقص تنبيه لا يمنع الإخلاء. والعقد المجدد يأخذ قراءات السكن من العقد الذي قبله */
const PKG = [['in', 'تسليم الوحدة للمستأجر عند السكن', 'deliver'], ['out', 'استلام الوحدة من المستأجر', 'receive'], ['util', 'براءة الكهرباء والماء', 'utilclr'], ['rel', 'المخالصة وإبراء الذمة', 'release']];
const PKG_M = [['keys', 'المفاتيح'], ['elec', 'عداد الكهرباء'], ['water', 'عداد الماء']], UTIL_ST = { ok: 'مسددة ومعه براءة', due: 'عليه مبلغ لم يُسدَّد', na: 'ليست على المستأجر' };
function pkgIn(l) { for (let x = l, n = 0; x && n < 50; x = x.from && S.leases[x.from], n++) { if (x.tenantId !== l.tenantId || x.unitId !== l.unitId) break; if ((x.ho || {}).in) return x.ho.in; } return null; }
const pkgRec = (l, k) => (k === 'in' ? pkgIn(l) : (l.ho || {})[k]) || null;
const pkgDoc = h => h && h.doc ? docGet(lastDoc(h.doc)) : null;
// off: أُلغي مستنده فيُسجَّل من جديد
const pkgOff = h => { const d = pkgDoc(h); return !!(d && (d.status === 'cancelled' || d.arch)); };
const pkgOk = (l, k) => { const h = pkgRec(l, k); return !!h && !pkgOff(h) && !(k === 'util' && h.st === 'due'); };
const pkgMiss = l => PKG.filter(([k]) => !pkgOk(l, k)).map(x => x[1]);
const pkgRow = l => (m => ['حزمة الإخلاء', m.length ? 'ينقصها: ' + m.join('، ') : 'مكتملة'])(pkgMiss(l));
const pkgBtn = (l, c, t = 'حزمة الإخلاء') => canDocEdit() && !isGuard() && !isMaint() && !isBk(l) ? `<button class="${c}" data-act="pkg" data-id="${esc(l.id)}">${t}</button>` : '';
const rd = (v, u = '') => v === '' || v == null ? '' : num(v).toLocaleString('en-US', { maximumFractionDigits: 3 }) + u;
function pkgFacts(l, k, h) {
  const inn = k === 'out' ? pkgIn(l) : null, F = [['التاريخ', dmy(h.date)]];
  if (k === 'in' || k === 'out') PKG_M.forEach(([m, t]) => F.push([t, h[m] == null ? '' : rd(h[m]) + (inn && inn[m] != null ? ' (الفرق ' + rd(num(h[m] - inn[m])) + ')' : '')]));
  if (k === 'util') F.push(['الحالة', UTIL_ST[h.st] || ''], ['رقم الشهادة', h.no || (h.st === 'ok' ? 'لم يُكتب' : '')], ['المبلغ', num(h.amount) > 0 ? kdc(h.amount) : '']);
  if (k === 'rel') F.push(['المتبقي يوم الإبراء', num(h.bal) > EPS ? kdc(h.bal) + ' على المستأجر' : num(h.bal) < -EPS ? kdc(-h.bal) + ' للمستأجر' : 'لا يوجد']);
  return [...F, ['ملاحظات', h.note || '']];
}
function pkgDrawer(id) {
  const l = S.leases[id]; if (!l || isBk(l)) return; const u = unit(l.unitId), t = ten(l.tenantId), m = pkgMiss(l), a = arrears(l), ed = can(PE_) && canDocEdit() && !SY.ro;
  const ids = PKG.map(([k]) => pkgDoc(pkgRec(l, k))).filter(d => d && d.status !== 'cancelled' && !d.arch).map(d => d.id);
  openDrawer(`<div class="dh c-${m.length ? 'vac' : 'ok'}"><div><div style="font-size:var(--fs-label)">حزمة الإخلاء · العقد ${esc(noS(l))}</div><big>${esc(t?.name || '')}</big><b>${esc(unitLabel(u))} · ${m.length ? 'مكتمل ' + (4 - m.length) + ' من 4' : 'مكتملة'}</b></div><button class="x" data-act="closeD" aria-label="إغلاق">×</button></div>
  <div class="db"><dl class="facts" style="margin:0">${factH('المدة', esc(dmy(l.start) + ' إلى ' + (l.end ? dmy(l.end) : 'مفتوح')))}${factH('التسليم', l.evicted ? esc(dmy(l.evicted.date)) : 'لم يُسجَّل بعد', l.evicted ? '' : 'vac')}${factH('المتبقي على المستأجر', a > EPS ? esc(kdc(a)) : 'لا يوجد', a > EPS ? 'late' : 'ok')}${factH('التأمين', num(l.deposit) ? esc(kdc(l.deposit)) : 'لا يوجد')}</dl>
  ${PKG.map(([k, tt]) => { const h = pkgRec(l, k), d = pkgDoc(h), off = pkgOff(h), own = k !== 'in' || !h || (l.ho || {}).in, w = !h ? ['late', 'ناقص'] : off ? ['late', 'أُلغي مستنده'] : pkgOk(l, k) ? ['ok', 'مسجّل'] : ['vac', 'عليه مبلغ'];
    return `<div class="tl pk${h && !off ? '' : ' nil'}"><div class="tl-h"><b>${tt}</b>${st(...w)}</div>${h && !off ? `<dl class="facts">${pkgFacts(l, k, h).map(([a, b]) => factH(a, esc(b))).join('')}${d ? factH('المستند', docSt(d) + ' · ' + (d.files.length ? 'مرفقات ' + d.files.length : 'بلا نسخة مرفوعة')) : ''}${own ? '' : factH('المصدر', 'مسجّل على العقد السابق')}</dl>` : ''}
    <div class="acts">${k === 'rel' ? finBtn(l, 'btn' + (h && !off ? ' alt' : '')) : ed && !(d && d.signed && !off) ? `<button class="btn${h && !off ? ' alt' : ''}" data-act="pkgForm" data-id="${esc(id)}" data-k="${k}">${h && !off ? 'تعديل' : 'تسجيل'}</button>` : ''}${d ? `<button class="btn alt" data-act="doc" data-id="${esc(d.id)}">المستند والرفع</button>` : ''}</div></div>`; }).join('')}
  <div class="dacts">${dActs([ids.length ? `<button class="btn" data-act="pkgPrint" data-id="${esc(id)}">طباعة الحزمة (${ids.length})</button>` : '', finBtn(l, 'btn'), evFixBtn(l, 'btn alt'), a > EPS ? `<button class="btn alt" data-act="collect" data-id="${esc(id)}">تحصيل المتبقي</button>` : '', !l.evicted && !l.moved && (leaseOn(l) || heldOn(l)) ? `<button class="btn no" data-act="evict" data-id="${esc(id)}">${heldOn(l) ? 'إنهاء وتسليم' : 'إخلاء الوحدة'}</button>` : '', `<button class="btn alt" data-act="leaseForms" data-id="${esc(id)}">نماذج أخرى</button>`, t ? `<button class="btn alt" data-act="tenant" data-id="${esc(t.id)}">بطاقة المستأجر</button>` : ''].filter(Boolean))}</div></div>`, () => pkgDrawer(id));
}
const pkgPrint = id => { const l = S.leases[id]; if (l) peDocsPrint(PKG.map(([k]) => pkgDoc(pkgRec(l, k))).filter(d => d && d.status !== 'cancelled' && !d.arch).map(d => d.id)); };
function pkgForm(id, k) {
  // المخالصة وإبراء الذمة صارت المخالصة النهائية (0.87.0)، فلا إبراءان
  if (k === 'rel') { closeForm(); closeDrawer(); go('f-' + id); return; }
  const l = S.leases[id], P0 = PKG.find(x => x[0] === k); if (!l || !P0) return; const h = (l.ho || {})[k], d0 = pkgDoc(h), old = h && !pkgOff(h) && d0;
  if (old && d0.signed) { toast('المستند ' + d0.no + ' موقّع ومقفل. ألغه من صفحته أولاً ثم سجّل من جديد', 'info'); go('d-' + d0.id); return; }
  const t = ten(l.tenantId), inn = k === 'out' ? pkgIn(l) : null, live = leaseOn(l) && !l.evicted, meter = k === 'in' || k === 'out', bal = arrears(l);
  const day = k === 'in' ? l.start : k === 'out' ? (l.evicted || {}).date || today() : today(), noMeter = COST_KEYS.slice(0, 2).every(([c]) => costWho(l, c) !== 'tenant');
  openForm({ title: P0[1], saveText: 'متابعة للتأكيد', values: { date: day, ...(k === 'util' ? { st: noMeter ? 'na' : '' } : {}), ...(h || {}) }, fields: [
    { k: '_h', type: 'sep', label: (t?.name || '') + ' · ' + unitLabel(unit(l.unitId)) + (inn ? ' · عند السكن: ' + (PKG_M.filter(([m]) => inn[m] != null).map(([m, x]) => x + ' ' + rd(inn[m])).join('، ') || 'بلا قراءات') : k === 'rel' ? ' · المتبقي الآن: ' + (bal > EPS ? kdc(bal) : bal < -EPS ? 'له ' + kdc(-bal) : 'لا يوجد') : '') },
    { k: 'date', label: k === 'in' ? 'تاريخ التسليم' : k === 'out' ? 'تاريخ الاستلام' : 'التاريخ', type: 'date', req: 1 },
    ...(meter ? [{ k: 'keys', label: 'عدد المفاتيح', type: 'number' }, { k: 'elec', label: 'قراءة عداد الكهرباء', type: 'number', dec: 1 }, { k: 'water', label: 'قراءة عداد الماء', type: 'number', dec: 1 }] : []),
    ...(k === 'util' ? [{ k: 'st', label: 'الكهرباء والماء', type: 'select', opts: Object.entries(UTIL_ST).map(([v, t]) => ({ v, t })), blank: '- اختر -', req: 1 }, { k: 'no', label: 'رقم شهادة براءة الذمة' }, { k: 'amount', label: 'المبلغ المتبقي (' + CUR + ')', type: 'number' }] : []),
    { k: 'note', label: 'ملاحظات', type: 'textarea' }],
    onSave: v => {
      if (v.date < l.start && k !== 'in') return bad('date', 'التاريخ قبل بداية العقد (' + dmy(l.start) + ')'); if (v.date > today()) return bad('date', 'التاريخ لم يأتِ بعد');
      if (meter && PKG_M.every(([m]) => v[m] === '')) return bad('keys', 'اكتب عدد المفاتيح أو قراءة عداد واحد على الأقل');
      if (k === 'util' && !UTIL_ST[v.st]) return bad('st', 'اختر حالة الكهرباء والماء'); if (k === 'util' && v.st !== 'due') delete v.amount; if (k === 'util' && v.st !== 'ok') delete v.no;
      const n = { date: v.date }; [...(meter ? PKG_M.map(x => x[0]) : k === 'util' ? ['st', 'no', 'amount'] : []), 'note'].forEach(x => { if (v[x] !== '' && v[x] != null) n[x] = v[x]; }); if (k === 'rel') n.bal = bal;
      const low = inn ? PKG_M.slice(1).filter(([m]) => n[m] != null && inn[m] != null && n[m] < inn[m]).map(x => x[1]) : [];
      confirmOp({ op: 'edit', title: P0[1], okText: 'حفظ وإنشاء المستند', rows: [['المستأجر', t?.name], ['العقار / الوحدة', unitLabel(unit(l.unitId))], ['رقم العقد', noS(l)], ...pkgFacts({ ...l, ho: { ...l.ho, [k]: n } }, k, n), ['تنبيه', low.length ? 'قراءة ' + low.join(' و') + ' أقل من قراءة السكن' : ''], ['العقد', k !== 'in' && live ? 'ما زال سارياً. سجّل الإخلاء أولاً ليُحسب المتبقي حتى يوم التسليم' : ''], ['التأمين', k === 'rel' && num(l.deposit) ? kdc(l.deposit) + ' خارج الإبراء، ويُسوّى وحده' : ''], ['المستند', old ? 'يُعدَّل ' + d0.no : 'مستند جديد للطباعة والتوقيع']],
        onOk: () => { const cur = S.leases[id]; if (!cur) return; closeForm();
          const cx = { inn, sg: k === 'rel' ? (bal > EPS ? 1 : bal < -EPS ? -1 : 0) : 0, bal: kdc(Math.abs(bal)) + ' (' + tafq(Math.abs(bal)) + ')', dep: num(l.deposit) ? kdc(l.deposit) : '' };
          const nd = formDoc(P0[2], n, id, old ? d0.id : uid(), {}, cx), s = stamp();
          S.docs[nd.id] = old ? { ...S.docs[d0.id], date: nd.date, paras: nd.paras, signs: nd.signs, log: [...(S.docs[d0.id].log || []), { t: 'تعديل', n: 'من حزمة الإخلاء', by: s.by, at: s.at }] } : { ...nd, ...(cur.demo ? { demo: 1 } : {}) };
          save('leases', { ...cur, ho: { ...cur.ho, [k]: { ...n, doc: nd.id, ...s } } }); toast('حُفظ «' + P0[1] + '»، والمستند ' + (old ? d0.no : nd.no) + ' جاهز للطباعة'); pkgDrawer(id); } });
      return 'wait';
    } });
}
/* ---------- المخالصة النهائية وتسوية التأمين (0.87.0، النقطة 22) ----------
 * الحساب من قواعد النظام نفسها (charges وextras والمدفوع والتأمين)، وتوزيعه على السندات من settle.js وحدها.
 * المسودة l.ho.fin تتعدل. والاعتماد والإلغاء بدالتي الخادم settle_lease وsettle_cancel (ملف 057): بعد الاعتماد l.fin مقفلة هي وسنداتها وإقرارها */
const SETTLE = window.AqarSettle;
const finCan = l => !!l && !isBk(l) && !l.void && !!l.evicted && !(l.moved && l.moved.sw) && !lMoved(l);
const finBtn = (l, c) => l && (l.fin || finCan(l)) && !isGuard() && !isMaint() ? `<button class="${c}" data-act="fin" data-id="${esc(l.id)}">المخالصة النهائية</button>` : '';
const finDraft = l => (l.ho || {}).fin || {};
const monthTxt = d => 'شهر ' + +d.slice(5, 7) + '-' + d.slice(0, 4);
// شهر عدم الإبلاغ: القاعدة في settle.notice، ومبلغه إيجار شهر واحد من فترة العقد التي فيها الشهر التالي
function ntcOf(l, nd) {
  const ev = l.evicted, r = ev && !isBk(l) ? SETTLE.notice(l.ntc, ev.date, nd || ev.nd, ev.oe) : null; if (!r) return null;
  const c = charges({ ...l, end: '', evicted: null }, r.from).filter(x => !x.h).pop();
  return { ...r, amount: c ? mny(num(c.amount) / PER[perOf(l)].n) : 0 };
}
// أُخلي قبل نهاية عقده، فلاختيار حساب آخر شهر أثر
const finEarly = l => !!l.evicted && l.end === l.evicted.date && l.evicted.oe !== l.end;
// عقود المستأجر في الوحدة (التجديدات)، الأقدم أولاً
function finChain(l) { const out = [l]; for (let x = l, n = 0; x.from && S.leases[x.from] && n++ < 50;) { x = S.leases[x.from]; if (x.void || x.tenantId !== l.tenantId || x.unitId !== l.unitId) break; out.unshift(x); } return out; }
function finCalc(l) {
  const d = finDraft(l), dmg = d.damages || [], upto = l.evicted && l.evicted.date > today() ? l.evicted.date : today();
  // الإيجار حتى تاريخ الإخلاء ولو كان قادماً
  const rows = finChain(l).map(x => ({ l: x, id: x.id, charges: num(sum(charges(x, upto), c => c.amount)), extras: extras(x, upto), paid: num(idx().paid[x.id] || 0), bal: num(sum(charges(x, upto), c => c.amount) + sum(extras(x, upto), e => e.amount) - (idx().paid[x.id] || 0)), held: Math.max(0, depOf([x], L('txns').filter(t => t.leaseId === x.id)).held) }));
  const util = num(d.util), damage = num(sum(dmg, x => x.amount)), nt = ntcOf(l, d.nd), ntcAmt = nt && nt.late && !d.ntcw ? nt.amount : 0, p = SETTLE.plan(rows, util, num(damage + ntcAmt));
  // تأمين العقد الأخير الذي لم يُحصَّل: للعلم فقط، لا يُخصم ولا يصير ديناً
  const got = num(sum(rows, r => depOf([r.l], L('txns').filter(t => t.leaseId === r.id)).plus)), short = Math.max(0, num(num(l.deposit) - got));
  return { d, dmg, rows, util, damage, nt, ntcAmt, short, p };
}
function finSave(id, patch) { const l = S.leases[id]; if (!l || l.fin) return; save('leases', { ...l, ho: { ...l.ho, fin: { ...finDraft(l), ...patch, ...stamp() } } }); }
const finEd = l => !l.fin && finCan(l) && can(PE_) && canDocEdit() && !SY.ro;
const finResult = (refund, remain) => refund > EPS ? ['ok', 'يُعاد للمستأجر ' + kdc(refund)] : remain > EPS ? ['late', 'يبقى على المستأجر ' + kdc(remain)] : ['ok', 'لا يبقى لأي طرف مبلغ'];
function vFin() {
  const l = S.leases[finSel]; if (!l || isBk(l)) return emptyBox('العقد غير متاح.', '<a class="btn" href="#leases">العقود</a>');
  const u = unit(l.unitId), t = ten(l.tenantId), head = `<div class="bar"><div><h1>المخالصة النهائية</h1><span class="mute">${esc((t?.name || '') + ' · ' + unitLabel(u) + ' · العقد ' + noS(l))}</span></div></div>`;
  if (l.fin) return head + finDone(l);
  const log = finLogHtml(l);
  if (!finCan(l)) return head + emptyBox(l.moved && l.moved.sw ? 'حلّ محل هذا العقد عقد آخر، والمخالصة على العقد الأخير.' : 'المخالصة بعد تسجيل الإخلاء.', !l.evicted && can(PE_) ? `<button class="btn no" data-act="evict" data-id="${esc(l.id)}">تسجيل الإخلاء</button>` : '') + log;
  const C0 = finCalc(l), { d, dmg, rows, p } = C0, ed = finEd(l), res = finResult(p.refund, p.remain);
  const balTxt = v => v > EPS ? `<span class="st c-late"><i></i>عليه ${kd(v)}</span>` : v < -EPS ? `<span class="st c-ok"><i></i>له ${kd(-v)}</span>` : st('ink', 'مسدد');
  const ex = rows.flatMap(r => r.extras.map(x => ({ r, x })));
  const fact = (k, v, c) => factH(k, v, c);
  const early = l.evicted.date > today() ? `<p class="fin-early">${st('vac', 'تاريخ الإخلاء قادم: ' + dmy(l.evicted.date))}<br>الاعتماد الآن يعني أن التلفيات وقراءات العدادات كما سُجلت الآن.</p>` : '';
  return head + early + `<dl class="facts">${fact('تاريخ الإخلاء', esc(dmy(l.evicted.date)))}${fact('الحالة', esc('مسودة لم تُعتمد'), 'vac')}${fact('النتيجة', esc(res[1]), res[0])}</dl>
  <section class="st-sec"><h2>الإيجار والمستحقات حتى الإخلاء (${CUR})</h2>${tableBox(['العقد', 'من', 'الإيجار المستحق', 'مستحقات مسجلة', 'المسدد', 'الرصيد'], rows.map(r => `<tr><td>${esc(noS(r.l))}</td><td class="n">${esc(dmy(r.l.start))}</td><td class="n">${kd(r.charges)}</td><td class="n">${kd(sum(r.extras, x => x.amount))}</td><td class="n">${kd(r.paid)}</td><td class="n">${balTxt(r.bal)}</td></tr>`).join(''), '')}</section>
  ${ex.length ? `<section class="st-sec"><h2>مستحقات مسجلة سابقاً (محسوبة في الرصيد ولا تتكرر)</h2>${tableBox(['التاريخ', 'البيان', 'المبلغ'], ex.map(({ x }) => `<tr><td class="n">${esc(dmy(x.date))}</td><td>${esc(x.desc || '')}</td><td class="n">${kd(x.amount)}</td></tr>`).join(''), '')}</section>` : ''}
  <section class="st-sec"><h2>آخر شهر والإبلاغ بالإخلاء</h2><dl class="facts">${finEarly(l) ? fact('حساب آخر شهر', l.pro ? 'بالأيام الفعلية' : 'الشهر كامل') : ''}${C0.nt ? fact('تاريخ الإبلاغ', esc(dmy(C0.nt.told) + (C0.nt.late ? ' (بعد ' + dmy(C0.nt.last) + ')' : ' (في موعده)'))) + (C0.nt.late ? fact('إيجار ' + monthTxt(C0.nt.from) + ' لعدم الإبلاغ', esc(d.ntcw ? 'معفى: ' + d.ntcw : kdc(C0.ntcAmt)), d.ntcw ? 'ok' : 'late') : '') : fact('شهر عدم الإبلاغ', l.ntc ? 'لا ينطبق: العقد ينتهي قبل الشهر التالي' : 'العقد لا يشترطه')}</dl></section>
  <section class="st-sec"><h2>فاتورة الخدمات</h2><dl class="facts">${fact('المبلغ', C0.util > EPS ? esc(kdc(C0.util)) : 'لا يوجد')}${fact('مرجع الفاتورة', esc(d.utilRef || ''))}${fact('البيان', esc(d.utilNote || ''))}${fact('قراءات الإخلاء', esc(PKG_M.slice(1).filter(([m]) => ((l.ho || {}).out || {})[m] != null).map(([m, x]) => x + ' ' + rd(l.ho.out[m])).join('، ')))}</dl></section>
  <section class="st-sec"><h2>التلفيات</h2>${dmg.length ? tableBox(['الوصف', 'التكلفة المقدرة', 'الصورة', ''], dmg.map(x => `<tr><td>${esc(x.desc)}</td><td class="n">${kd(x.amount)}</td><td>${x.file ? `<button type="button" class="fin-ph" data-act="finView" data-id="${esc(l.id)}" data-k="${esc(x.id)}" title="عرض الصورة"><img data-finimg="${esc(l.id + '|' + x.id)}" alt="صورة التلفية"></button>` : st('late', 'ينقصها صورة')}</td><td><span class="acts">${ed ? `<label class="btn sm alt">${x.file ? 'تغيير الصورة' : 'إضافة صورة'}<input type="file" accept="image/*" hidden data-finph="${esc(x.id)}" data-id="${esc(l.id)}"></label><button class="btn sm alt" data-act="finDmg" data-id="${esc(l.id)}" data-k="${esc(x.id)}">تعديل</button>` : ''}</span></td></tr>`).join(''), '') : '<p class="mute">لا توجد تلفيات مسجلة.</p>'}</section>
  <section class="st-sec"><h2>التأمين</h2><dl class="facts">${fact('المستلم والمحتفظ به', esc(kdc(p.held)))}${fact('تأمين العقد', num(l.deposit) ? esc(kdc(l.deposit)) : 'لا يوجد')}${C0.short > EPS ? fact('لم يُحصَّل (لا يُخصم ولا يُطالَب هنا)', esc(kdc(C0.short)), 'vac') : ''}${fact('يُخصم منه', esc(kdc(p.applied)))}${p.offset > EPS ? fact('رصيد مقدّم يُقابَل بالمطلوب', esc(kdc(p.offset))) : ''}${fact('يُعاد للمستأجر', esc(kdc(p.refund)), p.refund > EPS ? 'ok' : '')}${fact('يبقى على المستأجر', esc(kdc(p.remain)), p.remain > EPS ? 'late' : '')}${fact('طريقة الرد', p.refund > EPS ? esc(d.method || M1()) : '')}${fact('ملاحظات', esc(d.note || ''))}</dl></section>
  ${log}<div class="acts foot-acts">${isMgr() ? `<button type="button" class="btn" data-act="finApprove" data-id="${esc(l.id)}">اعتماد المخالصة</button>` : ''}${evFixBtn(l, 'btn alt')}${ed ? `<button type="button" class="btn alt" data-act="finDmg" data-id="${esc(l.id)}">+ تلفية</button><button type="button" class="btn alt" data-act="finUtil" data-id="${esc(l.id)}">فاتورة الخدمات</button>${l.ntc || (finEarly(l) && isMgr()) ? `<button type="button" class="btn alt" data-act="finEnd" data-id="${esc(l.id)}">آخر شهر والإبلاغ</button>` : ''}<button type="button" class="btn alt" data-act="finNote" data-id="${esc(l.id)}">الرد والملاحظات</button>` : ''}</div>${isMgr() ? '' : '<p class="mute">المسودة محفوظة، واعتمادها للمدير وحده.</p>'}`;
}
const finLogHtml = l => (l.finLog || []).length ? `<section class="st-sec"><h2>مخالصات ملغاة</h2>${tableBox(['اعتُمدت', 'النتيجة', 'ألغاها', 'السبب'], l.finLog.map(x => `<tr><td class="n">${esc(dmy(x.date))}</td><td>${esc(finResult(num(x.refund), num(x.remain))[1])}</td><td>${esc(((x.void || {}).by || '') + ' · ' + whenTxt((x.void || {}).at))}</td><td>${esc((x.void || {}).reason || '')}</td></tr>`).join(''), '')}</section>` : '';
function finDone(l) {
  const x = l.fin, res = finResult(num(x.refund), num(x.remain)), d = docGet(x.doc), tx = (x.txns || []).map(i => S.txns[i]).filter(Boolean);
  return `<dl class="facts">${factH('الحالة', esc('منتهٍ بمخالصة'), 'ok')}${factH('اعتمدها', esc(x.by + ' · ' + whenTxt(x.at)))}${factH('تاريخ الإخلاء', esc(dmy(x.exit)))}${factH('المطلوب', esc(kdc(x.due)))}${num(x.ntcAmt) ? factH('شهر عدم الإبلاغ', esc(kdc(x.ntcAmt))) : x.ntcw ? factH('شهر عدم الإبلاغ', esc('معفى: ' + x.ntcw)) : ''}${factH('التأمين المحتفظ به', esc(kdc(x.held)))}${factH('المخصوم من التأمين', esc(kdc(x.applied)))}${factH('النتيجة', esc(res[1]), res[0])}</dl>
  <section class="st-sec"><h2>سندات المخالصة (${CUR})</h2>${tx.length ? tableBox(['رقم السند', 'النوع', 'البند', 'المبلغ', 'الطريقة', ''], tx.map(t => `<tr><td><bdi>${esc(t.no || '')}</bdi></td><td>${t.kind === 'in' ? 'قبض' : 'صرف'}</td><td>${esc(t.cat)}</td><td class="n">${kd(t.amount)}</td><td>${esc(t.method || '')}</td><td><button type="button" class="btn sm alt" data-act="finRcpt" data-id="${esc(t.id)}">السند</button></td></tr>`).join(''), '') : '<p class="mute">لا سندات: لا تأمين ولا رصيد يُسوّى.</p>'}</section>
  ${finLogHtml(l)}<p class="mute">المخالصة المعتمدة لا تتعدل. للتصحيح: يلغيها المدير بسبب مكتوب، ثم تُعتمد من جديد بأرقام سندات جديدة.</p>
  <div class="acts foot-acts">${d ? `<button type="button" class="btn" data-act="finPrint" data-id="${esc(l.id)}">طباعة الإقرار</button><button type="button" class="btn alt" data-act="doc" data-id="${esc(d.id)}">المستند والرفع</button>` : ''}${isMgr() && !SY.ro ? `<button type="button" class="btn no" data-act="finCancel" data-id="${esc(l.id)}">إلغاء المخالصة</button>` : ''}<button type="button" class="btn alt" data-act="pkg" data-id="${esc(l.id)}">حزمة الإخلاء</button></div>`;
}
function finDmg(id, k) {
  const l = S.leases[id]; if (!l || !finEd(l)) return; const dmg = finDraft(l).damages || [], x = dmg.find(y => y.id === k);
  openForm({ title: x ? 'تعديل تلفية' : 'تلفية جديدة', saveText: 'حفظ المسودة', values: x || {}, fields: [{ k: 'desc', label: 'وصف التلفية', req: 1, full: 1 }, { k: 'amount', label: 'التكلفة المقدرة (' + CUR + ')', type: 'number', req: 1 }, { k: '_h', type: 'sep', label: 'الصورة تُضاف من جدول التلفيات بعد الحفظ' }],
    onSave: v => { if (!String(v.desc || '').trim()) return bad('desc', 'اكتب وصف التلفية'); if (!(num(v.amount) > 0)) return bad('amount', 'اكتب التكلفة المقدرة');
      const r = { ...(x || { id: uid() }), desc: String(v.desc).trim().slice(0, 300), amount: num(v.amount) };
      closeForm(); finSave(id, { damages: x ? dmg.map(y => y.id === k ? r : y) : [...dmg, r] }); toast('حُفظت التلفية في المسودة'); return 'wait'; },
    ...(x ? { deleteText: 'حذف', onDelete: () => confirmOp({ op: 'del', title: 'حذف تلفية من المسودة', amount: x.amount, rows: [['الوصف', x.desc]], okText: 'حذف', onOk: () => { closeForm(); finSave(id, { damages: (finDraft(S.leases[id]).damages || []).filter(y => y.id !== k) }); toast('حُذفت التلفية من المسودة'); } }) } : {}) });
}
function finUtil(id) {
  const l = S.leases[id]; if (!l || !finEd(l)) return; const d = finDraft(l), h = (l.ho || {}).util || {};
  openForm({ title: 'فاتورة الخدمات المستحقة على المستأجر', saveText: 'حفظ المسودة', values: { util: d.util ?? (h.st === 'due' ? h.amount : ''), utilRef: d.utilRef || '', utilNote: d.utilNote || '' }, fields: [{ k: 'util', label: 'المبلغ (' + CUR + ')، فارغ = لا يوجد', type: 'number' }, { k: 'utilRef', label: 'مرجع الفاتورة (رقمها)' }, { k: 'utilNote', label: 'البيان', full: 1 }],
    onSave: v => { const a = num(v.util); if (a < 0) return bad('util', 'المبلغ لا يكون سالباً'); if (a > 0 && !String(v.utilRef || '').trim()) return bad('utilRef', 'اكتب رقم الفاتورة أو مرجعها');
      closeForm(); finSave(id, { util: a, utilRef: String(v.utilRef || '').trim(), utilNote: String(v.utilNote || '').trim() }); toast('حُفظت المسودة'); return 'wait'; } });
}
function finNote(id) {
  const l = S.leases[id]; if (!l || !finEd(l)) return; const d = finDraft(l);
  openForm({ title: 'طريقة الرد والملاحظات', saveText: 'حفظ المسودة', values: { method: d.method || M1(), note: d.note || '' }, fields: [{ k: 'method', label: 'طريقة رد المبلغ', type: 'select', opts: METH() }, { k: 'note', label: 'ملاحظات تُطبع في الإقرار', type: 'textarea' }],
    onSave: v => { closeForm(); finSave(id, { method: v.method, note: v.note || '' }); toast('حُفظت المسودة'); return 'wait'; } });
}
function finEnd(id) {
  const l = S.leases[id]; if (!l || !finEd(l)) return; const d = finDraft(l), mgr = isMgr(), pro = mgr && finEarly(l), nd = !!l.ntc;
  if (!pro && !nd) return;
  openForm({ title: 'آخر شهر والإبلاغ بالإخلاء', saveText: 'حفظ المسودة', values: { pro: l.pro ? '1' : '0', nd: d.nd || l.evicted.nd || l.evicted.date, ntcw: d.ntcw || '' }, fields: [...(pro ? [{ k: 'pro', label: 'حساب آخر شهر', type: 'select', opts: [{ v: '1', t: 'بالأيام الفعلية' }, { v: '0', t: 'الشهر كامل' }] }] : []), ...(nd ? [{ k: 'nd', label: 'تاريخ إبلاغ المستأجر', type: 'date', req: 1 }, ...(mgr ? [{ k: 'ntcw', label: 'سبب الإعفاء من شهر عدم الإبلاغ (فارغ = لا إعفاء)', full: 1 }] : [])] : [])],
    onSave: v => { if (nd && (!v.nd || v.nd > l.evicted.date)) return bad('nd', 'تاريخ الإبلاغ لا يكون بعد تاريخ الإخلاء');
      const cur = S.leases[id]; if (!cur || cur.fin) return; const nl = { ...cur, ho: { ...cur.ho, fin: { ...finDraft(cur), ...(nd ? { nd: v.nd, ...(mgr ? { ntcw: String(v.ntcw || '').trim().slice(0, 300) } : {}) } : {}), ...stamp() } } };
      if (pro) { if (+v.pro) nl.pro = 1; else delete nl.pro; }
      closeForm(); save('leases', nl); toast('حُفظت المسودة'); return 'wait'; } });
}
async function finPhoto(id, k, f) {
  const l = S.leases[id]; if (!l || !finEd(l) || !f) return;
  if (!/^image\//.test(f.type) || /svg/i.test(f.type)) { toast('الملف المقبول صورة فقط', 'err'); return; }
  if (CLOUD && !SY.on) { toast('لا يمكن رفع الصورة قبل اكتمال الاتصال بقاعدة البيانات', 'err'); return; }
  toast('جارٍ رفع الصورة…', 'info');
  try {
    const data = await compressImg(f, 1600, 0.72), rec = { id: uid(), name: f.name || 'صورة.jpg', type: 'image/jpeg', size: Math.round((data.length - data.indexOf(',')) * 0.75), ...(({ by, at }) => ({ by, at }))(stamp()) };
    if (SY.on) { const raw = fetchData(data), blob = raw.slice(0, raw.size, rec.type);
      rec.path = [SY.org, (unit(l.unitId) || {}).propId || '_', 'fin-' + id.replace(/[^A-Za-z0-9_-]/g, ''), rec.id + '.jpg'].join('/');
      const { error } = await SB.storage.from('docs').upload(rec.path, blob, { contentType: rec.type, upsert: false }); if (error) throw error;
    } else rec.data = data;
    const cur = S.leases[id]; finSave(id, { damages: (finDraft(cur).damages || []).map(x => x.id === k ? { ...x, file: rec } : x) }); toast('حُفظت الصورة');
  } catch (e) { toast('تعذّر رفع الصورة. تأكد من الاتصال وصلاحيتك', 'err'); }
}
document.addEventListener('change', e => { const i = e.target.closest && e.target.closest('input[data-finph]'); if (i && i.files[0]) finPhoto(i.dataset.id, i.dataset.finph, i.files[0]); });
const FIN_URL = {};
async function finUrl(f) { if (safeImg(f.data)) return f.data; if (!f.path || !SY.on) return ''; if (!FIN_URL[f.path]) { const { data } = await SB.storage.from('docs').createSignedUrl(f.path, 3600); FIN_URL[f.path] = (data || {}).signedUrl || ''; } return FIN_URL[f.path]; }
const finFile = (id, k) => (finDraft(S.leases[id] || {}).damages || []).find(x => x.id === k)?.file;
function finThumbs() { document.querySelectorAll('#main img[data-finimg]').forEach(async im => { const f = finFile(...im.dataset.finimg.split('|')); if (f) { const u = await finUrl(f); if (u) im.src = u; } }); }
async function finView(id, k) { const f = finFile(id, k); if (!f) return; const u = await finUrl(f); if (!u) { toast('تعذّر فتح الصورة', 'err'); return; }
  openDrawer(`<div class="dh c-info"><div><big>صورة التلفية</big><b>${esc(f.name)}</b></div><button class="x" data-act="closeD" aria-label="إغلاق">×</button></div><div class="db"><img src="${esc(u)}" alt="صورة التلفية" style="max-width:100%;height:auto"></div>`, () => finView(id, k)); }
// إقرار المخالصة: أرقام السندات يضعها الخادم مكان ⟦معرّف السند⟧
function finDocOf(l, C0, vs, date) {
  const p = t => ({ type: 'text', text: t }), h = t => ({ type: 'heading', text: t }), money = v => kd(v), D = '............';
  const u = unit(l.unitId) || {}, pr = prop(u.propId) || {}, t = ten(l.tenantId) || {}, owner = pr.owner || orgName() || D, mgr = orgName() || pr.owner || D, { rows, p: P, dmg, d, util } = C0;
  const due = [];
  rows.forEach(r => { const n = rows.length > 1 ? ' (العقد ' + (r.l.no || '') + ')' : ''; due.push({ a: 'الإيجار المستحق حتى تاريخ الإخلاء' + n, b: money(r.charges) }); r.extras.forEach(x => due.push({ a: (x.desc || 'مستحق إضافي') + n, b: money(x.amount) })); if (Math.abs(r.paid) > EPS) due.push({ a: 'يُطرح: المسدد' + n, b: money(-r.paid) }); });
  if (util > EPS) due.push({ a: 'فاتورة خدمات' + (d.utilNote ? ' - ' + d.utilNote : '') + ' (مرجع ' + d.utilRef + ')', b: money(util) });
  dmg.forEach(x => due.push({ a: 'تلفية: ' + x.desc + ' (صورتها محفوظة مع الإقرار)', b: money(x.amount) }));
  if (C0.ntcAmt > EPS) due.push({ a: 'إيجار ' + monthTxt(C0.nt.from) + ' لعدم الإبلاغ بالإخلاء في موعده', b: money(C0.ntcAmt) });
  const total = num(sum(rows, r => r.bal) + util + C0.damage + C0.ntcAmt);
  due.push({ a: total < -EPS ? 'الصافي: مدفوع مقدماً للمستأجر' : 'الصافي المطلوب من المستأجر', b: money(Math.abs(total)) });
  const dep = [{ a: 'التأمين المستلم والمحتفظ به', b: money(P.held) }, ...(C0.short > EPS ? [{ a: 'من تأمين العقد لم يُحصَّل (لا يُخصم)', b: money(C0.short) }] : []), { a: 'المخصوم من التأمين', b: money(P.applied) }, { a: 'المعاد للمستأجر', b: money(P.refund) }, { a: 'المتبقي على المستأجر', b: money(P.remain) }];
  const cols = x => [{ key: 'a', label: 'البيان' }, { key: 'b', label: x + ' (' + CUR + ')' }];
  return [p('إنه في يوم ' + DAYN[pd(date).getDay()] + ' الموافق ' + dmy(date) + '.'),
    p('تمت المخالصة بين:\nالطرف الأول (المؤجر): ' + owner + (mgr !== owner ? '، ويمثله ' + mgr : '') + '.\nالطرف الثاني (المستأجر): ' + (t.name || D) + '، ' + idL(t.civil) + ': ' + (idT(t.civil) || D) + '.'),
    p('عن ' + [utName(u), 'رقم ' + (u.no || ''), floorName(u.floor)].filter(Boolean).join(' ') + ' في عقار ' + (pr.name || D) + '، عقد الإيجار رقم (' + (l.no || D) + ')، ' + (l.evicted.date > date ? 'وتُسلَّم' : 'وسُلّمت') + ' العين في \u2066' + dmy(l.evicted.date).replace(/-/g, '-\u2060') + '\u2069.'),
    h('المستحق على المستأجر'), { type: 'table', columns: cols('المبلغ'), rows: due },
    h('التأمين'), { type: 'table', columns: cols('المبلغ'), rows: dep },
    ...(vs.length ? [h('السندات'), { type: 'table', columns: [{ key: 'n', label: 'رقم السند' }, { key: 'k', label: 'النوع' }, { key: 'c', label: 'البند' }, { key: 'a', label: 'المبلغ (' + CUR + ')' }, { key: 'm', label: 'الطريقة' }], rows: vs.map(v => ({ n: '⟦' + v.id + '⟧', k: v.kind === 'in' ? 'قبض' : 'صرف', c: v.cat, a: money(v.amount), m: v.by || d.method || M1() })) }] : []),
    p(P.refund > EPS ? 'يُعاد للطرف الثاني مبلغ ' + kdc(P.refund) + ' (' + tafq(P.refund) + ').' : P.remain > EPS ? 'يبقى على الطرف الثاني مبلغ ' + kdc(P.remain) + ' (' + tafq(P.remain) + ')، ولا يشمله هذا الإبراء حتى يُسدَّد.' : 'لا يبقى لأي من الطرفين مبلغ لدى الآخر.'),
    p('وفيما عدا ما ذُكر أعلاه، يبرئ كل طرف ذمة الطرف الآخر من أي حق أو مطالبة ناشئة عن عقد الإيجار المذكور.'), ...(d.note ? [p('ملاحظات: ' + d.note)] : []), p('حُرر من نسختين، بيد كل طرف نسخة.')];
}
let finBusy = false;
const finErr = e => (e && /[؀-ۿ]/.test(e.message || '') ? e.message : 'تعذّر التنفيذ. تأكد من الاتصال ثم حاول مرة أخرى');
async function finRpc(fn, args) {
  await syDrain(); if (syDiff().length) throw new Error('انتظر حتى يكتمل حفظ التعديلات، ثم أعد المحاولة');
  const { error } = await SB.rpc(fn, { p_org: SY.org, ...args }); if (error) throw error;
  await syPull(false, true).catch(() => {});
}
function finApprove(id) {
  const l = S.leases[id]; if (!l || l.fin || !finCan(l)) return;
  if (!isMgr()) { toast('اعتماد المخالصة للمدير وحده', 'err'); return; }
  if (!CLOUD || !SY.on || SY.ro) { toast('الاعتماد يحتاج اتصالاً بقاعدة البيانات', 'err'); return; }
  const C0 = finCalc(l), { d, dmg, rows, p: P, util } = C0;
  if (dmg.some(x => !x.file || !x.file.path)) { toast('أضف صورة لكل تلفية قبل الاعتماد', 'err'); return; }
  if (util > EPS && !d.utilRef) { toast('اكتب مرجع فاتورة الخدمات قبل الاعتماد', 'err'); return; }
  confirmOp({ op: 'evict', title: 'اعتماد المخالصة النهائية', amount: P.refund > EPS ? P.refund : P.remain, rows: [['المستأجر', ten(l.tenantId)?.name], ['العقار / الوحدة', unitLabel(unit(l.unitId))], ['النتيجة', finResult(P.refund, P.remain)[1]], ['المخصوم من التأمين', kdc(P.applied)], ['عدد السندات', String(P.vouchers.length)], ...(C0.ntcAmt > EPS ? [['شهر عدم الإبلاغ', kdc(C0.ntcAmt)]] : []), ...(l.evicted.date > today() ? [['تاريخ الإخلاء قادم', dmy(l.evicted.date) + '. الاعتماد الآن يعني أن التلفيات وقراءات العدادات كما سُجلت الآن، وأي شيء يظهر بعدها يحتاج إلغاء المخالصة وإعادة إصدارها']] : []), ['تنبيه', 'بعد الاعتماد لا تتعدل المخالصة ولا سنداتها. التصحيح بإلغائها وإعادة إصدارها']], okText: 'اعتماد المخالصة',
    onOk: async () => {
      if (finBusy) return; finBusy = true; closeForm(); toast('جارٍ اعتماد المخالصة…', 'info');
      try {
        const vs = P.vouchers.map(v => ({ ...v, id: uid() })), did = uid(), date = today(), files = dmg.map(x => x.file);
        const doc = { id: did, no: docNo(letter('doc'), Object.values(S.docs)), title: 'إقرار المخالصة النهائية', date, code: dCode(did), files, paras: finDocOf(l, C0, vs, date), signs: [{ label: 'الطرف الأول (المؤجر)', name: (prop((unit(l.unitId) || {}).propId) || {}).owner || orgName(), org: true }, { label: 'الطرف الثاني (المستأجر)', name: ten(l.tenantId)?.name || '' }] };
        await finRpc('settle_lease', { p_lease: id, p: { id: uid(), util, utilRef: d.utilRef || '', utilNote: d.utilNote || '', damages: dmg.map(x => ({ id: x.id, desc: x.desc, amount: num(x.amount), file: x.file.id })), method: d.method || M1(), note: d.note || '', refund: P.refund, remain: P.remain, ntc: C0.ntcAmt, nd: C0.nt ? C0.nt.told : '', ntcw: C0.nt && C0.nt.late ? d.ntcw || '' : '', prefix: { in: letter('in'), out: letter('out') }, leases: rows.map(r => ({ id: r.id, bal: r.bal, held: r.held, paid: r.paid })), vouchers: vs, doc } });
        render(); toast('اعتُمدت المخالصة وأُنشئت سنداتها وإقرارها');
      } catch (e) { toast(finErr(e), 'err'); } finally { finBusy = false; }
    } });
}
function finCancel(id) {
  const l = S.leases[id]; if (!l || !l.fin || !isMgr()) return;
  openForm({ title: 'إلغاء المخالصة · ' + (ten(l.tenantId)?.name || ''), saveText: 'متابعة للتأكيد', fields: [{ k: 'reason', label: 'سبب الإلغاء', type: 'textarea', req: 1 }],
    onSave: v => { const why = String(v.reason || '').trim(); if (!why) return bad('reason', 'اكتب سبب الإلغاء');
      confirmOp({ op: 'void', title: 'إلغاء المخالصة المعتمدة', rows: [['المستأجر', ten(l.tenantId)?.name], ['العقار / الوحدة', unitLabel(unit(l.unitId))], ['السبب', why], ['ما يُلغى', 'سندات المخالصة (' + (l.fin.txns || []).length + ') وإقرارها وما أضافته على العقد. تبقى في السجل مشطوبة'], ['بعدها', 'تعود مسودة للتصحيح، وتُعتمد بأرقام سندات جديدة']], okText: 'تأكيد الإلغاء',
        onOk: async () => { if (finBusy) return; finBusy = true; closeForm(); try { await finRpc('settle_cancel', { p_lease: id, p_reason: why }); render(); toast('أُلغيت المخالصة، وعادت مسودة للتصحيح'); } catch (e) { toast(finErr(e), 'err'); } finally { finBusy = false; } } });
      return 'wait'; } });
}
/* ---------- غرامة التأخير (0.83.0): مقفولة وبلا رقم حتى يفتحها المدير من «مواعيد الدفع» ----------
 * print_cfg.fee = { on, k: fix مبلغ | pct نسبة من الدفعة، v }، وتكتبها set_late_fee وحدها (ملف 055) وتسجل كل فتح وإغلاق.
 * لا تُضاف تلقائياً: زر على العقد، مرة لكل دفعة مضى آخر موعد لها. والقاعدة تفحص الشيء نفسه */
const feeCfg = () => { const f = peRaw().fee || {}; return { on: f.on === true && num(f.v) > 0, k: f.k === 'pct' ? 'pct' : 'fix', v: num(f.v) }; };
const feeT = f => f.k === 'pct' ? f.v + '% من الدفعة' : kdc(f.v) + ' لكل دفعة';
const feeOf = (f, a) => f.k === 'pct' ? mny(num(a) * f.v / 100 + 1e-9) : mny(f.v);
// الدفعات المتأخرة غير المسددة (الأقدم يُسدَّد أولاً) وليس عليها غرامة
function feeDues(l) {
  if (!feeCfg().on || isBk(l) || l.fin) return []; let left = lateA(l); if (!(left > EPS)) return []; const has = new Set(rawExtras(l, '9999').filter(x => x.src === 'late').map(x => x.due)), out = [];
  for (const c of charges(l).filter(c => lastDay(l, c.date) < today()).reverse()) { if (!(left > EPS)) break; left -= c.amount; if (!has.has(c.date) && feeOf(feeCfg(), c.amount) > 0) out.unshift(c); }
  return out;
}
const feeBtn = l => feeDues(l).length ? `<button class="btn alt" data-act="feeAdd" data-id="${esc(l.id)}">غرامة تأخير</button>` : '';
function feeAdd(id) {
  const l = S.leases[id], f = feeCfg(), ds = l ? feeDues(l) : []; if (!ds.length) { toast(f.on ? 'لا توجد دفعة متأخرة بلا غرامة' : 'غرامة التأخير مقفولة. يفتحها المدير من الإعدادات', 'info'); return; }
  openForm({ title: 'غرامة تأخير · ' + (ten(l.tenantId)?.name || ''), saveText: 'متابعة للتأكيد', values: { due: ds[0].date }, fields: [{ k: 'due', label: 'الدفعة المتأخرة', type: 'select', full: 1, opts: ds.map(c => ({ v: c.date, t: 'دفعة ' + dmy(c.date) + ' · ' + kdc(c.amount) + ' · آخر موعد ' + dmy(lastDay(l, c.date)) })) }],
    onSave: v => { const c = ds.find(x => x.date === v.due); if (!c) return bad('due', 'اختر الدفعة'); const a = feeOf(f, c.amount), desc = 'غرامة تأخير عن دفعة ' + dmy(c.date);
      confirmOp({ op: 'edit', title: 'إضافة غرامة تأخير', amount: a, rows: [['المستأجر', ten(l.tenantId)?.name], ['العقار / الوحدة', unitLabel(unit(l.unitId))], ['البيان', desc], ['آخر موعد كان', dmy(lastDay(l, c.date))], ['الغرامة المعتمدة', feeT(f)], ['المستحق بعدها', kdc(num(arrears(l) + a))]], okText: 'إضافة الغرامة',
        onOk: () => { closeForm(); const cur = S.leases[id]; save('leases', { ...cur, extras: [...(cur.extras || []), { id: uid(), date: today(), amount: a, desc, src: 'late', due: c.date, ...stamp() }] }); toast('أُضيفت ' + desc + ': ' + kdc(a)); } });
      return 'wait'; } });
}
/* ---- قسم «مواعيد الدفع» في الإعدادات ---- */
let FEEH = null, FEEH_P = 0;
async function loadFeeH() { if (FEEH_P) return; FEEH_P = 1; const org = AU.org.id; try { const { data, error } = await SB.from('audit_log').select('at,action,before,after').eq('org_id', org).in('action', ['late_fee_on', 'late_fee_off', 'late_fee_set']).order('at', { ascending: false }).limit(100); FEEH = { org, list: data || [], err: !!error }; } catch (e) { FEEH = { org, list: [], err: true }; }
  FEEH_P = 0; if (view === 'settings' && sTab === 'due' && !formOpen()) render(); }
const FEE_A = { late_fee_on: ['vac', 'فتح'], late_fee_set: ['info', 'تغيير القيمة'], late_fee_off: ['ink', 'إغلاق'] };
function feeHist() {
  if (!CLOUD || !AU.org) return ''; if (!FEEH || FEEH.org !== AU.org.id) { loadFeeH(); return '<p>جارٍ تحميل السجل…</p>'; } if (FEEH.err) return '<p>تعذّر تحميل السجل. افتح القسم مرة أخرى.</p>';
  const val = x => x && x.on ? feeT({ k: x.k, v: num(x.v) }) : '-';
  return FEEH.list.length ? `<h3 class="fsep">سجل الفتح والإغلاق</h3>${pagedBox(['العملية', 'قبل', 'بعد', 'بواسطة', 'الوقت'], FEEH.list.map(x => `<tr><td>${st(...FEE_A[x.action])}</td><td>${esc(val(x.before))}</td><td>${esc(val(x.after))}</td><td>${esc((x.after || {}).by || '')}</td><td class="n">${esc(whenTxt(x.at))}</td></tr>`), x => x, '', null, 'feeh')}` : '<p class="mute">لم تُفتح من قبل.</p>';
}
function dueSection() {
  const c = dueCfg(), f = feeCfg(), n = L('leases').filter(l => !isBk(l) && (leaseOn(l) || heldOn(l)) && !(l.pay && l.pay.d != null && l.pay.g != null)).length;
  return `<section class="card pad"><div class="bar to-foot"><h2 style="margin:0">مواعيد الدفع</h2><button class="btn" data-act="dueSave">حفظ المواعيد</button></div>
    <div class="let-g due-g"><label class="field"><span class="lt">يوم الاستحقاق${tipL('يوم الاستحقاق')}</span><select id="due_d">${opts(DAY_OPTS, String(c.d))}</select></label>
    <label class="field"><span class="lt">مهلة السماح بالأيام${tipL('مهلة السماح بالأيام')}</span><input id="due_g" type="text" inputmode="numeric" maxlength="2" value="${c.g}"></label>
    <label class="field"><span class="lt">آخر يوم للإبلاغ بالإخلاء (للعقود الجديدة)</span><select id="due_n">${opts(ntcOpts(), String(ntcCfg()))}</select></label></div>
    <p style="margin:8px 0 0">يأخذها كل عقد جديد ويمكن تغييرها فيه. وتسري الآن على ${n} عقداً قائماً لم يُحدَّد له موعد خاص. المبالغ والأرصدة لا تتغير.</p></section>
  ${isMgr() && !AU.sup ? `<section class="card pad"><h2 style="margin:0">غرامة التأخير ${f.on ? st('vac', 'مفتوحة: ' + feeT(f)) : st('ink', 'مقفولة')}</h2>
    <p style="margin:6px 0">لا تُفتح إلا بعد رأي محامٍ. وبعد فتحها لا تُضاف تلقائياً: يضيفها الموظف بزر على العقد، مرة واحدة لكل دفعة متأخرة، ويمكن إلغاؤها. وكل فتح وإغلاق يُسجَّل باسم من فعله.</p>
    <div class="let-g due-g"><label class="field">النوع<select id="fee_k">${opts([{ v: 'fix', t: 'مبلغ ثابت' }, { v: 'pct', t: 'نسبة من الدفعة %' }], f.on ? f.k : 'fix')}</select></label><label class="field">القيمة<input id="fee_v" type="text" inputmode="decimal" maxlength="10" value="${f.on ? f.v : ''}"></label></div>
    <div class="acts" style="margin-top:10px"><button class="btn${f.on ? ' alt' : ''}" data-act="feeOn">${f.on ? 'حفظ القيمة' : 'فتح الغرامة'}</button>${f.on ? '<button class="btn no" data-act="feeOff">إغلاق الغرامة</button>' : ''}</div><br>${feeHist()}</section>` : ''}`;
}
function dueSave() {
  if (SY.ro) { toast('للمشاهدة فقط'); return; } const g = DUE.int(digitsOf(($('#due_g') || {}).value).trim() || '0', DUE.MAXG); if (g == null) return need('#due_g', 'المهلة رقم صحيح من 0 إلى ' + DUE.MAXG + ' يوماً');
  const o = dueCfg(), n = { d: +$('#due_d').value, g }, nt = +($('#due_n') || {}).value || 0, ot = ntcCfg(); if (o.d === n.d && o.g === n.g && nt === ot) { toast('لم يتغير شيء', 'info'); return; }
  const ls = L('leases').filter(l => !isBk(l) && !lMoved(l) && arrears(l) > EPS), cnt = cfg => ls.filter(l => num(DUE.late(arrears(l), charges(l), DUE.pay(l.pay, cfg), today())) > EPS).length;
  confirmOp({ op: 'edit', title: 'تغيير مواعيد الدفع', rows: [['قبل', payTxt(o)], ['بعد', payTxt(n)], ['العقود المتأخرة الآن', String(cnt(o))], ['العقود المتأخرة بعد الحفظ', String(cnt(n))], ['المبالغ والأرصدة', 'لا تتغير'], ['العقود التي لها موعد خاص', 'لا تتغير'], ...(nt !== ot ? [['يوم الإبلاغ بالإخلاء للعقود الجديدة', nt ? 'يوم ' + nt : 'لا يُشترط']] : [])], okText: 'حفظ المواعيد',
    onOk: async () => { try { await officePut({ pr: { ...peRaw(), due: n, ntc: nt } }); } catch (e) { toast('تعذّر الحفظ: ' + e.message, 'err'); return; } C = null; toast('تم حفظ مواعيد الدفع: ' + payTxt(n)); render(); } });
}
async function feePut(on, k, v) {
  if (!CLOUD) { await officePut({ pr: { ...peRaw(), fee: on ? { on, k, v } : { on: false } } }); return; }
  const { data, error } = await SB.rpc('set_late_fee', { p_org: AU.org.id, p_on: on, p_kind: on ? k : null, p_val: on ? v : null });
  if (error) throw new Error(/function|schema/.test(error.message) ? 'القاعدة تحتاج تحديثاً (ملف 055)' : error.message);
  const put = o => { if (o) o.print_cfg = { ...(o.print_cfg || {}), fee: data }; }; put(AU.org); const x = AU.orgs.find(o => o.id === AU.org.id); if (x !== AU.org) put(x); FEEH = null;
}
function feeSet(on) {
  if (!isMgr() || AU.sup) { toast('غرامة التأخير لمدير المنشأة فقط'); return; } if (SY.ro) { toast('للمشاهدة فقط'); return; } const f = feeCfg();
  const go2 = (k, v, msg) => async () => { try { await feePut(on, k, v); } catch (e) { toast('تعذّر الحفظ: ' + e.message, 'err'); return; } toast(msg); render(); };
  if (!on) return confirmOp({ op: 'edit', title: 'إغلاق غرامة التأخير', rows: [['الغرامة الآن', feeT(f)], ['الغرامات المضافة من قبل', 'تبقى حتى يلغيها المدير'], ['سجل التدقيق', 'يُكتب الإغلاق باسمك']], okText: 'إغلاق الغرامة', onOk: go2('', 0, 'أُغلقت غرامة التأخير') });
  const k = $('#fee_k').value, v = +decOf($('#fee_v').value); if (!(v > 0) || (k === 'pct' && v > 100) || v > 1e9 || num(v) !== v) return need('#fee_v', k === 'pct' ? 'اكتب نسبة من 0.001 إلى 100' : 'اكتب قيمة الغرامة');
  if (f.on && f.k === k && f.v === v) { toast('لم يتغير شيء', 'info'); return; }
  confirmOp({ op: 'edit', title: f.on ? 'تغيير غرامة التأخير' : 'فتح غرامة التأخير', rows: [['قبل', f.on ? feeT(f) : 'مقفولة'], ['بعد', feeT({ k, v })], ['تنبيه', 'تأكد من رأي المحامي قبل فتحها'], ['الإضافة', 'بزر على العقد، ولا شيء يُضاف تلقائياً'], ['سجل التدقيق', 'يُكتب باسمك']], okText: f.on ? 'حفظ القيمة' : 'فتح الغرامة', onOk: go2(k, v, 'غرامة التأخير: ' + feeT({ k, v })) });
}
/* رفع مستند موقّع (بند 31): يُقرأ رمز QR من الصورة فيُعرف المستند، وإن تعذّر اختاره المستخدم من المنتظرة */
async function qrDoc(files) {
  if (!window.BarcodeDetector) return null;
  const det = new window.BarcodeDetector({ formats: ['qr_code'] }), ls = allDocs();
  for (const f of files) {
    if (!/^image\//.test(f.type)) continue;
    try {
      const img = await createImageBitmap(f), found = await det.detect(img);
      for (const q of found) { const d = ls.find(x => x.code && String(q.rawValue).includes(x.code)); if (d) return d; }
    } catch (e) { /* صورة لا تُقرأ: يختار المستخدم */ }
  }
  return null;
}
async function sigUpload(files) {
  if (!files.length) return;
  const d = await qrDoc(files);
  const attach = id => { go('d-' + id); docAddFiles(id, files); };
  if (d) { if (d.signed || d.status === 'cancelled') { toast('المستند ' + d.no + ' مقفل أو ملغي', 'err'); go('d-' + d.id); return; } toast('تعرّف النظام على المستند ' + d.no); attach(d.id); return; }
  const wait = docVisible(allDocs()).filter(x => !x.signed && !x.hidden && x.status !== 'cancelled' && (x.printedN || !x.src)).sort((a, b) => String(b.printedAt).localeCompare(String(a.printedAt))).slice(0, 200);
  if (!wait.length) { toast('لا توجد مستندات بانتظار التوقيع', 'info'); return; }
  openForm({ title: 'لأي مستند هذه النسخة؟', values: {}, saveText: 'إرفاق', fields: [{ k: 'id', label: 'المستند', type: 'select', full: 1, req: 1, blank: '- اختر -', opts: wait.map(x => ({ v: x.id, t: [x.title, x.no, docParty(x)].filter(Boolean).join(' · ') })) }],
    onSave: v => { closeForm(); attach(v.id); return 'wait'; } });
}

const localMb = () => (Object.values(S.docs).reduce((a, d) => a + (d.files || []).reduce((b, f) => b + (f.data ? f.data.length : 0), 0), 0) / 1048576).toFixed(1);
/* 18: الأصل من النظام بجانب النسخة المرفوعة */
async function docCompare(id) {
  const v = docGet(id), PE = window.PrintEngine; if (!v || !PE) return;
  const files = v.files.filter(x => !x.off && canFile(v, x)), doc = peDoc(id); if (!doc || !files.length) return;
  openDrawer(`<div class="dh c-ok"><div><big style="font-size:var(--fs-h2)">مقارنة بالأصل</big><b>${esc(v.title + ' ' + (v.no || ''))}</b></div><button class="x" data-act="closeD" aria-label="إغلاق">×</button></div>
  <div class="db"><div class="cmp-g"><section><h3>الأصل من النظام</h3><div class="cmp-sys"><div id="cmpSys"></div></div></section><section><h3>النسخة المرفوعة</h3><div id="cmpUp"></div></section></div></div>`);
  $('#drawer').classList.add('wide');
  const up = $('#cmpUp');
  for (const f of files) {
    const x = await docFile(f), url = x && x.url; if (!up.isConnected) return;
    up.insertAdjacentHTML('beforeend', !x ? '<p>تعذّر فتح الملف. تأكد من الاتصال.</p>' : !x.type ? `<p>${BAD_FILE}</p>` : x.type === 'application/pdf' ? `<p><a class="btn alt" href="${esc(url)}" target="_blank" rel="noopener">فتح ${esc(f.name)}</a></p>` : `<img src="${esc(url)}" alt="${esc(f.name)}">`);
  }
  try {
    await peFiles(); const c = peCfg(), loc = docLoc(id), host = $('#cmpSys'); if (!host) return;
    if (loc && (loc.cur !== LOC.cur || c.org.currency.code !== LOC.cur)) c.org.currency = { code: loc.cur, label: curSym(loc.cur, loc.sy), decimals: CURS[loc.cur][2] };
    const r = await PE.render(host, { org: c.org, prefs: c.prefs, doc, vars: peVars() });
    host.style.zoom = Math.min(1, host.parentElement.clientWidth / (r.widthMm * 96 / 25.4));
    host.style.width = r.widthMm + 'mm';
  } catch (e) { toast('تعذّر عرض الأصل: ' + e.message, 'err'); }
}
/* 14: كل مرفقات عقار أو مستأجر في ملف مضغوط واحد (تخزين بلا ضغط، فالصور والـPDF مضغوطة أصلاً) */
const CRC = Array.from({ length: 256 }, (_, n) => { for (let k = 0; k < 8; k++) n = n & 1 ? 0xEDB88320 ^ (n >>> 1) : n >>> 1; return n >>> 0; });
function zipBlob(list) {
  const enc = new TextEncoder(), parts = [], dir = []; let off = 0;
  const rec = (sig, fields, name) => { const b = new DataView(new ArrayBuffer(fields.reduce((a, f) => a + f[0], 4))); b.setUint32(0, sig, true); let p = 4; for (const [n, v] of fields) { b[n === 2 ? 'setUint16' : 'setUint32'](p, v, true); p += n; } return [new Uint8Array(b.buffer), name].filter(Boolean); };
  for (const f of list) {
    const name = enc.encode(f.name); let c = 0xFFFFFFFF; for (const x of f.data) c = CRC[(c ^ x) & 255] ^ (c >>> 8); c = (c ^ 0xFFFFFFFF) >>> 0;
    const common = [[2, 20], [2, 0x800], [2, 0], [2, 0], [2, 33], [4, c], [4, f.data.length], [4, f.data.length], [2, name.length], [2, 0]];
    const head = rec(0x04034b50, common, name); parts.push(...head, f.data);
    dir.push(...rec(0x02014b50, [[2, 20], ...common, [2, 0], [2, 0], [2, 0], [4, 0], [4, off]], name));
    off += head.reduce((a, x) => a + x.length, 0) + f.data.length;
  }
  const size = dir.reduce((a, x) => a + x.length, 0);
  return new Blob([...parts, ...dir, ...rec(0x06054b50, [[2, 0], [2, 0], [2, list.length], [2, list.length], [4, size], [4, off], [2, 0]])], { type: 'application/zip' });
}
async function docZip({ tenantId, propId }) {
  if (!await exportOk(['docs'], 'مرفقات مضغوطة')) return;
  const docs = docVisible(allDocs()).filter(d => tenantId ? d.tenantId === tenantId : d.propId === propId), out = [], seen = {}; let miss = 0, lock = 0;
  const clean = x => String(x || '').replace(/[\\/:*?"<>|]+/g, ' ').trim();
  toast('جارٍ تجهيز الملف…', 'info');
  for (const d of docs) for (const f of d.files) {
    if (!canFile(d, f)) { lock++; continue; }
    try {
      const res = f.data ? null : await fetch(await signedUrl(f.path)); if (res && !res.ok) throw 0;
      const buf = await (res ? res : fetchData(f.data)).arrayBuffer();
      let name = clean(d.title + ' ' + (d.no || '')) + '/' + (f.off ? 'مستبعد ' : '') + dlName(f.name, sniff(buf));
      if (seen[name]) name = name.replace(/(\.[^.]*)?$/, ' (' + ++seen[name] + ')$1'); else seen[name] = 1;
      out.push({ name, data: new Uint8Array(buf) });
    } catch (e) { miss++; }
  }
  if (!out.length) { toast(lock ? 'المرفقات هنا للمدير ولمن يمنحه «المستندات الموقّعة»' : 'لا توجد مرفقات يمكن تنزيلها', 'err'); return; }
  const who = tenantId ? ten(tenantId)?.name : prop(propId)?.name, a = document.createElement('a');
  a.href = URL.createObjectURL(zipBlob(out)); a.download = clean('مرفقات ' + (who || '') + ' ' + dmy(today())) + '.zip'; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 4000);
  toast('نُزّل ' + out.length + ' ملف' + (miss ? '، وتعذّر ' + miss : '') + (lock ? '. وملفات لا يحق لك فتحها: ' + lock : ''), miss ? 'err' : undefined);
}
/* 10: صور الإيصالات اليدوية القديمة المحفوظة داخل السند تُنقل إلى مخزن الملفات، دفعة صغيرة كل دخول */
let photoBusy = false;
async function photoMigrate() {
  if (photoBusy || !SY.on || SY.ro || !isMgr()) return; photoBusy = true;
  for (const x of Object.values(S.txns).filter(x => !x.photoPath && x.photo && safeImg(x.photo) && !x.demo).slice(0, 10)) {
    try {
      const path = [SY.org, recProp('txns', x) || '_', x.id, uid() + '.jpg'].join('/');
      const { error } = await SB.storage.from('docs').upload(path, fetchData(x.photo), { contentType: 'image/jpeg', upsert: false }); if (error) break;
      save('txns', { ...(S.txns[x.id] || x), photo: undefined, photoPath: path });
    } catch (e) { break; }
  }
  photoBusy = false;
}

/* ---- صفحة المستندات وصفحة المستند ---- */
// سجل الأرشفة القسرية من سجل التدقيق في القاعدة: من أرشف أو استرجع، ومتى، ولماذا. للمدير وحده، ولا يُعدَّل
let FLOG = null, FLOG_P = 0;
const FL_T = { force_archive: ['late', 'أرشفة'], force_restore: ['ok', 'استرجاع'], merge: ['info', 'دمج'], unmerge: ['ok', 'تراجع عن الدمج'], dup_ok: ['vac', 'إنشاء رغم التشابه'] };
async function loadFlog() {
  if (FLOG_P) return; FLOG_P = 1; const org = AU.org.id;
  try { const { data, error } = await SB.from('audit_log').select('at,action,after').eq('org_id', org).in('action', ['force_archive', 'force_restore', 'merge', 'unmerge', 'dup_ok']).order('at', { ascending: false }).limit(300); const mg = new Set((data || []).filter(x => /merge/.test(x.action)).map(x => x.at)); const od = await SB.from('audit_log').select('at,after').eq('org_id', org).eq('action', 'odd_ok').order('at', { ascending: false }).limit(300); const rt = await SB.from('audit_log').select('at,row_key,before,after').eq('org_id', org).eq('action', 'rent_terms').order('at', { ascending: false }).limit(300); FLOG = { org, rent: rt.data || [], odd: od.data || [], list: (data || []).filter(x => !(/^force_/.test(x.action) && mg.has(x.at))), err: !!(error || od.error || rt.error) }; /* أرشفة الدمج واسترجاعه يُكتبان في سطر الدمج نفسه */ } catch (e) { FLOG = { org, rent: [], odd: [], list: [], err: true }; }
  FLOG_P = 0; if (view === 'settings' && sTab === 'arch' && !formOpen()) render();
}
const archN = n => archRows(n || {}).map(r => r[0] + ' ' + ({ 'الوحدات': n.units, 'العقود': n.leases, 'الحجوزات القصيرة': n.books, 'المقبوضات': n.ins, 'المصروفات': n.outs, 'طلبات الصيانة': n.maint })[r[0]]).join('، ');
function flogBox() {
  if (!FLOG || FLOG.org !== AU.org.id) { loadFlog(); return '<p>جارٍ تحميل السجل…</p>'; }
  if (FLOG.err) return '<p>تعذّر تحميل السجل. افتح القسم مرة أخرى.</p>';
  return FLOG.list.length ? pagedBox(['العملية', 'السجل', 'السبب', 'ما ارتبط به', 'بواسطة', 'الوقت'], FLOG.list.map(({ at, action, after: a }) => `<tr><td>${st(...FL_T[action])}</td><td><b>${esc(a.name)}</b></td><td>${esc(a.reason || '')}</td><td>${esc(archN(a.n) + (a.n && a.n.docs ? '، المستندات ' + a.n.docs : '') || '-')}</td><td>${esc(a.by || '')}</td><td class="n">${esc(whenTxt(at))}</td></tr>`), x => x, '', null, 'flog') : '<p>لا توجد عمليات بعد.</p>';
}
// تعديلات الأشهر المجانية والإيجار المتدرج (0.84.0، ملف 056): قبل التعديل وبعده، من سجل التدقيق
function rentBox() {
  if (!FLOG || FLOG.org !== AU.org.id) return '<p>جارٍ تحميل السجل…</p>'; if (FLOG.err) return '<p>تعذّر تحميل السجل. افتح القسم مرة أخرى.</p>';
  const terms = x => [...((x || {}).free || []).map(([from, n]) => esc(freeTxt({ from, n: +n })) + ' مجاناً'), ...((x || {}).steps || []).map(([from, r]) => esc(kdc(r) + ' من ' + dmy(from)))].join('<br>') || 'لا شيء';
  return FLOG.rent.length ? pagedBox(['العقد', 'قبل التعديل', 'بعد التعديل', 'بواسطة', 'الوقت'], FLOG.rent.map(({ at, row_key, before, after }) => { const l = S.leases[row_key] || {}; return `<tr><td><b>${esc((S.tenants[l.tenantId] || {}).name || '')}</b><br>${esc(l.no || '')}</td><td>${terms(before)}</td><td>${terms(after)}</td><td>${esc((after || {}).by || '')}</td><td>${whenTxt(at)}</td></tr>`; }), x => x, '', null, 'rentlog') : '<p>لا توجد تعديلات مسجلة.</p>';
}
// المبالغ التي حُفظت رغم التحذير (0.71.0، ملف 051)
function oddBox() {
  if (!FLOG || FLOG.org !== AU.org.id) return '<p>جارٍ تحميل السجل…</p>'; if (FLOG.err) return '<p>تعذّر تحميل السجل. افتح القسم مرة أخرى.</p>';
  return FLOG.odd.length ? pagedBox(['المبلغ', 'الخانة', 'السجل', 'المعتاد وقتها', 'بواسطة', 'الوقت'], FLOG.odd.map(({ at, after: a }) => `<tr><td class="n">${st('vac', kdc(a.a))}</td><td>${esc(a.t || '')}</td><td><b>${esc(a.name || '')}</b>${a.n > 1 ? '<br><small>' + num(a.n) + ' وحدة</small>' : ''}</td><td>${esc(a.u || '')}</td><td>${esc(a.by || '')}</td><td class="n">${esc(whenTxt(at))}</td></tr>`), x => x, '', null, 'oddlog') : '<p>لم يُحفظ مبلغ رغم التحذير بعد.</p>';
}
const ARCH_S = { props: 'props', units: 'props', tenants: 'people' };
function archSection() {
  const ls = Object.keys(ARCH_C).filter(c => can(ARCH_S[c] + '.void')).flatMap(c => Object.values(S[c]).filter(o => o.void).map(o => ({ c, o })))
    // وحدات العقار المؤرشف تُسترجع معه فلا تُعرض وحدها، وكذلك ما أُرشف قسراً مع غيره
    .filter(x => !(x.c === 'units' && (S.props[x.o.propId] || {}).void) && !(inArch(x.o) && x.o.void.root !== x.c + ':' + x.o.id)).sort((a, b) => String(b.o.void.at).localeCompare(String(a.o.void.at)));
  const cnt = {}; ['units', 'leases', 'txns', 'maint'].forEach(c => Object.values(S[c]).forEach(o => { if (inArch(o)) { const n = cnt[o.void.root] = cnt[o.void.root] || {}, k = c === 'txns' ? o.kind === 'in' ? 'ins' : 'outs' : c === 'leases' && o.bk ? 'books' : c; n[k] = (n[k] || 0) + 1; } }));
  const row = ({ c, o }) => { const f = inArch(o), n = cnt[c + ':' + o.id], mg = o.void.into;
    return `<tr><td>${ARCH_C[c]}</td><td><b>${esc(c === 'units' ? unitLabel(o) : o.name)}</b></td><td>${esc(o.void.reason)}</td><td>${mg ? st('info', 'دمج') : f ? st('late', 'قسرية') + (n ? '<br><small>' + esc(archN(n)) + '</small>' : '') : 'عادية'}</td><td>${esc(o.void.by)}</td><td class="n">${esc(whenTxt(o.void.at))}</td><td>${(f || mg) && !canForce() ? 'يسترجعه المدير' : mg ? `<button type="button" class="btn sm alt" data-act="unarch" data-c="${c}" data-id="${esc(o.id)}">تراجع عن الدمج</button>` : `<button type="button" class="btn sm alt" data-act="unarch" data-c="${c}" data-id="${esc(o.id)}">استرجاع</button>`}</td></tr>`; };
  return `<section class="card pad"><div class="bar"><h2>المؤرشفات</h2></div><p class="mute">لا يُحذف شيء نهائياً. ما أُرشف يختفي من القوائم ويُسترجع من هنا. والأرشفة القسرية تأخذ معها العقود والسندات المرتبطة وترجعها كلها عند الاسترجاع. والمدموج في غيره يرجع بـ«تراجع عن الدمج».</p>${ls.length ? pagedBox(['النوع', 'الاسم', 'السبب', 'الأرشفة', 'بواسطة', 'الوقت', ''], ls.map(row), x => x, '', null, 'arch') : '<p>لا توجد سجلات مؤرشفة.</p>'}</section>${canForce() ? `<section class="card pad"><div class="bar"><h2>سجل الأرشفة القسرية والدمج</h2></div><p class="mute">كل أرشفة قسرية ودمج وتراجع، وكل سجل أُنشئ رغم التشابه: من ومتى ولماذا. يبقى السجل ولا يُعدَّل.</p>${flogBox()}</section><section class="card pad"><div class="bar"><h2>سجل المبالغ المؤكدة رغم التحذير</h2></div><p class="mute">كل مبلغ بعيد عن المعتاد اختار صاحبه «الحفظ كما هو»: من حفظه، وكم، وكم كان المعتاد. يبقى السجل ولا يُعدَّل.</p>${oddBox()}</section><section class="card pad"><div class="bar"><h2>سجل الأشهر المجانية والإيجار المتدرج</h2></div><p class="mute">كل إضافة أو تعديل على عقد: قبله وبعده ومن ومتى. يبقى السجل ولا يُعدَّل.</p>${rentBox()}</section>` : ''}`;
}
function unarchive(c, id) {
  const o = S[c] && S[c][id]; if (!o || !o.void || !can(ARCH_S[c] + '.void')) return;
  if (o.void.into) { mergeBack(c, id); return; }
  if (inArch(o)) { archBack(c, id); return; }
  if (c === 'units' && L('units').some(u => u.propId === o.propId && (u.bld || '') === (o.bld || '') && String(u.no) === String(o.no))) { toast('لا يمكن الاسترجاع: توجد وحدة نشطة بالرقم نفسه (' + o.no + '). غيّر رقمها أولاً ثم استرجع', 'err'); return; }
  // ما أُرشف معه في العملية نفسها. الخادم يختم وقت كل دفعة (150 سجلاً)، فقد تفصل بينها ثوانٍ
  const bk = ({ void: _v, ...x }) => x, same = x => x.void && x.void.arch && !x.void.root && (x.void.byId || '') === (o.void.byId || '') && Math.abs(new Date(x.void.at) - new Date(o.void.at)) <= 12e4;
  if (c === 'props') Object.values(S.units).filter(u => u.propId === id && same(u)).forEach(u => { S.units[u.id] = bk(u); });
  if (c !== 'tenants' && can('maint.void')) Object.values(S.maint).filter(m => (c === 'props' ? m.propId : m.unitId) === id && same(m)).forEach(m => { S.maint[m.id] = bk(m); });
  save(c, bk(o)); toast('تم استرجاع ' + (c === 'maint' || ARCH_C[c] ? svNm(c, o) : withNo((COL1[c] || 'السجل'), o.no || o.title)));
}
function vDocs() {
  const all = allDocs().filter(d => !isGuard() || myProps().some(p => p.id === d.propId));
  const head = '<div class="bar"><div><h1>المستندات</h1></div></div>';
  const n = Object.values(docAlerts(all)).reduce((a, x) => a + x.length, 0);
  // الكمبيوتر: تبويبان للمستندات والتنبيهات. الهاتف: زر «التنبيهات» بجوار «فلترة»
  if (!matchMedia('(max-width:700px)').matches) {
    const tabs = `<div class="tabs pg-tabs" role="tablist">${[['list', 'المستندات'], ['al', 'التنبيهات (' + n + ')']].map(([k, t]) => `<button role="tab" aria-selected="${dTab === k}" class="${dTab === k ? 'on' : ''}" data-act="dTab" data-id="${k}">${t}</button>`).join('')}</div>`;
    return head + tabs + (dTab === 'al' ? docAlertPanel(all) || '<p>لا توجد تنبيهات.</p>' : docsPanel(all, {}));
  }
  return head + docsPanel(all, {}, false, { n, html: docAlertPanel(all) });
}
let docSel = '';
function vDoc() {
  const d = docGet(docSel);
  if (!d || (d.hidden && !can(DV_))) return emptyBox('المستند غير متاح.', '<a class="btn" href="#docs">المستندات</a>');
  const f = factH, edit = canDocEdit(), live = d.status !== 'cancelled' && d.status !== 'superseded', lockedF = !!d.signed;
  const link = id => { const x = docGet(id); return x ? `<a href="#d-${esc(id)}">${esc(x.title + ' ' + (x.no || ''))}</a>` : ''; };
  const facts = f('الحالة', docSt(d)) + f('الرقم', '<bdi>' + esc(d.no || '') + '</bdi>') + f('كود التحقق', '<bdi dir="ltr">' + esc(d.code) + '</bdi>') + f('التاريخ', esc(dmy(d.date) + hjS(d.date)))
    + f('الطرف', d.tenantId && ten(d.tenantId) ? `<a href="#t-${esc(d.tenantId)}">${esc(ten(d.tenantId).name)}</a>` : esc(docParty(d))) + f('العقار / الوحدة', esc(docWhere(d)))
    + f('مرات الطباعة', d.printedN ? String(d.printedN) : '') + f('اعتُمد', d.signed ? esc(d.signed.by) + '<br><bdi style="white-space:nowrap">' + esc(whenTxt(d.signed.at)) + '</bdi>' : '')
    + f('ينتهي في', d.exp ? esc(dmy(d.exp)) : '', d.exp && d.exp < today() ? 'late' : '') + f(d.fa && !d.void ? 'الأرشفة القسرية' : 'الإلغاء', d.void || (d.o && d.o.void) ? esc((d.void || d.o.void).reason + ' · ' + (d.void || d.o.void).by + ' · ' + whenTxt((d.void || d.o.void).at)) : '', 'late')
    + f('الأرشفة', d.arch ? esc(d.arch.reason + ' · ' + d.arch.by + ' · ' + whenTxt(d.arch.at)) : '') + f('النسخة الأحدث', d.next ? link(d.next) : '') + f('النسخة السابقة', d.prev ? link(d.prev) : '') + f('ملحق لـ', d.parent ? link(d.parent) : '') + f('ملاحظات', d.note ? esc(d.note) : '');
  // بيانات السند نفسه في أعلى صفحة مستنده (المبلغ والبند والبيان وعلى من)
  const tx = d.src === 't' ? d.o : null, mn = tx && tx.kind === 'out' ? L('maint').find(q => q.txnId === tx.id) : null;
  // اسم من تحمّل التكلفة: من المستحق المضاف على العقد عند الاعتماد، وإلا عقد الوحدة
  const mLs = mn ? L('leases').filter(l => (l.extras || []).some(e => e.maintId === mn.id && !e.void)) : [], mL = mLs.length ? mLs : mn && mn.unitId && maintWho(mn) === 'tenant' && costLease(mn.unitId) ? [costLease(mn.unitId)] : [];
  const payer = [...new Set(mL.map(l => ten(l.tenantId)?.name).filter(Boolean))].join('، ');
  const money = !tx ? '' : f('المبلغ', '<b style="font-size:var(--fs-h2)">' + kdc(tx.amount) + '</b>') + f('البند', esc(tx.cat || '')) + f('البيان', esc(tx.note || (mn && mn.title) || ''))
    + f('على من', !mn ? '' : mn.charge && mn.charge.ok ? esc(payer || 'المستأجر') + ' · مستأجر (اعتُمد ' + kdc(mn.charge.amount) + ')' : maintWho(mn) === 'tenant' ? esc(payer || 'المستأجر') + ' · مستأجر (بانتظار الاعتماد)' : 'المالك') + f('طريقة الدفع', esc(tx.method || '')) + f('رقم مرجعي / شيك', tx.ref ? esc(tx.ref) : '');
  const adds = Object.values(S.docs).filter(x => x.parent === d.id).map(x => docGet(x.id));
  const files = d.files.map(x => `<div class="dfile${x.off ? ' off' : ''}"><button type="button" class="dthumb" data-act="docView" data-id="${esc(d.id)}" data-f="${esc(x.id)}" title="${canFile(d, x) ? 'عرض' : 'للمدير ولمن يمنحه «المستندات الموقّعة»'}">${!canFile(d, x) ? `<b>${ICON.lock || 'مقفل'}</b>` : x.type === 'application/pdf' ? '<b>PDF</b>' : `<img alt="${esc(x.name)}" data-thumb="${esc(d.id + '|' + x.id)}">`}</button><span><b>${esc(x.name)}</b><small>${esc([x.by, x.at ? whenTxt(x.at) : '', x.size ? Math.round(x.size / 1024) + ' ك.ب' : ''].filter(Boolean).join(' · '))}</small>${x.off ? st('info', 'استُبعد') : ''}</span>${edit && live && !lockedF && !x.legacy && !x.off ? `<button type="button" class="btn sm alt" data-act="docOff" data-id="${esc(d.id)}" data-f="${esc(x.id)}">استبعاد</button>` : ''}</div>`).join('');
  const active = d.files.filter(x => !x.off).length;
  const up = canDocOn(d) && live && !lockedF ? `<div class="acts"><label class="btn" for="docCam">تصوير بالكاميرا</label><input id="docCam" type="file" accept="image/*" capture="environment" hidden data-id="${esc(d.id)}"><label class="btn alt" for="docPick">اختيار صور أو PDF</label><input id="docPick" type="file" accept="image/*,application/pdf" multiple hidden data-id="${esc(d.id)}">${active ? `<button type="button" class="btn gold" data-act="docSign" data-id="${esc(d.id)}">اعتماد النسخة الموقّعة</button>` : ''}</div>` : lockedF ? `<p class="mute" style="margin:0">${st('ok', 'مقفل')} لا يُغيَّر الملف بعد الاعتماد. ${d.type === 'contract' || d.type === 'booking' ? 'أي تعديل يكون بنسخة محدّثة أو ملحق.' : ''}</p>` : '';
  const log = [...(d.o ? [{ t: 'إنشاء', by: d.src === 'l' ? (d.o.created || {}).by : d.o.by, at: d.src === 'l' ? (d.o.created || {}).at : d.o.at || d.o.date }] : []), ...(d.log || [])].filter(x => x.at).reverse();
  const printable = (d.src || d.paras) && d.status !== 'superseded' && !(d.src === 't' && d.o && d.o.void);
  // تعديل العقد وتجديده من صفحة مستنده: بنفس أزرار وشروط بطاقة المستأجر (عقد ساري أو لم يبدأ، والعقار غير منقول)
  const ls = d.src === 'l' && live && d.type === 'contract' ? d.o : null, lsOn = ls && !ls.void && !isBk(ls) && !isMv(unit(ls.unitId)?.propId) && (leaseOn(ls) || ls.start > today() && !lMoved(ls));
  const acts = [
    printable && d.files.some(x => !x.off && canFile(d, x)) ? `<button type="button" class="btn alt" data-act="docCmp" data-id="${esc(d.id)}">مقارنة بالأصل</button>` : '',
    tx && !tx.void ? `<button type="button" class="btn alt" data-act="rcpt" data-id="${esc(tx.id)}">عرض السند</button>` : '',
    printable ? `<button type="button" class="btn" data-act="docPrint" data-id="${esc(d.id)}">${d.printedN ? 'إعادة طباعة' : 'طباعة'}</button>` : '',
    printable ? `<button type="button" class="btn alt" data-act="docPdf" data-id="${esc(d.id)}" title="نسخة للإرسال يظهر فيها الختم والتوقيع: اختر «حفظ كملف PDF» في نافذة الطباعة">نسخة PDF</button>` : '',
    lsOn ? `<button type="button" class="btn alt" data-act="editLease" data-id="${esc(ls.id)}">تعديل العقد</button>` : '',
    lsOn && !swNew(ls) ? `<button type="button" class="btn alt" data-act="${heldOn(ls) ? 'renewHeld' : 'renew'}" data-id="${esc(ls.id)}">تجديد</button>` : '',
    edit && live ? `<button type="button" class="btn alt" data-act="docCust" data-id="${esc(d.id)}">مكان الأصل</button>` : '',
    edit && live && !d.src && !lockedF ? `<button type="button" class="btn alt" data-act="docData" data-id="${esc(d.id)}">تعديل البيانات</button>` : '',
    edit && live && d.src && !d.signed ? `<button type="button" class="btn alt" data-act="docData" data-id="${esc(d.id)}">تاريخ الانتهاء</button>` : '',
    can(DV_) && live && d.signed ? `<button type="button" class="btn alt" data-act="docReplace" data-id="${esc(d.id)}">استبدال النسخة الموقّعة</button>` : '',
    can(DV_) && live && d.signed && d.type === 'contract' ? `<button type="button" class="btn alt" data-act="docVer" data-id="${esc(d.id)}">نسخة محدّثة</button>` : '',
    edit && isMgr() && live && d.signed ? `<button type="button" class="btn alt" data-act="docAdd" data-id="${esc(d.id)}">ملحق</button>` : '',
    can(DV_) && !d.arch && d.status !== 'cancelled' ? `<button type="button" class="btn alt" data-act="docArch" data-id="${esc(d.id)}">أرشفة</button>` : '',
    can(DV_) && d.arch ? `<button type="button" class="btn alt" data-act="docUnarch" data-id="${esc(d.id)}">استرجاع من الأرشيف</button>` : '',
    can(DV_) && live && !d.src ? `<button type="button" class="btn no" data-act="docVoid" data-id="${esc(d.id)}">إلغاء المستند</button>` : ''].join('');
  return `<div class="bar"><div><h1>${withNo(d.title, d.no) === d.title + ' ' + (d.no || '') ? esc(d.title) + ' <bdi>' + esc(d.no || '') + '</bdi>' : esc(withNo(d.title, d.no))}</h1><span class="mute">${esc([docParty(d), docWhere(d)].filter(Boolean).join(' · '))}</span></div><div class="acts">${acts}</div></div>
  <div class="doc-g">
    ${money ? `<section class="card pad"><h2>${tx.kind === 'in' ? 'سند القبض' : 'سند الصرف'}</h2><dl class="facts" style="margin:0">${money}</dl></section>` : ''}
    <section class="card pad"><h2>المستند</h2><dl class="facts" style="margin:0">${facts}</dl>${adds.length ? `<h3>الملاحق</h3>${adds.map(x => `<button type="button" class="lrow" data-act="doc" data-id="${esc(x.id)}"><span>${esc(x.title + ' ' + (x.no || ''))}</span>${docSt(x)}</button>`).join('')}` : ''}</section>
    <section class="card pad"><h2>النسخة الموقّعة والمرفقات</h2>${files || '<p class="mute" style="margin:0 0 8px">لم يُرفع ملف بعد.</p>'}${!CLOUD && up ? `<p style="margin:0 0 8px">${st('vac', 'تُحفظ الملفات مصغّرة على هذا الجهاز وحده، والمساحة محدودة (المستعمل ' + localMb() + ' ميجا)')}</p>` : ''}${up}</section>
    <section class="card pad"><h2>مكان النسخة الأصلية</h2><p style="margin:0">${d.cust ? st(d.cust.where === 'lost' ? 'late' : d.cust.where === 'tenant' ? 'vac' : 'ok', custTxt(d.cust)) : st('info', 'لم يُحدَّد')}</p>${d.cust ? `<small class="mute">${esc([d.cust.on && 'بتاريخ ' + dmy(d.cust.on), d.cust.staff && 'سلّمه ' + d.cust.staff, d.cust.note].filter(Boolean).join(' · '))}</small>` : ''}</section>
    <section class="card pad doc-log"><h2>سجل التدقيق</h2>${log.length ? pagedBox(['الحركة', 'التفاصيل', 'المستخدم', 'الوقت'], log.map(x => `<tr><td><b>${esc(x.t)}</b></td><td>${esc(x.n || '')}</td><td>${esc(x.by || '-')}</td><td class="n">${esc(whenTxt(x.at))}</td></tr>`), x => x, '', null, 'doclog') : '<p class="mute">لا حركات بعد.</p>'}</section>
  </div>`;
}
const whenTxt = at => { if (!at) return ''; const x = new Date(at); return isNaN(x) ? String(at) : dmy(ds(x)) + ' ' + pad(x.getHours()) + ':' + pad(x.getMinutes()); };

/* ---- الإجراءات ---- */
function docNew(preset = {}) {
  const p = preset.propId || (preset.unitId && unit(preset.unitId)?.propId) || '';
  openForm({ title: 'مستند جديد', values: { type: p && !preset.unitId ? 'license' : 'id', date: today(), tenantId: preset.tenantId || '', unitId: preset.unitId || '', propId: p }, fields: [
    { k: 'type', label: 'نوع المستند', type: 'select', opts: DUPLOAD.map(k => ({ v: k, t: DTYPES[k] })), req: 1 }, { k: 'title', label: 'العنوان (اختياري)' },
    { k: 'tenantId', label: 'المستأجر', type: 'select', opts: tenOpts(), blank: '- بدون -' }, { k: 'unitId', label: 'الوحدة', type: 'select', opts: L('units').filter(u => !isGuard() || (me().propIds || []).includes(u.propId)).map(u => ({ v: u.id, t: unitLabel(u) })), blank: '- بدون -' },
    { k: 'propId', label: 'العقار', type: 'select', opts: propOpts(), blank: '- بدون -' }, { k: 'date', label: 'تاريخ المستند', type: 'date', req: 1 },
    { k: 'exp', label: 'تاريخ انتهاء الصلاحية (اختياري)', type: 'date' }, { k: 'note', label: 'ملاحظات', type: 'textarea' }],
    onSave: v => {
      if (!v.tenantId && !v.unitId && !v.propId) return bad('tenantId', 'اربط المستند بمستأجر أو وحدة أو عقار');
      const id = uid(), s = stamp(), no = docNo(letter('doc'), Object.values(S.docs));
      save('docs', { id, src: '', ver: 1, ...v, propId: v.unitId ? unit(v.unitId)?.propId || v.propId : v.propId, no, code: dCode(id), files: [], created: s, log: [{ t: 'إنشاء', by: s.by, at: s.at, n: DTYPES[v.type] }] });
      toast('تم إنشاء المستند ' + no + '. ارفع ملفه'); go('d-' + id);
    } });
}
function docData(id) {
  const d = docGet(id); if (!d || d.signed) return;
  openForm({ title: d.src ? 'تاريخ انتهاء الصلاحية' : 'بيانات المستند', values: d, fields: d.src ? [{ k: 'exp', label: 'ينتهي في', type: 'date', full: 1 }] : [{ k: 'title', label: 'العنوان' }, { k: 'date', label: 'تاريخ المستند', type: 'date' }, { k: 'exp', label: 'تاريخ انتهاء الصلاحية', type: 'date' }, { k: 'note', label: 'ملاحظات', type: 'textarea' }],
    onSave: v => { docEdit(id, v, 'تعديل البيانات', v.exp ? 'ينتهي ' + dmy(v.exp) : ''); toast('تم حفظ بيانات ' + withNo(v.title || d.title, d.no)); } });
}
function docCust(id) {
  const d = docGet(id); if (!d) return;
  openForm({ title: 'مكان النسخة الأصلية ' + (d.no || ''), values: { where: 'office', on: today(), to: ten(d.tenantId)?.name || '', staff: me()?.name || '', ...(d.cust || {}) }, fields: [
    { k: 'where', label: 'المكان', type: 'select', opts: Object.entries(WHERE).map(([v, t]) => ({ v, t })), req: 1, full: 1 },
    { k: 'file', label: 'رقم الملف' }, { k: 'drawer', label: 'الدرج' }, { k: 'shelf', label: 'الرف' },
    { k: 'to', label: 'اسم المستلم (عند التسليم)' }, { k: 'staff', label: 'الموظف المسلّم' }, { k: 'on', label: 'التاريخ', type: 'date', req: 1 }, { k: 'note', label: 'ملاحظة / بلاغ داخلي', type: 'textarea' }],
    onSave: v => {
      if (v.where === 'tenant' && !v.to) return bad('to', 'اكتب اسم المستلم');
      if (v.where === 'tenant' && !v.staff) return bad('staff', 'اكتب اسم الموظف المسلّم');
      if (v.where === 'lost' && !v.note) return bad('note', 'اكتب ملاحظة عن الفقد أو التلف');
      const c = { where: v.where, on: v.on, note: v.note, ...(v.where === 'office' ? { file: v.file, drawer: v.drawer, shelf: v.shelf } : v.where === 'tenant' ? { to: v.to, staff: v.staff } : {}) };
      docEdit(id, { cust: c }, v.where === 'lost' ? 'بلاغ فقد أو تلف' : 'مكان الأصل', custTxt(c) + (v.note ? ' · ' + v.note : '')); toast('تم تسجيل مكان أصل ' + withNo(d.title, d.no));
    } });
}
function docSign(id) {
  const d = docGet(id); if (!d || d.signed || !d.files.some(x => !x.off)) return;
  confirmOp({ op: 'edit', title: 'اعتماد النسخة الموقّعة', rows: [['المستند', withNo(d.title, d.no)], ['الملفات', String(d.files.filter(x => !x.off).length)], ['بعد الاعتماد', 'يُقفل: لا تغيير للملف ولا للبيانات ولا حذف']], okText: 'اعتماد وأرشفة',
    onOk: () => { const s = stamp(); docEdit(id, { signed: { by: s.by, at: s.at }, ...(d.o && d.src === 'l' ? { snap: { ...leaseSnap(d), ...(isBk(d.o) ? {} : { clauses: d.clauses || clFill(d.o) }) } } : { loc: LOC, tpl: 2 }) }, 'اعتماد: موقّع ومؤرشف', ''); toast('تم اعتماد النسخة الموقّعة: ' + withNo(d.title, d.no)); } });
}
const leaseSnap = d => ({ no: d.o.no || '', date: d.date, tenantId: d.tenantId, unitId: d.unitId, propId: d.propId, loc: docLoc(d.id) || LOC });
function docVersion(id) {
  const d = docGet(id); if (!d || !d.signed || d.src !== 'l' || !opAct('docVer')) return;
  const nid = 'l-' + d.ref + '-v' + (d.ver + 1);
  confirmOp({ op: 'edit', title: 'نسخة محدّثة من العقد', rows: [['العقد', d.no], ['النتيجة', 'تُصبح هذه النسخة «مستبدَلة» وتبقى محفوظة، وتُفتح نسخة جديدة تُعدَّل وتُطبع وتُوقَّع']], okText: 'إنشاء النسخة',
    onOk: () => { const snap = S.docs[id].snap || leaseSnap(d), s = stamp();
      S.docs[nid] = { id: nid, src: 'l', ref: d.ref, ver: d.ver + 1, type: d.type, prev: id, files: [], redo: 'new', code: dCode(nid), no: d.o.no || '', unitId: d.unitId, propId: d.propId, tenantId: d.tenantId, created: s, ...(d.o.demo ? { demo: 1 } : {}), log: [{ t: 'إنشاء نسخة محدّثة', n: 'بدل ' + d.no, by: s.by, at: s.at }] };
      docEdit(id, { next: nid, snap }, 'استُبدل بنسخة أحدث', '');
      toast('تم إنشاء نسخة جديدة من ' + withNo(d.title, d.no) + '. عدّل العقد ثم اطبعه'); editLease(d.ref); } });
}
// استبدال النسخة الموقّعة (المالك والمدير، بسبب): لا تُمس القديمة، بل تصير «مستبدَلة» وتُرفع البديلة على نسخة جديدة
function docReplace(id) {
  const d = docGet(id); if (!d || !d.signed || d.next || !opAct('docReplace')) return;
  openForm({ title: 'استبدال النسخة الموقّعة ' + (d.no || ''), saveText: 'متابعة', fields: [{ k: 'reason', label: 'سبب الاستبدال', type: 'textarea', req: 1 }],
    onSave: v => {
      if (!v.reason) return bad('reason', 'اكتب السبب');
      const old = S.docs[id], s = stamp(), ver = (old.ver || 1) + 1, nid = d.src ? d.src + '-' + d.ref + '-v' + ver : uid();
      if (S.docs[nid]) return 'النسخة موجودة، حدّث الصفحة';
      const { signed, snap, next, files, log, tpl, cust, arch, ...keep } = old;
      S.docs[nid] = { ...keep, id: nid, ver, prev: id, redo: 'replace', ...((snap || {}).clauses ? { clauses: snap.clauses } : {}), files: [], code: dCode(nid), created: s, log: [{ t: 'نسخة بديلة', n: v.reason, by: s.by, at: s.at }] };
      docEdit(id, { next: nid }, 'استُبدلت النسخة الموقّعة', v.reason);
      closeForm(); toast('تم فتح نسخة بديلة من ' + withNo(d.title, d.no) + '، وبقيت القديمة محفوظة. ارفع البديلة ثم اعتمدها'); go('d-' + nid); return 'wait';
    } });
}
function docAddendum(id) {
  const d = docGet(id); if (!d || !isMgr()) return;
  // العقد الموقّع الساري: الملحق إما نص فقط، أو يفتح بنود العقد لتعديل واحد يُسجَّل فيه
  const can = d.src === 'l' && d.o && !isBk(d.o) && !d.o.void && d.signed && !d.next;
  openForm({ title: 'ملحق على ' + withNo(d.title, d.no), values: { date: today() }, fields: [{ k: 'title', label: 'عنوان الملحق', req: 1 }, { k: 'date', label: 'التاريخ', type: 'date', req: 1 }, ...(can ? [{ k: 'chg', label: 'هل يغيّر بنود العقد في النظام؟', type: 'select', full: 1, opts: [{ v: '', t: 'لا، نص فقط' }, { v: '1', t: 'نعم، أعدّل البنود الآن' }] }] : []), { k: 'note', label: 'ما يغيّره الملحق', type: 'textarea' }],
    onSave: ({ chg, ...v }) => {
      if (chg) { closeForm(); editLease(d.ref, { _add: v }); return 'wait'; }
      const a = addRec(d, v); save('docs', a); toast('تم إنشاء الملحق ' + a.no); go('d-' + a.id);
    } });
}
function docReason(id, kind) {
  const d = docGet(id); if (!d || !can(DV_)) return; const cancel = kind === 'void';
  openForm({ title: (cancel ? 'إلغاء ' : 'أرشفة ') + withNo(d.title, d.no), saveText: cancel ? 'تأكيد الإلغاء' : 'تأكيد الأرشفة', fields: [{ k: 'reason', label: cancel ? 'سبب الإلغاء' : 'سبب الأرشفة', type: 'textarea', req: 1 }],
    onSave: v => { if (!v.reason) return bad('reason', 'اكتب السبب'); const s = stamp(); docEdit(id, { [cancel ? 'void' : 'arch']: { reason: v.reason, by: s.by, at: s.at } }, cancel ? 'إلغاء' : 'أرشفة', v.reason); toast((cancel ? 'تم إلغاء ' : 'تمت أرشفة ') + withNo(d.title, d.no) + '. يبقى محفوظاً'); } });
}
function docOff(id, fid) {
  const d = S.docs[id]; if (!d || d.signed) return; const x = (d.files || []).find(f => f.id === fid); if (!x) return;
  if (!isMgr()) { toast('استبعاد الملف للمالك والمدير فقط', 'err'); return; }
  openForm({ title: 'استبعاد ' + x.name, saveText: 'استبعاد', fields: [{ k: 'reason', label: 'السبب', type: 'textarea', req: 1 }],
    onSave: v => { if (!v.reason) return bad('reason', 'اكتب السبب'); docEdit(id, { files: d.files.map(f => f.id === fid ? { ...f, off: 1 } : f) }, 'استبعاد مرفق', x.name + ' · ' + v.reason); toast('تم استبعاد الملف ' + x.name + '، وبقي محفوظاً'); } });
}
const VIEWS = { docs: vDocs, doc: () => docHtml(docSel, vDoc), tenant: vTenant, admin: vAdmin, clients: vClients, login: vLogin, collect: () => qc.rcpt && S.txns[qc.rcpt] ? docHtml('t-' + qc.rcpt, vCollect) : vCollect(), home: vHome, add: vAdd, prop: vProp, tenants: vTenants, leases: vLeases, money: vMoney, maint: vMaint, statements: vStatements, fin: vFin, leasedoc: () => docHtml(leaseDocId(ldId), vLeaseDoc), bkdoc: () => docHtml(leaseDocId(bkdId), vBkDoc), settings: vSettings, setup: vSetup, imp: vImp, guide: vGuide, security: vSecurity };
// بطاقات الوحدات: إن لم يتسع الدور لكل وحداته بعرض 132 بكسل للبطاقة، تُوزَّع على صفوف متساوية (8 = 4+4، 6 = 3+3)
const UC_MIN = 132, UC_GAP = 8;
function fitCards() {
  fitPick();
  if (matchMedia('(max-width:700px)').matches) return;
  document.querySelectorAll('.ucards').forEach(g => {
    const per = +g.style.getPropertyValue('--per') || 5, max = Math.max(1, Math.floor((g.clientWidth + UC_GAP) / (UC_MIN + UC_GAP)));
    if (max >= per) { g.style.removeProperty('--pc'); return; }
    const rows = Math.ceil(per / max); g.style.setProperty('--pc', Math.ceil(per / rows));
  });
}
if (window.ResizeObserver) new ResizeObserver(() => fitCards()).observe(document.getElementById('main'));
if (document.fonts) document.fonts.ready.then(fitPick);
function render() {
  C = null; locSync();
  if (peHold() || accHold()) return;
  renderBars();
  Object.keys(PGS).forEach(k => delete PGS[k]);
  const y = scrollY; mainLoc = ''; $('#main').innerHTML = vLoad() || (VIEWS[view] || vHome)(); $('#main').dataset.loc = mainLoc; enhanceTables($('#main')); setPageTitle(); fitCards(); tipify($('#main')); fabAsk(); docThumbs(); finThumbs(); peMount(); accMount(); scrollTo(0, y);
  cnPut();
  if (dRe && !$('#drawer').hidden) { const d = $('#drawer'), top = d.scrollTop, more = !!d.querySelector('.dacts.open'); dRe(); d.scrollTop = top; if (more) d.querySelector('.dacts')?.classList.add('open'); }
  if (!$('#tbPanel').hidden && panelK) $('#tbPanel').innerHTML = panelHtml(panelK);
  if (bellAsk && me()) setTimeout(bellOpen, 0);
}
function route() {
  const h = location.hash.slice(1); axCheck();
  dF = ''; dFl = DF0(); dOpen = false; alOpen = false; dTab = 'list';
  if (docPre && h === 'docs') { dF = 'wait'; if (docPre !== 'all') dFl.type = docPre; } docPre = '';
  closePanels(); closeNav();
  if (!me()) { view = 'login'; propSel = null; closeDrawer(); render(); return; }
  if (isSA()) { view = ['admin', 'clients', 'security'].includes(h) ? h : 'admin'; propSel = null; closeDrawer(); render(); scrollTo(0, 0); return; }
  if (isGuard() && h === 'security') { view = 'security'; propSel = null; closeDrawer(); render(); scrollTo(0, 0); return; }
  // الحارس: صفحة مستند عقاراته فقط (لرفع سنده الموقّع)
  if (isGuard() && /^d-[a-z0-9-]+$/.test(h)) { const d = docGet(h.slice(2)); if (d && d.src === 't' && myProps().some(p => p.id === d.propId)) { view = 'doc'; docSel = d.id; propSel = null; closeDrawer(); render(); scrollTo(0, 0); return; } }
  if (isGuard()) { view = 'collect'; propSel = null; if (h !== 'collect') history.replaceState(null, '', '#collect'); closeDrawer(); render(); return; }
  if (isMaint()) { view = ['security', 'guide'].includes(h) ? h : 'maint'; propSel = null; if (h && h !== view) history.replaceState(null, '', '#maint'); closeDrawer(); render(); scrollTo(0, 0); return; }
  if (h === 'collect' && view !== 'collect' && !qc.keep) qc = { ...QC0 }; qc.keep = false;
  if (/^t-[a-z0-9-]+$/.test(h) && ten(h.slice(2))) { view = 'tenant'; tenSel = h.slice(2); propSel = null; }
  else if (/^f-[A-Za-z0-9_-]+$/.test(h) && S.leases[h.slice(2)]) { view = 'fin'; finSel = h.slice(2); propSel = null; }
  else if (/^d-[a-z0-9-]+$/.test(h) && docGet(h.slice(2))) { view = 'doc'; docSel = h.slice(2); propSel = null; }
  else if (/^p-[a-z0-9-]+$/.test(h)) { if (propSel !== h.slice(2)) { pTab = 'floors'; fEdit = false; uFilter = 'all'; flSel = ''; } view = 'prop'; propSel = h.slice(2); }
  else { view = VIEWS[h] && !['prop', 'login', 'admin', 'clients', 'tenant', 'doc', 'fin'].includes(h) ? h : 'home'; propSel = null; }
  // أول دخول للمدير: شاشة الإعداد مرة واحدة، والكتابة على رابطها لغير المدير تفتح الرئيسية
  if (view === 'home' && suDue()) { SU = { ...SU, s: 1, name: null, auto: peOrg() }; view = 'setup'; history.replaceState(null, '', '#setup'); }
  if (!opNav(view) && !(view === 'collect' && qc.rcpt) || (view === 'add' && !canAddProp())) { view = 'home'; history.replaceState(null, '', '#home'); }
  if (view === 'doc' && !opNav('docs')) { view = 'home'; history.replaceState(null, '', '#home'); }
  if (view === 'prop' && !opNav(pTab)) pTab = 'floors';
  if (view === 'setup' && !suCan()) { view = 'home'; history.replaceState(null, '', '#home'); }
  closeDrawer(); render(); scrollTo(0, 0); pgAnim();
}
// حركة فتح الصفحة (0.78.0): 150 مللي ثانية من جهة الزر المضغوط، ومحتوى الصفحة ظاهر من أول لحظة. كانت تكشفها من مستطيل الزر في 450 فتظهر الشاشة فارغة لحظة
function pgAnim() { const m = $('#main'), o = ZM.r; if (!m || !m.animate || !o || !ZM.t || Date.now() - ZM.t > 1500 || zmOff()) return; ZM.t = 0;
  const r = m.getBoundingClientRect(); if (!r.width) return;
  m.animate([{ transform: 'scale(.98)', opacity: .75, transformOrigin: `${o.left + o.width / 2 - r.left}px ${o.top + o.height / 2 - r.top}px` }, { transform: 'none', opacity: 1, transformOrigin: `${o.left + o.width / 2 - r.left}px ${o.top + o.height / 2 - r.top}px` }], { duration: 150, easing: 'ease-out' }); }
addEventListener('hashchange', onHash);
function setBind(path, v) { const ks = path.split('.'); let o = addS; for (let i = 0; i < ks.length - 1; i++) o = o[ks[i]]; o[ks[ks.length - 1]] = v; }
function go(v) { if (location.hash === '#' + v) route(); else location.hash = v; }

document.addEventListener('input', e => {
  const id = e.target.id || '';
  if (id === 'gSearch') { $('#gResults').innerHTML = searchHtml(e.target.value); return; }
  if (id === 'guideQ') { guideQ = e.target.value; const c = e.target.selectionStart; render(); const n = $('#guideQ'); if (n) { n.focus(); n.setSelectionRange(c, c); } return; }
  if (id === 'qcAmt') { const l = S.leases[qc.sel], a = mny(e.target.value.replace(/[٠-٩]/g, x => '٠١٢٣٤٥٦٧٨٩'.indexOf(x)).replace(/[^\d.]/g, '')); partHint(e.target, l && a > 0 ? oddPay(a, l) : ''); }
  if (id === 'qcQ') { qc.q = e.target.value; $('#qcRes').innerHTML = qcResults(); return; }
  if (id.startsWith('add_') && e.target.tagName !== 'SELECT') { const k = id.slice(4); const v = ['floors', 'per', 'mezzN', 'baseN', 'bldN'].includes(k) ? Math.max(0, Math.min(+e.target.max || 80, parseInt(e.target.value, 10) || 0)) : e.target.value; if (setCount(k, v)) { render(); return; } refreshAdd(); }
  const bind = e.target.dataset && e.target.dataset.bind;
  if (bind && /^blds\.\d+\.name$/.test(bind)) { addS.blds[+bind.split('.')[1]].auto = false; }
  if (bind && e.target.tagName === 'INPUT') { setBind(bind, e.target.dataset.amt ? (e.target.value === '' ? '' : String(mny(e.target.value))) : e.target.dataset.txt ? e.target.value : Math.max(0, Math.min(500, parseInt(e.target.value, 10) || 0))); refreshAdd(); }
});
document.addEventListener('change', e => {
  const id = e.target.id, v = e.target.value;
  if (e.target.classList.contains('ph-cc')) { const l = e.target.previousElementSibling; if (l) l.textContent = ccLab(v); const inp = e.target.closest('.ph-row').querySelector('input'); if (inp) { if (inp.placeholder) inp.placeholder = 'X'.repeat((CCS.find(c => c[0] === v) || CCS[0])[3]); inp.focus(); } return; }
  if (id === 'importFile') { importData(e.target.files[0]); return; }
  if (id === 'clF') { clF = v; render(); return; }
  if (id === 'laMode') { laSet(v); return; }
  if (id === 'sigUp') { const f = [...e.target.files]; e.target.value = ''; sigUpload(f); return; }
  if (id === 'docCam' || id === 'docPick') { const d = e.target.dataset.id, f = [...e.target.files]; e.target.value = ''; docAddFiles(d, f); return; }
  if (id === 'impFile' || e.target.classList.contains('impPick')) { impRead(e.target.files[0]); e.target.value = ''; return; }
  if (id === 'rcptPhoto') { const f = e.target.files[0], x = S.txns[e.target.dataset.id]; if (!f || !x) return; const manualNo = ($('#rcptManNo') || {}).value || x.manualNo || '';
    compressImg(f).then(async d => {
      // 0.14.4: مع قاعدة البيانات تُرفع الصورة إلى مخزن الملفات ويُحفظ مسارها فقط، حتى لا تُنزَّل الصور مع كل البيانات
      let pic = { photo: d, photoPath: undefined };
      if (SY.on) { const path = [SY.org, recProp('txns', x) || '_', x.id, uid() + '.jpg'].join('/');
        const { error } = await SB.storage.from('docs').upload(path, fetchData(d), { contentType: 'image/jpeg', upsert: false }); if (error) throw error;
        pic = { photo: undefined, photoPath: path }; }
      save('txns', { ...(S.txns[x.id] || x), ...pic, manualNo, photoAt: stamp() }); toast(withNo('حُفظت صورة الإيصال مع السند', x.no));
    }).catch(() => toast('تعذّر حفظ صورة الإيصال. تأكد من الاتصال ثم أعد التصوير', 'err')); }
  if (id === 'rcptManNo') { const x = S.txns[qc.rcpt]; if (x) { S.txns[x.id] = { ...x, manualNo: v }; persist(); } return; }
  if (id === 'add_gov' && e.target.tagName === 'SELECT') { addS.gov = v; addS.area = ''; render(); return; }
  if (id === 'add_area') { addS.area = v; refreshAdd(); return; }
  if (e.target.dataset.bind && e.target.tagName === 'SELECT') { const bd = e.target.dataset.bind; setBind(bd, v); if (/\.type$/.test(bd)) { const o = getPath(bd.replace(/\.type$/, '')); if (o && o.det) pruneDet(o.det, v); } render(); return; }
  if (e.target.dataset.df && e.target.dataset.df !== 'q') { const k = e.target.dataset.df; dFl[k] = v; if (k === 'prop') { dFl.unit = ''; dFl.tenant = ''; } if (k === 'period' && v !== 'range') { dFl.from = ''; dFl.to = ''; } docRefresh(k); return; }
  if (id === 'qcProp') { qc.prop = v; $('#qcRes').innerHTML = qcResults(); return; }
  if (id === 'calU') { calU = v; render(); return; }
  if (id === 'pSelM') { pSel = v; render(); return; }
  if (id === 'tKind') { tKind = v; render(); return; }
  const map = { fmProp: () => fmProp = v, fmMonth: () => fmMonth = v, fmVoid: () => fmVoid = v, fMs: () => fMs = v, stId: () => stId = v, stFrom: () => stFrom = v, stTo: () => stTo = v, rvProp: () => rvProp = v, txProp: () => txProp = v, txBy: () => txBy = v, txPer: () => { txPer = v; if (v) txSpan(v); }, txFrom: () => { txFrom = v; txPer = ''; }, txTo: () => { txTo = v; txPer = ''; } };
  if (map[id]) { map[id](); render(); const el = document.getElementById(id); if (el) el.focus(); }
});
document.addEventListener('submit', e => { if (e.target.id === 'addForm') { e.preventDefault(); createProp(); } if (e.target.id === 'authForm') { e.preventDefault(); doLogin(); } if (e.target.id === 'subForm') { e.preventDefault(); subSave(e.submitter || e.target.querySelector('button')); } if (e.target.id === 'bootForm') { e.preventDefault(); doBoot(); } if (e.target.id === 'forgotForm') { e.preventDefault(); doForgot(); } if (e.target.id === 'resetForm') { e.preventDefault(); doReset(); } });
$('#drawerBg').addEventListener('click', closeDrawer);
document.addEventListener('keydown', e => {
  if (e.key === 'Escape' && !$('#dlg').open) { if (!$('#drawer').hidden) closeDrawer(); else closePanels(); }
  if (e.key === 'Enter' && e.target.id === 'qcQ') { const r = $('#qcRes .qc-row'); if (r && $('#qcRes').querySelectorAll('.qc-row').length === 1) r.click(); }
  if (e.key === 'Enter' && e.target.id === 'qcAmt') qcPay('part', ($('[data-act=qcPay][data-id=part]') || { dataset: {} }).dataset.ck);
});
$('#navBg').addEventListener('click', closeNav);
$('#nav').addEventListener('click', e => { if (e.target.closest('a')) closeNav(); });
function setTheme(d) { document.documentElement.setAttribute('data-theme', d); try { localStorage.setItem('aqar_theme', d); } catch (x) {} render(); }
document.addEventListener('click', e => {
  if (!e.target.closest('#tbPanel,#searchFloat,#msheet,.tools,.nav-foot,.mtabs,dialog') && (panelK || tbMore || !$('#searchFloat').hidden || !$('#msheet').hidden)) closePanels();
  if (tbMore && e.target.closest('.tb-more-p [data-act]')) { tbMore = false; setTimeout(renderTools, 0); }
  if (e.target.closest('#tbPanel a,#msheet a,#gResults [data-act]')) setTimeout(closePanels, 0);
  const a = e.target.closest('[data-act]'); if (!a || a.closest('#frm')) return;
  if (a.tagName === 'TR' && e.target.closest('button,a,input,select,label')) return;
  const id = a.dataset.id;
  // فتح الإشعار يعلّمه مقروءاً ويغلق القائمة
  if (a.dataset.nk) { ntfMark([a.dataset.nk]); setTimeout(closePanels, 0); }
  const A = {
    doc: () => { closeDrawer(); go('d-' + (/^[lt]-/.test(id) ? lastDoc(id) : id)); }, docF: () => { dF = id; docRefresh(); }, docFClr: () => { dF = ''; dFl = DF0(); docRefresh(); }, docFTog: () => { dOpen = !dOpen; docRefresh(); }, docAlTog: () => { alOpen = !alOpen; docRefresh(); },
    docNew: () => { closeDrawer(); docNew(JSON.parse(a.dataset.preset || '{}')); }, docView: () => docView(id, a.dataset.f), docZoom: () => a.parentElement.classList.toggle('big'), docOff: () => docOff(id, a.dataset.f),
    docSign: () => docSign(id), docCust: () => docCust(id), docData: () => docData(id), docVer: () => docVersion(id), docReplace: () => docReplace(id), docCmp: () => docCompare(id), docZip: () => docZip(JSON.parse(a.dataset.preset || '{}')), docAdd: () => docAddendum(id), docArch: () => docReason(id, 'arch'), docVoid: () => docReason(id, 'void'),
    docUnarch: () => { const d = docGet(id); docEdit(id, { arch: null }, 'استرجاع من الأرشيف', ''); toast('تم استرجاع ' + withNo(d ? d.title : 'المستند', d && d.no)); }, docPrint: () => peDocPrint(id), docPdf: () => peDocPrint(id, 'digital'),
    tnTab: () => { tnTab = id; render(); }, fmK: () => { fmKind = id; render(); }, stKt: () => { stK = id; stId = ''; render(); document.querySelector('.pg-tabs .on')?.scrollIntoView({ inline: 'center', block: 'nearest' }); }, dTab: () => { dTab = id; render(); scrollTo(0, 0); }, udTab: () => { udTab = id; unitDrawer(a.dataset.u); }, mergeRec: () => mergeStart(a.dataset.c, id), dgSet: () => dgSet(), unarch: () => unarchive(a.dataset.c, id),
    theme: () => setTheme(isDark() ? 'light' : 'dark'), setTheme: () => setTheme(id),
    ntfOk: () => { ntfMark([id]); ntfDraw(); }, ntfNo: () => { ntfMark([id], false); ntfDraw(); }, ntfOkAll: () => { ntfMark(null); ntfDraw(); }, ntfX: () => closePanels(),
    ntfTog: () => { try { localStorage.setItem(ntfLs('hide'), ntfHide() ? '0' : '1'); } catch (x) {} ntfDraw(); }, ntfMore: () => { ntfAll.add(id); ntfDraw(); },
    ntfSnd: () => { const v = +AE.prefs().notify; AE.setPref('notify', v ? v - 1 : 3); AE.sound('notify', true); ntfDraw(); if (ACC.h && ACC.h.tab === 'alerts') ACC.h.open('alerts'); },
    panel: () => openPanel(id), more: () => openNav(), navClose: () => closeNav(), back: () => { if (view === 'collect' && qc.sel && qc.list && !qc.rcpt) { qc.sel = ''; render(); scrollTo(0, 0); } else if (history.length > 1) history.back(); else go('home'); },
    tbMore: () => { const o = !tbMore; closePanels(); tbMore = o; renderTools(); },
    tbSearch: () => { const o = $('#searchFloat').hidden; closePanels(); if (o) { $('#searchFloat').hidden = false; $('#gResults').innerHTML = searchHtml($('#gSearch').value); $('#gSearch').focus(); renderTools(); } },
    go: () => { closePanels(); if (id === 'collect') qc = { ...QC0 }; go(id); },
    logout: async () => { if (!await accLeave()) return; if (CLOUD) { cloudLogout(); return; } U.cur = ''; saveUsers(); closePanels(); route(); },
    assistant: () => { closeNav(); openAssistant(); },
    pickOrg: () => pickOrg(id), copyRef: () => { const r = dbRef(), done = () => toast('نُسخ معرّف المشروع: ' + r); if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(r).then(done).catch(done); else done(); }, switchOrg: async () => { if (!await accLeave()) return; closePanels(); U = { list: [], cur: '' }; AU.step = 'orgs'; route(); },
    addMember: () => addMember(), editMember: () => editMember(id), addClient: () => addClient(), editClient: () => editClient(id),
    forgotPw: () => { if (!CLOUD) { toast('اطلب من مالك النظام تغيير كلمة السر'); return; } AU.fEmail = AU.lt === 'email' && $('#a_email') ? $('#a_email').value.trim() : AU.fEmail || ''; AU.step = 'forgot'; AU.err = ''; route(); },
    lgBack: () => { AU.step = 'login'; AU.err = ''; route(); }, lgTab: () => { AU.lt = id; AU.err = ''; route(); const f = $(id === 'email' ? '#a_email' : '#a_phone'); if (f) f.focus(); },
    googleLogin: () => googleLogin(),
    admTab: () => { aTb = id; if (id === 'rec') RM = { l: null }; render(); }, rmSet: () => rmSet(id), egSet: () => egSet(), cnHide: () => cnDrop(), clKpi: () => { clF = id; location.hash = 'clients'; }, saGo: () => { aTb = id; closePanels(); if (view === 'admin') render(); else location.hash = 'admin'; },
    laPush: () => laPush(id === 'on', a), laTest: () => laTest(a), laHow: () => { aTab = 'alerts'; location.hash = '#security'; },
    secMode: () => { const m = id === 'prod' ? 'prod' : 'dev'; confirmOp({ op: 'sec', title: m === 'prod' ? 'تفعيل وضع التشغيل الفعلي' : 'رجوع لوضع التجربة', rows: [['النتيجة', m === 'prod' ? 'يطبق على كل المستخدمين فوراً: قفل أسرع، وخروج تلقائي بعد 30 دقيقة بلا نشاط، وكلمة سر قوية لكل كلمة سر جديدة.' : 'يخفف القفل ويلغي الخروج عند الخمول وشروط قوة كلمة السر لكل المستخدمين.']], okText: 'تأكيد', onOk: () => acctFn('set_mode', { mode: m }).then(() => acctFn('status')).then(x => { setSec(x); render(); toast(m === 'prod' ? 'فُعّل وضع التشغيل الفعلي' : 'رجع النظام لوضع التجربة'); }).catch(e => toast(e.message, 'err')) }); },
    pwEye: () => { const i = document.getElementById(id); if (!i) return; const sh = i.type === 'password'; i.type = sh ? 'text' : 'password'; a.innerHTML = sh ? PW_EYE_OFF : PW_EYE; a.title = sh ? 'إخفاء كلمة السر' : 'إظهار كلمة السر'; a.setAttribute('aria-label', a.title); }, loginAs: () => loginAs(id), addUser: () => editUser(), editUser: () => editUser(id),
    pSel: () => { pSel = id; pMore = false; render(); }, pMore: () => { pMore = !pMore; a.setAttribute('aria-expanded', pMore); fitPick(); }, fClr: () => clearFilters(a),
    saveWork: () => { const v = Math.round(Number(String(($('#workBase') || {}).value || '0').replace(/[^\d.-]/g, '')) || 0); try { localStorage.setItem(LS + '-workbase', String(v)); } catch (x) {} toast('تم الحفظ: ≈ ' + workTotal() + ' ساعة عمل'); render(); },
    qcOpen: () => { closePanels(); qc = { ...QC0, sel: id, keep: true }; if (location.hash === '#collect') render(); else location.hash = 'collect'; },
    qcLift: () => { qc.lift = id; const v = ($('#qcAmt') || {}).value; render(); if (v && $('#qcAmt')) $('#qcAmt').value = v; },
    qcSel: () => { qc = { ...QC0, q: qc.q, prop: qc.prop, method: qc.method, sel: id, list: true }; render(); scrollTo(0, 0); },
    qcM: () => qcSet('n', +id), qcD: () => qcSet('nd', +id), qcX: () => qcSet('nx', +id), qcAll: () => qcSet('n', null), qcOth: () => qcKeep(() => { qc.oth = !qc.oth; }),
    qcOthPay: () => qcOthPay(a.dataset.ck), qcMore: () => { [qc.rcpt, qc.more] = [qc.more, qc.rcpt]; qc.fresh = true; render(); scrollTo(0, 0); }, qcMethod: () => { qc.method = id; const v = ($('#qcAmt') || {}).value; render(); if (v && $('#qcAmt')) $('#qcAmt').value = v; },
    rcptDet: () => { const x = S.txns[id]; if (!x) return; if ((S.docs['t-' + id] || {}).signed) { toast('السند موقّع ومقفل'); return; } save('txns', { ...x, nodet: x.nodet ? 0 : 1 }); },
    qcPay: () => qcPay(id, a.dataset.ck), qcNew: () => { qc = { ...QC0, method: qc.method, prop: qc.prop }; render(); const i = $('#qcQ'); if (i) i.focus(); },
    qcPrint: () => peDocPrint('t-' + id),
    view: () => { VIEW = id; document.documentElement.setAttribute('data-view', id); try { localStorage.setItem('aqar_view', id); } catch (x) {} render(); },
    openProp: () => go('p-' + id), tab: () => { pTab = id; render(); }, stab: () => { sTab = id; if (id === 'issues') ISS = null; LCD = null; render(); scrollTo(0, 0); }, atab: () => { if (ACC.h) { ACC.h.open(id); scrollTo(0, 0); } }, accSave: () => ACC.h && ACC.h.save(), accUndo: () => ACC.h && ACC.h.undo(), uf: () => { uFilter = id; render(); }, lf: () => { lF = id; render(); },
    fEdit: () => { fEdit = !fEdit; render(); }, editFloor: () => editFloor(id, a.dataset.floor), copyFloor: () => copyFloor(id, a.dataset.floor), addFloor: () => addFloor(id),
    bldSel: () => { bldSel[id] = a.dataset.b; flSel = ''; render(); const on = $('.bcard.on'); if (on) on.scrollIntoView({ block: 'nearest', inline: 'nearest' }); }, bldNames: () => bldNames(id), bldAdd: () => bldAdd(id),
    splitUnit: () => splitUnit(id), unsplitUnit: () => unsplitUnit(id), distUtil: () => distUtil(id), voidExtra: () => voidExtra(id), fin: () => { closeDrawer(); go('f-' + id); }, finDmg: () => finDmg(id, a.dataset.k), finUtil: () => finUtil(id), finEnd: () => finEnd(id), evFix: () => evFix(id), finNote: () => finNote(id), finView: () => finView(id, a.dataset.k), finApprove: () => finApprove(id), finCancel: () => finCancel(id), finPrint: () => peDocsPrint([S.leases[id].fin.doc]), finRcpt: () => showReceipt(id), mCharge: () => maintCharge(id), leaseDoc: () => { closeDrawer(); ldId = id; go('leasedoc'); },
    addUnit: () => editUnit(null, id), addUnitFloor: () => editUnit(null, id, a.dataset.floor), editUnit: () => editUnit(id), mergeUnit: () => mergeUnit(id),
    heldAll: () => { lF = 'held'; pSel = ''; go('leases'); }, lateAll: () => { lF = 'late'; pSel = ''; go('leases'); }, endAll: () => { lF = 'soon'; pSel = ''; go('leases'); }, txAll: () => { fmKind = fmProp = fmMonth = fmVoid = ''; go('money'); }, unit: () => unitDrawer(id), dspEdit: () => editDispute(id), dspEnd: () => endDispute(id), dMore: () => { const b = a.closest('.dacts'); if (b) b.classList.toggle('open'); }, closeD: () => closeDrawer(), editProp: () => editProp(id),
    step: () => { const k = id, v = Math.max(0, Math.min(+a.dataset.max || 80, addS[k] + (+a.dataset.d))); if (setCount(k, v)) { render(); return; } const inp = $('#add_' + k); if (inp) inp.value = v; refreshAdd(); },
    numS: () => { addS.num.s = id; render(); }, renum: () => renumberProp(id),
    addType: () => { const old = PTYPES[addS.ptype].unit; addS.ptype = id; const nu = PTYPES[id].unit; [addS.types, ...addS.mezz.map(m => m.types)].forEach(l => l.forEach(t => { if (t.type === old) t.type = nu; })); if (PTYPES[id].ground && !(+addS.ground[0].n)) { addS.ground[0].type = 'محل'; addS.ground[0].n = Math.max(2, addS.per); } if (PTYPES[id].blds && !addS.blds.length) setBlds(3); render(); },
    bldMode: () => { addS.bldMode = id; addS.blds.forEach((b, i) => { if (b.auto) b.name = bldAuto(i, id); }); render(); },
    bldSame: () => { const v = id === '1'; if (v === addS.bldSame) return; if (v) { addS.blds.forEach(b => b.cfg = null); } else { const c = bldCfgNow(); addS.blds.forEach(b => b.cfg = JSON.parse(JSON.stringify(c))); } addS.bldSame = v; render(); },
    bldCur: () => { bldPick(+id); render(); },
    bldCopyAll: () => { const c = bldCfgNow(); addS.blds.forEach(b => b.cfg = JSON.parse(JSON.stringify(c))); toast('نُسخ تصميم ' + bldTitle(addS.blds[addS.bldCur].name) + ' لكل العمارات'); refreshAdd(); },
    addT: () => { const l = getPath(id), last = l[l.length - 1] || {}; l.push({ ...T0(last.type || 'شقة', 1), det: { ...(last.det || {}) } }); render(); },
    delT: () => { const l = getPath(id), i = +a.dataset.i; l.splice(i, 1); detOpen.clear(); render(); },
    detT: () => { if (detOpen.has(id)) detOpen.delete(id); else detOpen.add(id); render(); },
    leaseUnit: () => editLease(null, { unitId: id }), leaseUnitM: () => editLease(null, { unitId: id, per: 'm' }),
    newBk: () => editBooking(null, id ? { unitId: id } : {}), bookTen: () => { closeDrawer(); editBooking(null, { tenantId: id }); }, bk: () => bookingDrawer(id), editBk: () => editBooking(id), bkCancel: () => cancelBooking(id), bkSec: () => bkSecBack(id),
    bkDoc: () => { closeDrawer(); bkdId = id; go('bkdoc'); }, bkPrint: () => peDocPrint(leaseDocId(bkdId)),
    calNav: () => { calM = monthKey(addM(calM + '-01', id === '1' ? -1 : 1)); render(); }, calDay: () => editBooking(null, { unitId: id, start: a.dataset.d }), addLease: () => editLease(), editLease: () => editLease(id),
    renewHeld: () => { const l = S.leases[id]; if (!heldOn(l) || l.moved || l.evicted) return; closeDrawer(); const s = addD(l.end, 1); editLease(null, { _op: 'renew', _old: id, unitId: l.unitId, tenantId: l.tenantId, per: perOf(l), rent: l.rent, deposit: 0, start: s, end: durEnd(s, 12), purpose: l.purpose, ...(l.pay ? { pay: l.pay } : {}), ...(l.costs ? { costs: l.costs } : {}) }); },
    renew: () => { const l = S.leases[id]; const s = l.end ? addD(l.end, 1) : today(); editLease(null, { _op: 'renew', unitId: l.unitId, tenantId: l.tenantId, per: perOf(l), rent: l.rent, deposit: 0, start: s, end: durEnd(s, 12), purpose: l.purpose, ...(l.pay ? { pay: l.pay } : {}), ...(l.costs ? { costs: l.costs } : {}) }); },
    newLease: () => { const l = S.leases[id]; if (!l || !canSwap(l)) return; const t = today(), n = PER[perOf(l)].n; let k = 1; while (addM(l.start, k * n) < t || addM(l.start, k * n) < l.mgFrom) k++; let s = addM(l.start, k * n); if (l.end && s > l.end) s = addD(l.end, 1); closeDrawer();
      editLease(null, { _op: 'swap', _old: id, unitId: l.unitId, tenantId: l.tenantId, per: perOf(l), rent: l.rent, deposit: l.deposit || '', depAt: depAt(l), start: s, end: durEnd(s, 12), purpose: l.purpose, notes: l.notes || '', ...(l.tax ? { tax: { r: l.tax.r, from: s } } : {}), ...(l.pay ? { pay: l.pay } : {}), ...(l.costs ? { costs: l.costs } : {}) }); },
    collect: () => { closeDrawer(); qc = { ...QC0, sel: id, keep: true }; if (location.hash === '#collect') render(); else location.hash = 'collect'; }, evict: () => evictLease(id), editAdj: () => editAdj(id),
    copyTxn: () => { const x = S.txns[id]; if (!x) return; const { kind, cat, amount, method, propId, unitId, payee, note } = x; editTxn(null, { _copy: 1, kind, cat, amount, method, propId, unitId, payee, note }); },
    addIn: () => editTxn(null, { kind: 'in', cat: 'إيجار' }), addOut: () => editTxn(null, { kind: 'out', cat: 'صيانة' }), addOutProp: () => editTxn(null, { kind: 'out', cat: 'صيانة', propId: id }), editTxn: () => editTxn(id),
    addMaint: () => editMaint(null, { propId: id || propSel || '' }), maintUnit: () => editMaint(null, { unitId: id }), editMaint: () => editMaint(id), delMaint: () => delMaint(id),
    addTenant: () => newTenant(), newTenant: () => newTenant(id ? { unitId: id } : {}), editTenant: () => editTenant(id), tenant: () => tenantDrawer(id),
    leaseTen: () => { closeDrawer(); editLease(null, { tenantId: id }); }, rcpt: () => { closeDrawer(); showReceipt(id); },
    stmtUnit: () => { stK = 'unit'; stId = id; go('statements'); }, stmtProp: () => { stK = 'prop'; stId = id; go('statements'); }, stmtTen: () => { stK = 'tenant'; stId = id; go('statements'); },
    installApp: () => installApp(),
    formNew: () => { closeDrawer(); formNew(JSON.parse(a.dataset.preset || '{}')); }, leaseForms: () => { closeDrawer(); formNew({ leaseId: id }); }, pkg: () => pkgDrawer(id), pkgForm: () => pkgForm(id, a.dataset.k), pkgPrint: () => pkgPrint(id), feeAdd: () => feeAdd(id), dueSave: () => dueSave(), feeOn: () => feeSet(true), feeOff: () => feeSet(false), docWait: () => { docPre = id; go('docs'); }, sigSave: () => saveSig(), clSave: () => saveClauses(), clReset: () => confirmOp({ op: 'del', title: 'الرجوع إلى البنود الأصلية', okText: 'البنود الأصلية', rows: [['بنود العقد الحالية', clTpl().length + ' تُحذف وترجع بنود النظام الأصلية (' + CL_DEF.length + ')'], ['العقود الموقّعة', 'لا تتغير']], onOk: () => saveClauses(CL_DEF) }),
    clAdd: () => { const l = $('#clList'), r = l.lastElementChild.cloneNode(true); r.querySelector('textarea').value = ''; l.append(r); r.querySelector('textarea').focus(); },
    clDel: () => { const r = a.closest('.cl-row'); if (document.querySelectorAll('#clList .cl-row').length > 1) r.remove(); },
    letSave: () => saveLetters(), locSave: () => locSave(), ofcSave: () => { const v = (($('#ofcName') || {}).value || '').trim(); if (!v) { need('#ofcName', 'اكتب اسم الشركة'); return; } return saveOffice(namePatch(v), 'تم حفظ اسم الشركة: ' + v); },
    suGo: () => suGo(+id), suNext: () => suNext(a), suSkip: () => suSkip(), suOpen: () => suOpen(), suTo: () => { const [v, t] = id.split(':'); if (t) sTab = t; go(v); }, ofcDel: () => confirmOp({ op: 'del', title: 'حذف شعار الشركة', okText: 'حذف الشعار', rows: [['الشركة', orgName()], ['النتيجة', 'يختفي الشعار من الشريط العلوي ومن كل ما يُطبع. ترفعه من جديد متى شئت']], onOk: () => saveOffice({ logo: '' }, 'تم حذف شعار الشركة') }), peA: () => PES.h && PES.h.action(id),
    impTpl: () => impTemplate(), impSave: () => impSave(), impCancel: () => { IMP = null; sTab = 'props'; go('settings'); }, impGenDl: () => impGenDl(), expProps: () => exportProps(), expProp: () => exportProps(id, 1),
    syRetry: () => { syPull().catch(() => {}); }, supGrant: () => supGrant(), supRevoke: () => supRevoke(id), issScan: () => { toast('جارٍ الفحص…', 'info'); loadIssues(true); }, openClient: () => openClient(id), closeClient: () => closeClient(), preUp: () => preUpload(a), preDl: () => { const d = preData(); if (d) dlJson({ app: 'aqar', version: CFG.version, exported: new Date().toISOString(), data: d }, 'نسخة-المتصفح-' + today() + '.json'); },
    purgeDemo: () => { const n = COLS.reduce((x, c) => x + Object.values(S[c]).filter(o => o.demo).length, 0); confirmOp({ op: 'del', title: 'حذف البيانات التجريبية', okText: 'حذف التجريبية', rows: [['السجلات التجريبية', String(n)], ['العقارات', L('props').filter(o => o.demo).map(o => o.name).slice(0, 4).join('، ') + (L('props').filter(o => o.demo).length > 4 ? '…' : '')], ['بياناتك الحقيقية', 'تبقى كما هي'], ['بعد الحذف', 'لا تُسترجع، ويمكن إضافة بيانات تجريبية جديدة']], onOk: () => { const k = purgeDemo(); toast(k ? 'تم حذف البيانات التجريبية (' + k + ' سجل) وبقيت بياناتك الحقيقية' : 'لا توجد بيانات تجريبية'); go('settings'); } }); },
    mvProp: () => mvProp(id), mgNotice: () => mgNotice(id), mvUndo: () => mvUndo(id), mvXls: () => exportProps(id), xfNew: () => xfNew(id), xfGet: () => xfGet(), xfOk: () => xfAccept(a), xfNo: () => xfReject(), xfCancel: () => xfCancel(id),
    xfCopy: () => { const c = xfCode(((XF[id] || {}).d || {}).code), done = () => toast('نُسخ الرمز: ' + c); if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(c).then(done, () => toast('تعذّر النسخ. الرمز: ' + c, 'info')); else toast('الرمز: ' + c, 'info'); },
    print: () => printPage(), seed: () => seed(), export: () => exportData(),
  };
  if (!opAct(a.dataset.act) || (a.dataset.act === 'go' && !opNav(id))) { toast(OPDENY, 'info'); return; }
  if (mvLocked(a.dataset.act, id)) return;
  const act = a.dataset.act; if (!A[act] || actBusy.has(act)) return; const p = A[act]();
  // أزرار الحفظ في الصفحات: مقفلة حتى يرد الخادم، فالضغط المتكرر لا يرسل مرتين (0.77.0)
  if (ACT_LOCK.includes(act) && p && p.finally) { actBusy.add(act); a.disabled = true; p.finally(() => { actBusy.delete(act); a.disabled = false; }); }
});
const ACT_LOCK = ['letSave', 'locSave', 'ofcSave', 'clSave', 'sigSave', 'suNext'], actBusy = new Set();

/* ---------- النسخ الاحتياطي ---------- */
async function exportData() {
  if (!await exportOk(['props', 'people', 'txns', 'maint', 'docs'], 'نسخة احتياطية')) return;
  dlJson({ app: 'aqar', version: CFG.version, exported: new Date().toISOString(), org: (CLOUD && AU.org && AU.org.id) || '', data: S }, 'نسخة-احتياطية-' + today() + '.json');
}
// D7: الاسترجاع يضيف الناقص فقط ولا يكتب فوق سجل موجود (قد يكون أحدث)، ويرفض ملف منشأة أخرى
function importData(file) {
  if (!file) return; const i = $('#importFile'), ask = (title, rows, onOk) => confirmOp({ op: 'unarch', title, okText: 'متابعة', rows, onOk }), r = new FileReader(); if (i) i.value = '';
  const add = d => { let n = 0; COLS.forEach(c => Object.entries(d[c] || {}).forEach(([k, v]) => { if (!S[c][k]) { S[c][k] = v; n++; } })); C = null; if (n) persist(); toast(n ? 'تمت إضافة ' + cntT(n, 'سجل واحد', 'سجلين', 'سجلات', 'سجلاً') + ' من النسخة الاحتياطية' : 'كل ما في الملف موجود عندك، فلم يتغير شيء'); go('home'); };
  r.onload = () => { let j, d; try { j = JSON.parse(r.result); d = j.data || j; if (!d || typeof d.props !== 'object') throw 0; } catch (e) { toast('تعذّرت قراءة الملف: ليس نسخة احتياطية من النظام', 'err'); return; }
    if (CLOUD && j.org && AU.org && j.org !== AU.org.id) { toast('لا يمكن الاسترجاع: هذا الملف نسخة احتياطية لمنشأة أخرى، ولم يتغير شيء', 'err'); return; }
    // النسخ القديمة لا تحمل رقم المنشأة: إن لم يشترك الملف مع بياناتك في أي عقار يُنبَّه في التأكيد
    const odd = CLOUD && !j.org && Object.keys(S.props).length && !Object.keys(d.props).some(k => S.props[k]);
    ask('استرجاع نسخة احتياطية', [['الملف', file.name], ['تاريخ النسخة', j.exported ? dtTxt(j.exported) : ''], ['تنبيه', odd ? 'لا يوجد أي عقار مشترك بين الملف وبياناتك الحالية، وقد يكون لمنشأة أخرى' : ''], ['ما يُضاف', 'السجلات غير الموجودة عندك فقط'], ['سجلاتك الحالية', 'لا تتغير ولا يُحذف منها شيء']], () => add(d)); };
  r.readAsText(file);
}

// البيانات التجريبية: كل سجل منها يحمل demo، فيُحذف وحده وتبقى البيانات الحقيقية
const demoOk = () => !CLOUD || !!(AU.org && AU.org.demo);
const hasDemo = () => COLS.some(c => Object.values(S[c]).some(o => o.demo));
function purgeDemo() {
  const P = new Set(Object.values(S.props).filter(o => o.demo).map(o => o.id));
  const Un = new Set(Object.values(S.units).filter(o => o.demo || P.has(o.propId)).map(o => o.id));
  const Ls = new Set(Object.values(S.leases).filter(o => o.demo || Un.has(o.unitId)).map(o => o.id));
  const gone = { props: P, units: Un, leases: Ls,
    txns: new Set(Object.values(S.txns).filter(o => o.demo || P.has(o.propId) || Un.has(o.unitId) || Ls.has(o.leaseId)).map(o => o.id)),
    maint: new Set(Object.values(S.maint).filter(o => o.demo || P.has(o.propId) || Un.has(o.unitId)).map(o => o.id)) };
  // المستأجر التجريبي يُحذف ما لم يكن له عقد حقيقي باقٍ
  gone.tenants = new Set(Object.values(S.tenants).filter(o => o.demo && !Object.values(S.leases).some(l => l.tenantId === o.id && !Ls.has(l.id))).map(o => o.id));
  gone.docs = new Set(Object.values(S.docs).filter(o => o.demo).map(o => o.id));
  // غير الموسوم «تجريبي» مما سُجّل على بيانات تجريبية يُؤرشف ولا يُحذف
  let n = 0; Object.entries(gone).forEach(([c, ids]) => ids.forEach(id => { const o = S[c][id]; if (!o) return; if (o.demo || !CLOUD) delete S[c][id]; else if (!o.void) S[c][id] = archived(o, 'مرتبط ببيانات تجريبية'); n++; }));
  if (!CLOUD) { const before = U.list.length; U.list = U.list.filter(u => !(u.role === 'guard' && (u.propIds || []).some(id => P.has(id)))); if (U.list.length !== before) saveUsers(); }
  C = null; persist(); return n;
}
// مستخدمان تجريبيان لاختبار التحصيل السريع: حارس للعمارة ومندوب للعقارين
function seedUsers(P) {
  if (U.list.some(u => u.role === 'guard')) return;
  const cmp = P.find(p => p.ptype === 'cmp');
  U.list.push({ id: uid(), name: 'حارس ' + P[1].name, role: 'guard', phone: '', propIds: [P[1].id] }, ...(cmp ? [{ id: uid(), name: 'حارس ' + cmp.name, role: 'guard', phone: '', propIds: [cmp.id] }] : []), { id: uid(), name: 'مندوب التحصيل', role: 'guard', phone: '', propIds: P.map(p => p.id) });
  saveUsers();
}

/* ---------- بيانات تجريبية: مثال لكل نوع عقار (9 عقارات)، منها برج تجاري 20×8 وعمارة 9×5 بشقة مقسمة ---------- */
// معامل تقريبي ثابت للبيانات التجريبية فقط، لا سعر صرف
const DEMO_X = window.CXF;
// العناوين والهواتف والهويات في الأمثلة كويتية، فتُستبدل بما يناسب دولة المنشأة
function demoLoc(P, T) {
  if (LOC.c === 'KW') return; const G = ctry().gov, gs = Object.keys(G), alt = ['النخيل', 'الياسمين', 'الواحة', 'الربيع', 'الروضة', 'الزهور', 'السلام', 'النور', 'الفردوس', 'المروج', 'البستان', 'الأندلس'];
  P.forEach((p, i) => { const g = gs.length ? gs[Math.floor(i / 4) % gs.length] : '', a = (G[g] || [])[i % Math.max(1, (G[g] || []).length)] || '', nm = p.area && p.name.includes(p.area) ? p.area : p.name === 'عمارة النقرة' ? 'النقرة' : '';
    if (nm) p.name = p.name.replace(nm, a || alt[i % alt.length]);
    Object.assign(p, { gov: g, area: a, block: '', avenue: '' }); });
  T.forEach((t, i) => { t.name = t.name.replace('الفحيحيل', 'النخيل'); if (t.phone) t.phone = demoTel(digitsOf(t.phone).slice(-7)); if (t.civil) t.civil = demoId(i); });
}
function seed() {
  if (!demoOk()) { toast('البيانات التجريبية متاحة للمنشآت التجريبية فقط'); return; }
  if (hasDemo()) { toast('البيانات التجريبية موجودة بالفعل'); return; }
  let r = 7; const rnd = () => (r = (r * 9301 + 49297) % 233280) / 233280;
  const t = today(), m1 = t.slice(0, 8) + '01';
  const P = [{ id: uid(), name: 'برج الشرق التجاري', ptype: 'com', cat: 'تجاري', gov: 'العاصمة', area: 'الشرق', block: '3', street: 'خالد بن الوليد', plot: '12', owner: '[اسم المالك]' },
             { id: uid(), name: 'عمارة السالمية', ptype: 'inv', cat: 'استثماري', gov: 'حولي', area: 'السالمية', block: '5', street: 'عمر بن الخطاب', plot: '112', owner: '[اسم المالك]' }];
  const U = [];
  [[P[0], 20, 8, 'مكتب', 600], [P[1], 9, 5, 'شقة', 260]].forEach(([p, F, N, ty, base]) => { for (let f = 1; f <= F; f++) for (let j = 1; j <= N; j++) U.push({ id: uid(), propId: p.id, no: String(f * 100 + j), type: ty, floor: String(f), rent: base + (f % 5) * 10 + (j % 3) * 15, rooms: ty === 'شقة' ? String(2 + (j % 2)) : '', area: ty === 'شقة' ? 90 + (j % 3) * 20 : 60 + (j % 4) * 15 }); });
  // سرداب مواقف للإيجار ومواقف مشتركة في البرج، ومواقف مخصصة لكل شقة وغرفتا حارس في العمارة
  for (let j = 1; j <= 40; j++) U.push({ id: uid(), propId: P[0].id, no: 'س1-' + p2(j), type: 'موقف', floor: 'B1', pk: 'rent', rent: 25 });
  P[0].sharedParking = [{ loc: 'B2', n: 60 }];
  const flats = U.filter(u => u.propId === P[1].id);
  flats.forEach((f, j) => U.push({ id: uid(), propId: P[1].id, no: 'س1-' + p2(j + 1), type: 'موقف', floor: 'B1', pk: 'assigned', link: f.id }));
  for (let j = 1; j <= 2; j++) U.push({ id: uid(), propId: P[1].id, no: 'ر-' + p2(j), type: 'غرفة حارس', floor: 'R', svc: true });
  // شقة مقسمة: 305 قُسّمت إلى ثلاثة استديوهات خلف باب واحد، والكهرباء والماء عليهم بالتساوي
  const sp = flats.find(u => u.no === '305'); if (sp) { sp.split = { at: m1 }; sp.util = { mode: 'equal', pct: {} }; [['أ', 'شقة', 220], ['ب', 'استديو', 130], ['ج', 'استديو', 130]].forEach(([ch, ty, rt]) => U.push({ id: uid(), propId: P[1].id, no: '305' + ch, type: ty, floor: '3', rent: rt, parentId: sp.id })); }
  P[1].costs = { elec: 'incl', water: 'incl', ac: 'tenant', maint: 'owner', common: 'owner' };
  // شاليهات (0.11.5): كل شاليه وحدة واحدة مهما كانت أدواره، والأدوار تفصيل (levels)، وكلها في صف «الشاليهات»
  P.push({ id: uid(), name: 'شاليهات الخيران', ptype: 'chalet', cat: 'شاليه', gov: 'الأحمدي', area: 'الخيران', block: '2', street: 'البحر', plot: '7', owner: '[اسم المالك]', num: { ...NUM0 } });
  [[1, 2, 950, 'بمسبح'], [2, 2, 950, 'بمسبح'], [3, 2, 900, ''], [4, 2, 900, ''], [5, 1, 600, ''], [6, 1, 600, '']].forEach(([n, lv, rt, ds]) => U.push({ id: uid(), propId: P[2].id, no: String(n), type: 'شاليه', floor: 'C', rent: rt, levels: lv, ...(n < 3 ? { land: LANDS[2 - n] } : {}), ...(n === 1 ? { landTo: addD(today(), 20) } : {}), rooms: lv * 2, baths: lv + 1, ...(lv > 1 ? { pwd: 70, pwe: 120, pwk: 550 } : { pwd: 45, pwe: 80, pwk: 350 }), ...(ds ? { desc: ds } : {}) }));
  // مثال لكل نوع عقار (0.12.0): سكني، سكني تجاري، جواخير، مخازن، ورش حرفية، مجمع بثلاث عمارات
  const addP = o => { P.push({ id: uid(), cat: PTYPES[o.ptype].t, owner: '[اسم المالك]', num: { ...NUM0 }, sharedParking: [], ...o }); return P[P.length - 1]; };
  const uAdd = (p, floor, no, type, rent, x = {}) => { const u = { id: uid(), propId: p.id, no: String(no), type, floor, rent, ...x }; U.push(u); return u; };
  const forceLate = new Set(), forceVac = new Set();
  // 1. بيت سكني: كل دور وحدة، وملحق على السطح شاغر
  const pH = addP({ name: 'بيت مشرف', ptype: 'res', gov: 'حولي', area: 'مشرف', block: '4', street: '12', avenue: '3', plot: '18', costs: { elec: 'tenant', water: 'tenant', ac: 'tenant', maint: 'owner', common: 'owner' }, got: { from: 'مكتب إدارة سابق', date: addM(m1, -2) }, hist: [{ org: 'مكتب إدارة سابق', to: addM(m1, -2) }] });
  uAdd(pH, 'الأرضي', 'أ-01', 'دور', 650, { area: 300, rooms: 4, master: 2, halls: 2, baths: 4, kitchen: 'عادي', maid: 'نعم', ac: 'مركزي', furn: 'غير مفروشة' });
  uAdd(pH, '1', '101', 'دور', 550, { area: 280, rooms: 4, master: 1, halls: 1, baths: 3, kitchen: 'عادي', maid: 'نعم', ac: 'مركزي', furn: 'غير مفروشة' });
  uAdd(pH, '2', '201', 'دور', 550, { area: 280, rooms: 4, master: 1, halls: 1, baths: 3, kitchen: 'عادي', maid: 'نعم', ac: 'مركزي', furn: 'غير مفروشة' });
  forceVac.add(uAdd(pH, 'R', 'ر-01', 'ملحق', 250, { area: 70, rooms: 1, halls: 1, baths: 1, kitchen: 'أمريكي (مفتوح)', ac: 'وحدات (سبليت)', furn: 'غير مفروشة' }).id);
  // 2. سكني تجاري: محلات في الأرضي وشقق فوقها، وأحد المحلات متأخر
  const pX = addP({ name: 'عمارة الفحيحيل', ptype: 'mix', gov: 'الأحمدي', area: 'الفحيحيل', block: '9', street: 'مكة', plot: '41' });
  [['بقالة', 650, 'على الشارع'], ['صالون', 450, 'على الشارع'], ['صيدلية', 700, 'على الشارع'], ['مطعم', 600, 'داخلي']].forEach(([d, rt, loc], j) => { const u = uAdd(pX, 'الأرضي', 'أ-' + p2(j + 1), 'محل', rt, { desc: d, area: 45 + j * 10, front: 5, mezzIn: j === 3 ? 'نعم' : 'لا', wc: 'نعم', ac: 'وحدات (سبليت)', loc }); if (j === 1) forceLate.add(u.id); });
  // محل شاغر لتجربة تحذير المبلغ الغريب (0.71.0): إيجاره المسجل 650، فيُسأل عن 0.002 و65 و6500
  forceVac.add(uAdd(pX, 'الأرضي', 'أ-05', 'محل', 650, { desc: 'مثال تحذير المبلغ', area: 55, front: 5, wc: 'نعم', ac: 'وحدات (سبليت)', loc: 'على الشارع' }).id);
  for (let f = 1; f <= 3; f++) for (let j = 1; j <= 4; j++) uAdd(pX, String(f), f * 100 + j, 'شقة', 230 + (j % 2) * 30, { rooms: 2 + (j % 2), area: 85 + (j % 2) * 20, baths: 2, ac: 'شباك' });
  // 3. جواخير: كل جاخور وحدة بمساحته وسكن عماله
  const pF = addP({ name: 'جواخير كبد', ptype: 'farm', gov: 'الجهراء', area: 'كبد', block: '1', street: 'الجواخير', plot: '33', num: { ...NUM0, s: 'seq', gnd: 'in' } });
  for (let j = 1; j <= 6; j++) uAdd(pF, 'الأرضي', j, 'جاخور', 150 + (j % 3) * 50, { area: 1000 + (j % 3) * 250, rooms: 1 + (j % 2), baths: 1, labor: 'نعم' });
  // 4. مخازن: شركات بعقود سنتين وشيكات
  const pS = addP({ name: 'مخازن الري', ptype: 'ind', gov: 'العاصمة', area: 'الري', block: '2', street: '25', plot: '60', num: { ...NUM0, s: 'seq', gnd: 'in' }, costs: { elec: 'tenant', water: 'tenant', ac: 'tenant', maint: 'tenant', common: 'owner' } });
  for (let j = 1; j <= 8; j++) uAdd(pS, 'الأرضي', j, 'مخزن', 1000 + (j % 4) * 250, { area: 300 + (j % 4) * 70, height: 8, truck: j % 3 ? 'نعم' : 'لا', power: j % 2 ? 'صناعي' : 'عادي', wc: 'نعم' });
  // 5. ورش حرفية
  const pW = addP({ name: 'ورش العارضية الحرفية', ptype: 'craft', gov: 'الفروانية', area: 'العارضية', block: '1', street: '7', plot: '22', num: { ...NUM0, s: 'seq', gnd: 'in' } });
  ['نجارة', 'حدادة', 'تنجيد', 'ميكانيك', 'نجارة', 'ألمنيوم', 'تنجيد', 'كهرباء سيارات'].forEach((d, j) => uAdd(pW, 'الأرضي', j + 1, 'ورشة', 350 + (j % 4) * 50, { desc: d, area: 120 + (j % 3) * 30, height: 6, truck: 'لا', power: j % 2 ? 'صناعي' : 'عادي', wc: 'نعم' }));
  // 6. مجمع بثلاث عمارات A B C، كل عمارة 4 أدوار × 4 شقق، ومواقف مشتركة خارج العقار
  const blds = ['A', 'B', 'C'].map(name => ({ id: uid(), name }));
  const pC = addP({ name: 'مجمع المهبولة السكني', ptype: 'cmp', gov: 'الأحمدي', area: 'المهبولة', block: '2', street: '100', plot: '5', blds, sharedParking: [{ loc: 'P', n: 40 }], costs: { elec: 'incl', water: 'incl', ac: 'incl', maint: 'owner', common: 'owner' } });
  blds.forEach((b, bi) => { for (let f = 1; f <= 4; f++) for (let j = 1; j <= 4; j++) uAdd(pC, String(f), f * 100 + j, 'شقة', 200 + (j % 2) * 40 + bi * 10, { bld: b.id, rooms: 2 + (j % 2), area: 80 + (j % 2) * 25, baths: 2, ac: 'مركزي' }); });
  // 7. عمارة انتهت إدارتها وسُلّمت لإدارة أخرى أول هذا الشهر، وعلى أحد مستأجريها متأخر (0.16.0)
  const pM = addP({ name: 'عمارة النقرة', ptype: 'inv', gov: 'حولي', area: 'حولي', block: '6', street: 'تونس', plot: '27', got: { from: 'مكتب إدارة سابق', date: addM(m1, -18) }, hist: [{ org: 'مكتب إدارة سابق', to: addM(m1, -18) }], moved: { date: m1, to: 'شركة الإدارة الجديدة', reason: 'انتهاء عقد الإدارة', arr: 'old', dep: 'keep', note: 'سُلّمت مفاتيح المدخل وغرفة العدادات', by: 'بيانات تجريبية', at: m1 + 'T09:00:00.000Z' } });
  for (let f = 1; f <= 2; f++) for (let j = 1; j <= 3; j++) { const u = uAdd(pM, String(f), f * 100 + j, 'شقة', 240 + (j % 2) * 20, { rooms: 2, area: 90, baths: 2, ac: 'شباك' }); if (f === 1 && j === 2) forceLate.add(u.id); if (f === 2 && j === 3) forceVac.add(u.id); }
  // بيت مشرف استلمنا إدارته قبل شهرين بعقوده القائمة: عقد مستمر كما هو، وعقد حلّ محله عقد جديد أول هذا الشهر (0.49.0)، وعقد عليه متأخرات سابقة منقولة، والتأمين عند الإدارة السابقة (0.16.0)
  const taken = U.find(u => u.propId === pH.id && u.no === '101'), swU = U.find(u => u.propId === pH.id && u.no === '201');
  // محل بعقد عليه ضريبة: مثال جاهز حتى والضريبة معطلة في الإعدادات (0.48.0)
  const taxU = U.find(u => u.propId === pX.id && u.desc === 'مطعم'), demoR = taxCfg().r || taxSug(LOC.c).r || 5;
  const FN = ['أحمد', 'محمد', 'خالد', 'فهد', 'يوسف', 'سالم', 'عبدالله', 'ناصر', 'مشعل', 'بدر', 'سارة', 'نورة', 'مريم', 'حسين', 'علي'], LN = ['العنزي', 'الشمري', 'المطيري', 'الرشيدي', 'الكندري', 'العجمي', 'الهاجري', 'الدوسري', 'الصباح', 'القحطاني'];
  const CO = ['شركة الريادة', 'مؤسسة النخبة', 'مكتب السلام للمحاماة', 'شركة الأفق', 'مكتب الخليج للاستشارات', 'شركة الإتقان', 'مجموعة البيان', 'شركة المدار', 'مكتب الدقة للمحاسبة', 'شركة الواحة'];
  // أسماء وهمية لمستأجري المحلات والمخازن والورش، والغرض من العقد حسب نوع الوحدة
  const CO2 = { 'محل': ['بقالة الفحيحيل المركزية', 'صالون اللمسة الذهبية', 'صيدلية الشفاء', 'مطعم البيت الشامي'],
    'مخزن': ['شركة الخليج للتخزين', 'شركة النقل السريع', 'مؤسسة الأمانة للتجارة العامة', 'شركة البناء للمواد الإنشائية', 'شركة الوطنية للأغذية', 'مؤسسة الصفوة للأثاث', 'شركة المستقبل للإلكترونيات', 'شركة الساحل للتبريد'],
    'ورشة': ['ورشة النجار الحديث', 'ورشة الحداد الماهر', 'ورشة تنجيد الأناقة', 'كراج الصيانة السريعة', 'ورشة الخشب الذهبي', 'ورشة ألمنيوم الخليج', 'ورشة تنجيد الراحة', 'ورشة كهرباء السيارات الحديثة'] }, coN = {};
  const PURP = { 'محل': 'تجاري', 'مخزن': 'تخزين', 'ورشة': 'حرفي', 'جاخور': 'تربية مواشي', 'دور': 'سكن عائلي', 'ملحق': 'سكن' };
  const T = [], LS2 = [], X = [], M = []; // 0.66.0: الأرقام تكمل بعد آخر رقم موجود من الصيغة نفسها، فلا تتكرر
  const mx = (c, p) => Object.values(S[c]).reduce((a, o) => { const m = new RegExp('^' + p + '-(\\d+)$').exec(o.no || ''); return m ? Math.max(a, +m[1]) : a; }, 0), ln0 = mx('leases', 'ع') + 1, mt0 = +/ (\d+)\//.exec(maintNo())[1];
  let qi = mx('txns', 'ق') + 1, si = mx('txns', 'ص') + 1, demoAdj = 0, demoHeld = 0;
  U.forEach((u, i) => {
    if (u.pk || u.svc || u.split || u.type === 'شاليه') return; // الشاليهات بحجوزات قصيرة بعد هذه الحلقة
    const x = rnd(); if ((x < 0.1 && u !== taken && u !== swU && u !== taxU && !forceLate.has(u.id)) || forceVac.has(u.id)) return; // شاغرة
    if (x < 0.12 && u !== taken && u !== swU && u !== taxU && u.propId !== pM.id) { u.maint = 'نعم'; return; } // صيانة
    const com = ['مكتب', 'محل', 'مخزن', 'ورشة'].includes(u.type), cn = CO2[u.type] && CO2[u.type][(coN[u.type] = (coN[u.type] ?? -1) + 1) % CO2[u.type].length];
    const tt = { id: uid(), name: u === taxU ? 'مطعم البيت الشامي (مثال ضريبة)' : cn ? cn : com ? CO[i % CO.length] + (i >= CO.length ? ' ' + (Math.floor(i / CO.length) + 1) : '') : FN[i % FN.length] + ' ' + LN[(i * 7) % LN.length], kind: com ? 'شركة' : 'فرد', phone: '+965 ' + (50000000 + Math.floor(rnd() * 49999999)), civil: com ? '' : String(280000000000 + Math.floor(rnd() * 99999999)) };
    T.push(tt);
    const back = 3 + Math.floor(rnd() * 18), start = addM(m1, -back), end = rnd() < 0.08 ? addD(addM(t, 1), Math.floor(rnd() * 25)) : addD(addM(start, back >= 12 ? 24 : 12), -1);
    // أنواع الإيجار (0.13.0): نصف المخازن بدفعات ربع سنوية، والصيدلية بإيجار سنوي بخصم 5%
    const per = u.type === 'مخزن' && i % 2 ? 'q' : u.desc === 'صيدلية' ? 'y' : 'm';
    const l = { id: uid(), no: 'ع-' + String(LS2.length + ln0).padStart(4, '0'), unitId: u.id, tenantId: tt.id, start, end, per, rent: num(u.rent * PER[per].n * (per === 'y' ? 0.95 : 1)), deposit: u.rent, purpose: PURP[u.type] || (com ? 'مكتبي' : 'سكن عائلي'), ...(u.parentId ? { costs: { elec: 'tenant', water: 'tenant' } } : {}) };
    if (u === taxU || (com && taxCfg().on)) l.tax = { r: demoR, from: l.start };
    if (u.propId === pH.id) Object.assign(l, { mgFrom: addM(m1, -2), depAt: 'prev', ...(u === taken ? { prevDue: 120, oldNo: 'عقد 7/' + addM(m1, -2).slice(0, 4) } : {}) });
    // الخصم والمبلغ الإضافي (0.59.0): عقد يُحصَّل أقل منه، وعقد أقل من المحصَّل وكهرباؤه على المستأجر
    if (demoAdj < 2 && !com && per === 'm' && u !== swU && u !== taxU && u !== taken && !u.parentId && !forceLate.has(u.id) && u.propId !== pH.id && u.propId !== pM.id) {
      const sign = demoAdj++ ? 1 : -1, a = sign < 0 ? 30 : 20;
      tt.name += sign < 0 ? ' (مثال خصم)' : ' (مثال مبلغ إضافي)';
      l.adj = [{ id: uid(), sign, a, desc: sign < 0 ? 'خصم متفق عليه' : 'بدل كهرباء وماء', from: start, by: 'بيانات تجريبية', at: start + 'T09:00:00.000Z' }];
      if (sign > 0) l.costs = { elec: 'tenant', water: 'tenant' };
    }
    // عقد منتهٍ والمستأجر باقٍ (0.80.0): شهري غير مسدد بعد النهاية، وشهري مسدد لتجربة التجديد، وسنوي يُحسب شهرياً
    const hx = (u.desc === 'صيدلية' && taxU !== u) ? 3 : demoHeld < 2 && !com && per === 'm' && !l.adj && u !== swU && u !== taken && !u.parentId && !forceLate.has(u.id) && u.propId === P[1].id ? ++demoHeld : 0;
    if (hx) { Object.assign(l, { start: addM(m1, -14), end: addD(addM(m1, -2), -1) }); tt.name += hx === 3 ? ' (مثال سنوي منتهٍ)' : hx === 1 ? ' (مثال منتهٍ وباقٍ)' : ' (مثال منتهٍ مسدد)'; }
    LS2.push(l);
    const late = hx ? (hx === 2 ? 0 : 3) : u === swU ? 0 : forceLate.has(u.id) ? 2 : rnd() < 0.09 && per === 'm' ? 1 + Math.floor(rnd() * 2) : 0;
    const ch = charges(l, t).filter(c => u.propId !== pM.id || c.date < pM.moved.date);
    ch.forEach((c, k) => { if (k >= ch.length - late) return; X.push({ id: uid(), no: 'ق-' + String(qi++).padStart(4, '0'), kind: 'in', cat: 'إيجار', amount: c.amount, date: addD(c.date, k % 5), method: u.type === 'مخزن' ? 'شيك' : METH()[k % 4], unitId: u.id, propId: u.propId, leaseId: l.id, tenantId: tt.id }); });
    if (u === swU) { const n = { ...l, id: uid(), no: 'ع-' + String(LS2.length + ln0).padStart(4, '0'), start: m1, end: addD(addM(m1, 12), -1), rent: u.rent + 25, from: l.id }; delete n.mgFrom; LS2.push(n);
      Object.assign(l, { end: addD(m1, -1), moved: { sw: 1, to: n.id, date: m1, end: l.end, by: 'بيانات تجريبية', at: m1 + 'T09:00:00.000Z' } }); const y = X[X.length - 1]; if (y.leaseId === l.id && y.date >= m1) Object.assign(y, { leaseId: n.id, amount: n.rent }); }
    if (u.propId !== pH.id) X.push({ id: uid(), no: 'ق-' + String(qi++).padStart(4, '0'), kind: 'in', cat: 'تأمين', amount: l.deposit, date: l.start, method: 'شيك', bank: 'بنك المثال', ref: '000451', unitId: u.id, propId: u.propId, leaseId: l.id, tenantId: tt.id });
  });
  // يوم الاستحقاق ومهلة السماح (0.83.0): يوم 5 ومهلة 5 أيام، ودفعة في مهلتها الآن، وعقد يبدأ يوم 31. وما مضى آخر موعد له مسدد
  { const dl = LS2.filter(l => { const u = U.find(x => x.id === l.unitId); return u.type === 'شقة' && !u.parentId && !u.split && [P[0].id, P[1].id].includes(u.propId) && l.per === 'm' && !l.adj && !l.moved && !l.from && !l.mgFrom && !l.tax && l.end > addD(t, 40) && !forceLate.has(u.id) && l.start < addM(m1, -2) && !T.find(x => x.id === l.tenantId).name.includes('('); }).slice(-3);
    const re = (l, tag, pay, x = {}, owe = 0) => { Object.assign(l, { pay }, x); T.find(y => y.id === l.tenantId).name += ' (مثال ' + tag + ')'; for (let i = X.length - 1; i >= 0; i--) if (X[i].leaseId === l.id && X[i].cat === 'إيجار') X.splice(i, 1); X.filter(y => y.leaseId === l.id && y.cat === 'تأمين').forEach(y => y.date = l.start);
      const cs = charges(l, t); cs.slice(0, cs.length - owe).filter(c => DUE.last(c.date, pay) < t).forEach(c => X.push({ id: uid(), no: 'ق-' + String(qi++).padStart(4, '0'), kind: 'in', cat: 'إيجار', amount: c.amount, date: DUE.day(c.date, pay.d), method: M1(), unitId: l.unitId, propId: U.find(x => x.id === l.unitId).propId, leaseId: l.id, tenantId: l.tenantId })); };
    if (dl[0]) re(dl[0], 'يوم 5 ومهلة 5', { d: 5, g: 5 }, {}, 1);
    if (dl[1]) re(dl[1], 'مستحق في مهلته', { d: +addD(t, -3).slice(8), g: 5 });
    if (dl[2]) { let s = addD(addM(m1, -3), -1); while (!s.endsWith('-31')) s = addD(s.slice(0, 8) + '01', -1); re(dl[2], 'بداية يوم 31', { d: 0, g: 5 }, { start: s, end: addD(addM(s, 24), -1) }); } }
  // حزمة إخلاء مكتملة على عقد انتهى قبل هذا الشهر (0.83.0). مستنداتها في seedDocs
  { const u = U.find(x => x.type === 'شقة' && !x.pk && !x.split && !x.parentId && !x.maint && !forceVac.has(x.id) && [P[0].id, P[1].id].includes(x.propId) && !LS2.some(l => l.unitId === x.id));
    if (u) { const out = addD(m1, -1), tt = { id: uid(), name: 'راشد المري (مثال حزمة إخلاء)', kind: 'فرد', phone: '+965 55500020', civil: '280010100020' }; T.push(tt);
      const l = { id: uid(), no: 'ع-' + String(LS2.length + ln0).padStart(4, '0'), unitId: u.id, tenantId: tt.id, start: addM(m1, -12), end: out, per: 'm', rent: u.rent, deposit: u.rent, purpose: 'سكن عائلي', pay: { d: 5, g: 5 }, costs: { elec: 'tenant', water: 'tenant' }, evicted: { date: out, note: 'سُلّمت في موعدها', by: 'بيانات تجريبية', at: out + 'T09:00:00.000Z' },
        ho: { in: { date: addM(m1, -12), keys: 3, elec: 12450, water: 830.5 }, out: { date: out, keys: 3, elec: 18920, water: 1012.25 }, util: { date: out, st: 'ok', no: 'ش-000 (مثال)' }, rel: { date: out, bal: 0 } } }; LS2.push(l);
      charges(l, t).forEach(c => X.push({ id: uid(), no: 'ق-' + String(qi++).padStart(4, '0'), kind: 'in', cat: 'إيجار', amount: c.amount, date: addD(c.date, 4), method: M1(), unitId: u.id, propId: u.propId, leaseId: l.id, tenantId: tt.id }));
      X.push({ id: uid(), no: 'ق-' + String(qi++).padStart(4, '0'), kind: 'in', cat: 'تأمين', amount: l.deposit, date: l.start, method: M1(), unitId: u.id, propId: u.propId, leaseId: l.id, tenantId: tt.id }); } }
  // حالات الإيجار الخاصة (0.84.0): أشهر مجانية، إيجار متدرج، وكسر شهر مع تأمين على قسطين ثانيهما متأخر
  { const free = () => U.find(x => x.type === 'شقة' && !x.pk && !x.split && !x.parentId && !x.maint && !forceVac.has(x.id) && [P[0].id, P[1].id].includes(x.propId) && !LS2.some(l => l.unitId === x.id));
    const make = (tag, phone, o, depPaid) => { const u = free(); if (!u) return; const tt = { id: uid(), name: tag, kind: 'فرد', phone, civil: '2800101000' + phone.slice(-2) }; T.push(tt);
      const l = { id: uid(), no: 'ع-' + String(LS2.length + ln0).padStart(4, '0'), unitId: u.id, tenantId: tt.id, per: 'm', rent: u.rent, deposit: u.rent, purpose: 'سكن عائلي', pro: 1, ...o(u.rent) }; LS2.push(l);
      const pay = (cat, amount, date) => X.push({ id: uid(), no: 'ق-' + String(qi++).padStart(4, '0'), kind: 'in', cat, amount, date, method: M1(), unitId: u.id, propId: u.propId, leaseId: l.id, tenantId: tt.id });
      charges(l, t).filter(c => c.amount > 0).forEach(c => pay('إيجار', c.amount, c.date)); pay('تأمين', depPaid ? l.depPlan[0].a : l.deposit, l.start); };
    const s3 = addM(m1, -3);
    make('سالم الدوسري (مثال شهر مجاني)', '+965 55500021', () => ({ start: s3, end: addD(addM(s3, 12), -1), free: [{ id: uid(), from: s3, n: 1 }, { id: uid(), from: addM(s3, 6), n: 1 }] }));
    make('نورة العجمي (مثال إيجار متدرج)', '+965 55500022', r => ({ start: addM(m1, -13), end: addD(addM(m1, 11), -1), steps: [{ id: uid(), from: addM(m1, -1), rent: num(r + 25) }] }));
    const s1 = addD(addM(m1, -2), 14);
    make('خالد الهاجري (مثال كسر شهر وتأمين بقسطين)', '+965 55500023', r => ({ start: s1, end: addD(addM(m1, 12), 9), cal: 1, depPlan: [{ id: uid(), d: s1, a: mny(r / 2) }, { id: uid(), d: addM(s1, 1), a: num(r - mny(r / 2)) }] }), true); }
  // التحصيل السريع (0.89.0): شهران متأخران وتأمين غير محصّل وصيانة على المستأجر
  { const u = U.find(x => !x.pk && !x.split && !x.parentId && !x.maint && x.rent > 0 && !forceVac.has(x.id) && ![P[2].id, pH.id, pM.id].includes(x.propId) && !LS2.some(l => l.unitId === x.id));
    if (u) { const tt = { id: uid(), name: 'مبارك الشمري (مثال تحصيلات أخرى)', kind: 'فرد', phone: '+965 55500024', civil: '280010100024' }; T.push(tt);
      const l = { id: uid(), no: 'ع-' + String(LS2.length + ln0).padStart(4, '0'), unitId: u.id, tenantId: tt.id, per: 'm', start: addM(m1, -4), end: addD(addM(m1, 8), -1), rent: u.rent, deposit: u.rent, purpose: 'سكن عائلي', costs: { elec: 'tenant', water: 'tenant' }, extras: [{ id: uid(), date: m1, amount: 35, desc: 'إصلاح مكيف على المستأجر', src: 'maint', by: 'بيانات تجريبية', at: m1 + 'T09:00:00.000Z' }] }; LS2.push(l);
      charges(l, t).slice(0, -2).forEach(c => X.push({ id: uid(), no: 'ق-' + String(qi++).padStart(4, '0'), kind: 'in', cat: 'إيجار', amount: c.amount, date: c.date, method: M1(), unitId: u.id, propId: u.propId, leaseId: l.id, tenantId: tt.id })); } }
  // عقد ملغي (0.66.0): يبقى في قسم «الملغاة» برقمه، ولا يأخذه عقد غيره
  { const u = U.find(x => forceVac.has(x.id) && x.type === 'ملحق'), tt = T[0]; if (u && tt) LS2.push({ id: uid(), no: 'ع-' + String(LS2.length + ln0).padStart(4, '0'), unitId: u.id, tenantId: tt.id, start: m1, end: addD(addM(m1, 12), -1), per: 'm', rent: u.rent, deposit: u.rent, purpose: 'سكن', void: { reason: 'سُجّل على الوحدة بالخطأ', by: 'بيانات تجريبية', at: m1 + 'T09:00:00.000Z' } }); }
  // تأجير 25 موقفاً لمستأجري المكاتب
  const offL = LS2.filter(l => U.find(u => u.id === l.unitId).propId === P[0].id);
  U.filter(u => u.pk === 'rent').slice(0, 25).forEach((u, i) => { const ol = offL[i]; if (!ol) return; u.link = ol.unitId;
    const l = { id: uid(), no: 'ع-' + String(LS2.length + ln0).padStart(4, '0'), unitId: u.id, tenantId: ol.tenantId, start: ol.start, end: ol.end, rent: 25, deposit: 0, purpose: 'تجاري' }; LS2.push(l);
    charges(l, t).forEach((c, k) => X.push({ id: uid(), no: 'ق-' + String(qi++).padStart(4, '0'), kind: 'in', cat: 'إيجار', amount: 25, date: c.date, method: M1(), unitId: u.id, propId: u.propId, leaseId: l.id, tenantId: l.tenantId })); });
  // حجوزات الشاليهات (0.13.0): سابق مدفوع، مقيم الآن وعليه باقٍ، دخول اليوم وغداً، قادم بعربون، أسبوعي بلا عربون، منتهٍ متأخر، وملغى برد عربون
  const CH = U.filter(u => u.propId === P[2].id), GN = ['فيصل العتيبي', 'حمد البذالي', 'عبدالعزيز الفضلي', 'منيرة الصالح', 'جاسم الكندري', 'هيا المطيري', 'طلال العازمي', 'دانة الرشيد'];
  const GT = {}; let bn = mx('leases', 'ح') + 1;
  const bkAdd = (ci, gi, a, n, per, pays, x = {}) => { const u = CH[ci], g = GT[gi] || (GT[gi] = { id: uid(), name: GN[gi], kind: 'فرد', guest: 1, phone: '+965 ' + (60000000 + gi * 1234567) }); if (!T.includes(g)) T.push(g);
    const b = addD(a, n), amt = bkPrice(u, a, b, per).amt, l = { id: uid(), no: 'ح-' + String(bn++).padStart(4, '0'), unitId: u.id, tenantId: g.id, start: a, end: addD(b, -1), rent: amt, deposit: x.sec || '', bk: { per, inT: '16:00', outT: '12:00' }, notes: x.notes || '' }; LS2.push(l);
    pays.forEach(([cat, am, d]) => X.push({ id: uid(), no: 'ق-' + String(qi++).padStart(4, '0'), kind: 'in', cat, amount: am === 'all' ? amt : am === 'rest' ? num(amt - pays.filter(p0 => typeof p0[1] === 'number' && p0[0] !== 'تأمين').reduce((s0, p0) => s0 + p0[1], 0)) : am, date: d, method: M1(), unitId: u.id, propId: u.propId, leaseId: l.id, tenantId: g.id }));
    return l; };
  // حجز رُد تأمينه بعد خصم (0.76.0): 100 محصّل، 80 مردود، 20 مخصوم، فلا يبقى شيء
  { const b = bkAdd(0, 0, addD(t, -12), 2, 'd', [['عربون حجز', 40, addD(t, -20)], ['باقي الحجز', 'rest', addD(t, -12)], ['تأمين', 100, addD(t, -12)]], { sec: 100 }); b.bk.secCut = { amount: 20, note: 'كسر طاولة' };
    X.push({ id: uid(), no: 'ص-' + String(si++).padStart(4, '0'), kind: 'out', cat: 'رد تأمين', amount: 80, date: addD(t, -10), method: M1(), unitId: b.unitId, propId: P[2].id, leaseId: b.id, tenantId: b.tenantId, payee: GN[0], note: 'رد تأمين الحجز ' + b.no + ' بعد خصم 20: كسر طاولة' }); }
  bkAdd(0, 1, addD(t, -1), 3, 'd', [['عربون حجز', 60, addD(t, -7)], ['تأمين', 100, addD(t, -1)]], { sec: 100, notes: 'عائلة 6 أشخاص' });
  bkAdd(1, 2, t, 1, 'd', [['عربون حجز', 30, addD(t, -3)]]);
  bkAdd(2, 3, addD(t, 1), 2, 'd', []);
  bkAdd(3, 4, addD(t, 3), 2, 'd', [['عربون حجز', 50, addD(t, -2)]], { notes: 'حفلة تخرج' });
  bkAdd(4, 5, addD(t, 8), 7, 'w', []);
  const lt = bkAdd(5, 6, addD(t, -6), 2, 'd', [['عربون حجز', 25, addD(t, -10)]]);
  const cx = bkAdd(1, 7, addD(t, 10), 2, 'd', [['عربون حجز', 50, addD(t, -4)]]); cx.bk.cancel = { date: addD(t, -1), keep: 20, note: 'اعتذر الضيف لظرف طارئ', by: 'المحاسب', at: addD(t, -1) + 'T10:00:00' };
  X.push({ id: uid(), no: 'ص-' + String(si++).padStart(4, '0'), kind: 'out', cat: 'رد عربون', amount: 30, date: addD(t, -1), method: M1(), unitId: cx.unitId, propId: P[2].id, leaseId: cx.id, tenantId: cx.tenantId, payee: GN[7], note: 'رد مدفوعات الحجز الملغى ' + cx.no });
  bkAdd(2, 0, addD(t, -25), 7, 'w', [['باقي الحجز', 'all', addD(t, -25)]]);
  void lt;
  for (let k = -5; k <= 0; k++) P.forEach((p, j) => { if (p === pM && !k) return;
    const nU = j > 2 ? U.filter(u => u.propId === p.id && !u.pk && !u.svc).length : 0;
    X.push({ id: uid(), no: 'ص-' + String(si++).padStart(4, '0'), kind: 'out', cat: 'كهرباء وماء', amount: nU ? num(25 + nU * 2.75) : j ? 140.25 : 520.5, date: addD(addM(m1, k), 9), method: M1(), propId: p.id, payee: ctry().util });
    X.push({ id: uid(), no: 'ص-' + String(si++).padStart(4, '0'), kind: 'out', cat: 'رواتب عمال', amount: nU ? (nU > 20 ? 180 : 120) : j ? 180 : 650, date: addD(addM(m1, k), 27), method: 'تحويل بنكي', propId: p.id, payee: 'عمال العقار' });
  });
  U.filter(u => u.maint === 'نعم').forEach(u => M.push({ id: uid(), propId: u.propId, unitId: u.id, title: 'تجديد ودهان قبل التأجير', cat: 'دهان', status: 'prog', block: 'نعم', vendor: 'مؤسسة مقاولات', date: m1 }));
  M.push({ id: uid(), propId: P[0].id, unitId: '', title: 'صيانة دورية للمصاعد', cat: 'مصاعد', status: 'open', block: 'لا', date: t });
  const lkU = U.find(u => u.propId === P[1].id && !u.maint);
  M.push({ id: uid(), propId: P[1].id, unitId: lkU.id, title: 'تسريب مياه في المطبخ', cat: 'سباكة', status: 'open', block: 'لا', date: t });
  // طلب صيانة يناسب كل نوع (0.12.0)
  const fu = (p, ty) => U.find(u => u.propId === p.id && u.type === ty && !u.maint);
  [[pH, fu(pH, 'دور'), 'عطل في المكيف المركزي', 'تكييف'], [pX, fu(pX, 'محل'), 'تغيير لوحة كهرباء المحل', 'كهرباء'], [pF, fu(pF, 'جاخور'), 'تسريب في خزان الماء', 'سباكة'],
   [pS, fu(pS, 'مخزن'), 'صيانة باب الشاحنات الكهربائي', 'أخرى'], [pW, fu(pW, 'ورشة'), 'فحص طفايات الحريق', 'حريق وسلامة'], [pC, null, 'صيانة دورية لمصاعد العمارات', 'مصاعد']]
    .forEach(([p, u, title, cat]) => M.push({ id: uid(), propId: p.id, unitId: u ? u.id : '', title, cat, status: 'open', block: 'لا', date: addD(t, -1) }));
  // مثال سند صرف بوحدة ورقم شيك وبيان (0.11.8)
  X.push({ id: uid(), no: 'ص-' + String(si++).padStart(4, '0'), kind: 'out', cat: 'صيانة', amount: 85.5, date: addD(t, -3), method: 'شيك', bank: 'بنك المثال', propId: P[1].id, unitId: lkU.id, payee: 'مؤسسة الخليج للأدوات الصحية', ref: 'شيك 000123', note: 'إصلاح تسريب مياه المطبخ وتغيير خلاط', by: 'المحاسب' });
  M.forEach((m, i) => m.no = letter('maint') + ' ' + (i + mt0) + '/' + t.slice(0, 4));
  // عقار أُدخل مرتين وأُرشف قسراً مع عقده وسنداته (0.68.0): يظهر في المؤرشفات وحدها ويُسترجع منها
  { const p = addP({ name: 'عمارة الفحيحيل (مكررة)', ptype: 'mix', gov: 'الأحمدي', area: 'الفحيحيل', block: '9', street: 'مكة', plot: '41' }), [u, u2] = ['101', '102'].map(no => uAdd(p, '1', no, 'شقة', 260)), tt = T[0];
    const l = { id: uid(), no: 'ع-' + String(LS2.length + ln0).padStart(4, '0'), unitId: u.id, tenantId: tt.id, start: addM(m1, -2), end: addD(addM(m1, 10), -1), per: 'm', rent: 260, deposit: 260, purpose: 'سكن' }; LS2.push(l);
    const xs = [-2, -1].map(k => ({ id: uid(), no: 'ق-' + String(qi++).padStart(4, '0'), kind: 'in', cat: 'إيجار', amount: 260, date: addM(m1, k), method: M1(), unitId: u.id, propId: p.id, leaseId: l.id, tenantId: tt.id })); X.push(...xs);
    [p, u, u2, l, ...xs].forEach(o => { o.void = { reason: 'أُدخل العقار مرتين بالخطأ', arch: 1, root: 'props:' + p.id, by: 'بيانات تجريبية', at: m1 + 'T09:00:00.000Z' }; }); }
  // تأمين على دفعتين مع إيجار مدفوع جزئياً (0.76.0): الرصيد 40 والتأمين المحتفظ به 260
  { const u = U.find(x => x.propId === P[1].id && x.type === 'شقة' && !x.maint && !x.split && !x.parentId && !LS2.some(l => l.unitId === x.id));
    if (u) { const tt = { id: uid(), name: 'سالم العجمي (مثال تأمين على دفعتين)', kind: 'فرد', phone: '+965 60001234' }, d2 = addD(m1, 4) < t ? addD(m1, 4) : t; T.push(tt);
      const l = { id: uid(), no: 'ع-' + String(LS2.length + ln0).padStart(4, '0'), unitId: u.id, tenantId: tt.id, start: m1, end: addD(addM(m1, 12), -1), per: 'm', rent: 100, deposit: 260, purpose: 'سكن' }; LS2.push(l);
      [['تأمين', 200, m1, 'الدفعة الأولى من التأمين'], ['تأمين', 60, d2, 'باقي التأمين'], ['إيجار', 60, d2, 'جزء من الإيجار']].forEach(([cat, amount, date, note]) => X.push({ id: uid(), no: 'ق-' + String(qi++).padStart(4, '0'), kind: 'in', cat, amount, date, note, method: M1(), unitId: u.id, propId: u.propId, leaseId: l.id, tenantId: tt.id })); } }
  // المستأجر نفسه سُجّل مرتين بكتابتين للاسم، ولكل نسخة عقد وسندات (0.69.0): مثال جاهز لـ«دمج مكرر»
  { const a = T.find(x => x.kind === 'فرد' && /^أحمد/.test(x.name) && !/مثال/.test(x.name)) || T.find(x => x.kind === 'فرد' && !/مثال/.test(x.name)), ul = U.find(u => u.propId === P[1].id && u.type === 'شقة' && !u.maint && !u.split && !u.parentId && !LS2.some(l => l.unitId === u.id));
    if (a && ul) { a.name += ' (مثال مكرر)'; const b = { ...a, id: uid(), name: a.name.replace(/^أ/, 'ا'), civil: '', work: 'شركة المثال للمقاولات' }; T.push(b);
      const l = { id: uid(), no: 'ع-' + String(LS2.length + ln0).padStart(4, '0'), unitId: ul.id, tenantId: b.id, start: addM(m1, -2), end: addD(addM(m1, 10), -1), per: 'm', rent: ul.rent, deposit: ul.rent, purpose: 'سكن عائلي' }; LS2.push(l);
      [-2, -1, 0].forEach(k => X.push({ id: uid(), no: 'ق-' + String(qi++).padStart(4, '0'), kind: 'in', cat: 'إيجار', amount: ul.rent, date: addM(m1, k), method: M1(), unitId: ul.id, propId: ul.propId, leaseId: l.id, tenantId: b.id })); } }
  // المخالصة النهائية (0.87.0): عقد أُخلي وعليه متأخر بسيط وتأمين مستلم ومسودة تلفية وفاتورة خدمات، تنقصها صورة التلفية ثم اعتماد المدير
  { const u = U.find(x => x.type === 'شقة' && !x.maint && !x.split && !x.parentId && !LS2.some(l => l.unitId === x.id));
    if (u) { const tt = { id: uid(), name: 'فهد الرشيدي (مثال مخالصة نهائية)', kind: 'فرد', phone: '+965 60001235' }, s0 = addM(m1, -3), out = addD(t, -2); T.push(tt);
      const l = { id: uid(), no: 'ع-' + String(LS2.length + ln0).padStart(4, '0'), unitId: u.id, tenantId: tt.id, start: s0, end: out, per: 'm', rent: 300, deposit: 400, pro: 1, ntc: 1, purpose: 'سكن عائلي', evicted: { date: out, nd: out, oe: addD(addM(s0, 12), -1), note: 'سُلّمت الشقة', by: 'بيانات تجريبية', at: out + 'T09:00:00.000Z' },
        ho: { fin: { util: 15, utilRef: 'ف-1204', utilNote: 'كهرباء وماء', damages: [{ id: uid(), desc: 'كسر في باب الغرفة', amount: 40 }], method: M1(), by: 'بيانات تجريبية', at: out + 'T09:00:00.000Z' } } }; LS2.push(l);
      X.push({ id: uid(), no: 'ق-' + String(qi++).padStart(4, '0'), kind: 'in', cat: 'تأمين', amount: 350, date: s0, method: M1(), unitId: u.id, propId: u.propId, leaseId: l.id, tenantId: tt.id });
      // المسدد = المستحق ناقص 50
      const paid = num(sum(charges(l, t), c => c.amount) - 50); if (paid > 0) X.push({ id: uid(), no: 'ق-' + String(qi++).padStart(4, '0'), kind: 'in', cat: 'إيجار', amount: paid, date: addM(s0, 1) < t ? addM(s0, 1) : s0, method: M1(), unitId: u.id, propId: u.propId, leaseId: l.id, tenantId: tt.id }); } }
  // 0.23.0: الأمثلة مكتوبة بالدينار الكويتي، فتُضرب بمعامل تقريبي حتى تبدو الإيجارات واقعية بعملة المنشأة
  demoLoc(P, T);
  const fx = DEMO_X[LOC.cur] || 1; if (fx !== 1) { const up = (o, ks) => ks.forEach(k => { if (num(o[k]) > 0) o[k] = Math.round(o[k] * fx); });
    U.forEach(u => up(u, ['rent', 'pwd', 'pwe', 'pwk'])); LS2.forEach(l => { up(l, ['rent', 'deposit', 'prevDue']); if (l.ho && l.ho.fin) { up(l.ho.fin, ['util']); l.ho.fin.damages.forEach(d => up(d, ['amount'])); } if (l.bk && l.bk.cancel) up(l.bk.cancel, ['keep']); if (l.bk && l.bk.secCut) up(l.bk.secCut, ['amount']); }); X.forEach(x => up(x, ['amount'])); }
  [['props', P], ['units', U], ['tenants', T], ['leases', LS2], ['txns', X.filter(x => x.date <= t)], ['maint', M]].forEach(([c, arr]) => arr.forEach(o => { o.demo = 1; S[c][o.id] = o; }));
  seedDocs(P, LS2, X.filter(x => x.date <= t), T);
  if (!CLOUD) seedUsers(P); C = null; persist(); toast('تمت إضافة بيانات تجريبية: ' + U.length + ' وحدة'); go('home');
  // مثال رأس وتذييل للطباعة (0.11.0): لا يُكتب فوق إعدادات وضعها المستخدم
  const of = office(); if (of && !(of.pr && (of.pr.pe || of.pr.mode)) && !of.lh && (!CLOUD || isOwner())) saveOffice({ pr: { ...(of.pr || {}), ...PR_DEMO(of.name || orgName()) } });
}
// أمثلة المستندات (0.14.0): موقّع، ومطبوع لم يوقَّع، وصلاحية تنتهي وأخرى انتهت
function demoImg(title) {
  const c = document.createElement('canvas'); c.width = 420; c.height = 594; const g = c.getContext('2d');
  g.fillStyle = '#fff'; g.fillRect(0, 0, 420, 594); g.strokeStyle = '#1B2733'; g.lineWidth = 3; g.strokeRect(14, 14, 392, 566);
  g.direction = 'rtl'; g.textAlign = 'center'; g.fillStyle = '#1B2733'; g.font = 'bold 30px sans-serif'; g.fillText(title, 210, 80); g.fillStyle = '#B42318'; g.fillText('مثال تجريبي', 210, 130);
  g.fillStyle = '#8a8a8a'; for (let i = 0; i < 12; i++) g.fillRect(50, 180 + i * 26, 320 - (i % 3) * 40, 6);
  g.fillStyle = '#1B2733'; g.font = '20px sans-serif'; g.fillText('التوقيع: ............', 210, 540);
  return c.toDataURL('image/jpeg', 0.6);
}
// 0.62.0: مع قاعدة البيانات تُرفع صور الأمثلة إلى المخزن باسم ثابت، فلا تتكرر مع كل تحميل للبيانات التجريبية
function demoFile(title, key) {
  const data = demoImg(title), o = { type: 'image/jpeg', size: Math.round(data.length * 0.75) }; if (!CLOUD) return { ...o, data };
  const path = [SY.org || AU.org.id, '_', 'demo', key + '.jpg'].join('/');
  SB.storage.from('docs').upload(path, fetchData(data), { contentType: 'image/jpeg', upsert: false }).catch(() => {});
  return { ...o, path };
}
function seedDocs(P, leases, txns, tenants) {
  const t = today(), by = 'بيانات تجريبية', iso = n => new Date(pd(addD(t, -n)).getTime() + 36e5 * 10).toISOString();
  const file = (title, n, key) => ({ id: uid(), name: title + '.jpg', ...demoFile(title, key), at: iso(n), by });
  const put = (id, o, n) => { S.docs[id] = { id, ver: 1, src: '', code: dCode(id), files: [], demo: 1, created: { by, at: iso(n) }, log: [], ...o }; };
  const src = (id, s, ref, type, o, extra, n) => put(id, { src: s, ref, type, no: o.no || '', tenantId: o.tenantId || '', unitId: o.unitId || '', propId: o.propId || S.units[o.unitId]?.propId || '', ...extra }, n);
  const inP = leases.filter(l => !isBk(l) && S.units[l.unitId]?.propId === P[1].id && leaseOn(l));
  if (inP[0]) { const l = inP[0]; src('l-' + l.id, 'l', l.id, 'contract', l, { printed: { n: 2, first: iso(30), last: iso(29) }, signed: { by, at: iso(28) }, snap: { no: l.no || '', date: l.start, tenantId: l.tenantId, unitId: l.unitId, propId: P[1].id, loc: LOC }, files: [file('عقد إيجار موقّع', 28, 'contract')], cust: { where: 'office', file: '12', drawer: '2', shelf: 'أ', on: addD(t, -28) },
    log: [{ t: 'طباعة', n: 'رقم 1', by, at: iso(30) }, { t: 'إعادة طباعة', n: 'رقم 2', by, at: iso(29) }, { t: 'رفع مرفق', by, at: iso(28) }, { t: 'اعتماد: موقّع ومؤرشف', by, at: iso(28) }, { t: 'مكان الأصل', n: 'في أرشيف المكتب', by, at: iso(28) }] }, 40);
    // ملحق عدّل بنداً في عقد موقّع (0.61.0)
    put(uid(), { type: 'addendum', parent: 'l-' + l.id, title: 'ملحق تعديل الغرض من العقد', date: addD(t, -10), note: 'الغرض: من سكن إلى ' + (l.purpose || 'سكن عائلي'), no: (l.no || '') + ' / م1', tenantId: l.tenantId, unitId: l.unitId, propId: P[1].id, printed: { n: 1, first: iso(10), last: iso(10) }, log: [{ t: 'إنشاء', n: 'ملحق ' + (l.no || '') + ' / م1', by, at: iso(10) }, { t: 'طباعة', n: 'رقم 1', by, at: iso(10) }] }, 10); }
  if (inP[1]) { const l = inP[1]; src('l-' + l.id, 'l', l.id, 'contract', l, { printed: { n: 1, first: iso(12), last: iso(12) }, log: [{ t: 'طباعة', n: 'رقم 1', by, at: iso(12) }] }, 12); }
  // عقد عُدّل بعد توقيعه: النسخة القديمة محفوظة والجديدة بحاجة لتوقيع (0.41.0)
  if (inP[2]) { const l = inP[2], nid = 'l-' + l.id + '-v2'; src('l-' + l.id, 'l', l.id, 'contract', l, { next: nid, printed: { n: 1, first: iso(60), last: iso(60) }, signed: { by, at: iso(59) }, snap: { no: l.no || '', date: l.start, tenantId: l.tenantId, unitId: l.unitId, propId: P[1].id, loc: LOC }, files: [file('عقد إيجار موقّع', 59, 'contract')], log: [{ t: 'اعتماد: موقّع ومؤرشف', by, at: iso(59) }, { t: 'استُبدل بنسخة أحدث', by, at: iso(4) }] }, 60);
    src(nid, 'l', l.id, 'contract', l, { ver: 2, prev: 'l-' + l.id, redo: 'new', log: [{ t: 'إنشاء نسخة محدّثة', by, at: iso(4) }] }, 4); }
  const v = txns.find(x => x.kind === 'out' && x.ref);
  if (v) src('t-' + v.id, 't', v.id, 'voucher', v, { printed: { n: 1, first: iso(3), last: iso(3) }, signed: { by, at: iso(2) }, loc: LOC, files: [file('سند صرف موقّع', 2, 'voucher')], cust: { where: 'office', file: '7', drawer: '1', on: addD(t, -2) }, log: [{ t: 'طباعة', n: 'رقم 1', by, at: iso(3) }, { t: 'اعتماد: موقّع ومؤرشف', by, at: iso(2) }] }, 3);
  // سند صرف طُبع ولم تُرفع نسخته الموقّعة (يظهر في تنبيهات غير الموقّع)
  const v2 = txns.find(x => x.kind === 'out' && x !== v && !x.void);
  if (v2) src('t-' + v2.id, 't', v2.id, 'voucher', v2, { printed: { n: 1, first: iso(8), last: iso(8) }, log: [{ t: 'طباعة', n: 'رقم 1', by, at: iso(8) }] }, 8);
  // مزيد من المتأخر توقيعه في عقار آخر، ليظهر عدده وفلتر العقار في تقرير المراجعة
  leases.filter(l => !isBk(l) && leaseOn(l) && S.units[l.unitId]?.propId === P[0].id).slice(0, 2).forEach((l, i) => { const n = 15 + i * 9; src('l-' + l.id, 'l', l.id, 'contract', l, { printed: { n: 1, first: iso(n), last: iso(n) }, log: [{ t: 'طباعة', n: 'رقم 1', by, at: iso(n) }] }, n); });
  const v3 = txns.find(x => x.kind === 'out' && x !== v && x !== v2 && !x.void && x.propId === P[0].id);
  if (v3) src('t-' + v3.id, 't', v3.id, 'voucher', v3, { printed: { n: 1, first: iso(5), last: iso(5) }, log: [{ t: 'طباعة', n: 'رقم 1', by, at: iso(5) }] }, 5);
  // مستندات حزمة الإخلاء (0.83.0)
  const hL = leases.find(l => l.ho && l.ho.rel);
  if (hL && FORMS().deliver) { let j = 80; const ho = { ...hL.ho }; for (const [k, , key] of PKG) { const id = uid(), d = formDoc(key, ho[k], hL.id, id, { demo: 1, printed: { n: 1, first: iso(3), last: iso(3) } }, { inn: k === 'out' ? ho.in : null, sg: 0, dep: kdc(hL.deposit) }); d.no = 'م ' + (j++) + '/' + t.slice(0, 4); if (k === 'util') d.files = [file('شهادة براءة الذمة', 3, 'util')]; S.docs[id] = d; ho[k] = { ...ho[k], doc: id, by, at: iso(3) }; } S.leases[hL.id] = { ...hL, ho }; }
  // نموذج ورقي مطبوع ينتظر التوقيع (0.30.0)
  if (inP[1] && FORMS().fine) { const id = uid(), d = formDoc('fine', { date: addD(t, -2), out: addD(t, 30), fine: 10 }, inP[1].id, id, { demo: 1, printed: { n: 1, first: iso(2), last: iso(2) } }); d.no = 'م 90/' + t.slice(0, 4); S.docs[id] = d; }
  // إشعار لمستأجر بيت استلمنا إدارته، جاهز للطباعة (0.49.0)
  const mL = leases.find(l => num(l.prevDue) > 0), mP = mL && P.find(p => p.id === S.units[mL.unitId]?.propId);
  if (mL && FORMS().mgmt) { const id = uid(), v = { date: addD(t, -1), eff: mL.mgFrom, prev: mP.got.from, next: orgName() || 'الإدارة الجديدة', meth: METH().slice(), pay: 'بنك المثال، حساب إدارة العقارات', tel: '2222 0000' }, d = formDoc('mgmt', v, mL.id, id, { demo: 1, mg: { ...v, out: 0 } }, mgCx(mP, [mL], v)); d.no = 'م 91/' + t.slice(0, 4); S.docs[id] = d; }
  let k = 0; const add = (type, o, n = 5) => { const id = uid(); put(id, { type, no: letter('doc') + ' ' + (++k) + '/' + t.slice(0, 4), date: addD(t, -n), files: [file(o.title || DTYPES[type], n, type)], cust: o.cust || { where: 'digital', on: addD(t, -n) }, log: [{ t: 'إنشاء', n: DTYPES[type], by, at: iso(n) }], ...o }, n); };
  if (inP[0]) add('id', { tenantId: inP[0].tenantId, unitId: inP[0].unitId, propId: P[1].id, exp: addD(t, 10) }, 200);
  add('insurance', { propId: P[1].id, title: 'وثيقة تأمين المبنى', exp: addD(t, -6) }, 371);
  add('mcontract', { propId: P[1].id, title: 'عقد صيانة المصاعد', exp: addD(t, 90), cust: { where: 'office', file: '3', drawer: '1', on: addD(t, -275) } }, 275);
  add('license', { propId: P[0].id, title: 'ترخيص البلدية للبرج', exp: addD(t, 21) }, 340);
}
const PR_DEMO = n => ({ mode: 'text', logo: 'l', pg: 1, sz: { rcpt: 'A5L' }, hd: { r: (n || 'مكتب إدارة العقارات') + '\n' + CTRY[LOC.c][0] + (LOC.c === 'KW' ? ' - حولي' : '') + ' - شارع تونس، برج النخيل، الدور 4', c: 'إدارة وتأجير العقارات', l: '' },
  ft: { r: 'هاتف: 2222 0000\nواتساب: 9999 0000', c: 'نشكر لكم حسن تعاملكم', l: 'info@example.com\nسجل تجاري: 000000' } });

/* ---------- التشغيل ---------- */
function applyConfig() {
  document.title = CFG.brandName || document.title;
  $('#brandName').textContent = CFG.brandMark || CFG.brandName || '';
  $('#brandSub').textContent = subTxt();
  if (CFG.logo) { const lg = $('#logo'); lg.textContent = ''; lg.classList.add('has-img'); const im = new Image(); im.src = CFG.logo; im.alt = CFG.brandName || ''; lg.appendChild(im); }
  const c = CFG.colors || {}, rs = document.documentElement.style;
  if (c.ink) rs.setProperty('--ink', c.ink); if (c.accent) rs.setProperty('--accent', c.accent);
  Object.entries(CFG.typeColors || {}).forEach(([k, v]) => { if (PTYPES[k] && v) PTYPES[k].color = v; });
}
applyConfig();
if (CLOUD) cloudBoot(); else { loadLocal(); loadUsers(); route(); }
})();
