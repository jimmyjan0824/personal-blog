# MySQL PITR 自動化 Lab（部分表 PITR，Percona Server 8.4 + XtraBackup 8.4）

部落格〈MySQL PITR 自動化實務：XtraBackup + binlog 只還原單一張表〉的驗證環境。

| 主機 | IP | 用途 |
| --- | --- | --- |
| db1 | 192.168.59.11 | 正式主庫（事故發生在這裡） |
| db2 | 192.168.59.12 | 從庫兼 XtraBackup 備份機，binlog 在 datadir |
| db3 | 192.168.59.13 | 還原機 |
| ctl | 192.168.59.20 | PITR 中控機：管理後台 + 還原引擎（http://127.0.0.1:8000） |

```bash
# 映像：mysqllab-ps84 用 ../mysql-ha-lab 的 Dockerfile 建置（只要 ps84 那個），再加 sshd
docker build -t mysqlpitr-ps84 .
# ctl 的映像 pitr-admin-local 由（未公開的）mysql_pitr 專案的 deploy/local/Dockerfile 建置；只做手動步驟可以不建
./10-setup.sh               # 主從、SSH、灌資料、db2 完整備份
./20-incident.sh            # 正常營運 → UPDATE 忘了 WHERE → 事故後繼續營運
./30-manual-table-pitr.sh   # 手動部分表 PITR：只還原 shop.orders 到事故前，再分批修回 db1
./40-admin-setup.sh         # 管理後台：帳號、2FA、主機
NODE_PATH=$(npm root -g) node shots/ui-01-hosts.js            # 登入、主機測試連線
NODE_PATH=$(npm root -g) node shots/ui-02-restore.js tables   # 指定表還原（實際送出並等完成）
NODE_PATH=$(npm root -g) node shots/ui-02-restore.js full     # 全庫還原
NODE_PATH=$(npm root -g) node shots/ui-03-jobs.js             # 工單細節、SQL 查詢驗證
./50-admin-jobs.sh          # 兩張工單每一步的時間與驗證結果
NODE_PATH=$(npm root -g) node shots/render.js shots/30.json   # 手動步驟的終端機截圖
docker compose down -v
```

- `lib.sh` 共用 `../mysql-ha-lab/lib.sh`（`x` / `m` 會先印出指令再執行），輸出記錄在 `results/`。
- `conf/pitr.cnf`：PITR 需要的 binlog 設定；`conf/find-big-dml.sh`：在 binlog 裡找「一個交易改了很多列」的交易。
- 只能透過 HTTPS 代理上網的環境，建置方式見 `../mysql-ha-lab/README.md`。
