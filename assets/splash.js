// شاشة التحميل (0.97.4): تغطي هيكل الصفحة حتى يجهز البرنامج. ملف صغير مستقل يعمل قبل تحميل app.js
(function () {
  var el = document.getElementById('splash'), v = (window.APP_CONFIG || {}).version || '', old = '';
  if (!el) return;
  try { old = localStorage.getItem('aqar_ver') || ''; } catch (e) {}
  if (old && old !== v) document.getElementById('spMsg').textContent = 'جارٍ تحميل التحديث…';
  // إن تعذّر التحميل أو طال لا تبقى الشاشة بلا مخرج
  var slow = setTimeout(function () {
    document.getElementById('spMsg').textContent = 'التحميل أبطأ من المعتاد، تحقق من الإنترنت';
    document.getElementById('spRetry').hidden = false;
  }, 45000);
  document.getElementById('spRetry').onclick = function () { location.reload(); };
  window.splashDone = function () {
    window.splashDone = null; clearTimeout(slow); el.parentNode.removeChild(el);
    try { localStorage.setItem('aqar_ver', v); } catch (e) {}
  };
})();
