#!/usr/bin/env bash
# 本機 DB 開關（/db 指令與終端機共用）
#   ./db/db.sh            同 up
#   ./db/db.sh up         DB 未開啟時開啟（含 Docker Desktop）；已開啟則只回報狀態
#   ./db/db.sh down       關閉 DB 並關閉 Docker Desktop（釋放記憶體）
#   ./db/db.sh status     顯示目前狀態
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
CONTAINER=centctrl-mssql

status() {
  if ! docker info >/dev/null 2>&1; then
    echo "● Docker：未執行　● DB：關閉"
    return 1
  fi
  local state
  state="$(docker container inspect -f '{{.State.Status}}' "$CONTAINER" 2>/dev/null || echo "不存在")"
  if [ "$state" = "running" ]; then
    local mem
    mem="$(docker stats --no-stream --format '{{.MemUsage}}' "$CONTAINER" 2>/dev/null || true)"
    echo "● Docker：執行中　● DB：開啟（127.0.0.1,1433 / Centctrl）　記憶體 $mem"
    return 0
  fi
  echo "● Docker：執行中　● DB：$state"
  return 1
}

case "${1:-up}" in
  up)
    if status >/dev/null 2>&1; then
      echo "DB 已在執行，不需動作"
      status
    else
      "$DIR/start-mssql.sh"
    fi
    ;;
  down)
    "$DIR/stop-mssql.sh" --all
    ;;
  status)
    status || true
    ;;
  *)
    echo "用法：db.sh [up|down|status]" >&2
    exit 2
    ;;
esac
