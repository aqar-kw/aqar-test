// دالة النسخ الاحتياطي (النقطة 30). تُنشر مع verify_jwt = false لأن المجدول داخل القاعدة يستدعيها بسرّ لا برمز مستخدم.
//   dispatch  يطلبه المجدول (بالسر): تشغيل مهمة النسخ أو الفحص الخارجية
//   now       صاحب النظام: «نسخة الآن»
//   status    صاحب النظام: هل الأسرار مضبوطة والمخزن يرد؟
//   get       صاحب النظام: ملف واحد من النسخ كما هو مشفراً. الخادم لا يملك ما يفكه
// الأسرار (تضبطها من لوحة Supabase): BACKUP_S3_KEY_ID وBACKUP_S3_SECRET وBACKUP_GH_TOKEN، ومعها BACKUP_GH_REPO إن غُيّر المستودع.
import { createClient } from 'npm:@supabase/supabase-js@2';
import { AwsClient } from 'npm:aws4fetch@1.0.20';

const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...cors, 'Content-Type': 'application/json' } });
const env = (k: string) => (Deno.env.get(k) || '').trim();

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method' }, 405);
  const sb = createClient(env('SUPABASE_URL'), env('SUPABASE_SERVICE_ROLE_KEY'), { auth: { persistSession: false } });
  const body = await req.json().catch(() => ({}));
  const secret = req.headers.get('x-backup-secret') || null;
  const tok = (req.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
  const user = !secret && tok ? (await sb.auth.getUser(tok)).data?.user?.id ?? null : null;
  const rpc = async (op: string, x: Record<string, unknown> = {}) => {
    const { data, error } = await sb.rpc('bk_server', { p_op: op, p_secret: secret, p_user: user, ...x });
    if (error) throw new Error(error.code === '42501' ? 'denied' : error.message);
    return data;
  };
  const who = await rpc('auth').catch(() => ({ ok: false }));
  if (!who.ok) return json({ error: 'هذا لصاحب النظام فقط' }, 403);

  const repo = env('BACKUP_GH_REPO') || 'aqar-kw/aqar-backup';
  const gh = (path: string, init: RequestInit = {}) => fetch('https://api.github.com/repos/' + repo + path, { ...init,
    headers: { Authorization: 'Bearer ' + env('BACKUP_GH_TOKEN'), Accept: 'application/vnd.github+json', 'User-Agent': 'backup-trigger', ...(init.headers || {}) } });
  const dispatch = async (mode: string, run: string | null) => {
    if (!env('BACKUP_GH_TOKEN')) throw new Error('رمز تشغيل المهمة غير مضبوط');
    const r = await gh('/actions/workflows/backup.yml/dispatches', { method: 'POST', body: JSON.stringify({ ref: 'main', inputs: { mode, run: run || '' } }) });
    if (!r.ok) throw new Error('تعذّر تشغيل المهمة (' + r.status + ')');
  };
  const s3 = async (key: string, method = 'GET') => {
    const st = await rpc('store');
    if (!st.endpoint || !st.bucket) throw new Error('المخزن غير محدد');
    if (!env('BACKUP_S3_KEY_ID') || !env('BACKUP_S3_SECRET')) throw new Error('مفتاح المخزن غير مضبوط');
    const aws = new AwsClient({ accessKeyId: env('BACKUP_S3_KEY_ID'), secretAccessKey: env('BACKUP_S3_SECRET'), service: 's3', region: 'auto' });
    return aws.fetch(st.endpoint + '/' + st.bucket + (key ? '/' + key : '?list-type=2&max-keys=1'), { method });
  };

  try {
    const act = String(body.action || '');
    if (act === 'dispatch') {
      const run = typeof body.run === 'string' ? body.run : null;
      try { await dispatch(body.mode === 'check' ? 'check' : 'backup', run); }
      catch (e) { if (run) await rpc('failed', { p_run: run, p_error: (e as Error).message }); throw e; }
      return json({ ok: true });
    }
    if (!who.sa) return json({ error: 'هذا لصاحب النظام فقط' }, 403);
    if (act === 'now') {
      const { run } = await rpc('now');
      try { await dispatch('backup', run); } catch (e) { await rpc('failed', { p_run: run, p_error: (e as Error).message }); throw e; }
      return json({ run });
    }
    if (act === 'status') {
      const out: Record<string, unknown> = { gh: false, store: false };
      try { out.gh = !!env('BACKUP_GH_TOKEN') && (await gh('/actions/workflows/backup.yml')).ok; } catch { /* يبقى false */ }
      try { const r = await s3(''); out.store = r.ok; if (!r.ok) out.storeError = 'رد المخزن ' + r.status; } catch (e) { out.storeError = (e as Error).message; }
      return json(out);
    }
    if (act === 'get') {
      const key = String(body.key || '');
      if (!(await rpc('known', { p_key: key })).ok) return json({ error: 'الملف غير موجود في السجل' }, 404);
      const r = await s3(key);
      if (!r.ok) return json({ error: 'تعذّر جلب الملف من المخزن (' + r.status + ')' }, 502);
      return new Response(r.body, { headers: { ...cors, 'Content-Type': 'application/octet-stream', 'Cache-Control': 'no-store' } });
    }
    return json({ error: 'action' }, 400);
  } catch (e) {
    const m = (e as Error).message;
    return json({ error: m === 'denied' ? 'هذا لصاحب النظام فقط' : m }, m === 'denied' ? 403 : 500);
  }
});
