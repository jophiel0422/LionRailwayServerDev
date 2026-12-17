#!/usr/bin/env bash
# 本機啟動 CENTCTRLAPI
#
#   ./run-local.sh            檢查 → 開 DB 與 mock → 以本機設定啟動主程式（Ctrl+C 結束）
#   ./run-local.sh --check    只做檢查並列出本機覆寫設定，不啟動
#   ./run-local.sh --no-deps  不自動開 DB／mock（已自行開好時用）
#
# 本機設定一律以環境變數覆寫（ASP.NET Core 的 Section__Key 格式），不改 repo 的 appsettings。
# 結束後 DB／mock 仍在背景執行，用 /db down、/mock down 關閉。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
PROJECT="$ROOT/server_repo/LionTech.InAPI.CENTCTRLAPI"
export DOTNET_ROOT="${DOTNET_ROOT:-$HOME/.dotnet}"
export PATH="$DOTNET_ROOT:$PATH"
export DOTNET_CLI_TELEMETRY_OPTOUT=1

CHECK_ONLY=false
WITH_DEPS=true
for a in "$@"; do
  case "$a" in
    --check) CHECK_ONLY=true ;;
    --no-deps) WITH_DEPS=false ;;
    *) echo "未知參數：$a" >&2; exit 2 ;;
  esac
done

# ---------- 檢查 ----------
ok=true
need() { if eval "$2"; then echo "✓ $1"; else echo "✗ $1 — $3"; ok=false; fi; }

[ -f "$ROOT/.env.local" ] && source "$ROOT/.env.local"

need ".NET 10 SDK" 'dotnet --list-sdks 2>/dev/null | grep -q "^10\."' "見 ONBOARDING.md 第 1 步"
need "主程式專案" '[ -f "$PROJECT/LionTech.InAPI.CENTCTRLAPI.csproj" ]' "找不到 $PROJECT"
# 私有套件：版本以 csproj 為準；已還原到 NuGet 快取（公司網路可直接還原）或 _packages/ 有 .nupkg 都算有
pkg_ok() {
  local id="$1" ver
  ver="$(sed -nE "s/.*Include=\"$id\" Version=\"([^\"]+)\".*/\1/p" "$PROJECT/LionTech.InAPI.CENTCTRLAPI.csproj" 2>/dev/null | head -1)"
  [ -n "$ver" ] || return 1
  local lid; lid="$(echo "$id" | tr '[:upper:]' '[:lower:]')"
  [ -d "${NUGET_PACKAGES:-$HOME/.nuget/packages}/$lid/$ver" ] || [ -n "$(find "$ROOT/_packages" -iname "$lid.$ver.nupkg" 2>/dev/null)" ]
}
need "私有套件 LionTech.AspNetCore.InApi" 'pkg_ok LionTech.AspNetCore.InApi' "執行 ./bootstrap.sh 還原；連不到公司套件庫時，把 .nupkg 放入 _packages/"
need "私有套件 LionTech.Utility" 'pkg_ok LionTech.Utility' "同上"
need "sa 密碼（.env.local）" '[ -n "${MSSQL_SA_PASSWORD:-}" ]' "執行 ./bootstrap.sh 產生"
need "加密連線字串（.env.local）" '[ -n "${CENTCTRLAPI_CONN_ENCRYPTED:-}" ]' "執行 ./bootstrap.sh 產生"
need "trh_mock 公鑰" '[ -f "$ROOT/trh_mock/keys/local_public.pem" ]' "執行 ./bootstrap.sh 產生"
need "本機 Redis（127.0.0.1:6379）" 'redis-cli -h 127.0.0.1 -p 6379 ping 2>/dev/null | grep -q PONG' "brew services start redis"

# ---------- 本機覆寫設定 ----------
source "$ROOT/tools/local-env.sh"

echo
echo "本機覆寫設定："
for k in ASPNETCORE_ENVIRONMENT Logging__File__Path Settings__LayoutTempPath SerpVerification__BaseUrl \
         TRH__BaseUrl TRH__KeyName TRHSftp__Host TRHSftp__Port TeamsWebhook__Enabled TeamsWebhookInternal__Enabled \
         TeamsWebhookInternal__CurrentBaseUrl Logging__Teams__Webhook Redis__ConnectionString Redis__ENV; do
  printf '  %-38s = %s\n' "$k" "${!k}"
done
printf '  %-38s = %s\n' CENTCTRLAPI__connectionString "$([ -n "$CENTCTRLAPI__connectionString" ] && echo '（已設定，加密字串）' || echo '（未設定）')"

if $CHECK_ONLY; then
  echo
  $ok && echo "✓ 檢查通過，可執行 ./run-local.sh" || echo "✗ 尚有未完成項目（見上方 ✗）"
  exit 0
fi
$ok || { echo; echo "✗ 檢查未通過，無法啟動（見上方 ✗；./run-local.sh --check 可重看）"; exit 1; }

# ---------- 相依服務 ----------
if $WITH_DEPS; then
  echo
  "$ROOT/db/db.sh" up
  "$ROOT/tools/mock.sh" up
fi

# ---------- 啟動 ----------
echo
echo "▶ 啟動 CENTCTRLAPI：http://127.0.0.1:6704/api/swagger"
echo "  登入：http://127.0.0.1:6704/api/Common/SerpSingleSignOn?userId=007257&systemId=CENTCTRLAP&sessionId=local"
echo
exec dotnet run --project "$PROJECT" --launch-profile LionTech.InAPI.CENTCTRLAPI
