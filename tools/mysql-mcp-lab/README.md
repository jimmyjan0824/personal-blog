# MySQL MCP Server 實測 Lab（MySQL 8.4 + askdba/mysql-mcp-server）

部落格〈MySQL MCP Server 實測 Lab〉的驗證環境。MCP Server 只連 replica（db2），用唯讀帳號 `mcp_ro`；
`mcp_client.py` 用 JSON-RPC over stdio 直接驅動 MCP Server，**送出的請求和 Claude Code / Cursor 等 AI 用戶端相同**，
只是呼叫哪個工具改由腳本決定，所以每次輸出都是真的。

| 主機 | IP | 用途 |
| --- | --- | --- |
| db1 | 10.0.9.11 | MySQL 8.4（官方 `mysql:8.4` 映像），primary |
| db2 | 10.0.9.12 | MySQL 8.4，replica（`super_read_only`、slow log 寫 TABLE），報表系統在這裡查詢 |
| mcp | 10.0.9.21 | askdba/mysql-mcp-server v1.8.0，stdio，每次由 `docker compose run -i` 啟動 |

```bash
./00-build.sh                 # 準備映像（mysql:8.4、ghcr.io/askdba/mysql-mcp-server:1.8.0）
./10-setup.sh                 # db1 → db2 GTID 複寫、shop 範例資料、mcp_ro / report 帳號、在 db2 跑報表查詢
./20-connect.sh               # MCP 握手、tools/list、連線身分 / TLS / 唯讀
./30-schema.sh                # 情境一：Schema 探索
./40-slow-query.sh            # 情境二：slow log、sys.statement_analysis、EXPLAIN / EXPLAIN ANALYZE、冗餘索引
./50-index-replica-lag.sh     # 情境三：在 db1 加索引 → db2 延遲，查出擋住複寫的連線
./60-verify.sh                # 情境四：驗證改善效果
./70-guardrails.sh            # 安全防護：寫入、危險函式、mysql schema、prompt injection、稽核 log
docker compose down -v        # 清除
```

- 30～70 要依序執行（後面的情境接著前面的狀態），重跑請從 `10-setup.sh` 開始。
- 輸出（指令 + 實際結果）記錄在 `results/`；MCP 的稽核 log 寫在 `results/audit/`（不進 git）。
- 也可以自己下指令：`python3 mcp_client.py tools`、`python3 mcp_client.py "sql=SHOW REPLICA STATUS"`、
  `python3 mcp_client.py explain_query '{"sql":"SELECT …","format":"traditional"}'`。
- `mcp_client.py` 只用 Python 標準函式庫。工具回傳的是 JSON；為了好讀，`run_query` 的 `{columns, rows}` 與物件陣列
  （processes、tables、indexes…）會畫成表格，其他結果照原樣排版。
- `shots/render.js` 把 `results/*.log` 的片段畫成終端機截圖：`node shots/render.js shots/lab.json`
  （需要 Node.js + Playwright），輸出到 `assets/img/posts/mysql-mcp-lab/`，再用 Pillow 轉 128 色：
  `python3 -c "import glob;from PIL import Image;[Image.open(f).convert('RGB').quantize(128,dither=0).save(f,optimize=True) for f in glob.glob('../../assets/img/posts/mysql-mcp-lab/*.png')]"`

## 拉不到 ghcr.io 映像時

例如只能經由代理上網的雲端沙箱（本文實測就是這種環境）：

```bash
MCP_BUILD=src ./00-build.sh                            # 用 v1.8.0 原始碼編譯（需要 Go 1.26），打包成 mysql-mcp-server:1.8.0-src
echo "MCP_IMAGE=mysql-mcp-server:1.8.0-src" > .env     # docker compose 會讀 .env
```

Docker Hub 被限流（429）時，可以改從 `mirror.gcr.io/library/mysql:8.4` 拉，再 `docker tag` 成 `mysql:8.4`。
