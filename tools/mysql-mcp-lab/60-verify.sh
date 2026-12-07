#!/usr/bin/env bash
# 情境四：驗證改善效果 —— 改寫 Q1、新索引的執行計畫、city 索引到底有沒有用、改善前後的 sys.statement_analysis
. "$(dirname "$0")/lib.sh"
exec > >(tee results/60-verify.log) 2>&1

Q1B="SELECT COUNT(*), SUM(total) FROM orders WHERE created_at >= '2026-11-15' AND created_at < '2026-11-15' + INTERVAL 1 DAY"
Q2="SELECT COUNT(*), SUM(total) FROM orders WHERE status = 'pending' AND created_at >= '2026-09-01'"
Q3="SELECT c.id, c.name, SUM(oi.qty * oi.price) AS amount FROM customers c JOIN orders o ON o.customer_id = c.id JOIN order_items oi ON oi.order_id = o.id WHERE c.city = '台中市' AND o.created_at >= '2026-11-01' GROUP BY c.id, c.name ORDER BY amount DESC LIMIT 10"

note "1. Q1 改寫成範圍條件、Q2 用上新索引"
mcp "explain=$Q1B" "sql=EXPLAIN ANALYZE $Q1B" "explain=$Q2" "sql=EXPLAIN ANALYZE $Q2"

note "2. Q3：試加 customers(city) 索引（在 db1 加，複寫到 db2）"
m db1 "ALTER TABLE shop.customers ADD INDEX idx_city (city);"
sync_db2
mcp "explain=$Q3" "sql=EXPLAIN ANALYZE $Q3"
m db1 "ALTER TABLE shop.customers DROP INDEX idx_city;   -- 沒有改善，移除"
sync_db2

note "3. 清空 db2 統計，用改寫後的程式（v2）再跑一次報表，比較 sys.statement_analysis"
m db2 "CALL sys.ps_truncate_all_tables(FALSE);"
echo "[db2]# bash /root/conf/workload.sh 5 v2"
docker compose exec -T db2 bash /root/conf/workload.sh 5 v2
echo
mcp "sql=SELECT query, exec_count, total_latency, avg_latency, rows_examined_avg, full_scan FROM sys.statement_analysis WHERE db = 'shop' LIMIT 5"
