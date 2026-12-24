// دالة إشعارات الأجهزة (بند 23). تُنشر مع verify_jwt = false لأن المجدول داخل القاعدة يستدعيها بسرّ لا برمز مستخدم.
//   key   يطلبه الموقع لمستخدم داخل: المفتاح العام للاشتراك. وأول مرة تُنشأ المفاتيح وتُحفظ في القاعدة
//   send  يطلبه المجدول كل 5 دقائق عند وجود ما يُرسل، ومعه السر من جدول push_config
import { createClient } from 'npm:@supabase/supabase-js@2';
import webpush from 'npm:web-push@3.6.7';

const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...cors, 'Content-Type': 'application/json' } });
// خدمات الإشعارات المعروفة فقط، فلا تُستعمل الدالة لطلب عنوان آخر
const HOSTS = /^https:\/\/([a-z0-9-]+\.)*(fcm\.googleapis\.com|push\.services\.mozilla\.com|notify\.windows\.com|push\.apple\.com)\//i;

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method' }, 405);
  const base = Deno.env.get('SUPABASE_URL')!, sb = createClient(base, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
  const body = await req.json().catch(() => ({}));
  const url = base + '/functions/v1/push';
  if (body.action === 'key') {
    const { data: u } = await sb.auth.getUser((req.headers.get('authorization') || '').replace(/^Bearer /i, ''));
    if (!u || !u.user) return json({ error: 'سجّل الدخول أولاً' }, 401);
    let { data, error } = await sb.rpc('push_keys', { p_url: url });
    if (!error && !data) { const k = webpush.generateVAPIDKeys(); ({ data, error } = await sb.rpc('push_keys', { p_url: url, p_public: k.publicKey, p_private: k.privateKey })); }
    return error || !data ? json({ error: 'تعذّر تجهيز الإشعارات' }, 500) : json({ key: data.pub });
  }
  if (body.action !== 'send') return json({ error: 'action' }, 400);
  const { data: list, error } = await sb.rpc('push_take', { p_secret: req.headers.get('x-push-secret') || '' });
  if (error) return json({ error: 'denied' }, 401);
  if (!list.length) return json({ sent: 0 });
  const { data: k } = await sb.rpc('push_keys');
  if (!k) return json({ error: 'keys' }, 500);
  webpush.setVapidDetails(base, k.pub, k.prv);
  let sent = 0; const dead: string[] = [], bad: number[] = [];
  await Promise.all(list.map(async (x: Record<string, string>) => {
    if (!HOSTS.test(x.endpoint)) { dead.push(x.endpoint); return; }
    try {
      await webpush.sendNotification({ endpoint: x.endpoint, keys: { p256dh: x.p256dh, auth: x.auth } }, JSON.stringify({ title: x.title, body: x.body || '', tag: x.tag }), { TTL: 12 * 3600, urgency: 'normal', timeout: 10000 });
      sent++;
    } catch (e) { const s = (e as { statusCode?: number }).statusCode || 0; bad.push(s); if (s === 404 || s === 410) dead.push(x.endpoint); }
  }));
  if (dead.length) await sb.rpc('push_dead', { p_endpoints: dead });
  if (bad.length) console.error('push failed', bad.join(','));
  return json({ sent, failed: bad.length, removed: dead.length });
});
