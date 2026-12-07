#!/usr/bin/env bash
# Lab 準備：db1 → db2 GTID 複寫、shop 範例資料、mcp_ro 唯讀帳號、在 db2 跑報表查詢
. "$(dirname "$0")/lib.sh"
exec > >(tee results/10-setup.log) 2>&1

note "1. 全新啟動 db1、db2（mysql:8.4）"
fresh
m db1 "SELECT @@hostname, @@version, @@version_comment, @@gtid_mode;"
m db2 "SELECT @@hostname, @@version, @@slow_query_log, @@log_output, @@long_query_time;"

note "2. db2 設為唯讀，建立 GTID 複寫：db1 → db2"
m db2 "SET PERSIST read_only = ON; SET PERSIST super_read_only = ON;"
# 官方映像初始化時建立 root 等帳號也會寫 binlog；兩台都清掉，db2 才不會帶著自己的 GTID（errant transaction）
m db1 "RESET BINARY LOGS AND GTIDS;"
m db2 "RESET BINARY LOGS AND GTIDS;"
m db1 "CREATE USER 'repl'@'10.0.9.%' IDENTIFIED BY 'ChangeMe_Repl_2026' REQUIRE SSL;
GRANT REPLICATION SLAVE ON *.* TO 'repl'@'10.0.9.%';"
m db2 "CHANGE REPLICATION SOURCE TO SOURCE_HOST='db1', SOURCE_USER='repl', SOURCE_PASSWORD='ChangeMe_Repl_2026',
  SOURCE_AUTO_POSITION=1, SOURCE_SSL=1;
START REPLICA;"
sleep 3
mg db2 "SELECT SERVICE_STATE FROM performance_schema.replication_connection_status UNION ALL SELECT SERVICE_STATE FROM performance_schema.replication_applier_status"

note "3. 在 db1 建立 shop 範例資料（複寫到 db2）"
echo "[db1]# mysql < /root/conf/shop.sql"
docker compose exec -T db1 bash -c "mysql --default-character-set=utf8mb4 -uroot -p'$PW' < /root/conf/shop.sql" 2>&1 | grep -v 'Using a password' | grep -v -E '^(Table|shop\.)' 
echo
m db1 "SELECT 'customers' AS tbl, COUNT(*) AS cnt FROM shop.customers UNION ALL SELECT 'products', COUNT(*) FROM shop.products
UNION ALL SELECT 'orders', COUNT(*) FROM shop.orders UNION ALL SELECT 'order_items', COUNT(*) FROM shop.order_items;"

note "4. 建立帳號（在 db1 建立，複寫到 db2）：mcp_ro 給 MCP Server、report 給報表系統"
m db1 "CREATE USER 'mcp_ro'@'10.0.9.%' IDENTIFIED BY 'ChangeMe_McpRo_2026' REQUIRE SSL WITH MAX_USER_CONNECTIONS 5;
GRANT SELECT, SHOW VIEW ON shop.* TO 'mcp_ro'@'10.0.9.%';
GRANT SELECT ON performance_schema.* TO 'mcp_ro'@'10.0.9.%';
GRANT SELECT, EXECUTE ON sys.* TO 'mcp_ro'@'10.0.9.%';
GRANT PROCESS, REPLICATION CLIENT ON *.* TO 'mcp_ro'@'10.0.9.%';
GRANT SELECT ON mysql.slow_log TO 'mcp_ro'@'10.0.9.%';
CREATE USER 'report'@'%' IDENTIFIED BY 'ChangeMe_Report_2026';
GRANT SELECT ON shop.* TO 'report'@'%';"
m db1 "SHOW GRANTS FOR 'mcp_ro'@'10.0.9.%';"

note "5. 確認 db2 已追上，並清空 db2 的統計"
sync_db2
m db2 "SELECT COUNT(*) AS orders_on_db2 FROM shop.orders;"
m db2 "CALL sys.ps_truncate_all_tables(FALSE); SET GLOBAL super_read_only = OFF; SET sql_log_bin = 0; TRUNCATE mysql.slow_log; SET GLOBAL super_read_only = ON;"   # sql_log_bin=0：不然 TRUNCATE 會在 replica 產生自己的 GTID

note "6. 在 db2 跑報表查詢（模擬報表系統，5 輪）"
echo "[db2]# bash /root/conf/workload.sh 5"
docker compose exec -T db2 bash /root/conf/workload.sh 5
echo
m db2 "SELECT COUNT(*) AS slow_log_rows FROM mysql.slow_log;"
