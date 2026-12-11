#!/usr/bin/env bash
# 共用 ../mysql-ha-lab/lib.sh 的 x / m / mg / q / note / init_node（印出指令再在容器內執行）
source "$(dirname "$0")/../mysql-ha-lab/lib.sh"
# 計時：t0 開始，tn <說明> 印出這一步花了幾秒
t0() { T0=$(date +%s.%N); }
tn() { printf '>>> 耗時 %.1f 秒：%s\n\n' "$(echo "$(date +%s.%N) - $T0" | bc)" "$*"; }
