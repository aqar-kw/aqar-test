<div dir="rtl">

# محرك «حسابي» المعياري (الإصدار 1.7.2)

صفحة حساب واحدة لأي نظام، بملفين: `account-engine.css` و`account-engine.js` في مجلد واحد. بلا مكتبات، ولا يتأثر بتصميم النظام ولا يؤثر عليه. و`sql/` ملف القاعدة، ويُطبَّق فقط عند ربط نظام يعمل على Supabase.

`index.html` و`demo.js` للتجربة فقط: المحرك نفسه بإعداد نظامين وبيانات مثال. كلمة السر الحالية فيها `12345678` ورمز البريد `123456`.

## الإضافة لأي نظام

1. انسخ المجلد `account-engine` إلى النظام، وأضف: `<script src="account-engine/account-engine.js"></script>`
2. طبّق `sql/001_account_engine.sql` على قاعدة النظام (بعد نسخة احتياطية)، ثم اكتب دوال النظام الأربع الموضحة في آخره. وشغّل `sql/test_account_engine.sql` للتأكد من العزل. وللأجهزة المسجلة طبّق بعده `sql/002_devices_activity.sql` ومرّر `devices: true`.
3. اعرض الصفحة:

```js
const page = AccountEngine.mount(element, {
  user: { name: 'الاسم', phone: '+965 ...', email: '' },
  info: [['الدور', 'محاسب'], ['الجهة', 'الإدارة المالية']],      // للقراءة فقط
  adapter: AccountEngine.supabase(client, { url, key, vapidKey }),
  storageKey: 'my-system', theme: 'light', idle: { min: 5, cap: 60, def: 30 }, sign: { stamp: true }
});
```

4. قبل الانتقال إلى صفحة أخرى داخل النظام: `if (await page.canLeave()) page.destroy();`

نظام بلا Supabase: مرّر `adapter` من عندك بالدوال أدناه.

## الثابت والخاص

الصفحة قسمان، حتى تتشابه في كل نظام:

- **الثابت:** التبويبات `me` `sign` `alerts` `view` `security` بهذا الترتيب دائماً، وفيها الاسم بالعربية والإنجليزية، الصورة، الهاتف، البريد، التوقيع والختم، الأصوات ووقت الهدوء ومدة الرسائل، الثيم وحجم الخط والعرض والتثبيت، كلمة السر والخروج بعد، الأجهزة، سجل النشاط والدخول، بياناتي.
- **الخاص:** ما يمرره النظام في `info` و`orgs` و`fields` و`custom`، ويظهر بعد الثابت تحت عنوان «خاص بـ» واسم النظام (`systemName`).

| النظام | ما يضيفه |
|---|---|
| إدارة العقارات | الدور، المنشأة، الاشتراك، ووضع الأمان لصاحب النظام |
| الصرف | الجهة والمدير المباشر، «بياناتي كمستفيد»، «الاعتماد الورقي»، ختم تأكيد الصرف |

## دوال الربط `adapter`

كل دالة اختيارية، والقسم الذي لا دالة له لا يظهر. عند الخطأ ترمي `Error` برسالة عربية تظهر للمستخدم كما هي.

| الدالة | ما يظهر بها |
|---|---|
| `load()` | يكمل بيانات المستخدم بعد الفتح: `{ photo, idleMin, idleCap, nameEn, quiet, pwAt, closeAt, signed }`. ‏`signed: false` يُظهر «التوقيع» في «ينقص حسابك» |
| `save(changes)` | زر الحفظ وتعديل الخانات. يصلها ما تغيّر فقط، في طلب واحد |
| `getSign()` | التوقيع: `{ signature, stamp, stamp2, mode, opts }`. ‏`opts`: المقاس بالمليمتر `{ signature: [40, 12], stamp: [30, 30], stamp2: [40, 15], stamp2On }`. بلا `opts` لا يُحفظ المقاس |
| `sendEmailCode(email)` و`verifyEmailCode(email, code)` | إضافة البريد وتغييره |
| `linkGoogle()` | ربط حساب Google (`user.google: true` = مربوط) |
| `changePassword(old, new)` | تغيير كلمة السر، وبعدها سؤال عن إخراج الأجهزة الأخرى |
| `sendPhoneCode(old, phone)` و`changePhone(old, phone, code)` | تغيير الهاتف: كلمة السر ثم رمز إلى البريد. الثانية تعيد الرقم الجديد. تحتاج دالة خادم من النظام، مثل `accounts` في العقارات |
| `getActivity()` | «سجل نشاطي»: `[{ at, kind, detail, ua, device_name, ip }]` والأنواع في `KIND` |
| `closeAccount(on, note)` | طلب إغلاق الحساب أو إلغاؤه. يقرأ المدير الطلبات بـ `acc_close_list` |
| `getDevices()` | «الأجهزة المسجلة»: `[{ id, device, name, ua, ip, createdAt, seenAt, current, known }]`. جلسات الجهاز الواحد تظهر سطراً واحداً |
| `endDevices(ids)` | خروج المحدد، و`null` = كل الأجهزة الأخرى. تعيد العدد |
| `nameDevice(device, name)` | تسمية الجهاز |
| `signOutOthers()` و`signOutAll()` | الخروج من الأجهزة. الأولى لا تلزم مع `getDevices` |
| `getLogins()` و`getOrgLogins()` | سجل الدخول: `[{ at, ok, ua, device, ip, name }]` |
| `push` | إشعارات الجهاز، من `AccountEngine.webPush(...)`. أو `{ why: "السبب" }` حين لا تعمل: يبقى الزر ظاهراً ومعطّلاً مع السبب |

شكل `changes`: ‏`{ name, nameEn, photo, idleMin, quiet, signature, stamp, stamp2, signMode, signOpts, fields: {}, custom: { القسم: {} } }`. الصور نص data URL، و`null` تعني الحذف.

استبدال دالة واحدة من الربط الجاهز: `{ ...AccountEngine.supabase(client, o), changePassword: myFn }`.

## خيارات `mount`

| الخيار | المعنى |
|---|---|
| `systemName` | اسم النظام في عنوان القسم الخاص |
| `tabs` | التبويبات الظاهرة ومعها معرّفات أقسامك. ما لا يُذكر يُخفى، والثابت ترتيبه واحد دائماً ثم الخاص بترتيبك |
| `nameEn: true` و`quiet: true` | خانة الاسم بالإنجليزية، وحفظ وقت الهدوء في القاعدة ليسري على كل الأجهزة (تحتاجان `sql/002`) |
| `phonePh` و`onPhone(phone)` | مثال رقم الهاتف، وما يُستدعى بعد تغييره |
| `titles` | تغيير اسم تبويب: `{ sign: 'التوقيع' }` |
| `tab` | التبويب الذي تُفتح عليه الصفحة |
| `fields` | خانات إضافية في «بياناتي»، وقيمها في `user.fields` |
| `custom` | أقسام خاصة بالنظام (أدناه) |
| `photo: false` و`nameLocked: true` | بلا صورة، والاسم للقراءة فقط |
| `sign` | `{ stamp, stamp2, mode, stampLabel, stampText, stamp2Label, help }` (`stampText`: الاسم المقترح في «ختم جاهز» للختم الأول)، و`stamp2Words: [['صُرف', 'out']]` للختم الجاهز، و`stamp2On: { def, opts: [[قيمة، اسم]] }` لمكان ظهوره |
| `idle` | `{ min, cap, def }` بالدقائق. `def: 0` = لا خروج تلقائي إلا لمن اختار مدة |
| `password` | `{ min: 8, strong: true }`: ‏strong ترفض السهلة وتشترط حروفاً وأرقاماً |
| `themes` | `{ list: [[مفتاح، اسم، لون]], value, set(key) }` |
| `widths` | `{ presets, min, max, def, set(px) }`، و0 = كامل الشاشة |
| `sounds: false` | إخفاء الأصوات |
| `install()` | زر تثبيت التطبيق |
| `orgs` و`onSwitchOrg(id)` | قائمة المنشآت، تظهر لمن له أكثر من واحدة |
| `deviceId` | معرّف هذا الجهاز لتمييزه في السجل |
| `theme` | `'light'` أو `'dark'`، أو دالة تعيد أحدهما |
| `font` | خط النظام. الافتراضي IBM Plex Sans Arabic إن كان محمّلاً في الصفحة |
| `toast(msg, type)` | رسائل النظام بدل رسائل المحرك |
| `noFoot: true` | إخفاء الشريط السفلي وتشغيل الحفظ من شريط النظام بـ `page.save()` و`page.undo()` و`onDirty(dirty, saving)` |
| `noTabs: true` | إخفاء شريط التبويبات، وعرضها في شريط النظام بـ `page.tabs` و`page.open(tab)` و`onTab` |
| `onSaved` `onEmail` `onSignedOut` `onTab` | تُستدعى بعد الحدث |

يعيد `mount`: ‏`open(tab)` `save()` `undo()` `isDirty()` `canLeave()` `setTheme(t)` `update(user)` `destroy()` `tabs`.

الألوان متغيرات CSS على العنصر: `--ae-ink` الأشرطة، `--ae-btn` الأزرار، `--ae-accent` زر الحفظ، `--ae-paper` `--ae-card` `--ae-line` `--ae-text` `--ae-sel`، ولليلي `--ae-ink-d` و`--ae-btn-d`. والمواضع: `--ae-top` ارتفاع شريط النظام العلوي، `--ae-bottom` السفلي، `--ae-min` أقل ارتفاع للصفحة.

## الأقسام الخاصة `custom`

```js
custom: [{
  id: 'paper', title: 'الاعتماد الورقي', help: 'شرح يظهر خلف ⓘ',
  into: 'security',                       // اختياري: داخل تبويب موجود بدل تبويب مستقل
  values: { on: false },                  // القيم الحالية
  fields: [
    { k: 'on', label: 'تفعيل', type: 'check' },
    { k: 'who', label: 'المسجِّل', type: 'select', opts: [['1', 'اسم']], show: v => v.on, req: 1, check: (x, v) => '' }
  ],
  validate: v => '',                      // رسالة خطأ أو فراغ
  confirm: v => '',                       // سؤال تأكيد قبل الحفظ أو فراغ
  render(el, api) { }                     // بدل fields: محتوى ترسمه أنت بشكل النظام، والحفظ بـ api.set(k, v)
}]
```

أنواع الخانات: `text` `number` `tel` `email` `select` `check` `textarea` `info`. وخيارات الخانة: `half` نصف العرض، `help` شرح، `ph` مثال، `dir: 'ltr'`، `max`، `req`، `show(v)`، `off(v)`، `check(x, v)`.

يصل القسم كاملاً في `changes.custom` إن تغيّرت فيه خانة واحدة.

## خارج الصفحة

```js
// الخروج عند الخمول، بعد الدخول. النشاط مشترك بين نوافذ المتصفح، والتنبيه قبل الخروج بدقيقة
const w = AccountEngine.idleWatch({ key: 'my-system', minutes: () => myMinutes, onTimeout: logout });
w.stop();                                   // عند الخروج العادي
// جلسة هذا الجهاز، بعد الدخول (تحتاج sql/002). onEnded: أُخرج من جهاز آخر فارجع إلى صفحة الدخول، وonReject: «لست أنا» فافتح تغيير كلمة السر
const s = AccountEngine.sessionWatch({ client, deviceId, onEnded: toLogin, onReject: () => page.changePassword() });
s.stop();                                   // عند الخروج العادي
AccountEngine.use('my-system');               // عند فتح النظام: مفتاح اختيارات هذا الجهاز
AccountEngine.isQuiet();                    // هل الآن وقت الهدوء؟ و sound('notify') يراعيه وحده
AccountEngine.sound('notify');              // أو 'ok' أو 'err': حسب اختيار المستخدم على هذا الجهاز
AccountEngine.holdMsg(el, isError, hide);   // يخفي رسالة النظام بعد المدة التي اختارها المستخدم (النجاح 6 ثوانٍ والخطأ 30)، ويتوقف والمؤشر عليها
AccountEngine.prefs('my-system').width;     // عرض الصفحات المختار، وnull = لم يختر
```

**حجم الخط:** يضع المحرك `--ae-fz` (0 أو 2 أو 4 بكسل) على الصفحة كلها. ليكبر كلام النظام معه اكتب المقاسات هكذا: `font-size: calc(14px + var(--ae-fz, 0px))`.

إشعارات الجهاز تحتاج في عامل الخدمة `sw.js`:

```js
self.addEventListener('push', e => { const d = e.data ? e.data.json() : {}; e.waitUntil(self.registration.showNotification(d.title || '', { body: d.body, dir: 'rtl', lang: 'ar', tag: d.tag, data: d.url })); });
self.addEventListener('notificationclick', e => { e.notification.close(); e.waitUntil(clients.openWindow(e.notification.data || './')); });
```

`vapidKey` نص المفتاح العام، أو دالة تجلبه من الخادم عند الضغط على «تفعيل الإشعارات». و`adapter.push.resume()` بعد كل دخول يربط الجهاز بالجلسة الجديدة.

والإرسال نفسه من خادم النظام (دالة ترسل إلى جدول `account_push`)، وليس جزءاً من المحرك. مثال كامل بلا رسوم في نظام العقارات: `supabase/031_push_send.sql` (الطابور والمجدول ومن يصله ماذا) و`supabase/functions/push` (الإرسال، والمفاتيح تُنشأ وحدها أول مرة).

## القاعدة والأمان

- الجداول `account_profile` و`account_private` و`account_config` و`account_push` و`login_attempts` مغلقة على المتصفح. كل شيء بدوال `acc_*` التي تعمل على صاحب الجلسة وحده.
- `acc_save` عملية واحدة: أي خطأ يلغي كل التغييرات. وسقف الخمول محفوظ ومطبق فيها، ويغيّره مدير النظام بـ `acc_set_idle_caps`.
- مقاس التوقيع والختم يحتاج `sql/003_sign_opts.sql` بعد 002. الصورة تُحفظ PNG شفافة بأبعاد المساحة نفسها، فيكفي النظام أن يطبعها بعرض `opts` وارتفاعه. المقاسات المشهورة في `SIGN_SIZES` و`STAMP_SIZES`، والحدود في `MM_LIM`: العرض حتى 80 والارتفاع حتى 50 مم (التوقيع 25).
- التوقيع والختم في `account_private` لصاحبهما فقط (`acc_sign_get`). طباعة توقيع شخص آخر تحتاج دالة خادم من النظام تتأكد أنه وقّع المستند نفسه.
- **كلمة السر الحالية:** الربط الجاهز يتحقق منها قبل التغيير. وللمنع من الخادم أيضاً فعّل «Require current password when changing password» في إعدادات الدخول في Supabase، أو مرّر دالة خادم مثل نظام العقارات.
- **سجل الدخول:** يقرأ من `login_attempts`، ويملؤه خادم النظام عند كل محاولة دخول. إن لم يكتب النظام فيه بقي السجل فارغاً.
- **الخروج من الأجهزة:** في Supabase يوقف تجديد الجلسة فقط، فيبقى الجهاز المفتوح يعمل حتى ساعة. ملف `002` يضيف فحصاً قبل كل طلب (`acc_check_session`) فيُرفض فوراً. المزامنة الفورية وملفات التخزين لا يمر عليهما الفحص، فأضف لجداولهما سياسة `restrictive` بـ `(select public.acc_session_ok())`.
- **زر الخروج العادي:** استعمل `signOut({ scope: 'local' })`. بلا هذا الخيار تُخرج مكتبة Supabase كل أجهزة المستخدم.
- عدّ وقت الخمول نفسه يعمل في المتصفح.
- إن كان في النظام سياسة CSP فاسمح بـ `data:` في `img-src` و`'unsafe-inline'` في `style-src`.

</div>
