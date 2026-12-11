#!/usr/bin/env bash
# 手動做一次「部分表 PITR」：只把 shop.orders 還原到事故前一筆交易，在 db3（還原機）上完成，再修回 db1
source "$(dirname "$0")/lib.sh"
SSH2='ssh -p 52222 root@db2'
STAGE=/data/pitr_stage
{
note "步驟 1：確認來源設定（db2 是備份機，binlog 就在它的 datadir）"
m db2 "SELECT @@hostname, @@version, @@gtid_mode, @@binlog_format, @@binlog_row_image, @@log_replica_updates, @@relay_log_basename;"
x db3 "mysqld --version; xtrabackup --version 2>&1 | tail -1"

note "步驟 2：找出出事的交易（GTID）"
x db2 'BK=$(cat /root/last_backup); echo "備份：$BK"; cat $BK/xtrabackup_binlog_info'
BKDIR=$(docker compose exec -T db2 cat /root/last_backup | tr -d '\r\n')
START=$(docker compose exec -T db2 bash -c "awk '{print \$1}' '$BKDIR/xtrabackup_binlog_info'" | tr -d '\r\n'); SN=${START#binlog.}; SN=$((10#$SN))
x db2 "cd /var/lib/mysql && ls binlog.0* | awk -F. '\$2 >= $SN' | tr '\n' ' '"
t0
x db2 'cd /var/lib/mysql && /root/pitr/find-big-dml.sh shop.orders 1000 $(ls binlog.0* | awk -F. "\$2 >= '$SN'")'
tn "掃描備份之後的 binlog"
BAD=$(docker compose exec -T db2 bash -c 'cd /var/lib/mysql && /root/pitr/find-big-dml.sh shop.orders 1000 $(ls binlog.0* | awk -F. "\$2 >= '$SN'")' | awk '{print $4}')
BADFILE=$(docker compose exec -T db2 bash -c 'cd /var/lib/mysql && /root/pitr/find-big-dml.sh shop.orders 1000 $(ls binlog.0* | awk -F. "\$2 >= '$SN'")' | awk '{print $1}')
echo "出事交易：$BAD（在 $BADFILE）"; echo
x db2 "cd /var/lib/mysql && mysqlbinlog --base64-output=DECODE-ROWS -vv --include-gtids='$BAD' $BADFILE | grep -A12 '^### UPDATE' | head -14"
BKDIR=$(docker compose exec -T db2 cat /root/last_backup | tr -d '\r\n')

note "步驟 3：只傳系統檔 + shop.orders 的檔案到 db3（在 db3 上執行，從 db2 拉）"
x db2 "cd '$BKDIR' && du -sh . && du -sh shop/* logdb/*"
x db3 "systemctl stop mysqld; mkdir -p $STAGE/backup $STAGE/binlog && rm -rf $STAGE/backup/* $STAGE/binlog/*; df -h $STAGE | tail -1"
t0
x db3 "$SSH2 \"cd '$BKDIR' && { find . -maxdepth 1 -type f; find ./mysql ./sys ./performance_schema -type f 2>/dev/null; ls ./shop/orders.ibd; } | tar -cf - -T -\" | tar -C $STAGE/backup -xf -
du -sh $STAGE/backup; find $STAGE/backup -name '*.ibd' | sort"
tn "傳送部分備份"

note "步驟 4：prepare（套用 redo log）"
t0
x db3 "xtrabackup --defaults-file=/etc/my.cnf --prepare --use-memory=1G --target-dir=$STAGE/backup > /tmp/prepare.log 2>&1; grep -ciE 'tablespace.*(missing|not found)|cannot open' /tmp/prepare.log; grep -iE 'missing|not found' /tmp/prepare.log | head -3; tail -1 /tmp/prepare.log"
tn "prepare"

note "步驟 5：清空 db3 的 datadir，move-back"
t0
x db3 "rm -rf /var/lib/mysql/* && xtrabackup --defaults-file=/etc/my.cnf --move-back --target-dir=$STAGE/backup > /tmp/moveback.log 2>&1; tail -1 /tmp/moveback.log; chown -R mysql:mysql /var/lib/mysql; ls /var/lib/mysql/shop"
tn "move-back"

note "步驟 6：先加 skip-replica-start 再啟動，清掉備份帶來的複寫設定"
x db3 "printf '[mysqld]\nskip-replica-start\n' > /etc/my.cnf.d/zz-pitr.cnf && systemctl start mysqld && systemctl is-active mysqld"
m db3 "SELECT channel_name, host, port FROM performance_schema.replication_connection_configuration;   -- 從 db2 的備份帶來的複寫設定"
m db3 "RESET REPLICA ALL; SELECT COUNT(*) AS channels FROM performance_schema.replication_connection_configuration;"
m db3 "SELECT COUNT(*) AS cnt, SUM(status='cancelled') AS cancelled FROM shop.orders;   -- 備份當下的資料"
m db3 "SELECT COUNT(*) FROM shop.customers;   -- 沒有傳的表：字典裡有，檔案不在"

note "步驟 7：GTID 起點設成備份的 GTID"
GT=$(docker compose exec -T db2 bash -c "awk '{print \$3}' '$BKDIR/xtrabackup_binlog_info'" | tr -d '\r\n')
m db3 "SELECT @@GLOBAL.gtid_executed;"
m db3 "RESET BINARY LOGS AND GTIDS; SET GLOBAL gtid_purged = '$GT'; SELECT @@GLOBAL.gtid_executed;"

note "步驟 8：把 binlog 搬成 db3 的 relay log"
m db3 "SELECT @@relay_log_basename, @@relay_log_index, @@server_id, @@replica_parallel_workers;"
x db3 "systemctl stop mysqld"
t0
x db3 "cd $STAGE/binlog && for f in \$(seq -f 'binlog.%06g' $SN $((10#${BADFILE#binlog.}))); do scp -q -P 52222 root@db2:/var/lib/mysql/\$f .; done; ls -l | awk 'NR>1 {print \$5, \$9}'"
tn "傳送 binlog"
x db3 "cd $STAGE/binlog && i=0; : > /var/lib/mysql/db3-relay-bin.index; for f in binlog.0*; do i=\$((i+1)); n=\$(printf 'db3-relay-bin.%06d' \$i); mv \$f /var/lib/mysql/\$n; echo /var/lib/mysql/\$n >> /var/lib/mysql/db3-relay-bin.index; done; chown mysql:mysql /var/lib/mysql/db3-relay-bin.*; cat /var/lib/mysql/db3-relay-bin.index"
x db3 "mysqlbinlog /var/lib/mysql/db3-relay-bin.000001 | grep -m3 -oE 'server id [0-9]+' | sort -u; systemctl start mysqld && systemctl is-active mysqld"

note "步驟 9：用 SQL thread 只重播 shop.orders，停在出事交易之前"
t0
m db3 "CHANGE REPLICATION SOURCE TO SOURCE_HOST='pitr-replay', RELAY_LOG_FILE='db3-relay-bin.000001', RELAY_LOG_POS=4;
CHANGE REPLICATION FILTER REPLICATE_DO_TABLE = (shop.orders);
SET GLOBAL sync_binlog = 0, GLOBAL innodb_flush_log_at_trx_commit = 0;
START REPLICA SQL_THREAD UNTIL SQL_BEFORE_GTIDS = '$BAD';
SHOW WARNINGS;"
for i in $(seq 1 300); do [ "$(q db3 "SELECT SERVICE_STATE FROM performance_schema.replication_applier_status")" = "OFF" ] && break; sleep 1; done
tn "重播到出事交易之前"
mg db3 "SHOW REPLICA STATUS" | grep -A1 -E 'mysql>|Replica_(IO|SQL)_Running:|Relay_Log_File|Until_Condition|Last_SQL_Errno|Last_SQL_Error:|Replicate_Do_Table|Executed_Gtid_Set' | grep -vE '^--$|Exec_Source_Log_Pos|Relay_Log_Pos|Relay_Source_Log_File|Replica_SQL_Running_State|Until_Log_File|Last_IO_Errno|Last_SQL_Error_Timestamp|Auto_Position|Replicate_Ignore_Table|Retrieved_Gtid_Set|Seconds_Behind|Source_SSL_Verify|Replica_IO_State'
m db3 "SET GLOBAL sync_binlog = 1, GLOBAL innodb_flush_log_at_trx_commit = 1;"

note "步驟 10：驗證 GTID 邊界與資料"
PREV=${BAD%:*}:$(( ${BAD##*:} - 1 ))
m db3 "SELECT GTID_SUBSET('$PREV', @@GLOBAL.gtid_executed) AS prev_applied, GTID_SUBSET('$BAD', @@GLOBAL.gtid_executed) AS bad_applied;   -- 要是 1 / 0"
m db3 "SELECT COUNT(*) AS cnt, SUM(status='cancelled') AS cancelled, SUM(CRC32(CONCAT_WS('#', id, customer_id, amount, status, updated_at))) AS crc FROM shop.orders;"
echo "事故前一刻在 db1 記下的值（筆數 / crc）：$(cat results/expected-orders.txt)"; echo
m db3 "STOP REPLICA; RESET REPLICA ALL; CHANGE REPLICATION FILTER REPLICATE_DO_TABLE = (); SELECT COUNT(*) AS channels FROM performance_schema.replication_connection_configuration;"
x db3 "rm -f /etc/my.cnf.d/zz-pitr.cnf"

note "步驟 11：匯出 shop.orders"
t0
x db3 "mkdir -p $STAGE/dump && cd $STAGE/dump && mysqldump --single-transaction --quick --set-gtid-purged=OFF --triggers --hex-blob shop orders | pigz -1 > shop.orders.sql.gz && sha256sum shop.orders.sql.gz | tee SHA256SUMS && ls -lh"
tn "mysqldump"

note "步驟 12：修回 db1：匯入暫存庫，只改回「事故後沒再被改過」的列"
x db3 "cd $STAGE/dump && sha256sum -c SHA256SUMS && scp -q -P 52222 shop.orders.sql.gz root@db1:/tmp/ && echo copied to db1:/tmp/"
x db1 "mysql -e 'CREATE DATABASE pitr_fix' && zcat /tmp/shop.orders.sql.gz | mysql pitr_fix && mysql -e 'SELECT COUNT(*) FROM pitr_fix.orders'"
m db1 "SELECT updated_at, COUNT(*) FROM shop.orders WHERE status = 'cancelled' GROUP BY updated_at ORDER BY 2 DESC LIMIT 3;   -- 事故那一句 UPDATE 寫入的時間"
TS=$(q db1 "SELECT updated_at FROM shop.orders WHERE status = 'cancelled' GROUP BY updated_at ORDER BY COUNT(*) DESC LIMIT 1")
t0
MAXID=$(q db1 "SELECT MAX(id) FROM pitr_fix.orders")
for lo in $(seq 0 50000 $MAXID); do
  m db1 "UPDATE shop.orders o JOIN pitr_fix.orders r ON r.id = o.id SET o.status = r.status, o.updated_at = r.updated_at WHERE o.id > $lo AND o.id <= $lo + 50000 AND o.status = 'cancelled' AND o.updated_at = '$TS'; SELECT ROW_COUNT() AS fixed;"
done
tn "分批修正 db1"
m db1 "SELECT COUNT(*) AS cnt, SUM(status='cancelled') AS cancelled, MAX(id) AS max_id FROM shop.orders;"
m db1 "SELECT COUNT(*) AS diff FROM shop.orders o JOIN pitr_fix.orders r USING (id) WHERE NOT (o.status <=> r.status AND o.amount <=> r.amount AND o.updated_at <=> r.updated_at);   -- 0 = 和事故前一致"
m db1 "SELECT COUNT(*) AS kept_after_incident FROM shop.orders o LEFT JOIN pitr_fix.orders r USING (id) WHERE r.id IS NULL;   -- 事故後的新訂單都還在"
G=$(q db1 'SELECT @@GLOBAL.gtid_executed' | tr -d '\n')
m db2 "SELECT WAIT_FOR_EXECUTED_GTID_SET('$G', 60) AS waited; SELECT COUNT(*) AS cnt, SUM(status='cancelled') AS cancelled FROM shop.orders;   -- 修正也複寫到從庫"
} 2>&1 | tee results/30-manual-table-pitr.log
