---
title: MySQL PITR 自動化實務：XtraBackup + binlog 只還原單一張表，誤下 UPDATE 不必整台倒回
date: 2026-12-11 18:00:00 +0800
categories: [MySQL, 維運]
tags: [mysql, mysql84, percona, xtrabackup, pitr, binlog, gtid, relay-log, replication-filter, backup, automation, dba]
description: 有人在正式機下了沒有 WHERE 的 UPDATE，30 分鐘後才發現，期間還有新訂單寫入。全庫還原會把新資料一起丟掉，所以改用「部分表 PITR」：從 XtraBackup 完整備份只取系統檔 + 出事的表，把 binlog 當成 relay log，用 REPLICATE_DO_TABLE + START REPLICA UNTIL SQL_BEFORE_GTIDS 只重播那張表、停在出事交易之前，再分批修回正式機。附完整手動步驟、PITR 管理後台的實際畫面，以及部分表與全庫還原的實測數據。
media_subpath: /assets/img/posts/mysql-pitr-automation
---

> **TL;DR**
>
> - **適用**：MySQL 8.4 LTS（8.0、5.7 指令不同處有註明）、Percona XtraBackup 8.4、`gtid_mode=ON`、`binlog_format=ROW`。
> - **情境**：只有一張表被改壞，而事故之後還有其他正常寫入。全庫還原會連那段時間的新資料一起倒回，所以只還原出事的那張表。
> - **做法**：從完整備份只傳**系統檔 + 指定表的 `.ibd`**，prepare / move-back 之後把 binlog 改名成**還原機的 relay log**，用 `CHANGE REPLICATION FILTER REPLICATE_DO_TABLE` + `START REPLICA SQL_THREAD UNTIL SQL_BEFORE_GTIDS` 只重播這張表、停在出事交易之前。
> - **結果**：1.3 GB 的備份只傳 137 MB。手動照做，結果和事故前一刻的 checksum 完全相同。用 PITR 管理後台點選操作，指定表還原 **21 秒**完成（全庫還原 38 秒），事故後新增的 200 筆訂單一筆都沒少。
{: .prompt-tip }

> **關於版本與實測範圍**
>
> - Percona Server **8.4.11-12**、Percona XtraBackup **8.4.0-8**，Rocky Linux 9 容器 + systemd（x86_64，4 vCPU / 15 GB）。
> - 文中指令與輸出都是實際執行的結果，終端機截圖由實測 log 產生。管理後台的畫面是在同一組環境實際操作時截的圖。
> - 資料量刻意縮小（備份 1.3 GB，其中 1.2 GB 是無關的大表），秒數只能看相對關係，不能直接換算成正式環境的時間。
> - 腳本與完整輸出：[`tools/mysql-pitr-lab`](https://github.com/jimmyjan0824/personal-blog/tree/main/tools/mysql-pitr-lab)（`10-setup.sh` → `20-incident.sh` → `30-manual-table-pitr.sh` → `40-admin-setup.sh` → `shots/ui-*.js`，輸出在 `results/`）。
> - PITR 管理後台與還原引擎是我自己寫的內部工具（Go 引擎 + Django 後台），程式碼沒有公開。手動步驟不需要這套工具，照著做就能重現。
{: .prompt-warning }

## 問題背景：為什麼需要「只還原一張表」

先看一個很常見的事故：

```sql
UPDATE shop.orders SET status = 'cancelled';   -- 本來要加 WHERE id = 12345
```

20 萬筆訂單全部變成 `cancelled`，主從複寫在幾毫秒內就同步到所有從庫，高可用架構擋不住。更麻煩的是，**通常不會馬上發現**：客服接到電話、追查原因、確認範圍，半小時就過去了，這段期間系統照常接單。

這時候手上的工具大概是這幾種：

| 做法 | 問題 |
| :--- | :--- |
| 延遲從庫 | 要在延遲時間內發現才有用（見 [HA Lab 11]({% post_url 2026-11-20-mysql-ha-lab-11-multisource-delayed-filter %})） |
| 全庫 PITR | 整個實例倒回事故前，**事故後的新訂單、其他表的正常異動全部消失**，還要再想辦法補回來 |
| 手動從 binlog 反推 | 用改前映像產生反向 SQL（flashback）。20 萬列可以做，但要自己處理 UPDATE 前後映像、欄位型別，而且很難驗證 |
| **部分表 PITR** | 只還原 `shop.orders` 到事故前一筆交易，匯出後再把「被事故改壞、之後沒再動過」的列修回去 |
{: .wrap }

這篇的主角是最後一種。它比全庫還原多幾個步驟，而且每一步都有坑，所以我把它寫成了自動化工具。下面先拆解原理，再一步一步手動做一次，最後看工具怎麼把同一件事變成點幾下滑鼠。

## 核心原理與方案比較

### 全庫 PITR 回顧

[HA Lab 12]({% post_url 2026-11-20-mysql-ha-lab-12-xtrabackup-pitr %}) 做過全庫 PITR，流程是：

1. XtraBackup 完整備份 → 另一台 **prepare**（套用 redo log）→ **copy-back / move-back**。
2. 啟動 MySQL，`gtid_purged` 設成備份的 GTID。
3. `mysqlbinlog --exclude-gtids=<出事那筆> ... | mysql` 重播 binlog。

這裡只需要改兩件事，就能變成「只還原一張表」：

### 改法 1：只傳系統檔 + 指定表的檔案

InnoDB 是 file-per-table，每張表一個 `.ibd`。還原機只需要：

- datadir 根目錄的檔案：`ibdata1`、`undo_001/002`、`mysql.ibd`（8.0 以後的資料字典）、`xtrabackup_*`。
- `mysql/`、`sys/`、`performance_schema/` 目錄。
- 要還原的表：`shop/orders.ibd`（分割表是 `orders#p#*.ibd`，5.7 還有 `.frm`）。

沒傳的表在資料字典裡**還在，只是檔案不在**。prepare 會出現 tablespace missing 的警告，MySQL 還是能正常啟動，查那些表會得到 `ERROR 1812 Tablespace is missing`，不去碰它們就好。

### 改法 2：用 SQL thread + 複寫過濾重播，而不是 `mysqlbinlog | mysql`

`mysqlbinlog` 最細只能用 `--database` 過濾到資料庫，沒有「只輸出某張表」的選項；而且同一個交易可能同時改了好幾張表，用文字處理去切 binlog 很容易切壞。比較穩的做法是讓 MySQL 自己的複寫 applier 來做：

1. 把備份之後的 binlog **改名成還原機的 relay log**，寫進 relay log index。
2. `CHANGE REPLICATION SOURCE TO ... RELAY_LOG_FILE='xxx-relay-bin.000001', RELAY_LOG_POS=4` 指向第一個檔（不需要真的連到任何 source）。
3. `CHANGE REPLICATION FILTER REPLICATE_DO_TABLE = (shop.orders)`：只套用這張表的列事件。同一個交易裡其他表的變更會被略過，**GTID 照樣記進 `gtid_executed`**，所以 GTID 邊界還是可以驗證。
4. `START REPLICA SQL_THREAD UNTIL SQL_BEFORE_GTIDS = '<出事那筆>'`：精確停在出事交易之前，只開 SQL thread，不開 IO thread。

### 方案比較

| | 全庫 PITR | 部分表 PITR |
| :--- | :--- | :--- |
| 傳輸 / 磁碟 | 整份備份 | 系統檔 + 指定表 |
| 重播方式 | `mysqlbinlog \| mysql` | relay log + SQL thread + `REPLICATE_DO_TABLE` |
| 停止點 | `--stop-position` / `--exclude-gtids` | `UNTIL SQL_BEFORE_GTIDS` / `SQL_AFTER_GTIDS` |
| 事故後的其他寫入 | 一起被倒回 | 不受影響（只修那張表） |
| 限制 | 幾乎沒有 | 需要 ROW 格式、外鍵要一起選、不能有 STATEMENT 格式的 DML |
| 適合 | 整台壞掉、大範圍誤刪 | 一兩張表被誤改、誤刪 |
{: .wrap }

我選部分表 PITR，再加上一個「修回正式機」的步驟：**還原機上的資料只是參考答案，正式機只修被事故改壞、之後沒再被改過的列**。

## 實驗環境

| 主機 | IP | 角色 |
| :--- | :--- | :--- |
| `db1` | 192.168.59.11 | 正式主庫，事故發生在這裡 |
| `db2` | 192.168.59.12 | 從庫兼 XtraBackup 備份機，`log_replica_updates=ON`，binlog 就在 datadir |
| `db3` | 192.168.59.13 | 還原機（獨立主機，不要在正式機上還原） |
| `ctl` | 192.168.59.20 | PITR 中控機：管理後台 + 還原引擎，用 SSH 52222 連 `db2`、`db3` |
{: .wrap }

資料：

| 表 | 筆數 | 備份裡的大小 | 說明 |
| :--- | ---: | ---: | :--- |
| `shop.orders` | 20 萬 | 31 MB | 要還原的表 |
| `shop.customers` / `shop.payments` | 1 萬 / 5 萬 | 9 MB / 13 MB | `payments` 有外鍵指向 `customers` |
| `logdb.access_log` | 100 萬 | 1.2 GB | 和事故無關的大表 |
{: .wrap }

時間線（`20-incident.sh`）：

1. 在 `db2` 做 XtraBackup 完整備份：`/opt/backup/mysql/20261211/17:24:25-F`。
2. 正常營運 200 輪：新訂單、更新訂單狀態、**同一個交易同時改 `customers` 和 `orders`**、大量寫入 `access_log`。
3. 記下 `shop.orders` 的筆數與 checksum：200400 筆、`430746814173034`，這就是還原的正確答案。
4. 事故：`UPDATE shop.orders SET status = 'cancelled';`（20 萬列）。
5. 事故後業務照常 100 輪，新增 200 筆訂單。全庫還原的話，這 200 筆會消失。

PITR 用到的設定（`conf/pitr.cnf`，`db1`、`db2`、`db3` 都放）：

```ini
[mysqld]
gtid_mode                  = ON
enforce_gtid_consistency   = ON
binlog_format              = ROW        # 部分表 PITR 一定要 ROW（8.4 預設）
binlog_row_image           = FULL       # 驗證資料內容需要完整的改前 / 改後映像（預設）
log_replica_updates        = ON         # 備份機（從庫）自己的 binlog 也記錄主庫的交易（8.4 預設）
binlog_expire_logs_seconds = 604800     # binlog 至少保留到下一次完整備份之後
```

## 實戰步驟：手動做一次部分表 PITR

以下每一步都是 `30-manual-table-pitr.sh` 實際執行的指令。`<備份目錄>`、GTID、檔名換成你環境的值。

### 步驟 0：事前檢查

在備份機（`db2`）確認來源的設定：

```sql
SELECT @@version, @@gtid_mode, @@binlog_format, @@binlog_row_image, @@log_replica_updates;
-- 8.4.11-12 | ON | ROW | FULL | 1
```

還原機（`db3`）的 MySQL 與 XtraBackup 大版本要和來源一樣：

```bash
mysqld --version
xtrabackup --version
```

### 步驟 1：找出出事的交易（GTID）

先看備份停在哪個 binlog 位置、GTID 到哪裡：

```bash
cat /opt/backup/mysql/20261211/17:24:25-F/xtrabackup_binlog_info
# binlog.000012	238	8e14d10f-f544-11f1-ae87-c2fb5aaa7ac5:1-24,90a6897c-f544-11f1-8fe3-2a6eca4364cd:1
```

接著掃描備份之後的 binlog，找出「一個交易改了很多 `shop.orders` 的列」的交易。我把它寫成一支小腳本 [`find-big-dml.sh`](https://github.com/jimmyjan0824/personal-blog/blob/main/tools/mysql-pitr-lab/conf/find-big-dml.sh)，核心是 `mysqlbinlog --base64-output=DECODE-ROWS -v` 加 awk 依 GTID 計數：

```bash
cd /var/lib/mysql
/root/pitr/find-big-dml.sh shop.orders 1000 binlog.000012 binlog.000013 binlog.000014 binlog.000015 binlog.000016 binlog.000017
```

![找出出事交易](m01-find-gtid.png){: .shadow }
_掃描 600 MB 的 binlog 約 7 秒，找到 `:865` 這筆 UPDATE 改了 200400 列_

再解碼這一筆確認內容：

```bash
mysqlbinlog --base64-output=DECODE-ROWS -vv --include-gtids='8e14d10f-f544-11f1-ae87-c2fb5aaa7ac5:865' binlog.000017 | grep -A12 '^### UPDATE' | head -14
```

![解碼出事交易](m02-decode.png){: .shadow }
_改前 `shipped`、改後 `cancelled`，`updated_at` 被改成事故當下的時間_

記下三個值：**出事 GTID** `…:865`、**binlog 範圍** `binlog.000012`（備份位置）到 `binlog.000017`（出事交易所在的檔）、**備份 GTID**（`xtrabackup_binlog_info` 第 3 欄）。

> 不想自己掃 binlog 的話，`mysqlbinlog -v` 加上 `grep -c '^### UPDATE'` 也能大概看出哪個檔有大量異動。用 GTID 而不是時間當停止點，因為同一秒內可能有很多筆交易，GTID 能精確到「出事那一筆的前一筆」。
{: .prompt-tip }

### 步驟 2：只傳系統檔 + 指定表到還原機

在還原機 `db3` 上執行，先停掉 MySQL、準備暫存目錄（和 datadir 放同一顆磁碟，之後 move-back 才只是改名）：

```bash
systemctl stop mysqld
mkdir -p /data/pitr_stage/backup /data/pitr_stage/binlog
```

從備份機用 tar 串流，只拉需要的檔案：

```bash
ssh -p 52222 root@db2 "cd '/opt/backup/mysql/20261211/17:24:25-F' && { find . -maxdepth 1 -type f; find ./mysql ./sys ./performance_schema -type f 2>/dev/null; ls ./shop/orders.ibd; } | tar -cf - -T -" | tar -C /data/pitr_stage/backup -xf -
```

- `find . -maxdepth 1 -type f`：根目錄的 `ibdata1`、`undo_*`、`mysql.ibd`、`xtrabackup_*`。
- `mysql/ sys/ performance_schema/`：系統庫。
- `./shop/orders.ibd`：要還原的表。多張表就多列幾個；分割表加上 `./shop/orders#p#*`；5.7 還要 `.frm`。

```bash
du -sh /data/pitr_stage/backup
# 137M
```

![只傳系統檔與指定表](m03-partial-copy.png){: .shadow }
_1.3 GB 的備份裡，1.2 GB 是無關的 `logdb.access_log`，只要傳 137 MB_

### 步驟 3：prepare

```bash
xtrabackup --defaults-file=/etc/my.cnf --prepare --use-memory=1G --target-dir=/data/pitr_stage/backup
```

輸出會有一行 `Use --innodb-directories to find the tablespace files...` 的警告，這是因為沒傳的表找不到檔案，**預期內**，最後一行是 `completed OK!` 就好。

> `--defaults-file` 要帶**還原機自己的 my.cnf**，而且要放在第一個參數。正式環境如果有設定 `innodb_undo_tablespaces` 之類的選項，XtraBackup 沒讀到的話 undo 檔不會放到正確位置，MySQL 會起不來。
{: .prompt-info }

### 步驟 4：清空 datadir、move-back

```bash
rm -rf /var/lib/mysql/*
xtrabackup --defaults-file=/etc/my.cnf --move-back --target-dir=/data/pitr_stage/backup
chown -R mysql:mysql /var/lib/mysql
```

用 `--move-back` 而不是 `--copy-back`：同一個檔案系統上只是改名，不用多佔一份空間。

### 步驟 5：先關掉自動複寫，再啟動

備份是在**從庫**做的，複寫設定（8.x 存在 `mysql.slave_master_info` 表裡）會跟著備份過來。直接啟動的話，還原出來的 MySQL 會自己連回 `db1`，把事故之後的交易（包含那筆 UPDATE）全部追上。

```bash
printf '[mysqld]\nskip-replica-start\n' > /etc/my.cnf.d/zz-pitr.cnf
systemctl start mysqld
```

```sql
SELECT channel_name, host, port FROM performance_schema.replication_connection_configuration;
-- ''  | db1 | 3306      ← 從 db2 的備份帶過來的
RESET REPLICA ALL;
SELECT COUNT(*) AS cnt, SUM(status='cancelled') AS cancelled FROM shop.orders;
-- 200000 | 0             ← 備份當下的資料
```

8.0.26 以前用 `skip-slave-start`；8.0.22 以前用 `RESET SLAVE ALL`。

### 步驟 6：GTID 起點設成備份的 GTID

```sql
RESET BINARY LOGS AND GTIDS;   -- 8.0 是 RESET MASTER
SET GLOBAL gtid_purged = '8e14d10f-f544-11f1-ae87-c2fb5aaa7ac5:1-24,90a6897c-f544-11f1-8fe3-2a6eca4364cd:1';
```

這樣 SQL thread 會自動略過備份裡已經有的交易。

### 步驟 7：把 binlog 搬成還原機的 relay log

先查還原機的 relay log 名稱與 `server_id`：

```sql
SELECT @@relay_log_basename, @@relay_log_index, @@server_id, @@replica_parallel_workers;
-- /var/lib/mysql/db3-relay-bin | /var/lib/mysql/db3-relay-bin.index | 3 | 4
```

停掉 MySQL（relay log index 要在 MySQL 停止時改），把 `binlog.000012` ～ `binlog.000017` 拉過來：

```bash
systemctl stop mysqld
cd /data/pitr_stage/binlog
for f in binlog.000012 binlog.000013 binlog.000014 binlog.000015 binlog.000016 binlog.000017; do scp -q -P 52222 root@db2:/var/lib/mysql/$f .; done
```

依序改名成 `db3-relay-bin.000001`、`000002`……，並寫進 index：

```bash
i=0
: > /var/lib/mysql/db3-relay-bin.index
for f in binlog.0*; do i=$((i+1)); n=$(printf 'db3-relay-bin.%06d' $i); mv $f /var/lib/mysql/$n; echo /var/lib/mysql/$n >> /var/lib/mysql/db3-relay-bin.index; done
chown mysql:mysql /var/lib/mysql/db3-relay-bin.*
```

確認 binlog 裡的 `server_id` 和還原機**不一樣**（一樣的話，SQL thread 會把它們當成自己的事件略過）：

```bash
mysqlbinlog /var/lib/mysql/db3-relay-bin.000001 | grep -m3 -oE 'server id [0-9]+' | sort -u
# server id 1
# server id 2
systemctl start mysqld
```

### 步驟 8：只重播 `shop.orders`，停在出事交易之前

```sql
CHANGE REPLICATION SOURCE TO SOURCE_HOST='pitr-replay', RELAY_LOG_FILE='db3-relay-bin.000001', RELAY_LOG_POS=4;
CHANGE REPLICATION FILTER REPLICATE_DO_TABLE = (shop.orders);
SET GLOBAL sync_binlog = 0, GLOBAL innodb_flush_log_at_trx_commit = 0;   -- 重播期間加速，結束改回
START REPLICA SQL_THREAD UNTIL SQL_BEFORE_GTIDS = '8e14d10f-f544-11f1-ae87-c2fb5aaa7ac5:865';
```

- `SOURCE_HOST='pitr-replay'` 只是個名字，不會真的連線，因為只啟動 SQL thread。
- 8.0 是 `CHANGE MASTER TO MASTER_HOST=...`、`START SLAVE SQL_THREAD UNTIL ...`。

等 SQL thread 自己停下來：

```sql
SHOW REPLICA STATUS\G
```

![重播到出事交易之前](m04-replay.png){: .shadow }
_`Until_Condition: SQL_BEFORE_GTIDS`，`Executed_Gtid_Set` 停在 `:1-864`，沒有錯誤_

重播結束後改回：

```sql
SET GLOBAL sync_binlog = 1, GLOBAL innodb_flush_log_at_trx_commit = 1;
```

### 步驟 9：驗證

GTID 邊界：前一筆已套用、出事那筆沒套用。

```sql
SELECT GTID_SUBSET('8e14d10f-f544-11f1-ae87-c2fb5aaa7ac5:864', @@GLOBAL.gtid_executed) AS prev_applied, GTID_SUBSET('8e14d10f-f544-11f1-ae87-c2fb5aaa7ac5:865', @@GLOBAL.gtid_executed) AS bad_applied;
```

資料：和事故前一刻在 `db1` 記下的值比對。

```sql
SELECT COUNT(*) AS cnt, SUM(status='cancelled') AS cancelled, SUM(CRC32(CONCAT_WS('#', id, customer_id, amount, status, updated_at))) AS crc FROM shop.orders;
```

![驗證](m05-verify.png){: .shadow }
_`1 / 0`，筆數 200400、checksum `430746814173034`，和事故前一刻完全相同_

清掉重播用的複寫設定與過濾，移除暫加的設定檔：

```sql
STOP REPLICA;
RESET REPLICA ALL;
CHANGE REPLICATION FILTER REPLICATE_DO_TABLE = ();
```

```bash
rm -f /etc/my.cnf.d/zz-pitr.cnf
```

### 步驟 10：匯出

```bash
mkdir -p /data/pitr_stage/dump
cd /data/pitr_stage/dump
mysqldump --single-transaction --quick --set-gtid-purged=OFF --triggers --hex-blob shop orders | pigz -1 > shop.orders.sql.gz
sha256sum shop.orders.sql.gz | tee SHA256SUMS
```

`--set-gtid-purged=OFF` 很重要：匯入正式機時不能帶 `SET @@GLOBAL.gtid_purged`。

### 步驟 11：修回正式機（只修事故改壞的列）

把匯出檔送到 `db1`，匯入**暫存庫**，不要直接覆蓋 `shop.orders`：

```bash
sha256sum -c SHA256SUMS
scp -P 52222 shop.orders.sql.gz root@db1:/tmp/
```

在 `db1`：

```bash
mysql -e 'CREATE DATABASE pitr_fix'
zcat /tmp/shop.orders.sql.gz | mysql pitr_fix
```

找出事故寫入的 `updated_at`。被事故改過、之後又被業務改過的列，`updated_at` 會不一樣，這些列不能蓋掉：

```sql
SELECT updated_at, COUNT(*) FROM shop.orders WHERE status = 'cancelled' GROUP BY updated_at ORDER BY 2 DESC LIMIT 3;
-- 2026-12-11 17:25:24.350336 | 200400
```

依主鍵分批修正（每批 5 萬列，避免一個大交易拖垮複寫）：

```sql
UPDATE shop.orders o JOIN pitr_fix.orders r ON r.id = o.id
   SET o.status = r.status, o.updated_at = r.updated_at
 WHERE o.id > 0 AND o.id <= 50000
   AND o.status = 'cancelled' AND o.updated_at = '2026-12-11 17:25:24.350336';
-- 下一批 o.id > 50000 AND o.id <= 100000，依此類推到 MAX(id)
```

![修回正式機](m06-repair.png){: .shadow }
_`diff = 0`：和事故前一致；`kept_after_incident = 200`：事故後的新訂單都還在；從庫也同步了修正_

`sql_log_bin` 保持開著，修正會照常複寫到所有從庫。

## PITR 自動化：同一件事變成點幾下滑鼠

上面 11 個步驟，每一步都有可能打錯一個字元：GTID 抄錯一碼、漏了 `skip-replica-start`、relay log index 順序不對、忘了把過濾條件拿掉。所以我把它做成一套內部工具：

- **還原引擎**（Go 單一執行檔）：SSH 到備份機讀 `xtrabackup_info` 和備份之後的 binlog，建立每秒交易量時間軸與風險操作清單；執行還原的每一步，並做 GTID 邊界與資料內容驗證。
- **管理後台**（Django）：帳號密碼 + TOTP 兩步驟驗證、主機管理、還原精靈、還原紀錄、匯出檔下載、唯讀 SQL 查詢驗證、稽核紀錄。

以下是在同一組實驗環境操作的實際畫面。

### 登入與主機設定

![登入](01-login.png){: .shadow }
_帳號密碼 + TOTP 兩步驟驗證，連續失敗 5 次鎖定_

「主機連線」按「測試連線」會記下 SSH 主機金鑰（之後用來驗證主機），並偵測 MySQL 與 XtraBackup 版本是否配對：

![主機連線](04-hosts.png){: .shadow }
_備份機 db2（含 binlog 目錄）、還原機 db3，版本都偵測到 8.4.11-12 / XtraBackup 8.4.0-8_

### 指定表還原

選子項目、選完整備份，按「讀取資料表與可還原時段」（第一次讀完所有 binlog，實測 6.4 秒，之後只讀最新的檔），勾選 `shop.orders`：

![勾選資料表](11-table-picker.png){: .shadow }
_只勾 orders：31 MB，備份共 4 張表_

時間軸是每秒交易量，下方是自動偵測的**風險操作清單**（DROP、TRUNCATE、ALTER、大量 DELETE / UPDATE）。直接點 `UPDATE 200400 列：shop.orders` 那一筆的「還原到這之前」，系統會用 GTID 停在它的前一筆，比用時間選點更精確：

![時間軸與風險操作](12-timeline.png){: .shadow }
_清單裡後面幾筆是手動修復時產生的 DROP TABLE（匯入暫存庫）與分批 UPDATE_

選還原機、輸入**來源**的 MySQL root 密碼（還原出來的實例沿用來源帳號；密碼只交給這次還原，不存檔）：

![選擇還原機](13-target.png){: .shadow }
_指定表還原一定會清空還原機的 datadir_

送出後到「還原紀錄」看即時進度和每一步實際執行的指令：

![執行中](14-running.png){: .shadow }

完成後的工單：

![還原內容](16-summary.png){: .shadow }
_停在 `:864`（出事交易 `:865` 的前一筆），重播 840 筆，共 21 秒_

![進度](17-progress.png){: .shadow }
_9 個步驟：只傳 136 MB、prepare、move-back、GTID 起點、binlog、重播、驗證、匯出_

![下載匯出檔](18-exports.png){: .shadow }
_每張表一個 `.sql.gz`，附 SHA-256 和 scp 指令_

引擎做的事和手動步驟一一對應，另外多了幾個手動容易漏掉的保護：

| 手動步驟 | 引擎的做法 |
| :--- | :--- |
| 2. 只傳需要的檔案 | 自動列出系統檔 + 勾選表的 `.ibd` / `.frm` / 分割區，備份機和還原機在同一個內網時直接傳，不經中控機 |
| 3～4. prepare / move-back | 從還原機的 systemd unit 讀出 `--defaults-file`；壓縮備份（qpress / zstd / lz4）先解壓 |
| 5. 關掉自動複寫 | 刪掉 `master.info` / `relay-log.info`，在 my.cnf 暫加 `skip-replica-start`，啟動後 `RESET REPLICA ALL` 再移除 |
| 7. binlog → relay log | 起點用 GTID 判斷（找 `Previous_gtids` 被備份涵蓋的最新一個檔），所以備份在從庫、binlog 從主庫來也能接；`server_id` 撞到時暫時改掉 |
| 8. 重播 | `UNTIL SQL_AFTER_GTIDS='<最後一筆要保留的交易>'`；重播前檢查 STATEMENT 格式 DML 與外鍵 |
| 9. 驗證 | GTID 邊界 + 從 binlog 取出邊界交易的改前 / 改後映像，用主鍵逐列比對 |
{: .wrap }

### 全庫還原（比較用）

同一個時間點，改用「執行還原（全庫 + binlog）」，勾選清空 datadir：

![全庫：選擇備份](21-backup.png){: .shadow }

![全庫：時間軸](22-timeline.png){: .shadow }
_一樣從風險操作清單點「還原到這之前」_

![全庫：選擇還原機](23-target.png){: .shadow }

![全庫：執行中](24-running.png){: .shadow }
_傳送 1.3 GiB 的完整備份_

![全庫：還原內容](26-summary.png){: .shadow }
_一樣停在 `:864`、重播 840 筆，共 38 秒_

![全庫：進度](27-progress.png){: .shadow }

工單頁可以分別在來源機和還原機下唯讀查詢比對。這裡清楚看到全庫還原的代價：還原機少了事故後新增的 200 筆訂單：

![SQL 查詢驗證](28-sql-verify.png){: .shadow }
_來源（已修復）200600 筆、`max_id` 262740；全庫還原 200400 筆、`max_id` 262540_

![還原紀錄](30-records.png){: .shadow }

## 驗證結果與數據對比

同一份備份（1.3 GB）、同一個停止點（`…:864`，重播 840 筆交易）：

| 項目 | 手動部分表 | 後台：指定表 | 後台：全庫 |
| :--- | ---: | ---: | ---: |
| 傳送備份 | 137 MB / 0.6 秒 | 136 MiB / 1 秒 | 1.3 GiB / 5 秒 |
| prepare | 3.2 秒 | 3 秒 | 4 秒 |
| move-back + 啟動 | 0.4 秒（不含啟動） | 3 秒 | 4 秒 |
| 傳送 binlog（6 個檔） | 2.0 秒 | 2 秒 | 2 秒 |
| 重播 | 1.7 秒 | 6 秒 | 17 秒 |
| 驗證 + 匯出 | 手動查詢 | 2 秒 | 3 秒（無匯出） |
| **總計** | 要一步一步下指令 | **21 秒** | **38 秒** |
| 事故後的 200 筆新訂單 | 保留 | 保留 | **遺失**（需另外補） |
{: .wrap }

- 部分表的傳輸量是全庫的 **1/10**（無關的 1.2 GB 大表完全不用傳）。正式環境的備份動輒數百 GB，差距會更明顯，而且還原機的磁碟不必和正式機一樣大。
- 重播時間差了將近 3 倍：同樣讀 840 筆交易，部分表只套用 `orders` 的列，`access_log` 每輪 2000 列的寫入全部略過。
- 手動做最花時間的不是指令執行，而是查 GTID、抄檔名、確認每一步的輸出。後台把這些都變成畫面上的選擇，結果也有紀錄可查。

數據來源：`results/30-manual-table-pitr.log`（手動）、`results/50-admin-jobs.log`（後台兩張工單每一步的起訖時間）。

## 踩坑紀錄與注意事項

### 1. 還原出來的 MySQL 連不上：`Host '127.0.0.1' is not allowed`

實驗第一次跑後台還原時，就卡在這裡。引擎用 TCP `127.0.0.1` 連還原機上的 MySQL，而還原出來的實例**沿用來源的帳號**。來源只有 `root@localhost`，又開了 `skip_name_resolve=ON`，`127.0.0.1` 對不到 `localhost`。解法是來源要有能從 `127.0.0.1` 登入的帳號（備份前就要有）：

```sql
CREATE USER 'root'@'127.0.0.1' IDENTIFIED BY '...';
GRANT ALL ON *.* TO 'root'@'127.0.0.1' WITH GRANT OPTION;
```

手動做的話用 socket 連線不會遇到，但自動化工具幾乎都走 TCP，**先在來源確認好帳號**。

### 2. 從庫備份會帶著複寫設定

8.x 預設把複寫設定存在表裡，會跟著 XtraBackup 備份過來（步驟 5 查到的 `db1:3306`）。沒加 `skip-replica-start` 就啟動，還原機會自己接回正式機，把事故那筆也追上，還原就白做了。驗證時用 `GTID_SUBTRACT(@@gtid_executed, '<備份 + 重播範圍>')` 檢查有沒有多出來的交易。

### 3. `SQL_BEFORE_GTIDS` 還是 `SQL_AFTER_GTIDS`

- `UNTIL SQL_BEFORE_GTIDS='<出事那筆>'`：出事交易**一定要在傳過去的 relay log 裡**，否則 SQL thread 會一直等下去。
- `UNTIL SQL_AFTER_GTIDS='<最後要保留的那筆>'`：比較保險，工具用這個。注意如果是指定表還原，「最後要保留的那筆」是整個實例的前一筆交易（不一定和這張表有關）。

### 4. 部分表 PITR 的限制

- **binlog 必須是 ROW 格式**：STATEMENT 格式的 `INSERT ... SELECT`、`UPDATE ... JOIN` 在只有部分表的實例上重播，可能讀到不存在的表。工具在重播前會掃描範圍內有沒有 STATEMENT 格式的 DML，有就拒絕，請改用全庫還原。
- **外鍵兩邊要一起選**：8.0 / 8.4 的資料字典裡還留著沒傳的表與外鍵，只選子表（例如只選 `shop.payments`，沒選 `shop.customers`）重播時會失敗。工具會先查 `information_schema.REFERENTIAL_CONSTRAINTS` 並列出要補選的表。5.7 prepare 時會把沒傳的表從字典移除，外鍵也跟著消失，所以檢查不到。
- **混合交易**：同一個交易改了 `customers` 和 `orders`，只會套用 `orders` 的部分，GTID 照樣記錄。這是想要的結果，但修回正式機時要記得這張表的狀態可能和其他表「不同步」。
- **沒選的表不要碰**：查詢會得到 `ERROR 1812 Tablespace is missing`；不要用 `DISCARD / IMPORT TABLESPACE` 硬救。
- `server_id` 不能和 binlog 裡的任何一個相同（預設 `replicate-same-server-id=OFF` 會略過）。

### 5. 修回正式機才是最危險的一步

- **不要整張表覆蓋**：事故後業務還在跑，有些列可能已經被正常修改。用「狀態 = 事故寫入的值 且 `updated_at` = 事故時間」鎖定只被事故改過的列。表沒有 `updated_at` 的話，就用 binlog 裡事故那筆的「改後映像」逐列比對。
- **分批**：每批幾萬列，避免一個大交易造成從庫延遲。
- **回滾方式**：修正前先備份要改的列（例如 `CREATE TABLE shop.orders_before_fix AS SELECT * FROM shop.orders WHERE status = 'cancelled'`），出問題時用它還原；`pitr_fix` 暫存庫和還原機上的實例都先留著，確認業務正常再清。
- **永遠不要在正式機上還原**：還原一定要在另一台主機做（工具也只允許還原機）。

### 6. 版本差異

| | 5.7 | 8.0 | 8.4 |
| :--- | :--- | :--- | :--- |
| XtraBackup | 2.4 | 8.0 | 8.4 |
| 清除 GTID | `RESET MASTER` | `RESET MASTER` | `RESET BINARY LOGS AND GTIDS` |
| 複寫語法 | `CHANGE MASTER TO`、`START SLAVE` | 兩種都可以（8.0.23+ 有新語法） | 只剩 `CHANGE REPLICATION SOURCE TO`、`START REPLICA` |
| 啟動時不開複寫 | `skip-slave-start` | `skip-slave-start`（8.0.26+ 可用 `skip-replica-start`） | `skip-replica-start` |
| 表的檔案 | `.frm` + `.ibd` | `.ibd`（SDI 在 `.ibd` 裡） | `.ibd` |
| binlog 時間精度 | 秒 | 微秒 | 微秒 |
{: .wrap }

5.7 的 binlog 時間只到秒，同一秒內有多筆交易時，**一定要用 GTID 選停止點**。

## 延伸閱讀與參考資料

- 前導文章：[MySQL 高可用實作 12：XtraBackup 全量 + 增量備份與 binlog 時間點復原]({% post_url 2026-11-20-mysql-ha-lab-12-xtrabackup-pitr %})、[MySQL 運維 02：備份與還原]({% post_url 2026-10-24-mysql-ops-02-backup-restore %})、[HA Lab 11：多來源、延遲與過濾複製]({% post_url 2026-11-20-mysql-ha-lab-11-multisource-delayed-filter %})
- MySQL 8.4：[Point-in-Time (Incremental) Recovery](https://dev.mysql.com/doc/refman/8.4/en/point-in-time-recovery.html)
- MySQL 8.4：[START REPLICA（UNTIL SQL_BEFORE_GTIDS / SQL_AFTER_GTIDS）](https://dev.mysql.com/doc/refman/8.4/en/start-replica.html)
- MySQL 8.4：[CHANGE REPLICATION FILTER](https://dev.mysql.com/doc/refman/8.4/en/change-replication-filter.html)、[How Servers Evaluate Replication Filtering Rules](https://dev.mysql.com/doc/refman/8.4/en/replication-rules.html)
- MySQL 8.4：[mysqlbinlog — Utility for Processing Binary Log Files](https://dev.mysql.com/doc/refman/8.4/en/mysqlbinlog.html)
- Percona XtraBackup 8.4：[Restore a backup](https://docs.percona.com/percona-xtrabackup/8.4/restore-a-backup.html)、[Restore individual tables](https://docs.percona.com/percona-xtrabackup/8.4/restore-individual-tables.html)
- 實驗腳本：[`tools/mysql-pitr-lab`](https://github.com/jimmyjan0824/personal-blog/tree/main/tools/mysql-pitr-lab)
