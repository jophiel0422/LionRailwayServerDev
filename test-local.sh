#!/usr/bin/env bash
# 本機執行 Centctrl.Api.Tests（黑箱測試需要本機 SQL Server 與 Redis；測試用資料庫 CentctrlTest 每次重建）
#
#   ./test-local.sh                          全部測試
#   ./test-local.sh --filter "Category!=Integration"   只跑不需要 DB 的測試
#
# 其餘參數原樣交給 dotnet test。設定與 run-local.sh 相同（tools/local-env.sh）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
export DOTNET_ROOT="${DOTNET_ROOT:-$HOME/.dotnet}"
export PATH="$DOTNET_ROOT:$PATH"
export DOTNET_CLI_TELEMETRY_OPTOUT=1

set -a
[ -f "$ROOT/.env.local" ] && source "$ROOT/.env.local"
set +a
source "$ROOT/tools/local-env.sh"

# 開發用的 Centctrl 先套用 patches、repo 的 Database/ 腳本與 seeds（都可重複執行）。
# 測試只用 CentctrlTest，新腳本若只在測試 DB 生效，主程式會因缺欄位或缺表失敗而測試看不出來（2026-12-16 ApiCallLog 欄位即是此例）
if ! out="$("$ROOT/db/apply-patches.sh" 2>&1)"; then
  echo "$out" >&2
  echo "✗ 套用 DB 腳本到 Centctrl 失敗" >&2
  exit 1
fi
echo "✓ Centctrl 已套用 DB 腳本"

# 每次測試前重建測試專用資料庫 CentctrlTest（只有結構），開發用的 Centctrl 不受影響
"$ROOT/db/test-db.sh"

# 測試準備資料與主程式都連 CentctrlTest（明文連線字串只存在於這個行程的環境變數；主程式用的加密版本由測試加密後設定）
export CENTCTRL_TEST_DB="Server=127.0.0.1,1433;Database=CentctrlTest;User Id=sa;Password=${MSSQL_SA_PASSWORD:-};TrustServerCertificate=True"

exec dotnet test "$ROOT/server_repo/Centctrl.Api.Tests/Centctrl.Api.Tests.csproj" "$@"
