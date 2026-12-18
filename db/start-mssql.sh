#!/usr/bin/env bash
# 本機 SQL Server 2022（Docker）啟動腳本
# - 容器已存在 → 啟動；不存在 → 建立（定序對齊測試站 Chinese_Taiwan_Stroke_CI_AS）
# - 資料存在具名 volume centctrl-mssql，刪容器不會遺失
# - 確保資料庫 Centctrl 存在（與測試站同名）
# - 不自動重啟、記憶體上限 2GB：用時執行本腳本，用完執行 stop-mssql.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
source "$ROOT/.env.local"

CONTAINER=centctrl-mssql
VOLUME=centctrl-mssql
IMAGE=mcr.microsoft.com/mssql/server:2022-latest
PORT=1433
DB=Centctrl   # 與測試站資料庫名稱一致
COLLATION=Chinese_Taiwan_Stroke_CI_AS

# Docker Desktop 未開 → 自動開啟並等待
if ! docker info >/dev/null 2>&1; then
  echo -n "▶ 啟動 Docker Desktop"
  # 若 Docker 仍在結束中，等它完全退出再開
  for _ in $(seq 1 30); do pgrep -f com.docker.backend >/dev/null || break; sleep 1; done
  open -a Docker
  for i in $(seq 1 60); do
    if docker info >/dev/null 2>&1; then echo " ✓"; break; fi
    # 每 20 秒補一次 open，防止啟動指令被忽略
    if [ $((i % 10)) -eq 0 ]; then open -a Docker; fi
    echo -n "."; sleep 2
  done
  docker info >/dev/null
fi

if docker container inspect "$CONTAINER" >/dev/null 2>&1; then
  echo "▶ 啟動既有容器 $CONTAINER"
  docker start "$CONTAINER" >/dev/null
else
  echo "▶ 建立容器 ${CONTAINER}（${IMAGE}）"
  docker run -d \
    --name "$CONTAINER" \
    --platform linux/amd64 \
    --restart no \
    --memory 2500m \
    -e ACCEPT_EULA=Y \
    -e MSSQL_PID=Developer \
    -e MSSQL_SA_PASSWORD="$MSSQL_SA_PASSWORD" \
    -e MSSQL_COLLATION="$COLLATION" \
    -e MSSQL_MEMORY_LIMIT_MB=2048 \
    -e TZ=Asia/Taipei \
    -p 127.0.0.1:$PORT:1433 \
    -v "$VOLUME":/var/opt/mssql \
    "$IMAGE" >/dev/null
fi

sqlcmd() {
  docker exec -e SQLCMDPASSWORD="$MSSQL_SA_PASSWORD" "$CONTAINER" \
    /opt/mssql-tools18/bin/sqlcmd -C -S 127.0.0.1 -U sa -b "$@"
}

echo -n "▶ 等待 SQL Server 就緒"
for _ in $(seq 1 60); do
  if sqlcmd -Q "SELECT 1" >/dev/null 2>&1; then echo " ✓"; break; fi
  echo -n "."; sleep 2
done
sqlcmd -Q "SELECT 1" >/dev/null

sqlcmd -Q "IF DB_ID(N'$DB') IS NULL CREATE DATABASE [$DB] COLLATE $COLLATION;"

sqlcmd -h -1 -W -Q "SET NOCOUNT ON; SELECT 'server: ' + CONVERT(nvarchar(128), SERVERPROPERTY('ProductVersion')) + ' / ' + CONVERT(nvarchar(128), SERVERPROPERTY('Collation')); SELECT 'db ${DB}: ' + CONVERT(nvarchar(128), DATABASEPROPERTYEX(N'$DB','Collation'));"
echo "✓ 連線：127.0.0.1,$PORT  帳號 sa（密碼見 .env.local）"
