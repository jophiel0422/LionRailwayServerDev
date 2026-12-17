#!/usr/bin/env bash
# 重建測試專用資料庫 CentctrlTest：只建結構（dump 的建表腳本＋sequence＋db/patches），不匯入資料。
# test-local.sh 每次執行測試前呼叫；開發用的 Centctrl 不受影響。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
source "$ROOT/.env.local"
CONTAINER=centctrl-mssql
DB=CentctrlTest

"$ROOT/db/start-mssql.sh" >/dev/null

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
# dump 開頭有 BOM 與 USE [Centctrl]，必須拿掉，否則會在開發用的 Centctrl 上 DROP／CREATE 資料表
iconv -f UTF-16LE -t UTF-8 "$ROOT/db/dump/CentralAPI_DB.sql" | tr -d '\r' | sed '1s/^\xEF\xBB\xBF//' \
  | grep -viE '^[^[:alnum:]]*USE[[:space:]]' > "$TMP/schema.sql"
# 防護：腳本中只要還有 USE 或指名 Centctrl，就停止
if grep -qiE '(^|[^[:alnum:]_])USE[[:space:]]+\[|\[Centctrl\]|Centctrl\.' "$TMP/schema.sql"; then
  echo "建表腳本仍指定資料庫，停止" >&2; exit 1
fi
# 明確指定在測試資料庫執行
{ printf 'USE [%s]\nGO\n' "$DB"; cat "$TMP/schema.sql"; } > "$TMP/schema_test.sql" && mv "$TMP/schema_test.sql" "$TMP/schema.sql"

cat > "$TMP/pre.sql" <<'SQL'
CREATE SEQUENCE dbo.seq_Request AS BIGINT START WITH 1 INCREMENT BY 1 NO CACHE;
CREATE SEQUENCE dbo.seq_Order AS BIGINT START WITH 1 INCREMENT BY 1 NO CACHE;
SQL

docker exec "$CONTAINER" rm -rf /tmp/testdb >/dev/null
docker exec "$CONTAINER" mkdir -p /tmp/testdb
docker cp "$TMP/." "$CONTAINER":/tmp/testdb/ >/dev/null

sqlcmd() {
  docker exec -e SQLCMDPASSWORD="$MSSQL_SA_PASSWORD" "$CONTAINER" \
    /opt/mssql-tools18/bin/sqlcmd -C -S localhost -U sa -b -I -f 65001 "$@" \
    | grep -vE '^\([0-9]+ rows? affected\)$|^$|^Changed database context' || true
  return "${PIPESTATUS[0]}"
}

sqlcmd -Q "IF DB_ID(N'$DB') IS NOT NULL BEGIN ALTER DATABASE [$DB] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [$DB]; END;
           CREATE DATABASE [$DB] COLLATE Chinese_Taiwan_Stroke_CI_AS;"
sqlcmd -d "$DB" -i /tmp/testdb/pre.sql
sqlcmd -d "$DB" -i /tmp/testdb/schema.sql
docker exec "$CONTAINER" rm -rf /tmp/testdb

"$ROOT/db/apply-patches.sh" "$DB" >/dev/null
n="$(docker exec -e SQLCMDPASSWORD="$MSSQL_SA_PASSWORD" "$CONTAINER" /opt/mssql-tools18/bin/sqlcmd -C -S localhost -U sa -h -1 -W -d "$DB" \
      -Q "SET NOCOUNT ON; SELECT COUNT(*) FROM sys.tables")"
[ "${n//[^0-9]/}" -gt 0 ] || { echo "$DB 沒有建出資料表" >&2; exit 1; }
echo "✓ 測試資料庫 $DB 已重建（只有結構）"
