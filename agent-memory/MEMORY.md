# 專案記憶索引（公開版）

> 從 Claude 專案記憶整理出的公開版本，已拿掉本機路徑、帳號 / 機器名稱與私有 repo 名稱；完整版只留在各機器的 `project-files/memory/`（不在 git 裡）。學到需要長期記住、且可公開的事就更新這裡。

- [Blog content map](blog-content-map.md): existing blog series and MySQL topic backlog
- [MySQL lab environment](mysql-lab-environment.md): how labs 07-12 run, sandbox proxy quirks, verified LTS/version facts
- Local checkouts: Jimmy works from a MacBook Air and a work iMac, both GitHub clones with `project-files/` copied in (git-excluded). The iMac's Ruby is 2.6, too old for `jekyll serve`.
- Lab posts (Jimmy, 2026-12-27): include the full contents of every script used so readers can reproduce it, in collapsible blocks so the post stays readable. Example: MCP lab post, PR 49 (merged 2026-12-27).
- Orca handoff (2026-12-28): Jimmy is moving blog development to Orca (assumed stablyai/orca). CLAUDE.md, process.md, AGENTS.md are on main and excluded from the site build. This cleaned memory lives in `agent-memory/` (also excluded from the build); the full copy stays untracked in `project-files/memory/`, copied to worktrees by the untracked `.worktreeinclude` (not yet tested in Orca).
