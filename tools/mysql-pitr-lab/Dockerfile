# syntax=docker/dockerfile:1
# MySQL PITR Lab：以 ../mysql-ha-lab 的 mysqllab-ps84（Rocky Linux 9 + systemd + Percona Server 8.4.11 + XtraBackup 8.4）為底，
# 再加上 sshd（PITR 中控機用 SSH 52222 連備份機與還原機）、pigz、tar，時區設為 Asia/Taipei。
FROM mysqllab-ps84
RUN dnf install -y openssh-server openssh-clients pigz tar rsync && dnf clean all \
 && ln -sf /usr/share/zoneinfo/Asia/Taipei /etc/localtime \
 && sed -i 's/^#\?Port .*/Port 52222/' /etc/ssh/sshd_config \
 && systemctl enable sshd
