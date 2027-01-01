// يرفع مرفقات نسخة مفكوكة إلى مشروع الاسترجاع: node upload-files.mjs <مجلد النسخة> <عنوان المشروع>
// مفتاح الخدمة للمشروع الجديد في المتغير SERVICE_ROLE_KEY. يحتاج Node 20 فأحدث.
import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
const [dir, url] = process.argv.slice(2), key = process.env.SERVICE_ROLE_KEY;
if (!dir || !url || !key) { console.error('الاستعمال: SERVICE_ROLE_KEY=… node upload-files.mjs <المجلد> <عنوان المشروع>'); process.exit(1); }
const m = JSON.parse(await readFile(join(dir, 'manifest.json'), 'utf8'));
let bad = 0;
for (const f of m.files) {
  const path = [f.bucket, ...f.name.split('/')].map(encodeURIComponent).join('/');
  const r = await fetch(url.replace(/\/+$/, '') + '/storage/v1/object/' + path, { method: 'POST', headers: { ...(key.startsWith('sb_') ? { apikey: key } : { Authorization: 'Bearer ' + key, apikey: key }), 'Content-Type': f.type || 'application/octet-stream', 'x-upsert': 'true' }, body: await readFile(join(dir, 'files', f.bucket, f.name)) });
  if (!r.ok) { bad++; console.error('تعذّر', f.name, r.status, await r.text()); }
}
console.log('رُفع', m.files.length - bad, 'من', m.files.length);
if (bad) process.exit(1);
