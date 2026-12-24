// صفحة التجربة: المحرك نفسه بإعداد نظامين. البيانات أمثلة، والحفظ في ذاكرة الصفحة فقط ويضيع عند إعادة فتحها.
// كلمة السر الحالية في التجربة: 12345678، ورمز البريد: 123456
(function () {
  const wait = ms => new Promise(r => setTimeout(r, ms));
  const UA = { ip: 'Mozilla/5.0 (iPhone) CriOS/131', pc: 'Mozilla/5.0 (Windows NT 10.0) Chrome/131 Safari/537', an: 'Mozilla/5.0 (Linux; Android 14; SM-S918B) SamsungBrowser/27 Chrome/125' };
  const ago = h => new Date(Date.now() - h * 36e5).toISOString();
  const logins = n => Array.from({ length: n }, (_, i) => ({ at: ago(i * 9 + 1), ok: i % 6 !== 3, ua: [navigator.userAgent, UA.pc, UA.an, UA.ip][i % 4], device: i % 4 ? 'other' : 'demo', ip: `192.0.2.${10 + i % 5}`, name: ['مدير تجريبي', 'محاسب تجريبي', 'حارس تجريبي'][i % 3] }));

  function memory(sign) { // يقوم مقام الخادم
    let pass = '12345678', on = false, ev = ['new'];
    const acts = [['new_device', 6, UA.ip], ['photo', 30], ['sign', 52], ['devices_out', 80, '', '2'], ['password', 900], ['email', 1400]].map(([kind, h, ua, detail]) => ({ at: ago(h), kind, detail, ua: ua || navigator.userAgent, ip: '192.0.2.10' }));
    const log = (kind, detail) => acts.unshift({ at: ago(0), kind, detail, ua: navigator.userAgent, ip: '192.0.2.10' });
    let devs = [['demo', '', navigator.userAgent, 0, 5, true], ['d2', 'هاتف المكتب', UA.an, 2, 70, true], ['d3', '', UA.pc, 30, 400, true], ['d4', '', UA.ip, 5, 6, false]]
      .map(([device, name, ua, seen, at, known], i) => ({ id: 's' + i, device, name, ua, ip: `192.0.2.${10 + i}`, seenAt: ago(seen), createdAt: ago(at), current: !i, known }));
    return {
      getDevices: async () => { await wait(300); return devs.map(d => ({ ...d })); },
      endDevices: async ids => { await wait(300); const n = devs.length; devs = devs.filter(d => d.current || (ids && !ids.includes(d.id))); if (n > devs.length) log('devices_out', String(n - devs.length)); return n - devs.length; },
      getActivity: async () => { await wait(300); return acts.map(x => ({ ...x })); },
      closeAccount: async on => { await wait(300); log(on ? 'close_on' : 'close_off'); },
      sendPhoneCode: async (p, ph) => { await wait(400); if (p !== pass) throw new Error('كلمة السر الحالية غير صحيحة'); }, changePhone: async (p, ph, c) => { await wait(400); if (c !== '123456') throw new Error('الرمز غير صحيح. رمز التجربة 123456'); log('phone'); return ph; },
      nameDevice: async (k, name) => { await wait(200); devs.forEach(d => { if (d.device === k) d.name = name; }); },
      save: async () => { await wait(500); }, getSign: async () => { await wait(300); return { ...sign }; },
      changePassword: async (a, b) => { await wait(500); if (a !== pass) throw new Error('كلمة السر الحالية غير صحيحة'); pass = b; log('password'); },
      sendEmailCode: async () => { await wait(400); }, verifyEmailCode: async (e, c) => { await wait(400); if (c !== '123456') throw new Error('الرمز غير صحيح. رمز التجربة 123456'); },
      signOutOthers: () => wait(400), signOutAll: () => wait(400), getLogins: async () => { await wait(400); return logins(23); },
      push: { events: [], status: async () => on ? 'on' : 'off', enable: async () => { await wait(300); on = true; }, disable: async () => { await wait(300); on = false; }, getEvents: async () => ev, setEvents: async l => { ev = l; } }
    };
  }
  const people = [['', 'اختر المسجِّل'], ['1', 'محاسب تجريبي'], ['2', 'سكرتير تجريبي'], ['3', 'مشرف تجريبي']];
  const S = {
    sarf() {
      const a = memory({ mode: 'fixed' });
      a.push.events = [['new', 'طلب جديد'], ['approve', 'اعتماد مقبول'], ['reject', 'رفض طلب'], ['paid', 'تم الصرف']]; a.linkGoogle = async () => { await wait(300); throw new Error('ربط Google غير متاح في صفحة التجربة'); };
      return {
        adapter: a, user: { name: 'معتمد تجريبي', phone: '+965 00000000', email: 'user@example.com', idleMin: 30, nameEn: 'Demo Approver', pwAt: ago(900), signed: true, photo: null }, systemName: 'نظام الصرف', nameEn: true,
        info: [['الدور', 'مدير إدارة'], ['الجهة التابع لها', 'إدارة المشاريع'], ['المدير المباشر', 'مدير تنفيذي تجريبي']],
        sign: { stamp: true, stampText: 'شركة المثال للإدارة', stamp2: true, mode: true, stamp2Label: 'ختم تأكيد الصرف' }, idle: { min: 5, cap: 60, def: 30 }, widths: {},
        tabs: ['me', 'benef', 'sign', 'paper', 'alerts', 'view', 'security'],
        custom: [
          { id: 'benef', title: 'بياناتي كمستفيد', help: 'تُستخدم تلقائياً عند طلبات مثل الراتب، فلا تكتبها في كل طلب.', values: {}, fields: [
            { k: 'iban', label: 'رقم الآيبان', dir: 'ltr', ph: 'KW00 XXXX XXXX', max: 34, req: 1, check: v => /^[A-Z]{2}\d{2}[A-Z0-9 ]{11,30}$/i.test(v) ? '' : 'رقم الآيبان غير صحيح' },
            { k: 'civil', label: 'الرقم المدني', type: 'number', max: 12, half: 1, check: v => /^\d{12}$/.test(v) ? '' : 'الرقم المدني 12 رقماً' }] },
          { id: 'paper', title: 'الاعتماد الورقي', help: 'توقّع على الطلب المطبوع، ويسجّل اعتمادك في النظام أحد المسجِّلين بإرفاق الورقة الموقعة.', values: { on: false }, fields: [
            { k: 'on', label: 'تفعيل الاعتماد الورقي', type: 'check' },
            { k: 'p1', label: 'المسجِّل الأول', type: 'select', opts: people, show: v => v.on, req: 1 }, { k: 'p2', label: 'المسجِّل الثاني', type: 'select', opts: people, show: v => v.on, check: (x, v) => x === v.p1 ? 'اختر شخصاً مختلفاً' : '' }] }]
      };
    },
    aqar() {
      const a = memory({ mode: 'fixed' });
      a.push.events = [['late', 'إيجار متأخر'], ['end', 'عقد ينتهي'], ['mnt', 'طلب صيانة']]; a.getOrgLogins = async () => { await wait(500); return logins(40); };
      return {
        adapter: a, user: { name: 'مدير تجريبي', phone: '+965 00000000', email: '', pwAt: ago(900), signed: false }, systemName: 'نظام إدارة العقارات', nameEn: true,
        info: [['الدور', 'مدير المنشأة'], ['الاشتراك', 'تجربة مجانية']],
        orgs: [{ id: '1', name: 'مكتب تجريبي لإدارة العقارات', current: true }, { id: '2', name: 'مالك تجريبي' }], onSwitchOrg: () => start(),
        sign: { stamp: true, stampText: 'شركة المثال للإدارة', stampLabel: 'الختم الشخصي', stamp2: true, stamp2Label: 'ختم الحالة', stamp2Words: [['صُرف', 'out'], ['مدفوع', 'in'], ['استُلم', 'in']], stamp2On: { def: 'out', opts: [['out', 'سندات الصرف'], ['in', 'سندات القبض'], ['all', 'الاثنين']] } }, idle: { min: 5, cap: 120, def: 30 }, password: { min: 8, strong: true }, install: () => alert('في النظام الفعلي يظهر هنا تثبيت التطبيق'), orgLogTitle: 'سجل دخول مستخدمي المنشأة',
        custom: [{ id: 'mode', into: 'security', title: 'وضع الأمان للنظام كله', help: 'لصاحب النظام فقط. مثال على قسم خاص داخل تبويب موجود.', values: { mode: 'dev' }, fields: [
          { k: 'mode', label: 'الوضع', type: 'select', opts: [['dev', 'تجربة وتطوير (سهل)'], ['prod', 'تشغيل فعلي (مشدد)']] }], confirm: v => v.mode === 'prod' ? 'يُطبَّق على كل المستخدمين: قفل أسرع وكلمة سر أقوى.' : '' }]
      };
    }
  };
  let sys = 'sarf', theme = matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light', page = null;
  const THEMES = [['light', 'نهاري', '#F7F6F2'], ['dark', 'ليلي', '#10161D']];
  const paint = () => { document.documentElement.classList.toggle('dark', theme === 'dark'); document.querySelectorAll('[data-sys]').forEach(b => { b.classList.toggle('on', b.dataset.sys === sys); b.setAttribute('aria-pressed', b.dataset.sys === sys); }); document.getElementById('dark').textContent = theme === 'dark' ? 'نهاري' : 'ليلي'; };
  function start() {
    if (page) page.destroy(); paint(); const c = S[sys]();
    page = window.demoPage = AccountEngine.mount(document.getElementById('account'), { ...c, storageKey: 'account-engine-demo', theme, deviceId: 'demo', onSignedOut: start, themes: { list: THEMES, value: theme, set: t => { theme = t; paint(); } } });
  }
  document.querySelectorAll('[data-sys]').forEach(b => b.addEventListener('click', async () => { if (b.dataset.sys !== sys && await page.canLeave()) { sys = b.dataset.sys; start(); scrollTo(0, 0); } }));
  document.getElementById('dark').addEventListener('click', async () => { theme = theme === 'dark' ? 'light' : 'dark'; paint(); page.setTheme(theme); });
  start();
})();
