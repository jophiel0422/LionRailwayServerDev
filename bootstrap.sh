#!/usr/bin/env bash
# 第一次建置本機環境（可重複執行，已完成的步驟會略過）
#
#   ./bootstrap.sh
#
# 1. 檢查必要工具與檔案（server_repo、db/dump）
# 2. 產生本機機密：.env.local（sa 密碼）、trh_mock 金鑰
# 3. 開 DB；資料庫 Centctrl 沒有資料表時以 db/dump 載入，已有時只套用 DB 腳本
# 4. 還原套件、產生加密連線字串
# 5. ./run-local.sh --check
# 詳細說明見 ONBOARDING.md
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
ENV="$ROOT/.env.local"
KEYS="$ROOT/trh_mock/keys"
export DOTNET_ROOT="${DOTNET_ROOT:-$HOME/.dotnet}"
export PATH="$DOTNET_ROOT:$PATH"
export DOTNET_CLI_TELEMETRY_OPTOUT=1

step() { echo; echo "▶ $*"; }
fail() { echo "✗ $*" >&2; exit 1; }

# ---------- 1. 檢查 ----------
step "檢查工具與檔案"
ok=true
need() { if eval "$2" >/dev/null 2>&1; then echo "✓ $1"; else echo "✗ $1 — $3"; ok=false; fi; }
need "Docker Desktop" 'command -v docker' "安裝 Docker Desktop（ONBOARDING.md 第 1 步）"
need ".NET 10 SDK" 'dotnet --list-sdks | grep -q "^10\."' "ONBOARDING.md 第 1 步"
need "Redis（127.0.0.1:6379）" 'redis-cli -h 127.0.0.1 -p 6379 ping | grep -q PONG' "brew install redis && brew services start redis"
need "openssl" 'command -v openssl' "macOS 內建，找不到時 brew install openssl"
need "python3（/test-audit 用）" 'command -v python3' "xcode-select --install"
need "server_repo" '[ -f "$ROOT/server_repo/LionTech.InAPI.CENTCTRLAPI/LionTech.InAPI.CENTCTRLAPI.csproj" ]' \
  "把公司 repo clone 到 $ROOT/server_repo（ONBOARDING.md 第 3 步）"
for f in CentralAPI_DB.sql CentralAPI_DB_DATA.sql CentralAPI_DB_DATA_Order.sql; do
  need "db/dump/$f" '[ -f "$ROOT/db/dump/$f" ]' "取得測試站 dump 放進 db/dump/（ONBOARDING.md 第 4 步）"
done
$ok || fail "請先完成上方 ✗ 的項目，再重新執行 ./bootstrap.sh"

# ---------- 2. 本機機密 ----------
step "本機機密"
if [ -f "$ENV" ] && grep -q '^MSSQL_SA_PASSWORD=.' "$ENV"; then
  echo "• .env.local 已有 sa 密碼，沿用"
else
  # SQL Server 要求大小寫、數字、符號；只用英數與 -，source 與連線字串都不需跳脫
  pw="Dev-$(openssl rand -hex 10)-Xy9"
  { echo "# 本機開發用機密，勿提交、勿外傳"; echo "MSSQL_SA_PASSWORD=$pw"; } > "$ENV"
  chmod 600 "$ENV"
  echo "✓ 已產生 .env.local（sa 密碼）"
fi
if [ -f "$KEYS/local_private.pem" ] && [ -f "$KEYS/local_public.pem" ]; then
  echo "• trh_mock 金鑰已存在，沿用"
else
  mkdir -p "$KEYS"
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$KEYS/local_private.pem" 2>/dev/null
  openssl pkey -in "$KEYS/local_private.pem" -pubout -out "$KEYS/local_public.pem"
  chmod 600 "$KEYS/local_private.pem"
  echo "✓ 已產生 trh_mock 金鑰（trh_mock/keys/）"
fi

# ---------- 3. DB ----------
step "本機 SQL Server"
"$ROOT/db/db.sh" up
# shellcheck disable=SC1090
source "$ENV"
tables="$(docker exec -e SQLCMDPASSWORD="$MSSQL_SA_PASSWORD" centctrl-mssql /opt/mssql-tools18/bin/sqlcmd -C -S 127.0.0.1 -U sa \
  -h -1 -W -d Centctrl -Q "SET NOCOUNT ON; SELECT COUNT(*) FROM sys.tables")"
if [ "${tables//[^0-9]/}" -eq 0 ]; then
  step "載入測試站 dump（約數分鐘）"
  "$ROOT/db/load-dump.sh" --yes
else
  echo "• Centctrl 已有資料表，不重新載入（要重載：./db/load-dump.sh --yes）"
  "$ROOT/db/apply-patches.sh"
fi

# ---------- 4. 套件與連線字串 ----------
step "還原套件"
for p in LionTech.InAPI.CENTCTRLAPI/LionTech.InAPI.CENTCTRLAPI.csproj Centctrl.Api.Tests/Centctrl.Api.Tests.csproj; do
  dotnet restore "$ROOT/server_repo/$p" >/dev/null || fail "還原失敗：${p}（再執行 dotnet restore $ROOT/server_repo/$p 看完整訊息；找不到 LionTech.* 表示連不到公司套件庫）"
done
echo "✓ 套件還原完成"

if grep -q '^CENTCTRLAPI_CONN_ENCRYPTED=.' "$ENV"; then
  echo "• .env.local 已有加密連線字串，沿用"
else
  step "產生加密連線字串"
  "$ROOT/tools/conn_encrypt.sh"
fi

# ---------- 5. 最終檢查 ----------
step "最終檢查"
"$ROOT/run-local.sh" --check | grep -E '^[✓✗]'
echo
echo "完成。啟動主程式：./run-local.sh　跑測試：./test-local.sh"
echo "用完關閉 DB 與 mock 釋放記憶體：./db/db.sh down、./tools/mock.sh down"
