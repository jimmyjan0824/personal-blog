#!/usr/bin/env bash
# 情境三：在 primary 套用索引建議 → replica 延遲了 —— 用 MCP 查出是誰擋住複寫
. "$(dirname "$0")/lib.sh"
exec > >(tee results/50-index-replica-lag.log) 2>&1

note "1. （模擬）報表系統在 db2 開了交易沒有結束：BEGIN; SELECT … 之後就閒置"
echo "[db2]# (echo \"BEGIN; SELECT COUNT(*) FROM orders WHERE customer_id = 1;\"; sleep 3600) | mysql -ureport shop &"
docker compose exec -d db2 bash -c "(echo \"BEGIN; SELECT COUNT(*) FROM orders WHERE customer_id = 1;\"; sleep 3600) | mysql --default-character-set=utf8mb4 -h127.0.0.1 -ureport -pChangeMe_Report_2026 shop >/dev/null 2>&1"
sleep 2
echo

note "2. DBA 在 db1 套用索引建議：新增 (status, created_at)、移除冗餘的 idx_customer"
m db1 "ALTER TABLE shop.orders ADD INDEX idx_status_created (status, created_at), DROP INDEX idx_customer;"
m db1 "INSERT INTO shop.orders (customer_id, status, total, created_at) VALUES (1, 'pending', 100, NOW()), (2, 'pending', 200, NOW());"
echo "# 主機端：sleep 30"
sleep 30
echo

note "3. 用 MCP 診斷：複寫狀態"
mcp "sql=SHOW REPLICA STATUS" \
  "sql=SELECT WORKER_ID, SERVICE_STATE, APPLYING_TRANSACTION, APPLYING_TRANSACTION_START_APPLY_TIMESTAMP AS apply_start FROM performance_schema.replication_applier_status_by_worker WHERE APPLYING_TRANSACTION <> ''"

note "4. 用 MCP 診斷：誰在等、誰擋住"
mcp process_list \
  "sql=SELECT object_name, waiting_pid, waiting_lock_type, blocking_pid, blocking_lock_type, sql_kill_blocking_connection FROM sys.schema_table_lock_waits" \
  "sql=SELECT trx_mysql_thread_id AS thread_id, trx_state, trx_started, TIMESTAMPDIFF(SECOND, trx_started, NOW()) AS age_sec, trx_query FROM information_schema.innodb_trx" \
  "sql=SHOW ENGINE INNODB STATUS"

BLOCKER=$(q db2 "SELECT blocking_pid FROM sys.schema_table_lock_waits LIMIT 1")
note "5. MCP 的 kill_query 能處理嗎？（blocking_pid = $BLOCKER）"
mcp kill_query "{\"id\": $BLOCKER}"

note "6. DBA 在 db2 結束卡住的連線，確認 replica 追上"
m db2 "KILL $BLOCKER;"
sync_db2
mcp "sql=SHOW REPLICA STATUS" list_indexes '{"database":"shop","table":"orders"}'
