/*
 * ملف الإعدادات الوحيد للموقع.
 * لعمل نسخة إنتاج أو موقع خاص لعميل: انسخ المستودع وعدّل هذا الملف فقط
 * (الاسم، الشعار، الألوان، العملة، ومفاتيح قاعدة البيانات).
 */
window.APP_CONFIG = {
  // رقم الإصدار، يُحدَّث مع كل تحديث ويُسجَّل في CHANGELOG.md
  version: '0.13.1',
  versionDate: '2026-12-20',

  // بيئة الموقع: 'test' لموقع التجربة، 'production' لموقع الإنتاج
  env: 'test',

  // الهوية
  brandName: 'إدارة العقارات',
  brandSub: 'نظام إدارة العقارات',
  logo: 'assets/logo.svg',          // مسار صورة الشعار مثل 'assets/logo.png'، فارغ = مربع "الشعار"

  // الألوان الأساسية (اختياري): تُطبَّق فوق ألوان الثيم
  colors: {
    ink: '',           // لون الشريط العلوي، الافتراضي #1B2733
    accent: ''         // لون زر "إضافة عقار"، الافتراضي #D4AF37
  },

  // لون رأس بطاقة كل نوع عقار (اختياري)، مثال: { inv: '#2E5F8A', com: '#1B2733' }
  // الأنواع: res سكني، inv استثماري، com تجاري، mix سكني تجاري، chalet شاليه، farm مزرعة/جاخور، ind صناعي/مخازن، craft حرفي
  typeColors: {},

  // الشريط السفلي: أرقام الدعم الفني (واتساب) كما في نظام الصرف
  support: {
    label: 'للدعم الفني',
    numbers: ['00201223800399', '0096598937472']
  },

  // صاحب النظام: اسمه (للمستخدم الأول)
  owner: { name: 'صاحب النظام' },

  // ساعات العمل على النظام كما في نظام الصرف: تظهر لمالك النظام وحده بجانب رقم الإصدار.
  // تقدير = وقت المحادثات + 25% للتجربة. تُحدَّث مع كل إصدار: base حتى تاريخ at، وextra بعده، وhours المجموع.
  // ويمكن للمالك إضافة تعديل يدوي من الإعدادات.
  work: { hours: 56, base: 22, extra: 34, at: '2026-12-16', since: '2026-12-13' },

  // المساعد الذكي (كما في نظام الصرف): الصفحة لا تحمل مفتاح الذكاء الاصطناعي، بل ترسل السؤال إلى مسار n8n
  // على خادم الشركة، وهو يحمل المفتاح ويقرأ ملف المعرفة «دليل-المساعد.md» ويعيد الجواب.
  // webhook فارغ = لا تظهر فقاعة المساعد. token يمنع الاستعمال العابر فقط (ظاهر في الصفحة)،
  // ويجب أن يطابق TOKEN في عقدة «تحقق وتنقية» داخل مسار n8n.
  assistant: {
    webhook: 'https://vmi3593541.contaboserver.net/webhook/aqar-assistant',
    token: '4fc5a542b1084d6dcaac107b406bb70f'
  },

  // العملة
  currency: 'د.ك',
  decimals: 3,

  // قاعدة البيانات (Supabase). فارغة = وضع محلي بلا تسجيل دخول حقيقي، والبيانات في هذا المتصفح فقط.
  // anonKey هو المفتاح العام فقط (آمن في الموقع لأن صلاحيات RLS تحمي البيانات). لا تضع هنا مفتاح الخدمة السري أبداً.
  supabase: {
    url: 'https://tuloezgbskdlxjvbdcyp.supabase.co',
    anonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InR1bG9lemdic2tkbHhqdmJkY3lwIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTczNTI4MjQsImV4cCI6MjExMjkyODgyNH0.ol40PuAM_WVaFxxOBaI9vCiwb1LdVAxM-ZgHdAkPgVc'
  },

  // طرق الدخول الإضافية. google: true بعد إعداد مفتاح Google في Supabase (Authentication > Providers > Google)
  auth: { google: false },

  // مفتاح التخزين المحلي، غيّره لكل عميل حتى لا تختلط البيانات على نفس الجهاز
  storageKey: 'aqar-test-v1'
};
