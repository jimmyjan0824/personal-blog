#!/usr/bin/env bash
# 情境二：報表變慢了 —— slow log、sys schema 找出元凶，EXPLAIN / EXPLAIN ANALYZE 判讀，冗餘索引
. "$(dirname "$0")/lib.sh"
exec > >(tee results/40-slow-query.log) 2>&1

Q1="SELECT COUNT(*), SUM(total) FROM orders WHERE DATE(created_at) = '2026-11-15'"
Q2="SELECT COUNT(*), SUM(total) FROM orders WHERE status = 'pending' AND created_at >= '2026-09-01'"
Q3="SELECT c.id, c.name, SUM(oi.qty * oi.price) AS amount FROM customers c JOIN orders o ON o.customer_id = c.id JOIN order_items oi ON oi.order_id = o.id WHERE c.city = '台中市' AND o.created_at >= '2026-11-01' GROUP BY c.id, c.name ORDER BY amount DESC LIMIT 10"

note "1. 慢查詢紀錄（mysql.slow_log）與 sys.statement_analysis"
mcp slow_query_log '{"limit":5}' \
  "sql=SELECT query, exec_count, total_latency, avg_latency, rows_examined_avg, full_scan FROM sys.statement_analysis WHERE db = 'shop' LIMIT 5"

note "2. 逐一看執行計畫（format=traditional 才會附 warnings）"
mcp "explain=$Q1" "explain=$Q2" "explain=$Q3"

note "3. EXPLAIN ANALYZE：實際執行，看每一步真正花的時間與筆數"
mcp "sql=EXPLAIN ANALYZE $Q2" "sql=EXPLAIN ANALYZE $Q3"

note "4. 索引健檢：冗餘索引、欄位選擇性"
mcp "sql=SELECT table_name, redundant_index_name, redundant_index_columns, dominant_index_name, dominant_index_columns FROM sys.schema_redundant_indexes WHERE table_schema = 'shop'" \
  "sql=SELECT status, COUNT(*) AS cnt FROM orders GROUP BY status ORDER BY cnt" \
  "sql=SELECT city, COUNT(*) AS cnt FROM customers GROUP BY city"
