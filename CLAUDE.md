# CLAUDE.md — personal-blog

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

## 注意事項

- `.gitmodules` 留有 `assets/lib`（chirpy-static-assets）的設定，但實際**沒有**加入 submodule，CI 也沒開 `submodules: true`；靜態資源走 CDN，不需要 `git submodule update`。
- 改 `_config.yml` 後要重開 `jekyll serve`。
- `_config.yml` 的 `baseurl` 是 `/personal-blog`，站內連結用 `{% post_url %}` / `relative_url`，不要寫死路徑。
- Google Search Console 驗證碼已設定（`webmaster_verifications.google`）；`analytics` 各項仍是空的。
- Lab 的 Docker 映像用 `rockylinux/rockylinux:9`（Docker Hub 的 `rockylinux:9` 停在 9.3）；Lab 10 需要 8 GB 以上記憶體。

## 本機 checkout

GitHub `jimmyjan0824/personal-blog` 的 `main` 是唯一來源，各機器用 `git pull` 同步，不要從專案庫複製 patch。

- 公司 iMac：`/Users/jimmy_chien_it/projects/personal_blog`
- MacBook Air：同樣是 GitHub clone，也有 `project-files/`
