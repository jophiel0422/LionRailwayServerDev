#!/usr/bin/env bash
# 測試稽核的自動部分（/test-audit 指令與終端機共用）：跑全部測試，同時產生逐筆結果與涵蓋率，整理成摘要
#   ./tools/test-audit.sh
# 需要本機 DB 已開啟（./db/db.sh up）。結果放在 _test-audit/latest/（每次覆蓋）：
#   results.trx               每個測試的結果（Visual Studio 等工具可開啟）
#   coverage.cobertura.xml    涵蓋率原始資料（只用到其中 Centctrl.Api 的部分）
#   summary.txt               摘要：測試結果、各檔涵蓋率、沒執行到的行與沒走完的分支（附原始碼）
# 涵蓋率用測試套件內建的量測功能（Microsoft.NET.Test.Sdk 已附），不需要另外安裝工具。
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/_test-audit/latest"
rm -rf "$OUT"
mkdir -p "$OUT"

"$ROOT/test-local.sh" \
  --logger "trx;LogFileName=$OUT/results.trx" \
  --collect "Code Coverage;Format=cobertura" \
  --results-directory "$OUT/raw" > "$OUT/test-output.log" 2>&1
status=$?

cov="$(find "$OUT/raw" -name '*.cobertura.xml' 2>/dev/null | head -1)"
if [ -z "$cov" ] || [ ! -f "$OUT/results.trx" ]; then
  echo "沒有產生測試結果或涵蓋率檔，測試輸出最後 30 行：" >&2
  tail -30 "$OUT/test-output.log" >&2
  exit 1
fi
mv "$cov" "$OUT/coverage.cobertura.xml"
rm -rf "$OUT/raw"

python3 "$ROOT/tools/test_audit_report.py" "$OUT/results.trx" "$OUT/coverage.cobertura.xml" > "$OUT/summary.txt"
cat "$OUT/summary.txt"
echo
echo "完整結果：$OUT"
exit $status
