#!/usr/bin/env bash
# 第一步：MCP 握手、工具清單，確認連線身分（mcp_ro@db2）、TLS 與唯讀交易
. "$(dirname "$0")/lib.sh"
exec > >(tee results/20-connect.log) 2>&1

note "1. 啟動 MCP Server 的設定（compose.yaml 的 mcp 服務）"
echo "# 主機端：docker compose config mcp 的 environment（節錄）"
docker compose --profile mcp config mcp 2>/dev/null | sed -n '/environment:/,/^    [a-z_]*:$/p' | grep -E '^ {6}MYSQL_' | sed 's/ChangeMe_McpRo_2026/********/'
echo

note "2. initialize + tools/list"
mcp --show-init tools

note "3. 連線身分、TLS、唯讀交易、權限"
mcp server_info \
  "sql=SELECT CURRENT_USER(), @@hostname, @@transaction_read_only, @@super_read_only" \
  "sql=SHOW SESSION STATUS LIKE 'Ssl_version'" \
  "sql=SHOW GRANTS"
