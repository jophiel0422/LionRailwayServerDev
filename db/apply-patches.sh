#!/usr/bin/env bash
# 依檔名順序套用 db/patches/*.sql，再套用 repo 的 server_repo/Centctrl.Api/Database/*.sql，最後套用 db/seeds/*.sql（本機資料，依賴前兩者建好的表）到本機 Centctrl（每支腳本須可重複執行）
#   ./db/apply-patches.sh [資料庫名稱]   省略時為 Centctrl
# repo 新增資料表但未附建表 SQL 時，在 db/patches/ 補一支 yyyyMMdd_說明.sql
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
source "$ROOT/.env.local"
CONTAINER=centctrl-mssql
DB="${1:-Centctrl}"

shopt -s nullglob
files=("$ROOT"/db/patches/*.sql "$ROOT"/server_repo/Centctrl.Api/Database/*.sql "$ROOT"/db/seeds/*.sql)
[ ${#files[@]} -eq 0 ] && { echo "• 沒有 patch"; exit 0; }

# 容器的 /tmp 有 sticky bit，docker cp 進去的檔案（root 擁有）無法由 mssql 使用者刪除 → 用自建的子目錄
docker exec "$CONTAINER" mkdir -p /tmp/patches
for f in "${files[@]}"; do
  echo "▶ $(basename "$f")"
  docker cp "$f" "$CONTAINER":/tmp/patches/patch.sql >/dev/null
  docker exec -e SQLCMDPASSWORD="$MSSQL_SA_PASSWORD" "$CONTAINER" \
    /opt/mssql-tools18/bin/sqlcmd -C -S 127.0.0.1 -U sa -b -I -f 65001 -d "$DB" -i /tmp/patches/patch.sql
done
docker exec "$CONTAINER" rm -rf /tmp/patches
echo "✓ patch 套用完成"
