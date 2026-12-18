#!/usr/bin/env bash
# 產生本機 DB 的加密連線字串，寫入 .env.local 的 CENTCTRLAPI_CONN_ENCRYPTED
# 需要：私有套件已放入 _packages/（LionTech.Utility）、.env.local 有 MSSQL_SA_PASSWORD
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ENV="$ROOT/.env.local"
export DOTNET_ROOT="${DOTNET_ROOT:-$HOME/.dotnet}"
export PATH="$DOTNET_ROOT:$PATH"
export DOTNET_CLI_TELEMETRY_OPTOUT=1

# shellcheck disable=SC1090
source "$ENV"
PLAIN="Server=127.0.0.1,1433;Database=Centctrl;User Id=sa;Password=${MSSQL_SA_PASSWORD};Encrypt=True;TrustServerCertificate=True"

# 第一次執行時 dotnet run 會先建置並把建置訊息印到 stdout，只取最後一行十六進位密文
ENC="$(printf '%s' "$PLAIN" | dotnet run "$ROOT/tools/conn_encrypt/encrypt.cs" | grep -E '^[0-9A-Fa-f]+$' | tail -n 1)"
[ -n "$ENC" ] || { echo "✗ 加密失敗：encrypt.cs 沒有輸出密文" >&2; exit 1; }

# 移除舊值後寫入（.env.local 權限維持 600）
grep -v '^CENTCTRLAPI_CONN_ENCRYPTED=' "$ENV" > "$ENV.tmp" || true
printf 'CENTCTRLAPI_CONN_ENCRYPTED=%s\n' "$ENC" >> "$ENV.tmp"
mv "$ENV.tmp" "$ENV"
chmod 600 "$ENV"
echo "✓ 已寫入 .env.local 的 CENTCTRLAPI_CONN_ENCRYPTED"
