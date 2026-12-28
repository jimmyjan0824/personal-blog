---
name: blog-content-map
description: What the personal-blog repo already covers (DB ops series) and the MySQL topic backlog proposed 2026-11-19
metadata:
  type: project
  modified: 2026-12-28
---

jimmyjan0824/personal-blog (Chirpy). As of 2026-11-19 posts are in Traditional Chinese:
- 10-part "運維 01~10" series for MySQL, PostgreSQL, MongoDB, Redis, Elasticsearch (install, backup, HA/DR, monitoring, tuning, capacity, security, change mgmt, troubleshooting, automation).
- MySQL HA Lab 01~06 on Percona Server 8.0 / Rocky Linux 9: GTID, semi-sync, parallel replication, Group Replication, InnoDB Cluster+Router, 5.7→8.0 upgrade.
- Labs for PG, Redis, ES too. Lab assets for 01~06 live in project files mysql-ha-lab/.

2026-11-20: MySQL HA Lab 07~12 (one PR): 8.0→8.4, 8.4→9.7, ReplicaSet, ClusterSet, multi-source/delayed/filter, XtraBackup+PITR. Each has terminal screenshots in assets/img/posts/mysql-ha-lab-NN (Jimmy asked for screenshots in every lab). Scripts in tools/mysql-ha-lab (see [[mysql-lab-environment]]).

2026-12-07: MySQL MCP Server feature post (one long post, category [MySQL, AI 整合], PR #44). No lab scripts; demos marked 示意. Follow-up lab (PR #46, merged 2026-12-07): MySQL 8.4.13 + askdba/mysql-mcp-server v1.8.0, scripts tools/mysql-mcp-lab (mcp_client.py drives MCP over stdio JSON-RPC), screenshots assets/img/posts/mysql-mcp-lab. Local build in cloud sandbox needs LANG=C.UTF-8 for htmlproofer. Jimmy dislikes tables that need horizontal scrolling: prefer rows = items, few columns, and add `{: .wrap }` (CSS in assets/css/jekyll-theme-chirpy.scss, PR #45) since Chirpy cells are nowrap.

2026-12-11: MySQL PITR automation post (partial-table PITR, PR #47), based on one of Jimmy's own private projects (Go engine + Django admin). Lab tools/mysql-pitr-lab (db1/db2/db3 + ctl admin container), UI screenshots via Playwright (shots/ui-*.js, TOTP key fixed in lab). Jimmy's rules: wants real UI screenshots for both table and full restore, NEVER put error/failed screens in posts, prefers speed. Keep company specifics (domain, GitLab, host inventory) out of the public blog.

Remaining MySQL backlog (proposed 2026-11-19, not yet written): Router deep dive, ProxySQL/Orchestrator lab, Shell dump/copy utilities, InnoDB internals, auth plugin changes, Operator for K8s, Health Monitor, REST Service, Duality Views/VECTOR.
**How to apply:** check this before suggesting new topics; update when posts land.
