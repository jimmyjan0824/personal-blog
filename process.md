# process.md — personal-blog

> 更新日期：2026-12-07（main 最新 commit：`642de41`）

## 目前狀態

共 76 篇文章：

| 系列 | 篇數 | 備註 |
|---|---|---|
| MySQL 維運（ops） | 10 | |
| MySQL 高可用實作（ha-lab） | 12 | 01–06（含 5.7→8.0 升級），07–12 於 2026-11-20 新增，皆附實測腳本與截圖 |
| PostgreSQL 維運（ops） | 10 | |
| PostgreSQL 實測 Lab | 2 | Standalone、Streaming Replication（陸續依讀者回饋修正，PR #11–#42） |
| Redis 維運 / Lab / 入門 | 10 / 3 / 1 | |
| MongoDB 維運 / 入門 | 10 / 1 | |
| Elasticsearch 維運 / Lab | 10 / 4 | |
| 資料庫比較 | 1 | |
| MySQL × AI | 2 | MySQL MCP Server 功能介紹 + 實測 Lab（2026-12-07，Lab 腳本在 `tools/mysql-mcp-lab`） |

實測環境：`tools/` 下有 mysql-ha-lab、mysql-upgrade-lab、mysql-mcp-lab、postgresql-lab、redis-lab、elasticsearch-lab（MongoDB 目前沒有 Lab）。

最近進度：
- 2026-12-07：新增〈MySQL MCP Server 實測 Lab〉（MySQL 8.4.13 + askdba/mysql-mcp-server v1.8.0，`mcp_client.py` 以 JSON-RPC 直接驅動）
- 2026-12-07：新增〈MySQL MCP Server 功能全解析〉（功能介紹長文，分類 `MySQL / AI 整合`）
- 2026-11-20～21：MySQL 高可用實作 07–12（8.0→8.4→9.7 升級、ReplicaSet、ClusterSet、多源 / 延遲 / 過濾複製、XtraBackup + PITR）
- 2026-10-27～28：PostgreSQL 實測 Lab 依讀者回饋連續修正（PR #11–#42）
- 2026-12-06：新增 CLAUDE.md、process.md
- 2026-12-07：公司 iMac 建立 checkout（`/Users/jimmy_chien_it/projects/personal_blog`），遠端 `claude/project-thread-*` 舊分支內容都已在 main，可以刪除

## 寫一篇實測文章的流程

1. 在 `tools/<db>-lab/` 新增編號腳本（沿用 `lib.sh`），每個腳本先 `docker compose down -v` 從乾淨環境開始
2. 執行腳本，輸出存到 `results/NN-*.log`
3. 用 `shots/render.js` 從 log 產生終端機截圖 → `assets/img/posts/<系列>-NN/` → Pillow 量化壓縮
4. 寫 `_posts/YYYY-MM-DD-<系列>-NN-*.md`，指令與輸出照 log 貼，註明版本與腳本路徑
5. 更新系列導覽（`_includes/*-series.md`）與前後篇連結
6. 本機 `bundle exec jekyll serve` 檢查 → `bash tools/test.sh`
7. 開 PR / push main → GitHub Actions 建置、htmlproofer、部署

## 修正流程

讀者或自己實作時發現問題 → 小 PR 一次修一件事（標題格式：`系列名：修正內容`）→ 必要時同步修改 `tools/` 腳本並重跑。

## 待辦 / 想法

- [ ] PostgreSQL 實測 Lab 擴充（`tools/postgresql-lab/30-extra.sh` 已有雛形）
- [ ] Redis `40-extra.sh` 對應文章
- [ ] 設定網站分析（`_config.yml` 的 analytics 目前都是空的；Search Console 驗證已完成）
- [ ] MongoDB 實測 Lab（目前只有維運 10 篇 + 入門 1 篇）
- [ ] 清掉遠端已併入 main 的 `claude/project-thread-*` 分支
- [ ] 公司 iMac 安裝 Ruby 3.x 才能本機 `jekyll serve`（內建 2.6 太舊）
