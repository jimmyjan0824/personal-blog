# 只在拉不到 ghcr.io 映像時使用（例如雲端沙箱）：
# 用 v1.8.0 原始碼在主機編譯好的靜態執行檔（編譯參數同官方 Dockerfile），放進同一個 distroless 基底
FROM gcr.io/distroless/static-debian12:nonroot
COPY mysql-mcp-server /mysql-mcp-server
USER nonroot:nonroot
ENTRYPOINT ["/mysql-mcp-server"]
