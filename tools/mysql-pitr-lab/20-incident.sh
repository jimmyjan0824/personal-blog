#!/usr/bin/env bash
# 模擬事故：備份之後正常營運 → 有人在 db1 下了沒有 WHERE 的 UPDATE → 之後業務照常寫入
source "$(dirname "$0")/lib.sh"
# 一輪正常營運：新訂單、更新幾筆訂單狀態、同一個交易同時改 customers 和 orders、寫存取紀錄（大量 binlog）
traffic() {
  local tag=$1 rounds=$2 i
  for i in $(seq 1 $rounds); do
    q db1 "SET SESSION cte_max_recursion_depth = 100000;
INSERT INTO shop.orders (customer_id, amount, status) VALUES (1 + FLOOR(RAND()*10000), 100 + $i, 'paid');
UPDATE shop.orders SET status='shipped' WHERE id = 1 + FLOOR(RAND()*200000) AND status='paid';
BEGIN; UPDATE shop.customers SET level='gold' WHERE id = $i; INSERT INTO shop.orders (customer_id, amount, status) VALUES ($i, 999, 'paid'); COMMIT;
INSERT INTO shop.payments (customer_id, amount) VALUES ($i, 10);
INSERT INTO logdb.access_log (path, body) WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n+1 FROM s WHERE n < 2000) SELECT '/api/$tag', REPEAT(MD5(n), 30) FROM s;" >/dev/null
  done
}
{
note "備份之後的正常營運（200 輪：訂單、混合交易、存取紀錄）"
t0; traffic before 200; tn "正常營運 200 輪"
x db1 "mysql -e 'FLUSH BINARY LOGS'; sleep 1"
note "事故前一刻的 shop.orders 狀態（之後拿來核對還原結果）"
m db1 "SELECT NOW(6) AS before_incident, COUNT(*) AS cnt, SUM(status='cancelled') AS cancelled, SUM(CRC32(CONCAT_WS('#', id, customer_id, amount, status, updated_at))) AS crc FROM shop.orders;"
q db1 "SELECT COUNT(*), SUM(CRC32(CONCAT_WS('#', id, customer_id, amount, status, updated_at))) FROM shop.orders" > results/expected-orders.txt
sleep 2
note "事故：忘了加 WHERE"
m db1 "UPDATE shop.orders SET status = 'cancelled';   -- 本來要加 WHERE id = 12345"
m db1 "SELECT NOW(6) AS after_incident, COUNT(*) AS cnt, SUM(status='cancelled') AS cancelled FROM shop.orders;"
sleep 2
note "事故之後業務照常寫入 30 分鐘才發現（這裡用 100 輪模擬）：全庫還原會把這段時間的新資料一起丟掉"
t0; traffic after 100; tn "事故後營運 100 輪"
x db1 "mysql -e 'FLUSH BINARY LOGS'"
G=$(q db1 'SELECT @@GLOBAL.gtid_executed' | tr -d '\n')
m db2 "SELECT WAIT_FOR_EXECUTED_GTID_SET('$G', 300) AS waited;   -- 0 = 從庫已同步（事故也同步過去了）"
m db2 "SELECT COUNT(*) AS cnt, SUM(status='cancelled') AS cancelled FROM shop.orders;"
x db2 "ls -l /var/lib/mysql/binlog.0* | awk '{print \$5, \$6, \$7, \$8, \$9}'"
} 2>&1 | tee results/20-incident.log
