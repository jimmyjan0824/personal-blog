#!/usr/bin/env bash
# 共用函式：先印出要執行的指令再執行，輸出就是文章裡的實測輸出
#   m   <節點> <SQL>   以 root 執行 SQL，印成「[節點] mysql> SQL」
#   mg  <節點> <SQL>   同上，直式輸出（\G）
#   mcp <步驟...>      用 mcp_client.py 驅動 MCP Server（以 mcp_ro 連 db2），印成「mcp> 工具 {參數}」
set -u
cd "$(dirname "$0")"
mkdir -p results/audit
chmod 777 results/audit                 # MCP 容器以 nonroot 執行，要能寫稽核 log
PW='ChangeMe_Root_2026'
m() {
  local n=$1 sql=$2
  echo "[$n] mysql> $sql"
  docker compose exec -T "$n" mysql --default-character-set=utf8mb4 -uroot -p"$PW" --table -e "$sql" 2>&1 | grep -v 'Using a password'
  echo
}
mg() {
  local n=$1 sql=$2
  echo "[$n] mysql> $sql\\G"
  docker compose exec -T "$n" mysql --default-character-set=utf8mb4 -uroot -p"$PW" --vertical -e "$sql" 2>&1 | grep -v 'Using a password'
  echo
}
q() { docker compose exec -T "$1" mysql --default-character-set=utf8mb4 -uroot -p"$PW" -N -r -e "$2" 2>/dev/null | tr -d '\r'; }   # 只取值、不印
mcp() { python3 ./mcp_client.py "$@"; }
note() { echo; echo "======== $* ========  ($(date '+%F %T'))"; }
# 等 mysqld 可以連線（官方映像第一次啟動會先初始化再重啟）
wait_db() {
  for n in "$@"; do
    for i in $(seq 1 90); do
      docker compose exec -T "$n" mysql --default-character-set=utf8mb4 -uroot -p"$PW" -e 'SELECT 1' >/dev/null 2>&1 && break
      sleep 2
    done
  done
}
fresh() {
  docker compose down -v >/dev/null 2>&1
  rm -f results/audit/*.jsonl
  docker compose up -d db1 db2 >/dev/null 2>&1
  wait_db db1 db2
}
# 等 db2 追上 db1
sync_db2() {
  local g; g=$(q db1 'SELECT @@GLOBAL.gtid_executed' | tr -d '\n')
  q db2 "SELECT WAIT_FOR_EXECUTED_GTID_SET('$g', 120)" >/dev/null
}
