#!/usr/bin/env bash
# 建立實驗環境：db1 主庫 → db2 從庫（XtraBackup 備份機）、db3 還原機、ctl 中控機；灌資料、在 db2 做完整備份
source "$(dirname "$0")/lib.sh"
{
fresh db1 db2 db3 ctl
note "初始化 MySQL（db1 主庫、db2 從庫、db3 還原機）"
init_node db1 1 00-server.cnf ../pitr/pitr.cnf
init_node db2 2 00-server.cnf ../pitr/pitr.cnf
init_node db3 3 00-server.cnf ../pitr/pitr.cnf
# 還原機的 mysqld 用 --defaults-file 啟動（正式環境常見的做法）：PITR 引擎會從 systemd unit 讀出 my.cnf 路徑，
# 交給 xtrabackup --defaults-file，並在第一次啟動前暫時加上 skip-replica-start
x db3 "mkdir -p /etc/systemd/system/mysqld.service.d && printf '[Service]\nExecStart=\nExecStart=/usr/sbin/mysqld --defaults-file=/etc/my.cnf \$MYSQLD_OPTS\n' > /etc/systemd/system/mysqld.service.d/defaults-file.conf && systemctl daemon-reload && systemctl restart mysqld && systemctl cat mysqld | grep -E '^ExecStart=.+'"
x db1 "mysqld --version; xtrabackup --version 2>&1 | tail -1; cat /etc/rocky-release"
m db1 "SELECT @@gtid_mode, @@binlog_format, @@binlog_row_image, @@log_replica_updates, @@max_binlog_size;"

note "主從複寫：db1 → db2（db2 也是備份機，log_replica_updates=ON，所以 db2 的 binlog 有主庫的所有交易）"
m db1 "CREATE USER 'repl'@'192.168.59.%' IDENTIFIED BY '$RPW'; GRANT REPLICATION SLAVE ON *.* TO 'repl'@'192.168.59.%';"
m db2 "CHANGE REPLICATION SOURCE TO SOURCE_HOST='db1', SOURCE_USER='repl', SOURCE_PASSWORD='$RPW', SOURCE_AUTO_POSITION=1, GET_SOURCE_PUBLIC_KEY=1; START REPLICA; SET PERSIST super_read_only=ON;"

note "PITR 引擎用 TCP 127.0.0.1 連還原出來的 MySQL（沿用來源的帳號）；skip_name_resolve=ON 時 root@localhost 對不到 127.0.0.1，所以來源要有 root@127.0.0.1"
m db1 "CREATE USER 'root'@'127.0.0.1' IDENTIFIED BY '$PW'; GRANT ALL ON *.* TO 'root'@'127.0.0.1' WITH GRANT OPTION; SELECT user, host FROM mysql.user WHERE user = 'root';"

note "SSH（port 52222、金鑰登入）：ctl（中控機）→ db2/db3；db3 → db2、db1（手動還原時在還原機拉備份、送回匯出檔）"
x ctl "python manage.py generate_ssh_key >/dev/null && cat /app/data/ssh/id_ed25519.pub | cut -c1-40"
x db3 "ssh-keygen -q -t ed25519 -N '' -f /root/.ssh/id_ed25519 <<< y >/dev/null; echo \$(hostname) key ok"
CTLPUB=$(docker compose exec -T ctl cat /app/data/ssh/id_ed25519.pub); DB3PUB=$(docker compose exec -T db3 cat /root/.ssh/id_ed25519.pub)
for n in db1 db2; do docker compose exec -T $n bash -c "mkdir -p /root/.ssh && chmod 700 /root/.ssh && printf '%s\n%s\n' '$CTLPUB' '$DB3PUB' > /root/.ssh/authorized_keys && chmod 600 /root/.ssh/authorized_keys"; done
docker compose exec -T db3 bash -c "printf '%s\n' '$CTLPUB' >> /root/.ssh/authorized_keys && chmod 600 /root/.ssh/authorized_keys"
x db3 "for h in db2 db1; do ssh -p 52222 -o StrictHostKeyChecking=accept-new -o BatchMode=yes root@\$h hostname; done"

note "灌資料：shop（要還原的業務表）+ logdb.access_log（約 1 GB、與這次事故無關的大表）"
m db1 "CREATE DATABASE shop; CREATE DATABASE logdb;
CREATE TABLE shop.customers (id INT PRIMARY KEY, name VARCHAR(40), level VARCHAR(10), updated_at DATETIME(6) DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6));
CREATE TABLE shop.orders (id BIGINT AUTO_INCREMENT PRIMARY KEY, customer_id INT NOT NULL, amount DECIMAL(10,2) NOT NULL, status VARCHAR(16) NOT NULL, updated_at DATETIME(6) DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6), KEY (customer_id), KEY (status));
CREATE TABLE shop.payments (id BIGINT AUTO_INCREMENT PRIMARY KEY, customer_id INT NOT NULL, amount DECIMAL(10,2), FOREIGN KEY (customer_id) REFERENCES shop.customers (id));
CREATE TABLE logdb.access_log (id BIGINT AUTO_INCREMENT PRIMARY KEY, ts DATETIME(6) DEFAULT CURRENT_TIMESTAMP(6), path VARCHAR(200), body VARCHAR(1000));
SET SESSION cte_max_recursion_depth = 1000000;
INSERT INTO shop.customers (id, name, level) WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n+1 FROM s WHERE n < 10000) SELECT n, CONCAT('customer-', n), ELT(1 + n % 3, 'normal', 'silver', 'gold') FROM s;
INSERT INTO shop.orders (customer_id, amount, status) WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n+1 FROM s WHERE n < 200000) SELECT 1 + n % 10000, (n % 997) + 0.5, ELT(1 + n % 4, 'paid', 'shipped', 'delivered', 'refunded') FROM s;
INSERT INTO shop.payments (customer_id, amount) SELECT customer_id, amount FROM shop.orders WHERE id <= 50000;"
t0
for i in $(seq 1 10); do
  q db1 "SET SESSION cte_max_recursion_depth = 1000000; INSERT INTO logdb.access_log (path, body) WITH RECURSIVE s(n) AS (SELECT 1 UNION ALL SELECT n+1 FROM s WHERE n < 100000) SELECT CONCAT('/api/v1/items/', n), REPEAT(MD5(n), 30) FROM s;"
done
tn "logdb.access_log 寫入 100 萬筆"
m db1 "SELECT table_schema, table_name, table_rows, ROUND((data_length+index_length)/1024/1024) AS mb FROM information_schema.tables WHERE table_schema IN ('shop','logdb') ORDER BY 1,2;"
sleep 5
G=$(q db1 'SELECT @@GLOBAL.gtid_executed' | tr -d '\n')
m db2 "SELECT WAIT_FOR_EXECUTED_GTID_SET('$G', 300) AS waited;   -- 0 = db2 已追上 db1"
x db2 "du -sh /var/lib/mysql; ls /var/lib/mysql/shop /var/lib/mysql/logdb"

note "在 db2（從庫）做 XtraBackup 完整備份：/opt/backup/mysql/YYYYMMDD/HH:MM:SS-F"
t0
x db2 'BK=/opt/backup/mysql/$(date +%Y%m%d)/$(date +%H:%M:%S)-F; mkdir -p $BK; xtrabackup --backup --parallel=4 --target-dir=$BK > /tmp/xtrabackup.log 2>&1; tail -1 /tmp/xtrabackup.log; echo $BK > /root/last_backup; echo "備份目錄：$BK"'
tn "完整備份"
x db2 'BK=$(cat /root/last_backup); du -sh $BK; cat $BK/xtrabackup_binlog_info; grep -E "^(tool_version|server_version|start_time|end_time|binlog_pos)" $BK/xtrabackup_info'
} 2>&1 | tee results/10-setup.log
