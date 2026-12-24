// عامل خدمة خفيف كنظام الصرف: الشبكة أولاً دائماً (لا نسخة قديمة تعلق)، ونسخة احتياطية للصفحة عند انقطاع الاتصال فقط.
// لا يخزّن أي طلب إلى قاعدة البيانات أو أي موقع آخر.
const CACHE = 'aqar-shell-v3';
self.addEventListener('install', () => { self.skipWaiting(); });
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim()));
});
// إشعارات الجهاز (ملف القاعدة 031): الضغط يفتح قائمة الإشعارات في النافذة المفتوحة، أو يفتح النظام
self.addEventListener('push', e => {
  let d = {}; try { d = e.data ? e.data.json() : {}; } catch (x) {}
  e.waitUntil(self.registration.showNotification(d.title || 'إدارة العقارات', { body: d.body || '', tag: d.tag, renotify: !!d.tag, dir: 'rtl', lang: 'ar', icon: 'icons/icon-192.png' }));
});
self.addEventListener('notificationclick', e => {
  e.notification.close();
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(l => { const w = l.find(c => c.url.startsWith(self.registration.scope) && !/-engine\//.test(c.url)); if (!w) return self.clients.openWindow('./#bell'); w.postMessage('bell'); return w.focus(); }));
});
// D8: عند حفظ ملف تُحذف نسخه بأرقام الإصدارات السابقة
self.addEventListener('fetch', e => {
  const r = e.request, u = new URL(r.url);
  if (r.method !== 'GET' || u.origin !== self.location.origin || u.searchParams.has('t')) return; // ?t= سؤال عن رقم الإصدار، لا يُحفظ
  e.respondWith(fetch(r).then(res => {
    if (res && res.ok) { const c = res.clone(); caches.open(CACHE).then(ca => ca.delete(r, { ignoreSearch: true }).then(() => ca.put(r, c))).catch(() => {}); }
    return res;
  }).catch(() => caches.match(r).then(m => m || (r.mode === 'navigate' ? caches.match('./') : undefined) || Response.error())));
});
