# Hermes Workflow Bridge

## 用途

Hermes bridge 是本机工作区的多 agent 调度层。它负责：
1. 监控 `_queue/tasks.jsonl` 发现待派单（`-Dispatch`）（原 PENDING_ASSIGNMENTS.md 已废弃归档）
2. 在策略允许的情况下启动目标 agent（`-Launch`）
3. 记录所有启动行为到 `_logs/_hermes_bridge/launch_ledger.jsonl`
4. 受控启动策略由 `HERMES_LAUNCH_POLICY.json` 控制

## 安全原则

- 启动默认关闭 — 策略缺失或 enabled:false 时 -Launch 被阻止
- kill switch — HERMES_LAUNCH_DISABLED 存在时无条件阻止
- 防重复 — 同一任务同一 agent 启动次数受 max_launches_per_task 限制
- 冷却期 — 两次启动之间至少间隔 cooldown_seconds
- 审计日志 — 每次启动尝试都写入 ledger

## 用法

```powershell
# 派单检查（安全）
workflow/workflow_hermes_bridge.ps1 -WorkspaceRoot <workspace_root> -Dispatch

# 派单 + 启动（受策略控制）
workflow/workflow_hermes_bridge.ps1 -WorkspaceRoot <workspace_root> -Dispatch -Launch

# 试跑
workflow/workflow_hermes_bridge.ps1 -WorkspaceRoot <workspace_root> -Dispatch -Launch -DryRun
```

## 文件

- `HERMES_LAUNCH_POLICY.json` — 启动策略
- `_logs/_hermes_bridge/launch_ledger.jsonl` — 启动记录
- `_logs/_hermes_bridge/launch_ledger_state.json` — 状态摘要
