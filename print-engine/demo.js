// صفحة التجربة: تعرض إعدادات محرك الطباعة ببيانات مثال، وتحفظ الاختيارات على هذا الجهاز فقط.
window.settings = PrintEngine.mountSettings(document.getElementById('settings'), {
  storageKey: 'print-engine-demo',
  ui: 'tabs', // الترتيب الجديد للتجربة
  theme: matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light'
});
