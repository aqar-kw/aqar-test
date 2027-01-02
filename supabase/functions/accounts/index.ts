// دالة الحسابات: إنشاء المستخدمين بالجوال وكلمة السر.
// مفتاح الخدمة يبقى هنا على الخادم فقط ولا يصل إلى الموقع أبداً.
// الإجراءات:
//   status        هل جُهّز النظام (يوجد صاحب نظام)؟ للزائر هذا فقط. ولمن دخل حسابه: قواعد الخمول وكلمة السر، واسم وضع الأمان للمدير وصاحب النظام فقط
//   bootstrap     أول حساب في النظام فقط: يصبح صاحب النظام (بلا منشأة)
//   create_client صاحب النظام يفتح حساب عميل (منشأة + مديرها) بمدة تجربة يختارها (الافتراضي 3 أشهر)
//   add_member    مدير المنشأة يضيف موظفاً بدوره وعقاراته. العضوية نفسها تكتبها دالة القاعدة member_add (ملفا 042 و043) بفحوصها.
//                 وتعديل الدور والإيقاف والإزالة لا تمر من هنا: يستدعي المتصفح member_update وmember_remove في القاعدة
//   set_password  مدير المنشأة يغيّر كلمة سر موظف لا ينتمي لمنشأة أخرى
//   change_password المستخدم يغيّر كلمة سره، ويتحقق الخادم من الحالية
//   reset_password كلمة سر جديدة بعد رمز الاستعادة الذي وصل إلى البريد
//   phone_code    المستخدم يطلب تغيير جواله: كلمة السر الحالية ثم رمز إلى بريده المؤكد
//   change_phone  يغيّر الجوال بعد كلمة السر والرمز معاً
//   set_phone     مدير المنشأة يغيّر جوال موظف لا ينتمي لمنشأة أخرى
//   login         الدخول عبر الخادم بالجوال أو البريد: قفل بعد المحاولات الخاطئة ورسالة خطأ واحدة وسجل دخول
//   set_mode      صاحب النظام يبدّل وضع الأمان: dev (تطوير سهل) أو prod (تشغيل مشدد)
//   team_add      مالك المنصة ينشئ حساب فريق بدور وكلمة سر مؤقتة (ملف 077). تغيير الدور والإيقاف ونقل الملكية دوال في القاعدة
//   team_password مالك المنصة يعيد تعيين كلمة سر عضو: مؤقتة، ويُخرج من أجهزته
import { createClient } from 'npm:@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const ROLES = ['manager', 'accountant', 'maint', 'guard', 'viewer'];
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...cors, 'Content-Type': 'application/json' } });
const fail = (msg: string, s = 400) => json({ error: msg }, s);

export function normPhone(p: unknown): string | null {
  let d = String(p ?? '').replace(/[٠-٩]/g, c => String('٠١٢٣٤٥٦٧٨٩'.indexOf(c))).replace(/\D/g, '');
  if (d.startsWith('00')) d = d.slice(2);
  if (d.length === 8) d = '965' + d;
  return /^\d{10,15}$/.test(d) ? d : null;
}
// بريد الدخول الداخلي عشوائي: لو بُني على الجوال لعرفه أي أحد وجرّب كلمات السر على خدمة الدخول مباشرة متجاوزاً القفل.
// لا يُكتب في profiles لأن مدير أي منشأة للمستخدم يقرؤه، ولا يحتاجه أحد غير هذه الدالة
const innerEmail = () => 'u' + crypto.randomUUID().replaceAll('-', '') + '@phone.aqar.app';

// الأعداد نفسها مكتوبة في push_login_fail (ملف 033) لإشعار صاحب النظام: من غيّرها هنا يغيّرها هناك
// إعدادات كل وضع: عدد الأخطاء المسموح، ونافذة القفل بالدقائق، والخمول بالدقائق (0 = بلا)
const MODES: Record<string, { idFails: number; ipFails: number; win: number; idle: number; strongPw: boolean }> = {
  dev: { idFails: 10, ipFails: 60, win: 5, idle: 0, strongPw: false },
  prod: { idFails: 5, ipFails: 25, win: 15, idle: 30, strongPw: true },
};
const COMMON = new Set(['12345678', '123456789', '1234567890', '87654321', '11111111', '00000000', '12341234', '11223344', 'password', 'password1', 'password123', 'qwerty123', 'qwertyuiop', 'abc12345', 'abcd1234', 'aa123456', 'a1234567', 'iloveyou1', 'kuwait123', 'kuwait1234', 'q1w2e3r4', '1q2w3e4r', 'admin123', 'welcome1', 'pass1234', '12qwaszx', 'asdf1234', 'zxcv1234']);
export function pwProblem(pw: unknown, strong: boolean): string | null {
  const s = String(pw ?? '');
  if (s.length < 8) return 'كلمة السر 8 أحرف على الأقل';
  if (s.length > 72) return 'كلمة السر طويلة جداً';
  if (!strong) return null;
  if (!/[A-Za-z\u0600-\u06FF]/.test(s) || !/[0-9٠-٩]/.test(s)) return 'كلمة السر تحتاج حروفاً وأرقاماً معاً';
  if (COMMON.has(s.toLowerCase()) || /^(.)\1+$/.test(s)) return 'كلمة السر سهلة التخمين، اختر غيرها';
  return null;
}
const GENERIC = 'بيانات الدخول غير صحيحة';
const BUSY = 'الخادم مشغول الآن، حاول بعد دقيقة';
// حد الطلبات أو عطل مؤقت في خدمة الدخول: كلمة السر لم تُجرَّب أصلاً، فلا تُعد محاولة خاطئة
const isBusy = (e: { status?: number } | null | undefined) => !!e && (!e.status || e.status === 429 || e.status >= 500);

// تجربة كلمة السر مع عنوان المستخدم، حتى يُحسب حد خدمة الدخول لكل مستخدم أو مكتب لا لعناوين خادمنا المشتركة.
// يحتاج المفتاح السري الجديد (sb_secret) وتفعيل IP address forwarding في Authentication ← Rate Limits. وبدونهما يعمل الدخول بالحد المشترك.
let secretKey = '';
try { secretKey = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') || '{}').default || ''; } catch { /* مشروع بلا مفاتيح جديدة */ }
async function tryPassword(email: string, password: string, ip: string | null) {
  const signIn = (key: string, headers: Record<string, string>) =>
    createClient(Deno.env.get('SUPABASE_URL')!, key, { auth: { persistSession: false, autoRefreshToken: false }, global: { headers } }).auth.signInWithPassword({ email, password });
  if (secretKey && ip) {
    const r = await signIn(secretKey, { 'Sb-Forwarded-For': ip });
    // 401 تعني رفض المفتاح نفسه، أما كلمة السر الخاطئة فرمزها 400
    if (r.error?.status !== 401) return r;
  }
  return signIn(Deno.env.get('SUPABASE_ANON_KEY')!, {});
}

// كلمة السر المخزّنة في خدمة الدخول ليست ما يكتبه المستخدم بل ناتجه بمفتاح لا يعرفه إلا الخادم (app_config.pw_key من ملف 032).
// فمن يعرف بريد المستخدم لا يستطيع تجربة كلمات السر على خدمة الدخول مباشرة متجاوزاً القفل. وبلا الملف 032 يبقى الدخول كما كان.
// تحذير: تغيير pw_key أو حذفه يمنع دخول الجميع
let pwKey = '';
async function sealer(admin: any): Promise<(pw: string) => Promise<string>> {
  if (!pwKey) {
    const { data, error } = await admin.from('app_config').select('v').eq('k', 'pw_key').maybeSingle();
    // العطل المؤقت لا يُعامل كأن المفتاح غير موجود
    if (error) throw new Busy(BUSY);
    pwKey = String(data?.v || '');
  }
  const k = pwKey;
  return async pw => {
    if (!k) return pw;
    const te = new TextEncoder(), key = await crypto.subtle.importKey('raw', te.encode(k), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
    const mac = new Uint8Array(await crypto.subtle.sign('HMAC', key, te.encode(pw)));
    return 'Aq1-' + btoa(String.fromCharCode(...mac)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  };
}
class Busy extends Error {}
// يجرّب كلمة السر المحوّلة ثم المكتوبة كما هي (حساب من قبل الملف 032، أو استعادة من نسخة قديمة للصفحة) ويقول أيهما نجح
async function tryBoth(seal: (pw: string) => Promise<string>, email: string, pw: string, ip: string | null) {
  const sealed = await seal(pw), r = await tryPassword(email, sealed, ip);
  if (!r.error || isBusy(r.error) || sealed === pw) return { ...r, raw: false };
  return { ...await tryPassword(email, pw, ip), raw: true };
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return fail('method', 405);
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
  let b: Record<string, any> = {};
  try { b = await req.json(); } catch { return fail('طلب غير صالح'); }

  // المستدعي (إن وُجد) من رمز الدخول
  const tok = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
  let caller: { id: string; sa: boolean } | null = null;
  // الدخول لا يحتاج المستدعي. والحالة يطلبها الزائر بالمفتاح العام، فلا يُسأل عن صاحبه توفيراً للوقت
  if (tok && b.action !== 'login' && !(b.action === 'status' && tok === Deno.env.get('SUPABASE_ANON_KEY'))) {
    const { data } = await admin.auth.getUser(tok);
    if (data?.user) {
      const { data: pr } = await admin.from('profiles').select('is_super_admin').eq('id', data.user.id).maybeSingle();
      caller = { id: data.user.id, sa: !!pr?.is_super_admin };
    }
  }
  const audit = (org_id: string | null, action: string, table_name: string, row_id: string | null, detail: unknown = null) =>
    admin.from('audit_log').insert({ org_id, user_id: caller?.id ?? null, action, table_name, row_id, after: detail });

  const modeName = async () => {
    const { data } = await admin.from('app_config').select('v').eq('k', 'security_mode').maybeSingle();
    return data?.v === 'prod' ? 'prod' : 'dev';
  };
  // حالة الحساب في فريق المنصة. بلا ملف 077 ليس أحد من الفريق، والخطأ المؤقت لا يُعامل كذلك
  const teamFlags = async (uid: string): Promise<{ role: string | null; blocked: boolean; pending: boolean }> => {
    const { data, error } = await admin.rpc('team_flags', { p_user: uid });
    if (error && error.code !== 'PGRST202') throw new Busy(BUSY);
    return data || { role: null, blocked: false, pending: false };
  };
  const teamDone = async (uid: string) => { const { error } = await admin.rpc('team_password_done', { p_user: uid }); if (error && error.code !== 'PGRST202') throw new Error('تغيّرت كلمة السر، وتعذّر تفعيل الصلاحية. أعد تغييرها'); };
  const saCount = async () => (await admin.from('profiles').select('id', { count: 'exact', head: true }).eq('is_super_admin', true)).count ?? 0;

  // إنشاء مستخدم جديد أو إيجاد الموجود بنفس الجوال
  async function ensureUser(phone: string, password: string | undefined, name: string) {
    const { data: ex } = await admin.from('profiles').select('id, full_name').eq('phone', phone).maybeSingle();
    if (ex) return { id: ex.id as string, created: false };
    const pp = pwProblem(password, MODES[await modeName()].strongPw); if (pp) throw new Error(pp);
    const { data, error } = await admin.auth.admin.createUser({ email: innerEmail(), password: await (await sealer(admin))(String(password)), email_confirm: true, user_metadata: { full_name: name, phone } });
    if (error || !data.user) throw new Error('تعذّر إنشاء المستخدم');
    const { error: e2 } = await admin.from('profiles').insert({ id: data.user.id, full_name: name, phone });
    if (e2) { await admin.auth.admin.deleteUser(data.user.id); throw new Error(e2.code === '23505' ? 'هذا الجوال مسجّل مسبقاً' : 'تعذّر حفظ بيانات المستخدم'); }
    return { id: data.user.id, created: true };
  }
  async function newOrg(name: string, kind: string, managerId: string, trialDays = 92) {
    const { data: o, error } = await admin.from('organizations').insert({ name, kind: kind === 'office' ? 'office' : 'owner', status: 'trial', trial_ends_at: new Date(Date.now() + trialDays * 864e5).toISOString() }).select('id').single();
    if (error || !o) throw new Error('تعذّر إنشاء حساب الإدارة');
    const { error: e2 } = await admin.from('memberships').insert({ org_id: o.id, user_id: managerId, role: 'manager' });
    if (e2) throw new Error('تعذّر ربط المدير بحساب الإدارة');
    await audit(o.id, 'create_org', 'organizations', o.id, { name, kind });
    return o.id as string;
  }

  // S11: القفل على الرقم والجهاز (أو العنوان) معاً، فلا يقفل غريبٌ حساب غيره من جهازه، مع حد أعلى للرقم وحده وحد للعنوان
  async function lockedOut(m: typeof MODES[string], ident: string, ip: string | null, device: string | null) {
    const since = new Date(Date.now() - m.win * 60e3).toISOString();
    const fails = async (eq: Record<string, string>) => {
      let q = admin.from('login_attempts').select('id', { count: 'exact', head: true }).eq('ok', false).gte('at', since);
      for (const [k, v] of Object.entries(eq)) q = q.eq(k, v);
      return (await q).count ?? 0;
    };
    const pair: Record<string, string> = device ? { ident, device } : ip ? { ident, ip } : { ident };
    const [byPair, byIdent, byIp] = await Promise.all([fails(pair), fails({ ident }), ip ? fails({ ip }) : 0]);
    return byPair >= m.idFails || byIdent >= m.idFails * 5 || (!!ip && byIp >= m.ipFails);
  }

  try {
    const act = String(b.action || '');
    if (act === 'status') {
      const [sa, m, ms] = await Promise.all([saCount(), caller ? modeName() : 'dev',
        caller ? admin.from('memberships').select('role').eq('user_id', caller.id).eq('active', true) : null]);
      const pub = { ready: sa > 0, phone: true }, roles = (ms?.data || []).map(x => x.role);
      // من سجّل نفسه في خدمة الدخول بلا عضوية يُعامل كالزائر
      const team = caller && !caller.sa && !roles.length ? !!(await teamFlags(caller.id)).role : false;
      if (!caller || !(caller.sa || team || roles.length)) return json(pub);
      const rules = { ...pub, idle: MODES[m].idle, strong: MODES[m].strongPw };
      return json(caller.sa || roles.includes('manager') ? { ...rules, mode: m } : rules);
    }

    if (act === 'login') {
      const ip = (req.headers.get('x-forwarded-for') || '').split(',')[0].trim().slice(0, 64) || null;
      const ua = String(req.headers.get('user-agent') || '').slice(0, 300);
      const device = String(b.device || '').replace(/[^\w-]/g, '').slice(0, 64) || null;
      const byEmail = b.email !== undefined && b.email !== '';
      const ident = byEmail ? String(b.email).trim().toLowerCase().slice(0, 200) : normPhone(b.phone);
      const pw = String(b.password ?? '');
      if (!ident || !pw || pw.length > 200) return fail(GENERIC, 401);
      // الطلبات المستقلة معاً لا متتابعة. القفل يُفحص دائماً قبل تجربة كلمة السر
      const q = admin.from('profiles').select('id');
      const [mode, { data: pr, error: pe }] = await Promise.all([modeName(),
        (byEmail ? q.ilike('email', ident.replace(/[%_\\]/g, '\\$&')) : q.eq('phone', ident)).limit(1).maybeSingle()]);
      if (pe) return fail(BUSY, 503);
      const m = MODES[mode];
      const okLogins = async (dev: string | null) => {
        if (!pr?.id || !device) return 0;
        const c = admin.from('login_attempts').select('id', { count: 'exact', head: true }).eq('user_id', pr.id).eq('ok', true);
        return (await (dev ? c.eq('device', dev) : c)).count ?? 0;
      };
      // بريد الدخول الحقيقي للحساب، وهل سبق الدخول من هذا الجهاز
      const [locked, au, seen, any] = await Promise.all([lockedOut(m, ident, ip, device),
        pr?.id ? admin.auth.admin.getUserById(pr.id) : null,
        okLogins(device), okLogins(null)]);
      if (locked) return json({ error: 'محاولات خاطئة كثيرة. حاول بعد ' + m.win + ' دقيقة', locked: true, minutes: m.win }, 429);
      if (isBusy(au?.error)) return fail(BUSY, 503);
      const authEmail = au?.data?.user?.email ?? null;
      const seal = await sealer(admin), first = await tryBoth(seal, authEmail || ('x' + crypto.randomUUID() + '@none.invalid'), pw, ip);
      let sg = first.data; const se = first.error;
      if (isBusy(se)) return fail(BUSY, 503);
      // أول دخول بعد الملف 032: تُحوَّل كلمة السر ثم يُعاد الدخول بها، لأن التغيير يُنهي الجلسات. إن تعذّر يبقى الدخول الأول وتُعاد المحاولة لاحقاً
      if (first.raw && !se && sg?.session) {
        const uid = sg.user!.id, t0 = new Date(Date.now() - 5000).toISOString();
        const { error: ue } = await admin.auth.admin.updateUserById(uid, { password: await seal(pw) });
        // عطل مؤقت: قد يكون التغيير تم وانتهت الجلسة، فيعيد المستخدم الدخول ويعمل بأي من الحالتين
        if (isBusy(ue)) return fail(BUSY, 503);
        // المستخدم لم يغيّر كلمة سره، فلا يظهر هذا التحويل في سجل نشاطه
        if (!ue) await admin.from('account_activity').delete().eq('user_id', uid).eq('kind', 'password').is('session_id', null).gte('at', t0);
        if (!ue) { const again = await tryPassword(authEmail!, await seal(pw), ip); if (again.error || !again.data?.session) return fail(BUSY, 503); sg = again.data; }
      }
      let ok = !!(authEmail && sg?.session && !se);
      // عضو فريق المنصة الموقوف: كلمة سره صحيحة ولا يدخل
      if (ok && (await teamFlags(sg.user!.id)).blocked) { ok = false; await admin.auth.admin.signOut(sg.session!.access_token, 'local'); }
      const uid = ok ? sg.user!.id : (pr?.id ?? null);
      const newDevice = ok && !!device && !seen && any > 0;
      await admin.from('login_attempts').insert({ ident, ip, ok, ua, device, user_id: uid });
      // S13: المحاولات الأقدم من 90 يوماً تُحذف (مرة كل نحو خمسين دخولاً)
      if (Math.random() < 0.02) await admin.from('login_attempts').delete().lt('at', new Date(Date.now() - 90 * 864e5).toISOString());
      if (!ok) return fail(GENERIC, 401);
      return json({ ok: true, session: { access_token: sg.session!.access_token, refresh_token: sg.session!.refresh_token }, new_device: newDevice, idle: m.idle });
    }

    const phone = b.phone !== undefined ? normPhone(b.phone) : null;
    const name = String(b.name || '').trim().slice(0, 120);

    if (act === 'bootstrap') {
      if ((await saCount()) > 0) return fail('النظام مُجهّز مسبقاً', 403);
      // S10: رمز التجهيز من ملف القاعدة، حتى لا يصير أول من يفتح الموقع صاحب النظام
      const { data: sc } = await admin.from('app_config').select('v').eq('k', 'setup_code').maybeSingle();
      if (!sc?.v || String(b.code || '').trim().toLowerCase() !== String(sc.v).toLowerCase()) return fail('رمز التجهيز غير صحيح', 403);
      if (!phone) return fail('رقم الجوال غير صحيح');
      if (!name) return fail('اكتب الاسم');
      // صاحب النظام حساب مستقل بلا منشأة، والعملاء يُفتحون من لوحته
      const u = await ensureUser(phone, b.password, name);
      await admin.from('profiles').update({ is_super_admin: true }).eq('id', u.id);
      await audit(null, 'bootstrap', 'profiles', u.id);
      return json({ ok: true });
    }

    if (!caller) return fail('سجّل الدخول أولاً', 401);

    if (act === 'set_mode') {
      if (!caller.sa) return fail('هذا لصاحب النظام فقط', 403);
      const v = b.mode === 'prod' ? 'prod' : 'dev';
      await admin.from('app_config').upsert({ k: 'security_mode', v, updated_at: new Date().toISOString() });
      await audit(null, 'set_mode', 'app_config', null, { mode: v });
      return json({ ok: true, mode: v });
    }

    if (act === 'create_client') {
      if (!caller.sa) return fail('هذا لصاحب النظام فقط', 403);
      if (!phone) return fail('رقم الجوال غير صحيح');
      const orgName = String(b.org_name || '').trim().slice(0, 120); if (!orgName) return fail('اكتب اسم حساب الإدارة');
      const trialDays = b.trial_days == null ? 92 : Math.round(Number(b.trial_days));
      if (!(trialDays >= 1 && trialDays <= 3650)) return fail('مدة التجربة من يوم إلى 3650 يوماً');
      if (!name) return fail('اكتب اسم المدير');
      const { data: sp } = await admin.from('profiles').select('is_super_admin').eq('phone', phone).maybeSingle();
      if (sp?.is_super_admin) return fail('هذا جوال صاحب النظام. استخدم رقماً آخر لمدير العميل');
      if (await isTeamPhone()) return fail('هذا الجوال لحساب من فريق المنصة. استخدم رقماً آخر لمدير العميل');
      const u = await ensureUser(phone, b.password, name);
      const org = await newOrg(orgName, b.org_kind, u.id, trialDays);
      return json({ ok: true, org_id: org, existing_user: !u.created });
    }

    // رقم فريق المنصة لا يدخل حساب إدارة
    async function isTeamPhone() {
      const { data } = await admin.from('profiles').select('id').eq('phone', phone).maybeSingle();
      return !!data && !!(await teamFlags(data.id)).role;
    }

    if (act === 'team_add' || act === 'team_password') {
      if (!caller.sa) return fail('هذا لمالك المنصة فقط', 403);
      const pp = pwProblem(b.password, MODES[await modeName()].strongPw); if (pp) return fail(pp);
      const refuse = (e: { message?: string; code?: string }) => fail(e.code === 'PGRST202' ? 'يحتاج تحديث قاعدة البيانات (ملف 077)' : /[\u0600-\u06FF]/.test(e.message || '') ? e.message! : 'تعذّر الحفظ', e.code === '42501' ? 403 : 400);
      if (act === 'team_add') {
        if (!phone) return fail('رقم الجوال غير صحيح');
        if (!name) return fail('اكتب الاسم');
        const u = await ensureUser(phone, b.password, name);
        // الرقم المسجّل مسبقاً لا يتحول لحساب فريق، فلا تتغير كلمة سر حساب قائم
        if (!u.created) return fail('هذا الجوال مسجّل لحساب آخر');
        const { error } = await admin.rpc('team_add', { p_by: caller.id, p_user: u.id, p_role: String(b.role || '') });
        if (error) { await admin.auth.admin.deleteUser(u.id); return refuse(error); }
        return json({ ok: true });
      }
      const uid = String(b.user_id || '');
      // يُعلَّم الحساب ويُخرج أولاً، فإن تعذّر تغيير كلمة السر بقي بلا صلاحية حتى يغيّرها
      const { error } = await admin.rpc('team_password_reset', { p_by: caller.id, p_user: uid });
      if (error) return refuse(error);
      const { error: e2 } = await admin.auth.admin.updateUserById(uid, { password: await (await sealer(admin))(String(b.password)) });
      if (e2) return fail('تعذّر تغيير كلمة السر، أعد المحاولة');
      return json({ ok: true });
    }

    // S12: كلمة السر الحالية تُفحص في الخادم مع القفل نفسه. يعيد رداً بالرفض أو بيانات الحساب
    const anonClient = () => createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, { auth: { persistSession: false, autoRefreshToken: false } });
    const checkOwn = async (m: typeof MODES[string]): Promise<Response | { email: string; phone: string }> => {
      const { data: u } = await admin.auth.admin.getUserById(caller!.id);
      const { data: pr } = await admin.from('profiles').select('phone').eq('id', caller!.id).maybeSingle();
      const email = u?.user?.email; if (!email) return fail('تعذّر التحقق من حسابك');
      const ident = String(pr?.phone || email), ip = (req.headers.get('x-forwarded-for') || '').split(',')[0].trim().slice(0, 64) || null;
      const device = String(b.device || '').replace(/[^\w-]/g, '').slice(0, 64) || null;
      if (await lockedOut(m, ident, ip, device)) return json({ error: 'محاولات خاطئة كثيرة. حاول بعد ' + m.win + ' دقيقة', locked: true }, 429);
      const { data: sg, error: se } = await tryBoth(await sealer(admin), email, String(b.old ?? ''), ip);
      if (isBusy(se)) return fail(BUSY, 503);
      if (se || !sg?.session) {
        await admin.from('login_attempts').insert({ ident, ip, ok: false, ua: String(req.headers.get('user-agent') || '').slice(0, 300), device, user_id: caller!.id });
        return fail('كلمة السر الحالية غير صحيحة', 401);
      }
      await admin.auth.admin.signOut(sg.session.access_token, 'local');
      return { email, phone: String(pr?.phone || '') };
    };
    if (act === 'change_password') {
      const m = MODES[await modeName()];
      const pp = pwProblem(b.password, m.strongPw); if (pp) return fail(pp);
      const own = await checkOwn(m); if (own instanceof Response) return own;
      const pending = (await teamFlags(caller.id)).pending;
      if (pending && b.password === b.old) return fail('اختر كلمة سر غير المؤقتة');
      const { error } = await admin.auth.admin.updateUserById(caller.id, { password: await (await sealer(admin))(String(b.password)) });
      if (error) return fail('تعذّر تغيير كلمة السر');
      await audit(null, 'change_password', 'profiles', caller.id);
      if (pending) await teamDone(caller.id);
      return json({ ok: true });
    }

    // الصفحة تتحقق من رمز الاستعادة فتأخذ جلسة، وهنا تُقبل الجلسة التي بدأت برمز خلال آخر 10 دقائق فقط
    if (act === 'reset_password') {
      const pp = pwProblem(b.password, MODES[await modeName()].strongPw); if (pp) return fail(pp);
      let amr: { method: string; timestamp: number }[] = [];
      // الرمز نفسه تحققت منه خدمة الدخول أعلاه (caller)
      try { amr = JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(tok.split('.')[1].replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0)))).amr || []; } catch { /* بلا بيانات */ }
      if (!amr.some(a => (a.method === 'otp' || a.method === 'recovery') && a.timestamp * 1000 > Date.now() - 6e5)) return fail('اطلب رمزاً جديداً ثم حاول', 403);
      const { data: u } = await admin.auth.admin.getUserById(caller.id), email = u?.user?.email;
      if (!email) return fail('تعذّر تغيير كلمة السر');
      const np = await (await sealer(admin))(String(b.password)), { error } = await admin.auth.admin.updateUserById(caller.id, { password: np });
      if (error) return fail('تعذّر تغيير كلمة السر');
      await audit(null, 'reset_password', 'profiles', caller.id);
      await teamDone(caller.id);
      const { data: sg } = await tryPassword(email, np, (req.headers.get('x-forwarded-for') || '').split(',')[0].trim() || null);
      return json({ ok: true, session: sg?.session ? { access_token: sg.session.access_token, refresh_token: sg.session.refresh_token } : null });
    }

    // الجوال اسم الدخول، فتغييره يحتاج كلمة السر ورمزاً يصل إلى البريد المؤكد
    const phoneTaken = async (uid: string) => !!(await admin.from('profiles').select('id').eq('phone', phone).neq('id', uid).limit(1).maybeSingle()).data;
    if (act === 'phone_code' || act === 'change_phone') {
      if (!phone) return fail('رقم الجوال غير صحيح');
      const own = await checkOwn(MODES[await modeName()]); if (own instanceof Response) return own;
      if (/@phone\./i.test(own.email)) return fail('أضف بريداً إلى حسابك أولاً، أو اطلب من مدير حساب إدارتك تغيير الرقم', 403);
      if (own.phone === phone) return fail('هذا رقمك الحالي');
      if (await phoneTaken(caller.id)) return fail('هذا الجوال مسجّل لحساب آخر');
      const anon = anonClient();
      if (act === 'phone_code') {
        // قالب الاستعادة هو الذي يعرض رمزاً من 6 أرقام، فلا يحتاج قالباً جديداً في الإعدادات
        const { error } = await anon.auth.resetPasswordForEmail(own.email);
        if (error) return fail(/rate|seconds|many/i.test(error.message) ? 'طلبت رموزاً كثيرة. انتظر قليلاً ثم حاول' : 'تعذّر إرسال الرمز');
        return json({ ok: true });
      }
      const { data: v, error: ve } = await anon.auth.verifyOtp({ email: own.email, token: String(b.code || '').replace(/\D/g, ''), type: 'recovery' });
      if (ve || v?.user?.id !== caller.id) return fail('الرمز غير صحيح أو انتهت صلاحيته', 401);
      await anon.auth.signOut({ scope: 'local' });
      const { error } = await admin.from('profiles').update({ phone }).eq('id', caller.id);
      if (error) return fail(error.code === '23505' ? 'هذا الجوال مسجّل لحساب آخر' : 'تعذّر تغيير رقم الجوال');
      await admin.auth.admin.updateUserById(caller.id, { user_metadata: { phone } });
      await audit(null, 'change_phone', 'profiles', caller.id, { from: own.phone, to: phone });
      return json({ ok: true, phone });
    }

    // الإجراءات التالية لمدير المنشأة
    const org_id = String(b.org_id || '');
    const { data: mine } = await admin.from('memberships').select('role, active').eq('org_id', org_id).eq('user_id', caller.id).maybeSingle();
    if (!(mine?.role === 'manager' && mine.active) && !caller.sa) return fail('هذا لمدير حساب الإدارة فقط', 403);
    const { data: org } = await admin.from('organizations').select('status, users_limit, trial_ends_at').eq('id', org_id).maybeSingle();
    if (!org) return fail('حساب الإدارة غير موجود', 404);
    const trialOver = org.status === 'trial' && org.trial_ends_at && Date.parse(org.trial_ends_at) + 7 * 864e5 < Date.now();
    if (act === 'add_member' && (trialOver || !['trial', 'active', 'grace'].includes(org.status))) return fail('الحساب للقراءة فقط، لا يمكن إضافة مستخدمين', 403);

    if (act === 'add_member') {
      if (!phone) return fail('رقم الجوال غير صحيح');
      if (!name) return fail('اكتب الاسم');
      const role = String(b.role || ''); if (!ROLES.includes(role)) return fail('اختر الدور');
      const prop_ids = Array.isArray(b.prop_ids) ? b.prop_ids.map(String).filter((x: string) => /^[0-9a-f-]{36}$/i.test(x)) : [];
      if (role === 'guard' && !prop_ids.length) return fail('اختر عقاراً واحداً على الأقل للحارس أو المندوب');
      // النطاق وما مُنح (ملف 043). نسخة التطبيق السابقة لا ترسل all: كل العقارات لغير الحارس كما كان
      const p_all = typeof b.all === 'boolean' ? b.all : role !== 'guard' && !prop_ids.length;
      const p_perms = b.perms && typeof b.perms === 'object' && !Array.isArray(b.perms) ? b.perms : {};
      if (org.users_limit) {
        const { count } = await admin.from('memberships').select('id', { count: 'exact', head: true }).eq('org_id', org_id).eq('active', true).neq('role', 'tenant');
        if ((count ?? 0) >= org.users_limit) return fail('وصلت حد المستخدمين في باقتك (' + org.users_limit + ')');
      }
      const { data: sp } = await admin.from('profiles').select('is_super_admin').eq('phone', phone).maybeSingle();
      if (sp?.is_super_admin) return fail('هذا جوال صاحب النظام، ولا يُضاف لحساب إدارة');
      const u = await ensureUser(phone, b.password, name);
      // الفحوص والتسجيل في سجل العمليات داخل القاعدة، باسم من أضاف
      const { error } = await admin.rpc('member_add', { p_by: caller.id, p_org: org_id, p_user: u.id, p_role: role, p_props: prop_ids, p_all, p_perms });
      if (error) {
        // حساب أُنشئ في هذا الطلب ولم يُضف إلى المنشأة لا يبقى معلّقاً
        if (u.created) await admin.auth.admin.deleteUser(u.id);
        return fail(/[\u0600-\u06FF]/.test(error.message || '') ? error.message : 'تعذّر إضافة المستخدم', error.code === '42501' ? 403 : 400);
      }
      return json({ ok: true, existing_user: !u.created });
    }

    if (act === 'set_password' || act === 'set_phone') {
      const uid = String(b.user_id || ''), isPw = act === 'set_password';
      if ((await teamFlags(uid)).role) return fail('هذا حساب من فريق المنصة، ويُدار من «إدارة المنصة»', 403);
      if (isPw) { const pp = pwProblem(b.password, MODES[await modeName()].strongPw); if (pp) return fail(pp); } else if (!phone) return fail('رقم الجوال غير صحيح');
      const { data: ms } = await admin.from('memberships').select('org_id').eq('user_id', uid);
      if (!ms?.length || !ms.some(x => x.org_id === org_id)) return fail('المستخدم ليس في حساب إدارتك', 404);
      // مالك حساب الإدارة (062): لا يغيّر كلمة سره ولا رقمه مدير آخر، وإلا دخل بحسابه واعتمد مصروف نفسه. قبل الملف لا يوجد العمود
      if (!caller.sa && uid !== caller.id) {
        const { data: own, error: oe } = await admin.from('memberships').select('is_owner').eq('org_id', org_id).eq('user_id', uid).maybeSingle();
        if (oe && oe.code !== '42703') return fail('تعذّر التحقق، أعد المحاولة');
        if (own?.is_owner) return fail('هذا مالك حساب الإدارة، ويغيّر ' + (isPw ? 'كلمة سره' : 'رقمه') + ' بنفسه', 403);
      }
      const { data: pr } = await admin.from('profiles').select('is_super_admin, phone').eq('id', uid).maybeSingle();
      if (!caller.sa && (ms.some(x => x.org_id !== org_id) || pr?.is_super_admin)) return fail('هذا المستخدم مرتبط بحساب إدارة آخر، ويغيّر ' + (isPw ? 'كلمة سره' : 'رقمه') + ' بنفسه', 403);
      if (isPw) {
        const { error } = await admin.auth.admin.updateUserById(uid, { password: await (await sealer(admin))(String(b.password)) });
        if (error) return fail('تعذّر تغيير كلمة السر');
        await audit(org_id, 'set_password', 'profiles', uid);
        return json({ ok: true });
      }
      if (await phoneTaken(uid)) return fail('هذا الجوال مسجّل لحساب آخر');
      // بريد الدخول لا يتغيّر مع الجوال، فلا علاقة بينهما
      const { error } = await admin.from('profiles').update({ phone }).eq('id', uid);
      if (error) return fail(error.code === '23505' ? 'هذا الجوال مسجّل لحساب آخر' : 'تعذّر تغيير رقم الجوال');
      await admin.auth.admin.updateUserById(uid, { user_metadata: { phone } });
      await audit(org_id, 'set_phone', 'profiles', uid, { from: pr?.phone, to: phone });
      return json({ ok: true, phone });
    }
    return fail('إجراء غير معروف');
  } catch (e) {
    if (e instanceof Busy) return fail(BUSY, 503);
    return fail((e as Error).message || 'خطأ غير متوقع', 400);
  }
});
