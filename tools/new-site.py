#!/usr/bin/env python3
"""ينسخ ملفات الموقع إلى مجلد جديد ويضبطها لقاعدة بيانات أخرى (موقع إنتاج أو موقع خاص لعميل).

الاستعمال:
  python3 tools/new-site.py DEST --url https://XXXX.supabase.co --key ANON_KEY --storage-key client-x-v1 \
      [--env production] [--name "اسم النظام"] [--sub "السطر الثاني"] [--assistant-webhook URL|none]

يعدّل: config.js (env، brandName، brandSub، supabase، storageKey، assistant)
       و index.html (عنوان قاعدة البيانات في ترويسة الحماية CSP)،
       ومع --name: عنوان الصفحة واسم التطبيق في manifest.webmanifest وعنوان الإشعار في sw.js.
لا يلمس مجلدات supabase وtools وملفات الإنشاء، فهي لا تُرفع لموقع العميل.
"""
import argparse, html, json, pathlib, re, shutil, sys

SRC = pathlib.Path(__file__).resolve().parent.parent
SKIP = {'.git', 'supabase', 'tools', '.github'}

ap = argparse.ArgumentParser()
ap.add_argument('dest')
ap.add_argument('--url', required=True)
ap.add_argument('--key', required=True)
ap.add_argument('--storage-key', required=True)
ap.add_argument('--env', default='production', choices=['test', 'production'])
ap.add_argument('--name')
ap.add_argument('--sub')
ap.add_argument('--assistant-webhook', help="رابط مسار n8n، أو none لإخفاء المساعد")
a = ap.parse_args()

url = a.url.rstrip('/')
if not re.fullmatch(r'https://[a-z0-9]+\.supabase\.co', url): sys.exit('رابط القاعدة يجب أن يكون مثل https://abcd.supabase.co')
if 'service_role' in a.key: sys.exit('هذا مفتاح الخدمة السري! ضع المفتاح العام (anon) فقط')
host = url[len('https://'):]

dst = pathlib.Path(a.dest); dst.mkdir(parents=True, exist_ok=True)
for p in SRC.iterdir():
    if p.name in SKIP: continue
    (shutil.copytree(p, dst / p.name, dirs_exist_ok=True) if p.is_dir() else shutil.copy2(p, dst / p.name))

def sub1(text, pat, rep, what):
    new, n = re.subn(pat, rep, text, count=1, flags=re.S)
    if n != 1: sys.exit('لم أجد ' + what)
    return new

c = (dst / 'config.js').read_text(encoding='utf-8')
q = lambda s: s.replace('\\', '\\\\').replace("'", "\\'")
c = sub1(c, r"env: '[^']*'", f"env: '{a.env}'", 'env')
c = sub1(c, r"(supabase: \{\s*url: )'[^']*'(,\s*anonKey: )'[^']*'", rf"\1'{url}'\2'{q(a.key)}'", 'supabase')
c = sub1(c, r"storageKey: '[^']*'", f"storageKey: '{q(a.storage_key)}'", 'storageKey')
if a.name:
    c = sub1(c, r"brandName: '[^']*'", f"brandName: '{q(a.name)}'", 'brandName')
    c = sub1(c, r"brandMark: '[^']*'", "brandMark: ''", 'brandMark')
    c = sub1(c, r"logoFull: '[^']*'", "logoFull: ''", 'logoFull')  # الاسم مرسوم داخله
if a.sub: c = sub1(c, r"brandSub: '[^']*'", f"brandSub: '{q(a.sub)}'", 'brandSub')
old_assist = re.search(r"webhook: '([^']*)'", c).group(1)
if a.assistant_webhook:
    w = '' if a.assistant_webhook == 'none' else a.assistant_webhook
    c = sub1(c, r"webhook: '[^']*'", f"webhook: '{q(w)}'", 'assistant.webhook')
(dst / 'config.js').write_text(c, encoding='utf-8')

h = (dst / 'index.html').read_text(encoding='utf-8')
h, n = re.subn(r'[a-z0-9]+\.supabase\.co(?= )', host, h)
if n < 2: sys.exit('لم أجد عنوان القاعدة في ترويسة الحماية بـ index.html')
if a.assistant_webhook:
    oh = re.match(r'https://[^/]+', old_assist).group(0) if old_assist else None
    nh = re.match(r'https://[^/]+', a.assistant_webhook).group(0) if a.assistant_webhook != 'none' else ''
    if oh and oh != nh: h = h.replace(' ' + oh, (' ' + nh) if nh else '')
if a.name:
    e = html.escape(a.name)
    h = sub1(h, r'<title>[^<]*<', lambda _: f'<title>{e}<', 'عنوان الصفحة')
    h = sub1(h, r'(app-title" content=)"[^"]*"', lambda m: f'{m[1]}"{e}"', 'اسم التطبيق في index.html')
    mf = dst / 'manifest.webmanifest'; m = json.loads(mf.read_text(encoding='utf-8'))
    m.update(name=a.name, short_name=a.name, description=a.sub or a.name)
    mf.write_text(json.dumps(m, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    sw = dst / 'sw.js'
    sw.write_text(sub1(sw.read_text(encoding='utf-8'), r"d\.title \|\| '[^']*'", lambda _: f"d.title || '{q(a.name)}'", 'عنوان الإشعار'), encoding='utf-8')
(dst / 'index.html').write_text(h, encoding='utf-8')
print('جاهز:', dst, '| القاعدة', host, '| البيئة', a.env, '| مفتاح التخزين', a.storage_key)
