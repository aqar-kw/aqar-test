# يبني tools/backup/decrypt.html: أداة فك النسخة على الجهاز بلا إنترنت (ملف واحد فيه مكتبة التشفير).
import pathlib
root = pathlib.Path(__file__).resolve().parents[2]
age = (root / 'assets/vendor/age.js').read_text(encoding='utf-8').replace('</script', '<\\/script')
tpl = (root / 'tools/backup/decrypt.tpl.html').read_text(encoding='utf-8')
(root / 'tools/backup/decrypt.html').write_text(tpl.replace('/*AGE*/', age), encoding='utf-8')
