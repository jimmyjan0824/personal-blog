---
name: mysql-lab-environment
description: How MySQL HA labs 07-12 are run (tools/mysql-ha-lab), cloud-sandbox proxy quirks, verified MySQL version/LTS facts
metadata:
  type: project
  modified: 2026-12-07
---

Labs 07–12 (written 2026-11-20) live in repo `tools/mysql-ha-lab/` (one compose: db1..db6, router, app; images mysqllab-ps80 / mysqllab-ps84 built by 00-build.sh; scripts NN-xx-*.sh write results/*.log via lib.sh). Labs 01–06 assets: project files mysql-ha-lab/ and repo tools/mysql-upgrade-lab/.

Cloud sandbox quirks (not needed on Jimmy's Mac):
- dockerd must be started by hand; docker exec umask is 0000 (lib.sh forces umask 022, else my.cnf.d files are world-writable and ignored).
- Containers have no direct internet: run a TCP forwarder 0.0.0.0:3128 -> 127.0.0.1:$HTTPS_PROXY port, build with `LAB_PROXY=http://172.17.0.1:3128 LAB_CA=<sandbox CA bundle> ./00-build.sh` (lab-proxy-setup.sh switches Rocky/Percona repos to https).
- (2026-12-07) Docker Hub may return 429: pull mirror.gcr.io/library/<img> and docker tag it. ghcr.io blobs (pkg-containers.githubusercontent.com) are blocked: build askdba MCP from source (`MCP_BUILD=src` in tools/mysql-mcp-lab/00-build.sh, .env sets MCP_IMAGE). Official mysql image: mysql client needs --default-character-set=utf8mb4 or CJK data is mojibake; set super_read_only via SET PERSIST after init, not in cnf.

Verified facts (2026-11): MySQL 9.7 LTS GA 2026-04-21; after 9.7 comes calendar versioning YY.M (26.7 Innovation 2026-07, 26.10), next LTS expected 28.4 (Apr 2028). 8.0 EOL Apr 2026; 8.4 LTS premier to Apr 2029. Percona repos: ps-84-lts latest 8.4.11-12.1, ps-97-lts 9.7.2-3.1, pxb-84-lts only 8.4.0-x.

See [[blog-content-map]].
