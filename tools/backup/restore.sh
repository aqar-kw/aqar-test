#!/usr/bin/env bash
# استرجاع نسخة مفكوكة إلى قاعدة فارغة (مشروع Supabase جديد). لا تشغّله أبداً على قاعدة الموقع العامل.
#   bash restore.sh <مجلد النسخة بعد فك الضغط> "<عنوان القاعدة الجديدة>"
set -euo pipefail
dir=${1:?مجلد النسخة المفكوكة}; db=${2:?عنوان القاعدة الجديدة}
n=$(psql "$db" -XAtc "select count(*) from pg_tables where schemaname = 'public'")
[ "$n" = 0 ] || { echo "القاعدة ليست فارغة (فيها $n جدولاً). توقف." >&2; exit 1; }
t0=$(date +%s)
q() { psql "$db" -X -q -v ON_ERROR_STOP=1 "$@"; }
q -c "create schema if not exists extensions" -c "create extension if not exists pgcrypto with schema extensions"
# المستخدمون أولاً لأن جداول النظام تشير إليهم، بلا مشغّلات. ثم الهيكل والبيانات، وschema public موجود سلفاً
q -1 -c "set session_replication_role = replica" -f "$dir/auth-storage-data.sql"
sed -e '/^CREATE SCHEMA public;$/d' "$dir/schema-and-data.sql" > "$dir/.restore.sql"
q -1 -f "$dir/.restore.sql"
rm -f "$dir/.restore.sql"
q -f "$dir/post-restore.sql"
echo "اكتملت القاعدة خلال $(( $(date +%s) - t0 )) ثانية. الباقي: رفع المرفقات ثم نشر دوال الخادم (دليل-الاسترجاع.md)."
