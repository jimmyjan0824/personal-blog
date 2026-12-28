# process.md — personal-blog

> 更新日期：2026-12-28（main 最新 commit：`bcd0d3f`，最後合併 PR #49）

## 目前狀態

共 77 篇文章：

| 系列 | 篇數 | 備註 |
|---|---|---|
| MySQL 維運（ops） | 10 | |
| MySQL 高可用實作（ha-lab） | 12 | 01–06（含 5.7→8.0 升級），07–12 於 2026-11-20 新增，皆附實測腳本與截圖 |
| MySQL 維運實務 | 1 | 〈MySQL PITR 自動化實務：只還原單一張表〉（2026-12-11，Lab 在 `tools/mysql-pitr-lab`） |
| PostgreSQL 維運（ops） | 10 | |
| PostgreSQL 實測 Lab | 2 | Standalone、Streaming Replication（陸續依讀者回饋修正，PR #11–#42） |
| Redis 維運 / Lab / 入門 | 10 / 3 / 1 | |
| MongoDB 維運 / 入門 | 10 / 1 | |
| Elasticsearch 維運 / Lab | 10 / 4 | |
| 資料庫比較 | 1 | |
| MySQL × AI | 2 | MySQL MCP Server 功能介紹 + 實測 Lab（2026-12-07，Lab 在 `tools/mysql-mcp-lab`） |

實測環境：`tools/` 下有 mysql-ha-lab、mysql-upgrade-lab、mysql-mcp-lab、mysql-pitr-lab、postgresql-lab、redis-lab、elasticsearch-lab（MongoDB 目前沒有 Lab）。

最近進度：
- 2026-12-28：專案記憶公開版上傳到 `agent-memory/`（不進網站建置）
- 2026-12-28：準備改用 Orca 開發，更新 CLAUDE.md / process.md，新增 AGENTS.md、`.worktreeinclude`、`project-files/memory/`
- 2026-12-27：〈MySQL MCP Server 實測 Lab〉補上每支腳本的完整內容（可收合區塊，PR #49）
- 2026-12-11：新增〈MySQL PITR 自動化實務〉（部分表 PITR，PR #47）；修正文章日期晚於 Pages 建置時間被略過（PR #48）
- 2026-12-07：新增〈MySQL MCP Server 功能全解析〉（PR #44）、表格改窄表 + `{: .wrap }`（PR #45）、〈MySQL MCP Server 實測 Lab〉（PR #46）
- 2026-11-20～21：MySQL 高可用實作 07–12（PR #43）
- 2026-10-27～28：PostgreSQL 實測 Lab 依讀者回饋連續修正（PR #11–#42）

## 寫一篇實測文章的流程

1. 在 `tools/<db>-lab/` 新增編號腳本（沿用 `lib.sh`），每個腳本先 `docker compose down -v` 從乾淨環境開始
2. 執行腳本，輸出存到 `results/NN-*.log`
3. 用 `shots/render.js` 從 log 產生終端機截圖（UI 截圖用 Playwright `shots/ui-*.js`）→ `assets/img/posts/<系列>-NN/` → Pillow 量化壓縮；不放錯誤畫面
4. 寫 `_posts/YYYY-MM-DD-<系列>-NN-*.md`，指令與輸出照 log 貼，註明版本與腳本路徑；每支腳本全文放 `<details>` 可收合區塊
5. 更新系列導覽（`_includes/*-series.md`）與前後篇連結
6. 本機 `bundle exec jekyll serve` 檢查 → `bash tools/test.sh`

## 部署流程

1. 在分支上開發（Orca 每個任務一個 worktree / 分支）→ push → 開 PR
2. PR 合併到 `main` 後，`.github/workflows/pages-deploy.yml` 自動執行：Ruby 3.4 `jekyll build`（`JEKYLL_ENV=production`）→ `htmlproofer --disable-external` → 上傳並部署 GitHub Pages
3. 到 Actions 確認綠燈，再開 https://jimmyjan0824.github.io/personal-blog/ 檢查；文章沒出現先檢查 `date` 是否晚於建置時間
4. 更新本檔的「最近進度」

## 修正流程

讀者或自己實作時發現問題 → 小 PR 一次修一件事（標題格式：`系列名：修正內容`）→ 必要時同步修改 `tools/` 腳本並重跑。

## 待辦 / 想法

- [ ] MySQL 題目（2026-11-19 提案，尚未寫）：Router 深入、ProxySQL / Orchestrator Lab、MySQL Shell dump / copy 工具、InnoDB 內部結構、認證外掛變更、K8s Operator、Health Monitor、REST Service、Duality Views / VECTOR
- [ ] PostgreSQL 實測 Lab 擴充（`tools/postgresql-lab/30-extra.sh` 已有雛形）
- [ ] Redis `40-extra.sh` 對應文章
- [ ] MongoDB 實測 Lab（目前只有維運 10 篇 + 入門 1 篇）
- [ ] 設定網站分析（`_config.yml` 的 analytics 目前都是空的；Search Console 驗證已完成）
- [ ] 清掉遠端已併入 main 的 `claude/*` 分支
- [ ] 公司 iMac 安裝 Ruby 3.x 才能本機 `jekyll serve`（2026-12-28 確認仍是內建 2.6.10）
