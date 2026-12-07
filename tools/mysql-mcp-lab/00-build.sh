#!/usr/bin/env bash
# 準備映像：mysql:8.4 與 askdba/mysql-mcp-server v1.8.0
#   一般電腦：直接 pull 官方映像即可
#   MCP_BUILD=src：拉不到 ghcr.io 時，從 v1.8.0 原始碼編譯（需要 Go 1.26），打包成 mysql-mcp-server:1.8.0-src
#                  之後執行其他腳本前要 export MCP_IMAGE=mysql-mcp-server:1.8.0-src
set -eu
cd "$(dirname "$0")"
mkdir -p results
exec > >(tee results/00-build.log) 2>&1
docker pull mysql:8.4 || echo "（pull 失敗，使用本機已有的 mysql:8.4）"
docker run --rm --entrypoint mysqld mysql:8.4 --version
if [ "${MCP_BUILD:-}" = "src" ]; then
  rm -rf /tmp/mysql-mcp-server-src
  git -c advice.detachedHead=false clone -q --depth 1 --branch v1.8.0 https://github.com/askdba/mysql-mcp-server.git /tmp/mysql-mcp-server-src
  ( cd /tmp/mysql-mcp-server-src && CGO_ENABLED=0 GOOS=linux go build \
      -ldflags="-s -w -X main.Version=v1.8.0 -X main.GitCommit=$(git rev-parse --short HEAD) -X main.BuildTime=$(date -u +%FT%TZ)" \
      -o "$OLDPWD/mcp/mysql-mcp-server" ./cmd/mysql-mcp-server )
  docker build -q -t mysql-mcp-server:1.8.0-src mcp/
  rm -f mcp/mysql-mcp-server
  MCP_IMAGE=mysql-mcp-server:1.8.0-src
else
  MCP_IMAGE=ghcr.io/askdba/mysql-mcp-server:1.8.0
  docker pull "$MCP_IMAGE"
fi
docker run --rm "$MCP_IMAGE" --version
