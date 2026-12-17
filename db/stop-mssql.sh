#!/usr/bin/env bash
# 停止本機 SQL Server 容器（資料保留在 volume）
#   ./db/stop-mssql.sh          只停容器
#   ./db/stop-mssql.sh --all    停容器並關閉 Docker Desktop（釋放全部記憶體）
set -euo pipefail
CONTAINER=centctrl-mssql

if docker info >/dev/null 2>&1; then
  if [ "$(docker container inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null)" = "true" ]; then
    echo "▶ 停止 $CONTAINER"
    docker stop "$CONTAINER" >/dev/null
  else
    echo "• $CONTAINER 未在執行"
  fi
  if [ "${1:-}" = "--all" ]; then
    echo "▶ 關閉 Docker Desktop"
    osascript -e 'quit app "Docker Desktop"' 2>/dev/null || osascript -e 'quit app "Docker"'
    # 等 Docker 完全結束，避免緊接著 start 時 open 被忽略
    for _ in $(seq 1 30); do
      pgrep -f com.docker.backend >/dev/null || break
      sleep 1
    done
  fi
else
  echo "• Docker 未在執行"
fi
echo "✓ 完成"
