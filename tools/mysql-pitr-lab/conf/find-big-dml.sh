#!/bin/bash
# 在 binlog 裡找「一個交易改了很多列」的交易：印出 binlog 檔、提交時間、GTID、列數
#   用法：find-big-dml.sh <db>.<table> <最少列數> <binlog 檔...>
#   例：  find-big-dml.sh shop.orders 1000 binlog.000012 binlog.000013
TBL=$1 MIN=$2; shift 2
DB=${TBL%%.*} T=${TBL#*.}
for f in "$@"; do
  mysqlbinlog --base64-output=DECODE-ROWS -v "$f" | awk -v f="$f" -v pat="^### (UPDATE|DELETE FROM|INSERT INTO) \`$DB\`.\`$T\`" -v min="$MIN" '
    /^#[0-9]{6} / && /GTID/ { ts = $1 " " $2 }                     # GTID 事件那一行有提交時間
    /GTID_NEXT=/ { g = $0; sub(/^[^\x27]*\x27/, "", g); sub(/\x27.*/, "", g) }
    $0 ~ pat     { op[g] = $2; n[g]++; t[g] = ts }
    END { for (k in n) if (n[k] >= min) printf "%s  %s  %s  %s %d 列\n", f, t[k], k, op[k], n[k] }'
done
