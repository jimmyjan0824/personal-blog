#!/usr/bin/env bash
# PITR 管理後台（ctl）：建立 DBA 帳號、2FA、分類 / 子項目 / 備份機 / 還原機（等同在畫面上新增，這裡用 manage.py shell 一次做完）
source "$(dirname "$0")/lib.sh"
ADMIN_PW='ChangeMe_Admin_2026'
{
note "還原機 db3：先停掉 MySQL（還原時會清空 datadir）"
x db3 "systemctl stop mysqld; systemctl is-active mysqld"
note "PITR 管理後台版本"
x ctl "pitr 2>&1 | head -1; python -c 'import django; print(\"Django\", django.get_version())'"
note "建立管理者 dba"
x ctl "ADMIN_PASSWORD='$ADMIN_PW' python manage.py create_admin dba --display-name 'DBA Jimmy'"
# 2FA：實驗環境用固定金鑰，截圖腳本才能算出 6 位數驗證碼（正式環境是第一次登入時用 Authenticator 掃 QR code）
docker compose exec -T ctl python manage.py shell -c "
from django.contrib.auth import get_user_model
from django_otp.plugins.otp_totp.models import TOTPDevice
u = get_user_model().objects.get(username='dba')
TOTPDevice.objects.filter(user=u).delete()
TOTPDevice.objects.create(user=u, name='authenticator', confirmed=True, key='3132333435363738393031323334353637383930')
print('2FA ready')"
note "主機連線：分類「電商」→ 子項目 shop_mysql84 → 備份機 db2、還原機 db3"
docker compose exec -T ctl python manage.py shell -c "
from inventory.models import Category, SubItem, Host
cat, _ = Category.objects.get_or_create(name='電商', defaults={'sort_order': 1, 'note': 'PITR Lab'})
sub, _ = SubItem.objects.update_or_create(category=cat, name='shop_mysql84', defaults={'mysql_version': '8.4', 'note': 'db1 主庫 / db2 從庫'})
Host.objects.update_or_create(sub_item=sub, role=Host.Role.BACKUP, defaults=dict(ip='192.168.59.12', data_dir='/opt/backup/mysql', binlog_dir='/var/lib/mysql', note='db2（從庫）'))
Host.objects.update_or_create(sub_item=sub, role=Host.Role.RESTORE, defaults=dict(ip='192.168.59.13', data_dir='/var/lib/mysql', mysql_port=3306, note='db3 還原機'))
for h in Host.objects.all(): print(h.sub_item.name, h.role, h.ip, h.ssh_port, h.data_dir, h.binlog_dir)"
} 2>&1 | tee results/40-admin-setup.log
