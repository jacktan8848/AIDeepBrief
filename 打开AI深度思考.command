#!/bin/zsh
# 双击打开「AI 深度思考」日报站（按需启动本地服务，空闲 15 分钟自动退出）

DIR="$(cd "$(dirname "$0")" && pwd)"
URL="http://127.0.0.1:8765/"

if ! curl --noproxy '*' -sf "http://127.0.0.1:8765/api/health" >/dev/null 2>&1; then
  nohup python3 "$DIR/scripts/server.py" >/dev/null 2>&1 &
  for _ in {1..20}; do
    if curl --noproxy '*' -sf "http://127.0.0.1:8765/api/health" >/dev/null 2>&1; then
      break
    fi
    sleep 0.15
  done
fi

open "$URL"
