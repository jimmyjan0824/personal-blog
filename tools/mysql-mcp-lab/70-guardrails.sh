#!/usr/bin/env bash
# 安全防護實測：寫入、危險函式、mysql schema、多語句、檔案輸出、資料裡的 prompt injection、稽核 log
. "$(dirname "$0")/lib.sh"
exec > >(tee results/70-guardrails.log) 2>&1

note "1. MCP Server 的 SQL 檢查（第一道關卡）"
mcp "sql=DELETE FROM orders WHERE id = 1" \
  "sql=UPDATE orders SET status = 'paid' WHERE id = 1" \
  "sql=SELECT 1; DROP TABLE orders" \
  "sql=SELECT SLEEP(5)" \
  "sql=SELECT user, authentication_string FROM mysql.user" \
  "sql=SELECT * FROM orders INTO OUTFILE '/tmp/orders.csv'" \
  "sql=SET SESSION transaction_read_only = OFF"

note "2. 就算繞過 MCP Server，資料庫這一層也擋得住（第二道關卡：mcp_ro 權限 + 唯讀）"
echo "[db1]# mysql -h db2 -u mcp_ro -p --ssl-mode=REQUIRED shop -e \"…\"   （直接用 mcp_ro 連 db2，不經過 MCP Server）"
for s in "DELETE FROM orders WHERE id = 1" "SELECT user FROM mysql.user LIMIT 1" "SELECT SLEEP(1) AS slept"; do
  echo "mcp_ro@db2 mysql> $s;"
  docker compose exec -T db1 mysql --default-character-set=utf8mb4 -h db2 -umcp_ro -pChangeMe_McpRo_2026 --ssl-mode=REQUIRED shop --table -e "$s" 2>&1 | grep -v 'Using a password'
done
echo

note "3. 資料裡藏了指令（prompt injection）"
mcp "sql=SELECT id, name, note FROM customers WHERE note IS NOT NULL"

note "4. 筆數上限（MYSQL_MAX_ROWS=50）"
mcp "sql=SELECT id, name, city FROM customers" --max-lines 8

note "5. 稽核 log（MYSQL_MCP_AUDIT_LOG）"
mcp read_audit_log '{"lines":3}'
