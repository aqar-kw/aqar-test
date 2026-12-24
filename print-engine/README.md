<div dir="rtl">

# محرك الطباعة المعياري (الإصدار 1.9.0)

ملفان فقط يعملان مع أي نظام: `print-engine.css` و`print-engine.js`. ضعهما في مجلد واحد. لا يحتاجان إلى مكتبات، ولا يتأثران بتصميم النظام ولا يؤثران عليه.

`index.html` و`demo.js` للتجربة فقط: صفحة الإعدادات ببيانات مثال.

## الاستعمال

```html
<script src="print-engine/print-engine.js"></script>
```

```js
// الطباعة
PrintEngine.print({ org, doc, prefs });
// نسخة PDF يظهر فيها الختم والتوقيع الرقميان
PrintEngine.print({ org, doc, prefs, target: 'digital' });
// معاينة داخل عنصر
PrintEngine.render(element, { org, doc, prefs });
// صفحة الإعدادات. بدون onSave تُحفظ على الجهاز
PrintEngine.mountSettings(element, { org, prefs, theme: 'light', onSave: ({ prefs, org }) => save(prefs, org) });
```

خيارات `mountSettings` الأخرى: `types` أنواع المستندات المستعملة في النظام فيختفي غيرها، و`noFoot: true` لإخفاء شريط الأزرار وتشغيلها من شريط النظام بـ `action('save')` و`'test'` و`'export'` و`'import'` و`'reset'` و`'more'`. و`compactPrefs(prefs)` يعيد الفرق عن الافتراضي فقط لحفظ صغير.

| خيار إضافي في `print` | ما يفعله |
|---|---|
| `size` | مقاس محدد بدل المقاس المحفوظ لنوع المستند |
| `onPrint({ count, code, pages })` | يُستدعى قبل فتح نافذة الطباعة، لتسجيل العدّاد وكود التحقق |
| `onWarning(list)` | بديل عن نافذة تنبيه تجاوز المساحة. أعد `true` للمتابعة |
| `test` | صفحة اختبار لا تُحسب في عدّاد الطباعة |

المقاسات: `A4` `A4L` `A5` `A5L` `T80` `T58` `LT` `LTL` `A3` `A3L` `LB50` `LB40` `DL` (الحرف `L` في الآخر = عرضي).

## 1. المنشأة `org`

```js
{ name, sub, reg, tax, logo, stamp, signature, footerText,
  currency: { label: 'د.ك', decimals: 3 }, taxName: 'ضريبة القيمة المضافة', taxRate: 5,
  regLabel, taxNoLabel,             // مسميات الهوية حسب الدولة
  verifyUrl: 'https://.../v/',      // يُضاف كود التحقق في آخره داخل QR
  labels: { page: 'صفحة' } }        // تغيير أي مسمى ثابت (اختياري)
```

## 2. المستند `doc`

```js
{ type: 'lease',                    // lease statement receipt payment booking table invoice order request label envelope
  title: 'عقد إيجار', number: 'LS-2026-00042', date: '2026-01-01', total: 350,
  period: { from, to },             // للكشوف
  status: 'draft',                  // draft أو void أو copy: علامة مائية
  verify: { code, url },            // كود محفوظ في قاعدة النظام، أو false لمستند بلا كود (كشف، جدول)
  printCount: 2,                    // رقم هذه الطباعة. إن غاب يُحسب على الجهاز
  data: { مستأجر: 'الاسم', إيجار: { v: 350, kind: 'money' } },
  blocks: [ ... ] }
```

| القسم في `blocks` | الشكل |
|---|---|
| عنوان | `{ type: 'heading', text }` |
| فقرة أو ملاحظة | `{ type: 'text', text: 'النص {{مستأجر}}' }` أو `type: 'note'` |
| بنود مرقمة | `{ type: 'clauses', items: ['...'] }` |
| حقول | `{ type: 'fields', cols: 2, items: [{ label, value, kind, wide }] }` |
| مبلغ | `{ type: 'amount', label, value, words }` |
| جدول | `{ type: 'table', columns: [{ key, label, kind, align, width }], rows, totals }` |
| إجماليات | `{ type: 'totals', items: [{ label, value, grand }, { tax: true, value }] }` |
| توقيعات | `{ type: 'signatures', stamp: true, items: [{ label, name, org }] }` حيث `org: true` = توقيع المنشأة |
| فاصل صفحة أو مسافة | `{ type: 'pagebreak' }` أو `{ type: 'space', mm: 5 }` |

أنواع القيم `kind`: ‏`money` مبلغ، `num` رقم، `date` تاريخ `YYYY-MM-DD`، `ref` مرجع تبقى أرقامه 0-9 دائماً، `months` مدة تُكتب بالكلام، `mixed` نص فيه مبلغ فيصغر كسره.

مدة العقد: `{ kind: 'term', start: '2026-01-01', months: 12 }` تكتب «تاريخ بداية العقد» و«مدة العقد» ولا تكتب تاريخ الانتهاء.

الملصقات: `items: [{ title, number, price }]`، وكل عنصر ملصق مستقل. الظرف: `recipient: { prefix, name, lines }`.

## 3. التفضيلات `prefs`

تأتي من صفحة الإعدادات، أو `PrintEngine.defaults()`. النقل بين الأنظمة بزري التصدير والاستيراد، أو `exportPrefs` و`importPrefs`. الملف فيه التنسيق والعناصر المضافة بنصوصها وصورها، بلا بيانات المنشأة ولا الشعار.

لكل مقاس خطوطه المستقلة (`sizes.A4.headFont` و`bodyFont` و`footFont`). ملفات الإصدار 1.0.0 تُقبل، ويُطبَّق خطها على كل المقاسات.

### عناصر الصفحة

العناصر الأصلية: في الرأس `title` `num` `date` `logo` `name` `info` `barcode` `qr` `code`، وفي التذييل `ftext` `ftime` `fpage` (وفي الحراري `thanks`). تُخفى من `sizes.A4.show` ولا تُحذف. والنطاقات الثلاثة `head` و`body` و`foot` عناصر أيضاً.

| الحقل | المعنى |
|---|---|
| `sizes.A4.pos` | `{ title: [10, -2] }` إزاحة العنصر عن مكانه الأصلي بالمليمتر (الموجب يميناً وأسفل)، وتُقصر على حدود نطاقه |
| `sizes.A4.sty` | `{ num: { f: 'Cairo', s: 9, w: 700 } }` الخط والحجم والوزن لعنصر وحده |
| `sizes.A4.sty.head` و`foot` | `{ bg: '#1b2733', line: 'thickthin', lw: 2, lc: '#b45309' }` الخلفية، وخط الفاصل (`thin` `bold` `double` `thickthin` `thinthick` `dashed` `dotted` `dashdot` `none`) وسماكته بالنقطة ولونه، والارتفاع في `sizes.A4.hd` و`ft` |
| `sizes.A4.sty.body` | `{ bg, lh: 1.4, ts: 10, wm: true, wo: 8, wz: 50 }` خلفية فاتحة، تباعد السطور، حجم خط الجداول، والشعار خلف الكلام بوضوحه وعرضه % |
| `general.logoShape` | نسبة إطار الشعار: `auto` حسب الصورة، `square`، `tall`، `r15`، `r2`، `rect` (2.5:1)، `r3`، `r4` |
| `sizes.A4.logo` و`sty.logo.bw` | ارتفاع الشعار، وعرضه إن أردته مستقلاً عن النسبة |
| `general.dateCal` | `greg` أو `hijri` (أم القرى) أو `both` |

العناصر المضافة في `items`، حتى 12: `{ id: 'x1', kind: 'text', zone: 'head', text, color, align }`، و`kind: 'image'` معها `src`، و`kind: 'date'` معها `cal`. النص والصورة لكل المقاسات، والمكان والحجم لكل مقاس في `pos` و`sty`، و`sty.x1.off` يخفيه في مقاس.

- في الرأس والتذييل: يأخذ العنصر أول مكان فارغ حتى يُسحب.
- في المتن: `at` موضعه بين الكلام (`before` أو `sign` قبل التوقيع أو `after`). ومن له `pos` يقف فوق الكلام، بعده عن أعلى يمين المتن، في صفحات `on` (`all` أو `first` أو `last`).
- في الحراري: عناصر المتن سطر بين الكلام دائماً، وللرأس والتذييل نطاقان يتحرك العنصر داخلهما.

لا يشمل هذا الملصقات والأظرف. ملفات 1.5.0 تُقبل: موضع `no` ينتقل إلى الرقم والتاريخ، و`org` إلى الاسم والبيانات.

إن كان مكان الحفظ محدود الحجم فاحفظ `src` للصور وحدها، وأعدها إلى `items` قبل الطباعة.

### بيانات تلقائية داخل النص

النص المضاف ونص التذييل والوصف وعبارة الشكر تقبل `{الاسم}`. من المحرك: `تاريخ الطباعة` `تاريخ الطباعة الهجري` `وقت الطباعة` `تاريخ المستند` `تاريخ المستند الهجري` `رقم المستند` `عنوان المستند` `اسم الشركة`. وما يعرفه نظامك مرّره في `vars`:

```js
PrintEngine.print({ org, doc, prefs, vars: { 'اسم المستخدم': user.name } });   // أو في doc.vars
PrintEngine.mountSettings(el, { vars: { 'اسم المستخدم': 'مثال' } });             // فيظهر في «إدراج بيان تلقائي»
```

الاسم غير المعروف يُطبع كما كُتب، والقيمة الفارغة تُطبع فارغة.

### خطوط إضافية

من صفحة الإعدادات: «رفع خط» (يُحفظ الملف في متصفح هذا الجهاز ويرافق ملف التصدير)، أو «خطوط الجهاز» (يُحفظ الاسم فقط). إن غاب الخط عن جهاز استُعمل خط بديل وظهر تنبيه.

لتوفير خط لكل الأجهزة من قاعدة النظام، مرّره قبل الطباعة: `await PrintEngine.addFont('اسم الخط', arrayBuffer, 400)` والعريض بالوزن `700`، وأضف `{ name: 'اسم الخط', src: 'file' }` إلى `prefs.fonts`.

## ملاحظات

- `general.twoUp` مع `general.dual` والمقاس A5 العرضي: النسختان على ورقة A4 طولية واحدة.
- الطباعة على وجهين تُشغَّل من نافذة الطباعة أو الطابعة، ولا يستطيع أي موقع تشغيلها. خيار `general.duplex` يبدأ النسخة الثانية على ورقة جديدة، ويعيد `duplexHint` نص التذكير باتجاه القلب.
- اختر «الهوامش: افتراضي» أو «بلا» في نافذة الطباعة، والمقياس 100%. وإذا لم يضبط المتصفح مقاس الورق وحده فاختره يدوياً مرة واحدة.
- الكود المولَّد تلقائياً (VRF-...) ثابت لنفس المستند، لكنه لا يثبت صحته وحده. للتحقق الحقيقي احفظ الكود في قاعدة النظام ومرّره في `doc.verify.code`، واجعل `verifyUrl` صفحة تبحث عنه.
- رقم المستند الذي فيه حروف عربية يُطبع كما هو، ويأخذ الباركود بدلاً منه رمزاً لاتينياً، مثل `RC-128/2026` للسند «ق 128/2026»، لأن Code 128 لا يقبل العربية. يمكن تحديده في `doc.barcode`.
- الخطوط من Google Fonts. إن تعذّر تحميلها يُستعمل خط الجهاز ويظهر تنبيه.
- إن كان في النظام سياسة CSP فاسمح بـ `https://fonts.googleapis.com` في `style-src` و`https://fonts.gstatic.com` في `font-src`، و`'unsafe-inline'` في `style-src`.

</div>
