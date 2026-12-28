# CLAUDE.md — personal-blog

> 給所有 coding agent（Claude Code、Codex 等，含在 Orca 裡跑的）共用的專案說明。開工前也請讀 `process.md`（進度、待辦、部署流程）；`agent-memory/`（從 `MEMORY.md` 開始）是過去對話累積的專案記憶（公開版），一併讀。

「Jimmy 的資料庫筆記」：Jekyll + Chirpy 主題的個人部落格，分享 MySQL、PostgreSQL、Redis、MongoDB、Elasticsearch 的觀念、維運與實測 Lab。網站：https://jimmyjan0824.github.io/personal-blog/（GitHub Pages）。

## 結構

| 路徑 | 內容 |
|---|---|
| `_posts/` | 文章，檔名 `YYYY-MM-DD-slug.md` |
| `_config.yml` | 網站設定（`lang: zh-TW`、`timezone: Asia/Taipei`） |
| `_includes/` | 共用片段：系列導覽 `*-series.md`、Lab 環境說明 `*-lab-env.md` |
| `_tabs/` | about、archives、categories、tags |
| `_data/` | contact、share 等 |
| `assets/img/posts/<系列>-NN/` | 文章截圖（文章用 `media_subpath` 指到這裡） |
| `tools/run.sh`、`tools/test.sh` | 本機啟動（`jekyll s -l`）、建置 + htmlproofer |
| `tools/<db>-lab/` | 實測環境：Docker Compose + 編號腳本（`00-build.sh`、`10-…`），輸出存 `results/`，截圖腳本 `shots/` |
| `agent-memory/` | 專案記憶公開版（已拿掉本機路徑、帳號、私有 repo 名稱），不進網站建置 |
| `project-files/` | 專案庫的附帶檔（如 `mysql-ha-lab/`），**不在 git 裡**：列在 `.git/info/exclude`，每台機器各自複製 |
| `.github/workflows/pages-deploy.yml` | push main → build → htmlproofer → 部署 Pages |

## 常用指令

```bash
bundle install                    # 需要 Ruby 3.x（CI 用 3.4）；macOS 內建 Ruby 2.6 太舊，請用 Homebrew / rbenv 安裝
bash tools/run.sh                 # 或 bundle exec jekyll serve → http://127.0.0.1:4000/personal-blog/
bash tools/test.sh                # 建置 + htmlproofer（CI 也會跑）
```

## 寫文章的慣例

- front matter：`title`、`date`（`+0800`）、`categories: [主分類, 子分類]`、`tags`（小寫）、`description`；有截圖時加 `media_subpath`。
- 主分類用：`MySQL`、`PostgreSQL`、`MongoDB`、`Redis`、`Elasticsearch`、`資料庫比較`、`SQL`、`維運`。
- 系列文章（ops 01–10、lab）在開頭 `{% include …-series.md %}`，上下篇用 `{% post_url %}` 連結；新增一篇要同步更新系列導覽。
- **實測文章的指令與輸出必須是真的跑過的結果**：先在 `tools/<db>-lab/` 寫腳本、跑完存 `results/*.log`，再寫文章；文中註明版本、環境與腳本路徑（`.prompt-warning` 區塊）。
- Chirpy 預設表格儲存格不換行，欄位多或文字長的表格在下一行加 `{: .wrap }`（樣式在 `assets/css/jekyll-theme-chirpy.scss`），手機上才不用左右拖拉。
- 指令一行一個，不要把多個指令擠在同一行（讀者會直接複製貼上）。
- 主機名稱、IP 要和腳本 / 截圖一致（例如 PostgreSQL 系列用 `STS-DB32-1～3`、`192.168.0.x`）。
- 截圖用 `shots/render.js` 產生，再用 Pillow 量化成 128 色 PNG 縮小檔案。
- 繁體中文、台灣用語；commit 訊息用繁體中文（PR 合併時常有中英各一）。
- **實測文章要附上用到的每一支腳本完整內容**，讓讀者能重現；用可收合區塊放，文章才好讀（範例：〈MySQL MCP Server 實測 Lab〉，PR #49）：

  ````markdown
  <details markdown="1">
  <summary markdown="span">展開 `10-setup.sh`（51 行）</summary>

  ```bash
  …腳本全文…
  ```

  </details>
  ````

  共用檔（`lib.sh`、`compose.yaml`、設定檔）放文末附錄。
- **文章裡不放錯誤 / 失敗畫面**；截圖要是真的 UI 或終端機畫面，不要用示意圖冒充（純功能介紹文的示範要標「示意」）。
- 表格用「一列一個項目、欄位少」的窄表，避免手機左右拖拉。
- `date` 不能晚於 GitHub Pages 建置時間，否則 Jekyll 當成未來文章直接略過（PR #48 踩過）；不確定就寫當天較早的時間。
- 公開部落格：**不要寫公司內部資訊**（網域、GitLab、主機清單、私有 repo 細節）。

## 注意事項

- `.gitmodules` 留有 `assets/lib`（chirpy-static-assets）的設定，但實際**沒有**加入 submodule，CI 也沒開 `submodules: true`；靜態資源走 CDN，不需要 `git submodule update`。
- 改 `_config.yml` 後要重開 `jekyll serve`。
- `_config.yml` 的 `baseurl` 是 `/personal-blog`，站內連結用 `{% post_url %}` / `relative_url`，不要寫死路徑。
- Google Search Console 驗證碼已設定（`webmaster_verifications.google`）；`analytics` 各項仍是空的。
- Lab 的 Docker 映像用 `rockylinux/rockylinux:9`（Docker Hub 的 `rockylinux:9` 停在 9.3）；Lab 10 需要 8 GB 以上記憶體。

## 在 Orca 裡開發

- Orca 用 `git worktree` 為每個任務開一份 checkout，**只會帶到已 commit 的檔案**。`CLAUDE.md`、`AGENTS.md`、`process.md` 要 commit 到 main，新 worktree 才看得到。
- `project-files/`（含完整版記憶 `project-files/memory/`）不在 git 裡，靠 repo 根目錄的 `.worktreeinclude` 讓 Orca 複製進新 worktree（`.worktreeinclude` 本身也列在 `.git/info/exclude`）。
- Claude Code 的自動記憶依資料夾路徑分開存，每個 worktree 各一份，所以**專案記憶以 `agent-memory/` 為準**（已 commit，每個 worktree 都有）；學到需要長期記住的事就更新那裡，並隨 PR 一起 commit。repo 是公開的，本機路徑、帳號、公司或私有 repo 資訊只寫在 `project-files/memory/`。
- 一個任務一個分支、一個 PR；合併後在 `process.md` 更新進度。

## 本機 checkout

GitHub `jimmyjan0824/personal-blog` 的 `main` 是唯一來源，各機器用 `git pull` 同步，不要從專案庫複製 patch。

- 公司 iMac：`/Users/jimmy_chien_it/projects/personal_blog`
- MacBook Air：同樣是 GitHub clone，也有 `project-files/`
