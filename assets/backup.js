/* النسخ الاحتياطي بموعد ثابت (النقطة 30): تبويب في لوحة صاحب النظام.
 * المفتاح الخاص يُنشأ هنا وينزل ملفاً، ولا يُرسل ولا يُحفظ في أي مكان. تجربة الاسترجاع تفك النسخة في هذا المتصفح
 * وتحمّلها في قاعدة بيانات مؤقتة داخله (لا تمس الموقع)، وتختفي بإغلاق الصفحة. */
(() => {
'use strict';
window.BKUI = d => {
  const { CFG, esc, st, toast, render, confirmOp, openForm, closeForm, pagedBox, whenTxt, zipBlob, here } = d;
  const SB = { rpc: (...a) => d.SB.rpc(...a), get auth() { return d.SB.auth; } };
  let S = null, ERR = '', busy = false, LOG = [], IMG = null, CONN = null;
  const FN = () => CFG.supabase.url + '/functions/v1/backup';
  const sha = async b => [...new Uint8Array(await crypto.subtle.digest('SHA-256', b))].map(x => x.toString(16).padStart(2, '0')).join('');
  const size = n => n == null ? '' : n < 1048576 ? Math.max(1, Math.round(n / 1024)) + ' ك.ب' : (n / 1048576).toFixed(1) + ' ميجا';
  const save = (blob, name) => { const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = name; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 60000); };
  const errTxt = e => String(e && e.message || e || 'حاول مرة أخرى');
  const draw = () => { if (here()) render(); };

  async function load() {
    const r = await SB.rpc('sa_backup_state');
    if (r.error) { ERR = /sa_backup_state|schema cache|does not exist/.test(r.error.message) ? 'يحتاج تشغيل ملف القاعدة 068 أولاً.' : r.error.message; S = S || false; }
    else { ERR = ''; S = r.data; }
    draw();
  }
  async function call(action, body = {}) {
    const tok = (await SB.auth.getSession()).data.session?.access_token;
    let r; try { r = await fetch(FN() + (CFG.supabase.functionRegion ? '?forceFunctionRegion=' + CFG.supabase.functionRegion : ''), { method: 'POST', headers: { 'Content-Type': 'application/json', apikey: CFG.supabase.anonKey, Authorization: 'Bearer ' + tok }, body: JSON.stringify({ action, ...body }) }); }
    catch (e) { throw new Error('تعذّر الاتصال بدالة النسخ. تأكد من نشرها ومن الإنترنت'); }
    if (action === 'get' && r.ok) return new Uint8Array(await r.arrayBuffer());
    const j = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(j.error || (r.status === 404 ? 'دالة النسخ غير منشورة بعد' : 'خطأ من الخادم (' + r.status + ')'));
    return j;
  }
  async function fetchObj(o) {
    const b = await call('get', { key: o.k });
    if (await sha(b) !== o.h) throw new Error('الملف ' + o.k + ' لا يطابق بصمته المسجلة');
    return b;
  }

  /* ---------- المفتاح ---------- */
  const readIdentity = async file => {
    const k = (await file.text()).split(/\s+/).find(x => x.startsWith('AGE-SECRET-KEY-1'));
    if (!k) throw new Error('هذا ليس ملف مفتاح النسخ');
    return { id: k, pub: await AGE.identityToRecipient(k) };
  };
  const fpOf = async pub => (await sha(new TextEncoder().encode(pub))).slice(0, 12);
  let NEWKEY = null;
  async function keyMake() {
    const id = await AGE.generateIdentity(), pub = await AGE.identityToRecipient(id), fp = await fpOf(pub);
    NEWKEY = { pub, fp };
    save(new Blob(['# مفتاح النسخ الاحتياطي، البصمة ' + fp + '\n# من يملك هذا الملف يفتح النسخ. ومن يفقده لا يفتحها أبداً.\n' + id + '\n'], { type: 'text/plain' }), 'backup-key-' + fp + '.txt');
    draw(); toast('نزل ملف المفتاح. احفظه ثم اختره للتأكيد', 'info');
  }
  async function keyConfirm(file) {
    try {
      const { pub } = await readIdentity(file);
      if (!NEWKEY || pub !== NEWKEY.pub) throw new Error('هذا ليس ملف المفتاح الذي نزل الآن');
      const r = await SB.rpc('sa_backup_key', { p_public: NEWKEY.pub, p_fp: NEWKEY.fp });
      if (r.error) throw new Error(r.error.message);
      NEWKEY = null; toast('حُفظ القفل العام. المفتاح الخاص عندك وحدك', 'ok'); await load();
    } catch (e) { toast(errTxt(e), 'err'); }
  }
  function keyNew() {
    if (!S.settings.public_key) { keyMake(); return; }
    confirmOp({ op: 'edit', title: 'إنشاء مفتاح جديد', okText: 'إنشاء مفتاح جديد', rows: [['المفتاح الحالي', S.settings.key_fp], ['تنبيه', 'النسخ السابقة لا تُفتح إلا بالمفتاح القديم، فاحتفظ به'], ['المرفقات', 'تُرفع كلها من جديد بالمفتاح الجديد']], onOk: keyMake });
  }

  /* ---------- الإعدادات ---------- */
  function settings() {
    const s = S.settings;
    openForm({ title: 'إعدادات النسخ الاحتياطي', values: { keep_daily: s.keep_daily, keep_monthly: s.keep_monthly, endpoint: s.endpoint || '', bucket: s.bucket || '' }, fields: [
      { k: 'keep_daily', label: 'نسخ يومية تبقى', type: 'number', req: 1 }, { k: 'keep_monthly', label: 'نسخ شهرية تبقى', type: 'number', req: 1 },
      { k: 'endpoint', label: 'عنوان المخزن (S3 API)', full: 1 }, { k: 'bucket', label: 'اسم المخزن', full: 1 }],
    onSave: v => {
      SB.rpc('sa_backup_save', { p_keep_daily: +v.keep_daily, p_keep_monthly: +v.keep_monthly, p_endpoint: String(v.endpoint || '').trim().replace(/\/+$/, ''), p_bucket: String(v.bucket || '').trim(), p_fn_url: FN() })
        .then(r => { if (r.error) { toast('تعذّر الحفظ: ' + r.error.message, 'err'); return; } closeForm(); CONN = null; toast('حُفظت إعدادات النسخ', 'ok'); load(); });
      return 'wait';
    } });
  }

  async function now() {
    if (busy) return; busy = true; draw();
    try { await call('now'); toast('بدأت النسخة. تظهر نتيجتها في السجل خلال دقائق', 'ok'); } catch (e) { toast(errTxt(e), 'err'); }
    busy = false; await load(); watch(0);
  }
  // يتابع السجل ما دامت نسخة قيد التنفيذ
  let tm = 0;
  function watch(n) { clearTimeout(tm); if (n < 60 && here() && S && S.runs.some(r => r.status === 'queued' || r.status === 'running')) tm = setTimeout(async () => { await load(); watch(n + 1); }, 10000); }
  async function test() {
    CONN = { wait: 1 }; draw();
    try { CONN = await call('status'); } catch (e) { CONN = { err: errTxt(e) }; }
    draw();
  }

  /* ---------- التنزيل: الملفات كما هي مشفرة في ملف واحد ---------- */
  async function download(id) {
    if (busy) return; busy = true; toast('جارٍ التنزيل…', 'info');
    try {
      const r = await SB.rpc('sa_backup_objects', { p_run: id }); if (r.error) throw new Error(r.error.message);
      const out = [];
      for (const o of r.data) out.push({ name: o.k, data: await fetchObj(o) });
      const run = S.runs.find(x => x.id === id);
      save(zipBlob(out), 'backup-' + (run.finished_at || '').slice(0, 10) + '-' + id.slice(0, 8) + '.zip');
      toast('نزلت النسخة مشفرة. تُفتح بمفتاحك', 'ok');
    } catch (e) { toast(errTxt(e), 'err'); }
    busy = false;
  }

  /* ---------- تجربة الاسترجاع ---------- */
  const gunzip = async b => new Uint8Array(await new Response(new Blob([b]).stream().pipeThrough(new DecompressionStream('gzip'))).arrayBuffer());
  function untar(b) {
    const T = new TextDecoder(), out = new Map(), str = (p, n) => T.decode(b.subarray(p, p + n)).replace(/\0[\s\S]*$/, '');
    for (let p = 0; p + 512 <= b.length;) {
      const name = str(p, 100); if (!name) break;
      const len = parseInt(str(p + 124, 12).trim() || '0', 8), type = str(p + 156, 1);
      if (!type || type === '0') out.set(name.replace(/^\.\//, ''), b.subarray(p + 512, p + 512 + len));
      p += 512 + Math.ceil(len / 512) * 512;
    }
    return out;
  }
  const q = s => '"' + String(s).replace(/"/g, '""') + '"';
  async function loadDb(tar, manifest, say) {
    const { PGlite } = await import(new URL('assets/vendor/pglite/pglite.js', document.baseURI).href);
    const db = await PGlite.create();
    try {
      await db.exec("set timezone to 'UTC'; set synchronize_seqscans to off; create schema if not exists private; create schema if not exists auth; create schema if not exists storage;");
      // كل مخطط في النسخة يُنشأ قبل جداوله (مثل supabase_migrations)
      for (const s of new Set(manifest.tables.map(t => t.s))) await db.exec('create schema if not exists ' + q(s));
      const bad = []; let rows = 0, i = 0;
      for (const t of manifest.tables) {
        say('تحميل الجداول ' + (++i) + ' من ' + manifest.tables.length);
        // سطر بسطر ودفعة بدفعة: الجدول الكبير (سجل العمليات) لا يُحمَّل نصاً واحداً في ذاكرة المتصفح
        const name = q(t.s) + '.' + q(t.t), data = tar.get(t.file), T = new TextDecoder();
        if (await sha(data) !== t.sha256) { bad.push(t.s + '.' + t.t + ': الملف تالف'); continue; }
        let pos = 0;
        const next = max => { const out = []; while (pos < data.length && out.length < max) { let e = data.indexOf(10, pos); if (e < 0) e = data.length; out.push(T.decode(data.subarray(pos, e))); pos = e + 1; } return out; };
        try {
          await db.exec('create unlogged table ' + name + ' (' + (t.cols || []).map(c => q(c[0]) + ' ' + c[1]).join(', ') + ')');
          for (let a = next(500); a.length; a = next(500)) await db.query('insert into ' + name + ' select * from json_populate_recordset(null::' + name + ', $1::text::json)', ['[' + a.join(',') + ']']);
          // ما في القاعدة المؤقتة يجب أن يطابق ما كان في الأصل حرفاً بحرف وبنفس الترتيب
          let n = 0, same = true; pos = 0;
          await db.exec('begin; declare bkc no scroll cursor for select to_jsonb(x)::text j from ' + name + ' x');
          for (;;) {
            const got = (await db.query('fetch 500 from bkc')).rows; if (!got.length) break;
            const want = next(got.length);
            got.forEach((r, k) => { if (r.j !== want[k]) same = false; }); n += got.length;
          }
          await db.exec('commit; drop table ' + name);
          if (n !== t.rows) bad.push(t.s + '.' + t.t + ': الصفوف ' + n + ' من ' + t.rows);
          else if (!same) bad.push(t.s + '.' + t.t + ': المحتوى مختلف');
          rows += n;
        } catch (e) { bad.push(t.s + '.' + t.t + ': ' + errTxt(e).slice(0, 120)); await db.exec('rollback').catch(() => {}); }
      }
      return { bad, rows };
    } finally { await db.close(); }
  }
  async function restore(id, file) {
    if (busy) return; busy = true; const t0 = performance.now(); LOG = []; IMG = null;
    const say = t => { LOG = [...LOG.filter(x => !x.live), { t, live: 1 }]; draw(); }, done = (ok, t) => { LOG = [...LOG.filter(x => !x.live), { ok, t }]; draw(); };
    let bad = [], detail = {}, started = false;
    try {
      const { id: identity, pub } = await readIdentity(file), run = S.runs.find(x => x.id === id);
      if (await fpOf(pub) !== run.key_fp) throw new Error('هذا المفتاح لا يخص هذه النسخة (بصمتها ' + run.key_fp + ')');
      done(true, 'المفتاح يخص النسخة');
      const dec = async b => { const x = new AGE.Decrypter(); x.addIdentity(identity); return x.decrypt(b); };
      const r = await SB.rpc('sa_backup_objects', { p_run: id }); if (r.error) throw new Error(r.error.message);
      started = true;
      say('تنزيل النسخة');
      const byKey = new Map(r.data.map(o => [o.k, o])), tar = untar(await gunzip(await dec(await fetchObj(r.data.find(o => o.k.startsWith('d/'))))));
      const m = JSON.parse(new TextDecoder().decode(tar.get('manifest.json')));
      done(true, 'فُكّت النسخة على هذا الجهاز');
      const res = await loadDb(tar, m, say); bad = res.bad;
      done(!bad.length, bad.length ? 'جداول لم تطابق: ' + bad.length : 'الجداول ' + m.tables.length + '، الصفوف ' + res.rows + '، كلها مطابقة للأصل');
      let n = 0, miss = 0, shown = false;
      for (const f of m.files) {
        say('فتح المرفقات ' + (++n) + ' من ' + m.files.length);
        try {
          const plain = await dec(await fetchObj(byKey.get(f.obj)));
          if (await sha(plain) !== f.sha256) throw new Error('بصمة مختلفة');
          if (!shown && /^(image\/(jpeg|png|webp)|application\/pdf)$/.test(f.type || '')) { shown = true; IMG = { url: URL.createObjectURL(new Blob([plain], { type: f.type })), pdf: f.type === 'application/pdf', name: f.name.split('/').pop() }; }
        } catch (e) { miss++; bad.push('مرفق ' + f.name.split('/').pop() + ': ' + errTxt(e).slice(0, 100)); }
      }
      done(!miss, miss ? 'مرفقات لم تُفتح: ' + miss : m.files.length ? 'المرفقات ' + m.files.length + '، كلها تُفتح ومطابقة' : 'لا مرفقات في هذه النسخة');
      detail = { tables: m.tables.length, rows: res.rows, files: m.files.length, bad: bad.slice(0, 20), bad_count: bad.length };
    } catch (e) { bad.push(errTxt(e)); done(false, errTxt(e)); detail = { bad, bad_count: bad.length }; }
    // مفتاح خاطئ أو ملف غير مفتاح لا يُسجَّل تجربةً فاشلة
    if (started) {
      const ms = Math.round(performance.now() - t0), r = await SB.rpc('sa_backup_restore_log', { p_run: id, p_ok: !bad.length, p_ms: ms, p_detail: detail });
      done(!bad.length, r.error ? 'تعذّر تسجيل النتيجة: ' + r.error.message : (bad.length ? 'فشلت التجربة' : 'نجحت التجربة') + ' خلال ' + Math.ceil(ms / 1000) + ' ثانية، وسُجلت');
    }
    busy = false; await load();
  }

  /* ---------- العرض ---------- */
  const STAT = { queued: ['info', 'تنتظر'], running: ['info', 'قيد التنفيذ'], ok: ['ok', 'ناجحة'], failed: ['late', 'فاشلة'] };
  function html() {
    if (S === null) { load().then(() => watch(0)); return '<section class="card pad"><p>جارٍ التحميل…</p></section>'; }
    if (!S) return '<section class="card pad"><p>' + esc(ERR) + '</p><button type="button" class="btn alt" data-bk="reload">إعادة المحاولة</button></section>';
    const s = S.settings, set = s.public_key && s.endpoint && s.bucket;
    const lastOk = S.runs.find(r => r.status === 'ok' && !r.deleted_at);
    const old = (t, h) => !t || Date.now() - new Date(t) > h * 36e5;
    const kpi = (k, t, v) => '<div class="kpi">' + st(k, t) + '<b>' + esc(v) + '</b></div>';
    const bar = '<div class="bar"><button type="button" class="btn gold" data-bk="now"' + (set && !busy ? '' : ' aria-disabled="true" data-why="' + (busy ? 'انتظر انتهاء العملية' : 'أنشئ المفتاح وحدّد المخزن أولاً') + '"') + '>نسخة الآن</button>' +
      (lastOk && !busy ? '<label class="btn">تجربة استرجاع<input type="file" data-bkfile="restore" data-id="' + esc(lastOk.id) + '" hidden></label>' : '') +
      '<button type="button" class="btn alt" data-bk="settings">إعدادات النسخ</button><button type="button" class="btn alt" data-bk="test">فحص الاتصال</button></div>';
    const cards = '<div class="kpis sa-k">' +
      kpi(lastOk && !old(S.last_ok, 26) ? 'ok' : 'late', 'آخر نسخة ناجحة', S.last_ok ? whenTxt(S.last_ok).slice(0, 10) : 'لا توجد بعد') +
      kpi(S.last_restore && !old(S.last_restore, 24 * 31) ? 'ok' : 'late', 'آخر تجربة استرجاع', S.last_restore ? whenTxt(S.last_restore).slice(0, 10) : 'لا توجد بعد') +
      kpi(s.public_key ? 'ok' : 'late', 'مفتاحك', s.public_key ? 'جاهز' : 'لم يُنشأ') +
      kpi(s.endpoint && s.bucket ? 'ok' : 'late', 'المخزن', s.bucket || 'غير محدد') + '</div>';
    const conn = !CONN ? '' : '<p>' + (CONN.wait ? 'جارٍ الفحص…' : CONN.err ? st('late', CONN.err) : st(CONN.store ? 'ok' : 'late', CONN.store ? 'المخزن يرد' : 'المخزن لا يرد' + (CONN.storeError ? ': ' + CONN.storeError : '')) + ' &nbsp; ' + st(CONN.gh ? 'ok' : 'late', CONN.gh ? 'مهمة النسخ جاهزة للتشغيل' : 'رمز تشغيل المهمة غير صالح')) + '</p>';
    const key = '<section class="card pad"><h2>مفتاح التشفير</h2><p class="mute">ينزل ملفاً على جهازك ولا يُحفظ في النظام. احفظ نسختين في مكانين خارج المخزن.</p>' + (s.key_fp ? '<p class="mute">بصمة المفتاح المعتمد: <b dir="ltr">' + esc(s.key_fp) + '</b></p>' : '') +
      (NEWKEY ? '<p>' + st('vac', 'احفظ الملف backup-key-' + NEWKEY.fp + '.txt ثم اختره لتأكيد أنه محفوظ') + '</p><div class="acts"><label class="btn">تأكيد الملف<input type="file" data-bkfile="key" hidden></label></div>'
        : '<div class="acts"><button type="button" class="btn alt" data-bk="key">' + (s.public_key ? 'مفتاح جديد' : 'إنشاء المفتاح') + '</button><a class="btn alt" href="tools/backup/decrypt.html" download="decrypt.html">أداة الفك</a></div>') +
      (!S.devices ? '<p class="note">' + st('vac', 'فعّل الإشعارات على جهازك من «حسابي» حتى يصلك تنبيه الفشل') + '</p>' : '') + '</section>';
    const prog = !LOG.length ? '' : '<section class="card pad"><h2>تجربة الاسترجاع</h2>' + LOG.map(x => '<p style="margin:0 0 6px">' + st(x.live ? 'info' : x.ok ? 'ok' : 'late', x.t) + '</p>').join('') +
      (IMG ? (IMG.pdf ? '<a class="btn alt" href="' + IMG.url + '" target="_blank" rel="noopener">فتح المرفق ' + esc(IMG.name) + '</a>' : '<p class="mute">مرفق من النسخة بعد فكها:</p><img alt="' + esc(IMG.name) + '" src="' + IMG.url + '" style="max-width:100%;max-height:320px">') : '') + '</section>';
    const runs = !S.runs.length ? '<p class="mute">لا توجد نسخ بعد.</p>' : pagedBox(['التاريخ', 'النوع', 'الحالة', 'الحجم', 'المرفقات', 'السبب', ''], S.runs, r => {
      const live = r.status === 'ok' && !r.deleted_at;
      return '<tr><td class="n">' + esc(whenTxt(r.finished_at || r.requested_at)) + '</td><td>' + (r.kind === 'manual' ? 'يدوية' : 'مجدولة') + '</td><td>' + (r.deleted_at ? st('info', r.status === 'ok' ? 'حُذفت بالاحتفاظ' : 'فاشلة ونُظفت') : st(...STAT[r.status])) +
        '</td><td class="n">' + esc(size(r.size == null ? null : r.size + (r.files_bytes || 0))) + '</td><td class="n">' + esc(r.files_count ?? '') + '</td><td>' + esc(r.error || '') + '</td><td>' +
        (live ? '<button type="button" class="btn sm alt" data-bk="dl" data-id="' + esc(r.id) + '">تنزيل</button> <label class="btn sm alt">استرجاع<input type="file" data-bkfile="restore" data-id="' + esc(r.id) + '" hidden></label>' : '') + '</td></tr>';
    }, 'bk', null, 'backupRuns');
    const checks = !S.checks.length ? '<p class="mute">لا توجد فحوص بعد.</p>' : pagedBox(['التاريخ', 'الفحص', 'النتيجة', 'المدة', 'التفاصيل'], S.checks, c => {
      const x = c.detail || {};
      return '<tr><td class="n">' + esc(whenTxt(c.at)) + '</td><td>' + (c.kind === 'restore' ? 'تجربة استرجاع' : 'سلامة شهرية') + '</td><td>' + st(c.ok ? 'ok' : 'late', c.ok ? 'ناجح' : 'يوجد اختلاف') + '</td><td class="n">' + esc(c.ms == null ? '' : Math.ceil(c.ms / 1000) + ' ثانية') + '</td><td>' +
        esc(x.bad_count ? (x.bad || []).map(b => typeof b === 'string' ? b : b.k + ' ' + b.why).join('، ') : c.kind === 'restore' ? 'الجداول ' + x.tables + '، الصفوف ' + x.rows + '، المرفقات ' + x.files : 'الملفات ' + x.objects) + '</td></tr>';
    }, 'bkc', null, 'backupChecks');
    watch(0);
    return bar + cards + conn + prog + key + '<section class="card pad"><h2>سجل النسخ</h2><p class="mute">يومياً 3 فجراً بتوقيت الكويت. تبقى ' + s.keep_daily + ' يومية و' + s.keep_monthly + ' شهرية.</p>' + runs + '</section><section class="card pad"><h2>سجل الفحوص</h2>' + checks + '</section>';
  }

  document.addEventListener('click', e => {
    const a = e.target.closest('[data-bk]'); if (!a || a.getAttribute('aria-disabled') === 'true') return;
    ({ now, settings, test, key: keyNew, reload: () => { S = null; draw(); }, dl: () => download(a.dataset.id) })[a.dataset.bk]();
  });
  document.addEventListener('change', e => {
    const a = e.target.closest?.('[data-bkfile]'); if (!a || !a.files[0]) return;
    const f = a.files[0]; a.value = '';
    if (a.dataset.bkfile === 'key') keyConfirm(f); else restore(a.dataset.id, f);
  });
  return { html, reset: () => { S = null; CONN = null; LOG = []; IMG = null; NEWKEY = null; } };
};
})();
