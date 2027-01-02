/* إدارة المنصة: الفريق وأدواره وسجل التدقيق وعدّادات الحسابات (النقطة 33، ملف القاعدة 077).
 * الأدوار وما تسمح به يقررها الخادم وحده (private.platform_can)، وما هنا للعرض. */
window.PFUI = d => {
  const { esc, st, toast, render, openForm, closeForm, formWait, bad, srvErr, confirmOp, emptyBox, pagedBox, dtTxt, normPhone, initial, acctFn } = d;
  const ROLE = { owner: 'مالك المنصة', manager: 'مدير منصة', reviewer: 'مراجع إعلانات', editor: 'محرر محتوى', viewer: 'مشاهد مؤشرات' };
  const TIP = {
    owner: 'كل شيء، ومنه الفريق ونقل الملكية وإعدادات الأمان',
    manager: 'الإعلانات والفنيون ونصوص الصفحة والمؤشرات وسجل التدقيق',
    reviewer: 'اعتماد الإعلانات والفنيين والبلاغات وحظر الأرقام',
    editor: 'البنرات والأقسام ونصوص الصفحة والأسئلة الشائعة',
    viewer: 'قراءة المؤشرات فقط، بلا تعديل',
  };
  const ACT = { team_add: 'إنشاء حساب فريق', team_role: 'تغيير دور', team_disable: 'تعطيل حساب', team_enable: 'تفعيل حساب', team_password_reset: 'إعادة تعيين كلمة سر',
    team_password_changed: 'تغيير كلمة السر المؤقتة', owner_transfer: 'نقل الملكية', login_fails: 'دخول فاشل متكرر', set_app_sub: 'تعديل وصف النظام', set_mode: 'تغيير وضع الأمان',
    set_login_alert: 'إشعار الدخول الخاطئ', change_password: 'تغيير كلمة السر', reset_password: 'استعادة كلمة السر', change_phone: 'تغيير الجوال', set_password: 'تغيير كلمة سر مستخدم',
    set_phone: 'تغيير جوال مستخدم', create_org: 'إنشاء حساب إدارة', update_organizations: 'تعديل حساب إدارة', insert_plans: 'إضافة باقة', update_plans: 'تعديل باقة',
    delete_plans: 'حذف باقة', update_rec_modes: 'تغيير فرض المخطط', support_open: 'فتح بيانات عميل (دعم)', bootstrap: 'تجهيز النظام', set_logo: 'تغيير الشعار',
    set_letterhead: 'تغيير الترويسة', set_print: 'إعدادات الطباعة', backup_settings: 'إعدادات النسخ', backup_key: 'مفتاح النسخ', backup_open: 'فتح نسخة احتياطية' };
  const VERB = { insert: 'إضافة', update: 'تعديل', delete: 'حذف' };
  const TARGET = { memberships: 'عضوية', support_grants: 'إذن دعم', free_grants: 'مدة مجانية', payments: 'دفعة', app_config: 'إعدادات النظام', profiles: 'حساب', organizations: 'حساب إدارة', plans: 'باقة', rec_modes: 'فرض المخطط', team: 'فريق المنصة' };
  const KEY = { role: 'الدور', active: 'الحالة', text: 'النص', mode: 'الوضع', status: 'الحالة', name: 'الاسم', kind: 'النوع', demo: 'تجريبي', trial_ends_at: 'نهاية التجربة', plan_id: 'الباقة',
    units_limit: 'حد الوحدات', users_limit: 'حد المستخدمين', billing_cycle: 'دورة الفوترة', renews_on: 'موعد التجديد', sub_start: 'بدء الاشتراك', units_max: 'حد الوحدات', users_max: 'حد المستخدمين',
    price_month: 'السعر الشهري', price_year: 'السعر السنوي', price_month_usd: 'الشهري بالدولار', price_year_usd: 'السنوي بالدولار', sort: 'الترتيب', features: 'المزايا', contact: 'السعر بالتواصل',
    count: 'العدد', previous_owner: 'المالك السابق', phone: 'الجوال', from: 'من', to: 'إلى', level: 'المستوى', ends_at: 'ينتهي', revoked_at: 'أُلغي' };
  const ST = { trial: 'تجريبي', active: 'نشط', grace: 'متأخر', readonly: 'قراءة فقط', suspended: 'موقوف' };
  const val = (k, v) => v === null || v === undefined || v === '' ? 'فارغ' : k === 'role' || k === 'previous_owner' ? ROLE[v] || v : k === 'active' ? (v ? 'فعّال' : 'موقوف')
    : k === 'status' ? ST[v] || v : k === 'plan_id' ? (d.planName(v) || 'باقة') : v === true ? 'نعم' : v === false ? 'لا' : /^\d{4}-\d\d-\d\dT/.test(v) ? dtTxt(v) : String(v).slice(0, 60);
  // ملخص قبل وبعد: ما تغيّر فقط، وحتى أربع خانات
  function change(x) {
    const b = x.before || {}, a = x.after || {};
    const ks = [...new Set([...Object.keys(a), ...Object.keys(b)])].filter(k => KEY[k] && JSON.stringify(a[k]) !== JSON.stringify(b[k]));
    return ks.slice(0, 4).map(k => `${KEY[k]}: ${x.before && k in b ? 'من «' + val(k, b[k]) + '» إلى «' + val(k, a[k]) + '»' : val(k, a[k])}`).join('، ') + (ks.length > 4 ? '…' : '');
  }
  const actName = x => ACT[x.action] || (VERB[x.action] ? VERB[x.action] + ' ' + (TARGET[x.target_type] || '') : x.action);

  let S = { id: '' };
  const state = () => { if (S.id !== d.myId()) S = { id: d.myId(), team: null, log: null, met: null, err: {} }; return S; };
  const errTxt = e => e && e.code === 'PGRST202' ? 'يحتاج تحديث قاعدة البيانات (ملف 077)' : /[\u0600-\u06FF]/.test((e && e.message) || '') ? e.message : 'تعذّر الاتصال، أعد المحاولة';
  // تُطلب مرة لكل دخول، وتُطلب من جديد بعد كل تغيير
  function need(key, fn, args) {
    const s = state();
    if (s[key] || s['_' + key]) return s[key];
    s['_' + key] = true;
    d.SB().rpc(fn, args).then(r => { if (S !== s) return; s['_' + key] = false; s.err[key] = r.error ? errTxt(r.error) : ''; s[key] = r.error ? (key === 'met' ? {} : []) : r.data; if (d.here()) render(); },
      () => { if (S !== s) return; s['_' + key] = false; });
    return null;
  }
  const wait = '<p role="status">جارٍ التحميل…</p>', errBox = k => state().err[k] ? `<p class="err">${esc(state().err[k])}</p>` : '';

  const roleStatus = m => !m.active ? st('late', 'موقوف') : m.must_change ? st('vac', 'بانتظار تغيير كلمة السر') : st('ok', 'فعّال');
  function teamTab() {
    const l = need('team', 'platform_team_list'); if (!l) return wait;
    if (state().err.team) return errBox('team');
    return `<div class="bar"><button type="button" class="btn gold" data-act="pfAdd">+ عضو فريق</button></div>
      <section class="card pad"><h2>فريق المنصة</h2><p class="mute">لكل شخص حساب باسمه. لا تعدّل حسابك من هنا، ولا يبقى النظام بلا مالك.</p>
      <div class="ulist">${l.map(m => { const me = m.user_id === d.myId(); return `<button type="button" class="urow mrow" data-act="pfEdit" data-id="${esc(m.user_id)}"><span class="tb-av ink">${esc(initial(m.name || '؟'))}</span>
        <span class="mi"><b>${esc(m.name || '')}${me ? ' <small class="you">(أنت)</small>' : ''}</b><small>${esc(ROLE[m.role] || m.role)} · <bdi dir="ltr">${m.phone ? '+' + esc(m.phone) : ''}</bdi></small><small>آخر دخول: ${m.last_in ? esc(dtTxt(m.last_in)) : 'لم يدخل بعد'}</small></span>
        <span class="ms">${roleStatus(m)}</span></button>`; }).join('')}</div></section>
      <section class="card pad"><h2>ما يسمح به كل دور</h2><dl class="facts">${Object.keys(ROLE).map(k => `<div><dt>${ROLE[k]}</dt><dd>${TIP[k]}</dd></div>`).join('')}</dl></section>`;
  }
  const roleOpts = () => Object.entries(ROLE).map(([v, t]) => ({ v, t }));
  const reload = () => { const s = state(); s.team = null; s.log = null; render(); };
  function add() {
    openForm({ title: 'عضو جديد في فريق المنصة', values: { role: 'reviewer' }, saveText: 'إنشاء الحساب', fields: [
      { k: 'name', label: 'الاسم', req: 1 }, { k: 'phone', label: 'رقم الجوال (غير مسجّل لحساب آخر)', type: 'tel', req: 1 },
      { k: 'role', label: 'الدور', type: 'select', opts: roleOpts(), req: 1, full: 1 },
      { k: 'password', label: 'كلمة سر مؤقتة (8 أحرف على الأقل)، يغيّرها أول دخول', type: 'text', req: 1, full: 1 }],
      onSave: v => {
        const ph = normPhone(v.phone); if (!ph) return bad('phone', 'اكتب رقم الجوال صحيحاً مع مفتاح الدولة');
        if (v.password.length < 8) return bad('password', 'كلمة السر 8 أحرف على الأقل');
        formWait(true);
        acctFn('team_add', { name: v.name, phone: ph, role: v.role, password: v.password })
          .then(() => { closeForm(); reload(); toast('أُنشئ حساب ' + v.name + '. أعطه جواله وكلمة السر المؤقتة', 'ok'); })
          .catch(e => { formWait(false); srvErr(e.message); });
        return 'wait';
      } });
  }
  async function rpc(fn, args) { const r = await d.SB().rpc(fn, args); if (r.error) throw new Error(errTxt(r.error)); return r.data; }
  function edit(id) {
    const m = (state().team || []).find(x => x.user_id === id); if (!m) return;
    if (id === d.myId()) { toast('حسابك تعدّله من «حسابي»، ودورك يغيّره مالك آخر', 'info'); return; }
    const canOwn = m.active && !m.must_change && m.role !== 'owner';
    openForm({ title: 'عضو الفريق: ' + m.name, values: { role: m.role, active: m.active ? '1' : '0' }, fields: [
      { k: 'role', label: 'الدور', type: 'select', opts: roleOpts(), req: 1 },
      { k: 'active', label: 'الحالة', type: 'select', opts: [{ v: '1', t: 'فعّال' }, { v: '0', t: 'موقوف: يخرج من كل أجهزته ولا يدخل' }] },
      { k: 'password', label: 'كلمة سر مؤقتة جديدة (اتركها فارغة إن لم تغيّرها)', type: 'text', full: 1 }],
      extra: canOwn ? { text: 'نقل الملكية', fn: () => transfer(m) } : null,
      onSave: v => {
        const on = v.active === '1';
        if (v.password && v.password.length < 8) return bad('password', 'كلمة السر 8 أحرف على الأقل');
        if (v.role === m.role && on === m.active && !v.password) return 'لا تغيير لحفظه';
        formWait(true);
        (async () => {
          if (v.role !== m.role || on !== m.active) await rpc('platform_team_update', { p_user: id, p_role: v.role, p_active: on });
          if (v.password) await acctFn('team_password', { user_id: id, password: v.password });
        })().then(() => { closeForm(); reload(); toast('تم حفظ حساب ' + m.name + (v.password ? '، وأُخرج من أجهزته حتى يدخل بالكلمة المؤقتة' : ''), 'ok'); })
          .catch(e => { formWait(false); reload(); srvErr(e.message); });
        return 'wait';
      } });
  }
  function transfer(m) {
    confirmOp({ op: 'sec', title: 'نقل ملكية المنصة', okText: 'تأكيد النقل', rows: [['المالك الجديد', m.name], ['أنت تصير', ROLE.manager], ['تنبيه', 'لا ترجع مالكاً إلا إذا أعادها لك المالك الجديد']],
      onOk: () => rpc('platform_transfer_owner', { p_user: m.user_id }).then(() => { toast('انتقلت الملكية إلى ' + m.name, 'ok'); d.refresh(); }).catch(e => toast(e.message, 'err')) });
  }

  // من وإلى: يفلتر الخادم بتاريخ الكويت، والشخص والإجراء والعنصر من «فلترة» الجدول
  function logTab() {
    const s = state(), from = s.from || '', to = s.to || '';
    const l = need('log', 'platform_audit_list', { p_from: from || null, p_to: to || null }); if (!l) return wait;
    if (s.err.log) return errBox('log');
    const range = `<div class="fsel"><label>من تاريخ<input type="date" id="pfFrom" value="${esc(from)}"></label><label>إلى تاريخ<input type="date" id="pfTo" value="${esc(to)}"></label></div>`;
    if (!l.length) return `<h2>سجل التدقيق</h2>${range}` + emptyBox(from || to ? 'لا إجراءات في هذه المدة.' : 'لا توجد إجراءات مسجّلة بعد.', '');
    return `${range}<h2>سجل التدقيق</h2>${pagedBox(['التاريخ والوقت', 'الشخص', 'الدور', 'الإجراء', 'العنصر', 'التفاصيل قبل وبعد'],
      l.map(x => `<tr><td class="n">${esc(dtTxt(x.at))}</td><td><b>${esc(x.by_name || '')}</b></td><td>${esc(ROLE[x.by_role] || '')}</td><td>${esc(actName(x))}</td><td>${esc(x.target_name || TARGET[x.target_type] || '')}</td><td>${esc(change(x))}</td></tr>`),
      x => x, from + to, null, 'platformLog')}`;
  }
  document.addEventListener('change', e => {
    const k = { pfFrom: 'from', pfTo: 'to' }[e.target.id]; if (!k) return;
    const s = state(); s[k] = e.target.value; s.log = null; s._log = false; render();
  });

  function metrics() {
    const m = need('met', 'platform_metrics'); if (!m) return wait;
    if (state().err.met) return errBox('met');
    return `<div class="kpis sa-k">${[['clients', 'ink', 'حسابات العملاء'], ['trial', 'info', 'في التجربة'], ['active', 'ok', 'مشتركون'], ['stop', 'late', 'موقوف أو محدود']].map(([k, c, t]) => `<div class="kpi">${st(c, t)}<b>${Number(m[k]) || 0}</b></div>`).join('')}</div>`;
  }
  return { ROLE, TIP, teamTab, logTab, metrics, add, edit, clear: () => { S = { id: '' }; } };
};
