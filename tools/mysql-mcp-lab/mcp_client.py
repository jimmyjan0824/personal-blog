#!/usr/bin/env python3
"""最小的 MCP client：用 JSON-RPC over stdio 直接驅動 MCP Server（只用 Python 標準函式庫）。

用法：
  mcp_client.py [選項] 步驟...
  步驟：
    tools                         列出工具（tools/list）
    <工具名稱> ['{"參數":"值"}']    呼叫工具（tools/call），參數是 JSON，可省略
    sql=<SQL>                     等於 run_query {"sql": "<SQL>"}
    explain=<SQL>                 等於 explain_query {"sql": "<SQL>", "format": "traditional"}
選項：
  --cmd "指令"      啟動 MCP Server 的指令（預設 docker compose run --rm -i -T mcp）
  --max-lines N     結果太長時只印前 N 行與最後 3 行（預設不限）
  --show-init       印出 initialize 的完整回應

每一步都會印成：
  mcp> 工具名稱 {參數}
  （結果：把工具回傳的 JSON 排版後印出）
這就是 AI 用戶端（Claude Code、Cursor…）在背後送出的同一組請求，只是改由腳本決定要呼叫什麼。
"""
import json
import os
import shlex
import subprocess
import sys
import time
import unicodedata

PROTOCOL = "2025-06-18"


def width(s):
    return sum(2 if unicodedata.east_asian_width(c) in "WF" else 1 for c in s)


def compact_json(v, ind=0):
    """排版 JSON：物件逐層縮排，純量組成的陣列放在同一行（比 indent=2 短很多，內容不變）"""
    pad = "  " * ind
    if isinstance(v, dict):
        if not v:
            return "{}"
        items = [f'{pad}  {json.dumps(k, ensure_ascii=False)}: {compact_json(x, ind + 1)}' for k, x in v.items()]
        return "{\n" + ",\n".join(items) + "\n" + pad + "}"
    if isinstance(v, list):
        if all(not isinstance(x, (dict, list)) for x in v):
            return json.dumps(v, ensure_ascii=False)
        items = [pad + "  " + compact_json(x, ind + 1) for x in v]
        return "[\n" + ",\n".join(items) + "\n" + pad + "]"
    return json.dumps(v, ensure_ascii=False)


def list_key(body):
    """回傳唯一一個「扁平物件陣列」的 key；值太長（例如整段 SQL）就不轉表格"""
    keys = [k for k, v in body.items() if isinstance(v, list) and v and all(isinstance(x, dict) for x in v)]
    if len(keys) != 1:
        return None
    if keys[0] == "processes":
        return keys[0]
    for it in body[keys[0]]:
        for v in it.values():
            if isinstance(v, (dict, list)) or len(str(v)) > 60:
                return None
    return keys[0]


def vertical(columns, rows):
    w = max(width(str(h)) for h in columns)
    out = []
    for n, r in enumerate(rows, 1):
        out.append(f"{'*' * 27} {n}. row {'*' * 27}")
        for h, c in zip(columns, r):
            out.append(" " * (w - width(str(h))) + f"{h}: {'NULL' if c is None else c}")
    return "\n".join(out)


def table(columns, rows):
    """run_query 的 {columns, rows} 畫成 mysql 用戶端風格的表格（回應本身是 JSON，這裡只是方便閱讀）"""
    cell = lambda c: "NULL" if c is None else json.dumps(c) if isinstance(c, bool) else str(c)
    cells = [[cell(c) for c in r] for r in rows]
    w = [max([width(str(h))] + [width(r[i]) for r in cells]) for i, h in enumerate(columns)]
    line = "+" + "+".join("-" * (x + 2) for x in w) + "+"
    fmt = lambda r: "| " + " | ".join(c + " " * (w[i] - width(c)) for i, c in enumerate(r)) + " |"
    return "\n".join([line, fmt([str(h) for h in columns]), line] + [fmt(r) for r in cells] + [line])


def main():
    args = sys.argv[1:]
    cmd = os.environ.get("MCP_CMD", "docker compose run --rm -i -T mcp")
    max_lines = 0
    show_init = False
    steps = []
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--cmd":
            cmd = args[i + 1]; i += 2; continue
        if a == "--max-lines":
            max_lines = int(args[i + 1]); i += 2; continue
        if a == "--show-init":
            show_init = True; i += 1; continue
        if a.startswith("sql="):          # 簡寫：sql=<SQL> → run_query {"sql": ...}
            steps.append(("run_query", {"sql": a[4:]})); i += 1; continue
        if a.startswith("explain="):      # 簡寫：explain=<SQL> → explain_query（traditional 格式才會附 warnings）
            steps.append(("explain_query", {"sql": a[8:], "format": "traditional"})); i += 1; continue
        params = {}
        if i + 1 < len(args) and args[i + 1].lstrip().startswith("{"):
            params = json.loads(args[i + 1]); i += 1
        steps.append((a, params))
        i += 1

    proc = subprocess.Popen(shlex.split(cmd), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.DEVNULL, text=True, bufsize=1)
    next_id = [0]

    def request(method, params=None):
        next_id[0] += 1
        msg = {"jsonrpc": "2.0", "id": next_id[0], "method": method}
        if params is not None:
            msg["params"] = params
        proc.stdin.write(json.dumps(msg, ensure_ascii=False) + "\n")
        proc.stdin.flush()
        while True:
            line = proc.stdout.readline()
            if not line:
                sys.exit("MCP Server 結束了，沒有回應")
            resp = json.loads(line)
            if resp.get("id") == next_id[0]:
                return resp

    def notify(method):
        proc.stdin.write(json.dumps({"jsonrpc": "2.0", "method": method}) + "\n")
        proc.stdin.flush()

    def out(text):
        lines = text.rstrip("\n").split("\n")
        if max_lines and len(lines) > max_lines + 3:      # 保留開頭 N 行與最後 3 行
            lines = lines[:max_lines] + [f"... （中間省略 {len(lines) - max_lines - 3} 行）"] + lines[-3:]
        print("\n".join(lines))

    init = request("initialize", {
        "protocolVersion": PROTOCOL,
        "capabilities": {},
        "clientInfo": {"name": "mcp-lab-client", "version": "1.0"},
    })
    notify("notifications/initialized")
    r = init["result"]
    print(f"mcp> initialize  → {r['serverInfo']['name']} {r['serverInfo'].get('version', '')}"
          f"（protocolVersion {r['protocolVersion']}）")
    if show_init:
        out(json.dumps(r, ensure_ascii=False, indent=2))
    print()

    for name, params in steps:
        if name == "tools":
            print("mcp> tools/list")
            tools = request("tools/list", {})["result"]["tools"]
            for t in tools:
                desc = t.get("description", "").split("\n")[0]
                if len(desc) > 72:
                    desc = desc[:70] + "…"
                print(f"  {t['name']:<22} {desc}")
            print(f"  （共 {len(tools)} 個工具）")
            print()
            continue
        shown = json.dumps(params, ensure_ascii=False) if params else ""
        print(f"mcp> {name} {shown}".rstrip())
        t0 = time.time()
        resp = request("tools/call", {"name": name, "arguments": params})
        ms = (time.time() - t0) * 1000
        if "error" in resp:
            out(f"JSON-RPC error {resp['error'].get('code')}: {resp['error'].get('message')}")
        else:
            res = resp["result"]
            body = res.get("structuredContent")
            if body is None:
                texts = [c.get("text", "") for c in res.get("content", []) if c.get("type") == "text"]
                body = "\n".join(texts)
                try:
                    body = json.loads(body)
                except ValueError:
                    pass
            if isinstance(body, dict) and "columns" in body and "rows" in body:
                rows = body["rows"]
                multiline = any("\n" in str(c) for r in rows for c in r)
                if len(body["columns"]) == 1 and multiline:
                    text = "\n".join(str(r[0]).rstrip("\n") for r in rows)     # EXPLAIN ANALYZE 等多行文字
                elif multiline or (len(rows) == 1 and len(body["columns"]) > 8):
                    text = vertical(body["columns"], rows) + f"\n{len(rows)} rows"   # 寬表改直式（同 \\G）
                else:
                    text = table(body["columns"], rows) + f"\n{len(rows)} rows"
                rest = {k: v for k, v in body.items() if k not in ("columns", "rows")}
                if rest:
                    text += "\n" + compact_json(rest)
            elif isinstance(body, dict) and list_key(body):
                k = list_key(body)                 # 物件陣列（processes、tables、indexes…）畫成表格
                items = body[k]
                cols = []
                for it in items:
                    cols += [c for c in it if c not in cols]
                first = [c for c in ("name", "table", "column", "type") if c in cols]
                cols = first + [c for c in cols if c not in first]
                if k == "processes":
                    cols = ["id", "user", "host", "db", "command", "time", "state", "info"]
                text = f"{k}:\n" + table(cols, [[it.get(c, "") for c in cols] for it in items]) + f"\n{len(items)} rows"
                rest = {x: v for x, v in body.items() if x != k}
                if rest:
                    text += "\n" + compact_json(rest)
            elif isinstance(body, dict) and isinstance(body.get("lines"), list):   # read_audit_log：每行是一筆 JSON
                text = f'path: {body.get("path")}\n' + "\n".join(body["lines"])
            elif isinstance(body, dict) and set(body) == {"create_statement"}:
                text = body["create_statement"]
            elif isinstance(body, str):
                text = body
            else:
                text = compact_json(body)
            if res.get("isError"):
                text = "isError: true\n" + text
            out(text)
        print(f"  （{ms:.0f} ms）")
        print()

    proc.stdin.close()
    proc.wait(timeout=10)


if __name__ == "__main__":
    main()
