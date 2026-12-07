#!/bin/bash
# 模擬報表系統在 replica（db2）上跑的查詢：以 report 帳號連線，每種查詢跑數次
#   用法（在 db2 容器內）：bash /root/conf/workload.sh [輪數，預設 5]
#   第二個參數 v2：Q1 改用範圍條件（照 MCP 診斷後的建議修改程式）
R=${1:-5}
V=${2:-v1}
M="mysql --default-character-set=utf8mb4 -h127.0.0.1 -ureport -pChangeMe_Report_2026 shop"
for i in $(seq 1 $R); do
  d=$(printf '2026-11-%02d' $((i + 10)))
  # Q1：某一天的訂單（對有索引的 created_at 套函式）
  if [ "$V" = v2 ]; then
    $M -e "SELECT COUNT(*), SUM(total) FROM orders WHERE created_at >= '$d' AND created_at < '$d' + INTERVAL 1 DAY" >/dev/null 2>&1
  else
    $M -e "SELECT COUNT(*), SUM(total) FROM orders WHERE DATE(created_at) = '$d'" >/dev/null 2>&1
  fi
  # Q2：某段期間 pending 訂單（status 沒有索引）
  $M -e "SELECT COUNT(*), SUM(total) FROM orders WHERE status = 'pending' AND created_at >= '2026-09-01'" >/dev/null 2>&1
  # Q3：各城市消費前 10 名（city 沒有索引，三表 JOIN）
  $M -e "SELECT c.id, c.name, SUM(oi.qty * oi.price) AS amount FROM customers c JOIN orders o ON o.customer_id = c.id JOIN order_items oi ON oi.order_id = o.id WHERE c.city = '台中市' AND o.created_at >= '2026-11-01' GROUP BY c.id, c.name ORDER BY amount DESC LIMIT 10" >/dev/null 2>&1
  # Q4：單一客戶的訂單（走 idx_customer，很快）
  $M -e "SELECT id, status, total FROM orders WHERE customer_id = $((i * 1000)) ORDER BY created_at DESC LIMIT 10" >/dev/null 2>&1
done 2>&1 | grep -v 'Using a password'
echo "workload done: $R rounds ($V)"
