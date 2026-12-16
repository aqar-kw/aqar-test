// يطبّق الثيم ونوع العرض المحفوظين قبل رسم الصفحة لتفادي وميض لون خاطئ.
(function () {
  try {
    var t = localStorage.getItem('aqar_theme');
    if (['light', 'dark', 'gold', 'teal', 'royal', 'emerald', 'maroon', 'slate', 'rose', 'lavender', 'mauve'].indexOf(t) === -1) {
      t = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
    }
    document.documentElement.setAttribute('data-theme', t);
    var v = localStorage.getItem('aqar_view');
    document.documentElement.setAttribute('data-view', v === 'classic' ? 'classic' : 'info');
  } catch (e) {}
})();
