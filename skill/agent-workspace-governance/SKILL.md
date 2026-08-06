---
name: agent-workspace-governance
description: 多Agent协作工作区治理——门禁注册、写锁互斥、标准目录、文件安全清理、执行者/观察者/审查者角色分工
---

# Agent 工作区管家

## 触发条件

当用户提到以下场景时激活本技能：
- **多Agent协作** — 两个或多个AI Agent共用同一个工作区
- **工作区初始化** — 创建 `_logs`、`_locks`、`_backups`、`_archive` 等标准目录
- **Agent门禁** — 入场/出场注册、角色分配
- **文件安全** — 清理或整理文件时不丢数据
- **项目治理** — 创建 `AGENTS.md`、`CLAUDE.md`、`WORKSPACE_PROTOCOL.md`
- **写冲突防护** — 文件加锁，防止Agent互相覆盖
- **审计追踪** — 访问日志、会话历史、过期锁检测
- **任务队列** — 从 `_queue/tasks.jsonl` 发现工作
- **审查流程** — 执行者 -> 审查者 -> 用户决策闭环

## 核心原则

治理优先，清理其次。默认扫描并报告，永远不自动删除。
平台支持：PowerShell 5.1+ / Core（Windows），或 `pwsh`（macOS/Linux）。同时提供 Shell (.sh) 脚本。

## 快速开始

`powershell
scripts/workspace_locate.ps1
scripts/agent_enter.ps1 -WorkspaceRoot `<root>` -Agent `my-agent` -Role executor -ProjectName `my-project` -Task `my-task`
scripts/agent_preflight.ps1 -WorkspaceRoot `<root>`
scripts/create_lock.ps1 -WorkspaceRoot `<root>` -ProjectName `my-project` -Owner `my-agent` -Task `my-task`
scripts/release_lock.ps1 -LockFile `<root>\_locks\<project>\<file>` -Owner `my-agent`
scripts/agent_exit.ps1 -WorkspaceRoot `<root>` -ProjectName `my-project` -SessionId `<id>` -Status completed
`

## 工作流程

1. **定位工作区** — scripts/workspace_locate.ps1
2. **读取协议** — WORKSPACE_HOME.json, WORKSPACE_REGISTRY.md, WORKSPACE_PROTOCOL.md, AGENTS.md
3. **选择角色** — executor(编辑+写锁), observer(只读), reviewer(审查)
4. **注册入场** — scripts/agent_enter.ps1
5. **预检** — scripts/agent_preflight.ps1 检查路径、文件、锁状态
6. **初始化目录** — scripts/init_workspace.ps1 或 init_workspace.sh
7. **分类扫描** — scripts/scan_workspace.ps1 -DryRun
8. **加写锁** — scripts/create_lock.ps1 (写锁互斥)
9. **发现任务** — 读取 _queue/tasks.jsonl 和 VERSION_PLAN.md
10. **审查/观察** — scripts/write_agent_note.ps1
11. **守护文件** — scripts/write_guard_files.ps1
12. **出场** — scripts/release_lock.ps1 -> scripts/agent_exit.ps1

所有脚本支持 -DryRun (.sh 为 --dry-run) 安全预览。

## 脚本清单

| 脚本 | 用途 |
|------|------|
| scripts/workspace_locate.{ps1,sh} | 定位工作区 |
| scripts/init_workspace.{ps1,sh} | 创建标准目录+协议文件模板 |
| scripts/agent_enter.{ps1,sh} | 注册入场、角色、位置、会话 |
| scripts/agent_position_register.ps1 | 更新位置(不开新会话) |
| scripts/agent_preflight.ps1 | 检查路径、必需文件、锁状态 |
| scripts/scan_workspace.ps1 | DryRun分类报告 |
| scripts/create_lock.{ps1,sh} | 创建协调锁 |
| scripts/release_lock.{ps1,sh} | 释放锁 |
| scripts/agent_exit.{ps1,sh} | 注册出场、释放会话 |
| scripts/agent_access_report.ps1 | 汇总访问事件 |
| scripts/agent_stale_scan.ps1 | 报告过期会话/锁 |
| scripts/write_agent_note.ps1 | 写观察笔记/审查报告 |
| scripts/write_guard_files.ps1 | 守护旧路径/禁止路径 |

## 参考文档

| 文档 | 内容 |
|------|------|
| references/directory_policy.md | 标准目录用途 |
| references/cleanup_safety_policy.md | 清理安全策略 |
| references/multi_agent_protocol.md | 多Agent协作协议 |
| references/task_version_review_workflow.md | 任务队列、版本、审查、决策流程 |
| references/permission_profile.md | 自动安全操作vs需用户确认操作 |
| references/platform_adapters.md | 各平台适配说明 |

## 验证

`powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests/test_dry_run_core.ps1
# 预期: 26/26 Passed, 0 Failed
`

所有核心脚本在 -DryRun 模式下必须返回0。6个参考文档必须全部存在。

## 常见问题

**本技能会自动删除文件吗？** 不会。所有清理脚本默认 -DryRun。

**两个Agent同时给同一项目加写锁怎么办？** 第二个会收到冲突报告，不会覆盖已有锁。

**需要特定Agent平台支持吗？** 不需要。核心脚本独立运行，支持 Codex, Claude Code, CodeWhale, 扣子Agent 等任意Agent。
