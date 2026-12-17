#!/usr/bin/env bash
# 本機假服務開關（/mock 指令與終端機共用）
#   ./tools/mock.sh [up|down|status|logs] [all|serp|trh]
#     up      未啟動者在背景啟動（預設，對象預設 all）
#     down    關閉
#     status  狀態
#     logs    顯示最近 40 行 log
#   serp = serp_mock（SERP SSO，6705）　trh = trh_mock（台鐵 TRH API，6706）
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOGDIR="$ROOT/_logs"
mkdir -p "$LOGDIR"
export DOTNET_ROOT="${DOTNET_ROOT:-$HOME/.dotnet}"
export PATH="$DOTNET_ROOT:$PATH"
export DOTNET_CLI_TELEMETRY_OPTOUT=1

ACTION="${1:-up}"
TARGET="${2:-all}"

name_of() { case "$1" in serp) echo "serp_mock（SERP SSO）";; trh) echo "trh_mock（台鐵 TRH API）";; esac; }
port_of() { case "$1" in serp) echo 6705;; trh) echo 6706;; esac; }
app_of()  { case "$1" in serp) echo "$ROOT/serp_mock/app.cs";; trh) echo "$ROOT/trh_mock/app.cs";; esac; }
log_of()  { echo "$LOGDIR/$1_mock.log"; }

is_up() { curl -s -o /dev/null -m 2 "http://127.0.0.1:$(port_of "$1")/"; }

up() {
  local t=$1 port; port=$(port_of "$t")
  if is_up "$t"; then echo "● $(name_of "$t")：已在執行 http://127.0.0.1:$port"; return 0; fi
  echo -n "▶ 啟動 $(name_of "$t")"
  nohup dotnet run "$(app_of "$t")" > "$(log_of "$t")" 2>&1 &
  for _ in $(seq 1 90); do
    if is_up "$t"; then echo " ✓ http://127.0.0.1:$port"; return 0; fi
    echo -n "."; sleep 2
  done
  echo " ✗ 啟動失敗，最後幾行 log："
  tail -15 "$(log_of "$t")"
  return 1
}

down() {
  local t=$1 pids; pids=$(lsof -ti tcp:"$(port_of "$t")" -sTCP:LISTEN 2>/dev/null)
  if [ -z "$pids" ]; then echo "● $(name_of "$t")：未執行"; return 0; fi
  kill $pids 2>/dev/null
  for _ in $(seq 1 10); do is_up "$t" || break; sleep 1; done
  echo "■ $(name_of "$t")：已關閉"
}

status() {
  local t=$1
  if is_up "$t"; then echo "● $(name_of "$t")：執行中 http://127.0.0.1:$(port_of "$t")"
  else echo "○ $(name_of "$t")：未執行"; fi
}

logs() { echo "── $(name_of "$1") log（$(log_of "$1")）"; tail -40 "$(log_of "$1")" 2>/dev/null || echo "（尚無 log）"; }

case "$TARGET" in
  all) TARGETS="serp trh" ;;
  serp|trh) TARGETS="$TARGET" ;;
  *) echo "用法：mock.sh [up|down|status|logs] [all|serp|trh]" >&2; exit 2 ;;
esac

rc=0
for t in $TARGETS; do
  case "$ACTION" in
    up) up "$t" || rc=1 ;;
    down) down "$t" ;;
    status) status "$t" ;;
    logs) logs "$t" ;;
    *) echo "用法：mock.sh [up|down|status|logs] [all|serp|trh]" >&2; exit 2 ;;
  esac
done
exit $rc
