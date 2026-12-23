<div dir="rtl">

# محرك الطباعة المعياري (الإصدار 1.5.0)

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

تأتي من صفحة الإعدادات، أو `PrintEngine.defaults()`. النقل بين الأنظمة بزري التصدير والاستيراد، أو `exportPrefs` و`importPrefs`. الملف فيه التنسيق فقط، بلا بيانات المنشأة ولا الشعار.

لكل مقاس خطوطه المستقلة (`sizes.A4.headFont` و`bodyFont` و`footFont`). ملفات الإصدار 1.0.0 تُقبل، ويُطبَّق خطها على كل المقاسات.

### ترتيب عناصر الرأس

`sizes.A4.pos = { title: [10, -2], barcode: [-20, 0] }`: إزاحة العنصر عن مكانه الأصلي بالمليمتر (الموجب يميناً وأسفل)، لكل مقاس على حدة. العناصر: `title` `no` `logo` `org` `barcode` `qr` `code`. الإزاحة تُقصر على حدود الرأس فلا يخرج عنصر منه، ويظهر تنبيه إن تداخل عنصران. في الحراري نطاقان: أعلى الإيصال (الشعار والاسم والعنوان) وأسفله (QR والكود والباركود). لا يشمل الملصقات والأظرف. من صفحة الإعدادات تُضبط بالسحب.

### خطوط إضافية

من صفحة الإعدادات: «رفع خط» (يُحفظ الملف في متصفح هذا الجهاز ويرافق ملف التصدير)، أو «خطوط الجهاز» (يُحفظ الاسم فقط). إن غاب الخط عن جهاز استُعمل خط بديل وظهر تنبيه.

لتوفير خط لكل الأجهزة من قاعدة النظام، مرّره قبل الطباعة: `await PrintEngine.addFont('اسم الخط', arrayBuffer, 400)` والعريض بالوزن `700`، وأضف `{ name: 'اسم الخط', src: 'file' }` إلى `prefs.fonts`.

## ملاحظات

- الطباعة على وجهين تُشغَّل من نافذة الطباعة أو الطابعة، ولا يستطيع أي موقع تشغيلها. خيار `general.duplex` يبدأ النسخة الثانية على ورقة جديدة، ويعيد `duplexHint` نص التذكير باتجاه القلب.
- اختر «الهوامش: افتراضي» أو «بلا» في نافذة الطباعة، والمقياس 100%. وإذا لم يضبط المتصفح مقاس الورق وحده فاختره يدوياً مرة واحدة.
- الكود المولَّد تلقائياً (VRF-...) ثابت لنفس المستند، لكنه لا يثبت صحته وحده. للتحقق الحقيقي احفظ الكود في قاعدة النظام ومرّره في `doc.verify.code`، واجعل `verifyUrl` صفحة تبحث عنه.
- رقم المستند الذي فيه حروف عربية يُطبع كما هو، ويأخذ الباركود بدلاً منه رمزاً لاتينياً، مثل `RC-128/2026` للسند «ق 128/2026»، لأن Code 128 لا يقبل العربية. يمكن تحديده في `doc.barcode`.
- الخطوط من Google Fonts. إن تعذّر تحميلها يُستعمل خط الجهاز ويظهر تنبيه.
- إن كان في النظام سياسة CSP فاسمح بـ `https://fonts.googleapis.com` في `style-src` و`https://fonts.gstatic.com` في `font-src`، و`'unsafe-inline'` في `style-src`.

</div>
