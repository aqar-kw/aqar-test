#!/usr/bin/env python3
# ينسخ «دليل-التشغيل.md» قسماً داخل «دليل-المساعد.md» بين العلامتين، لأن المساعد الذكي يقرأ ملفه وحده.
# شغّله بعد أي تعديل على دليل التشغيل:  python3 tools/merge-guide.py
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
A, B = '<!-- دليل-التشغيل: بداية -->', '<!-- دليل-التشغيل: نهاية -->'
src = (root / 'دليل-التشغيل.md').read_text(encoding='utf-8').strip().split('\n')[1:]  # بلا عنوان الملف
body = '\n'.join(src).strip()
block = f'{A}\n# 12 · دليل التشغيل: أين تضبط كل إعداد (لمدير المنشأة)\n\n{body}\n{B}'
p = root / 'دليل-المساعد.md'
s = p.read_text(encoding='utf-8')
if A in s:
    s = s[:s.index(A)] + block + s[s.index(B) + len(B):]
else:
    i = s.index('\n# أسئلة شائعة')
    s = s[:i] + '\n' + block + '\n' + s[i:]
p.write_text(s, encoding='utf-8')
