#!/usr/bin/env bash
# 管理後台的還原紀錄（#1 指定表、#2 全庫）：每一步的起訖時間、驗證結果
source "$(dirname "$0")/lib.sh"
{
note "還原紀錄（管理後台資料庫）"
docker compose exec -T ctl python manage.py shell -c "
from restores.models import RestoreJob
for j in RestoreJob.objects.order_by('pk'):
  print('== #%d %s %s 停在 %s，重播 %d 筆，共 %.1f 秒' % (j.pk, j.mode, j.status, j.stop_gtid, j.replayed_txns, (j.finished_at-j.started_at).total_seconds()))
  for s in j.steps: print('   %-28s %s ~ %s  %s' % (s.get('name'), s.get('startedAt','')[11:19], s.get('finishedAt','')[11:19], s.get('detail','')))
  for c in j.checks: print('   驗證 [%s] %s：%s' % (c.get('status'), c.get('name'), c.get('detail','')[:160]))
" 2>&1 | grep -v 'objects imported'
m db3 "SELECT COUNT(*) AS cnt, SUM(status='cancelled') AS cancelled, MAX(id) AS max_id FROM shop.orders;   -- db3 目前是 #2 全庫還原的結果"
m db1 "SELECT COUNT(*) AS cnt, SUM(status='cancelled') AS cancelled, MAX(id) AS max_id FROM shop.orders;   -- 正式主庫（已修復）"
} 2>&1 | tee results/50-admin-jobs.log
