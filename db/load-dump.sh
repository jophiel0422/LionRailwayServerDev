#!/usr/bin/env bash
# 以測試站 dump 重建本機資料庫 Centctrl（整個資料庫 DROP 後重建，本機資料全部覆蓋）
#
# 來源（db/dump/，測試站 SSMS 產生，UTF-16）：
#   CentralAPI_DB.sql             表結構與索引（IF NOT EXISTS 才 CREATE，所以先砍掉整個資料庫）
#   CentralAPI_DB_DATA.sql        資料（INSERT，不含 Order）
#   CentralAPI_DB_DATA_Order.sql  Order 資料（另外給的檔案）
# 處理：
#   - 先建 sequence（seq_Request／seq_Order；dump 未含，但資料表 DEFAULT 會用到）
#   - 結構檔已建好外鍵，而 Ticket／Train 參照 Order、Order 在另一個檔案：
#     匯入期間暫停所有外鍵，匯完再以 WITH CHECK 啟用（資料對不上會報錯）
#   - 不匯入 DataProtectionKeys（測試站 Cookie 金鑰，本機自行產生即可）
#   - 匯入後把 sequence 調到現有單號最大值 + 1，避免新單號撞號
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DUMP="$ROOT/db/dump"
# shellcheck disable=SC1091
source "$ROOT/.env.local"
CONTAINER=centctrl-mssql
DB=Centctrl

if [ "${1:-}" != "--yes" ]; then
  echo "將以 dump 重建本機資料庫 ${DB}（整個資料庫會被刪除重建）。確認請加 --yes"
  exit 1
fi

"$ROOT/db/start-mssql.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "▶ 轉換編碼（UTF-16 → UTF-8）"
iconv -f UTF-16LE -t UTF-8 "$DUMP/CentralAPI_DB.sql" | tr -d '\r' > "$TMP/schema.sql"
iconv -f UTF-16LE -t UTF-8 "$DUMP/CentralAPI_DB_DATA.sql" | tr -d '\r' \
  | awk '/SET IDENTITY_INSERT \[dbo\]\.\[DataProtectionKeys\] ON/{skip=1} !skip{print} /SET IDENTITY_INSERT \[dbo\]\.\[DataProtectionKeys\] OFF/{skip=0}' \
  > "$TMP/data.sql"
iconv -f UTF-16LE -t UTF-8 "$DUMP/CentralAPI_DB_DATA_Order.sql" | tr -d '\r' > "$TMP/data_order.sql"

cat > "$TMP/pre.sql" <<'SQL'
CREATE SEQUENCE dbo.seq_Request AS BIGINT START WITH 1 INCREMENT BY 1 NO CACHE;
CREATE SEQUENCE dbo.seq_Order AS BIGINT START WITH 1 INCREMENT BY 1 NO CACHE;
SQL

cat > "$TMP/fk_off.sql" <<'SQL'
EXEC sp_MSforeachtable N'ALTER TABLE ? NOCHECK CONSTRAINT ALL';
SQL

cat > "$TMP/fk_on.sql" <<'SQL'
EXEC sp_MSforeachtable N'ALTER TABLE ? WITH CHECK CHECK CONSTRAINT ALL';
SQL

cat > "$TMP/post.sql" <<'SQL'
SET NOCOUNT ON;
DECLARE @r BIGINT = ISNULL((SELECT MAX(CAST(RIGHT(reqOrdrNo, 5) AS BIGINT)) FROM dbo.Request WHERE reqOrdrNo LIKE N'REQ-%'), 0) + 1;
DECLARE @o BIGINT = ISNULL((SELECT MAX(CAST(RIGHT(bookOrdrNo, 5) AS BIGINT)) FROM dbo.[Order] WHERE bookOrdrNo LIKE N'BK-%'), 0) + 1;
DECLARE @sql NVARCHAR(400) = N'ALTER SEQUENCE dbo.seq_Request RESTART WITH ' + CAST(@r AS NVARCHAR(20)) + N'; ALTER SEQUENCE dbo.seq_Order RESTART WITH ' + CAST(@o AS NVARCHAR(20)) + N';';
EXEC (@sql);
SELECT CONCAT(N'seq_Request 下一號: ', @r, N'　seq_Order 下一號: ', @o);
SQL

docker exec "$CONTAINER" rm -rf /tmp/dump >/dev/null
docker exec "$CONTAINER" mkdir -p /tmp/dump
docker cp "$TMP/." "$CONTAINER":/tmp/dump/ >/dev/null

sqlcmd() {
  docker exec -e SQLCMDPASSWORD="$MSSQL_SA_PASSWORD" "$CONTAINER" \
    /opt/mssql-tools18/bin/sqlcmd -C -S 127.0.0.1 -U sa -b -I -f 65001 "$@"
  # -b：遇錯即停　-I：QUOTED_IDENTIFIER ON（Ticket 等表有篩選索引，INSERT 需要）
}

# 只顯示錯誤訊息（濾掉 "(n rows affected)"），保留 sqlcmd 結束碼
run_quiet() { sqlcmd "$@" | grep -vE '^\([0-9]+ rows? affected\)$|^$|^Changed database context' || true; return "${PIPESTATUS[0]}"; }

echo "▶ 重建資料庫 $DB"
sqlcmd -Q "IF DB_ID(N'$DB') IS NOT NULL BEGIN ALTER DATABASE [$DB] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [$DB]; END;
           CREATE DATABASE [$DB] COLLATE Chinese_Taiwan_Stroke_CI_AS;"
echo "▶ 建立 sequence";   run_quiet -d "$DB" -i /tmp/dump/pre.sql
echo "▶ 建立資料表與索引"; run_quiet -d "$DB" -i /tmp/dump/schema.sql
echo "▶ 暫停外鍵";        run_quiet -d "$DB" -i /tmp/dump/fk_off.sql
echo "▶ 匯入資料（約 18 萬筆，需數分鐘）"
time run_quiet -d "$DB" -i /tmp/dump/data.sql
echo "▶ 匯入 Order";      run_quiet -d "$DB" -i /tmp/dump/data_order.sql
echo "▶ 啟用並檢查外鍵";  run_quiet -d "$DB" -i /tmp/dump/fk_on.sql
echo "▶ 調整 sequence";   sqlcmd -d "$DB" -h -1 -W -i /tmp/dump/post.sql

docker exec "$CONTAINER" rm -rf /tmp/dump

# repo 新增、dump 尚未包含的資料表與索引
"$ROOT/db/apply-patches.sh"
echo "✓ 完成：資料庫 $DB"
