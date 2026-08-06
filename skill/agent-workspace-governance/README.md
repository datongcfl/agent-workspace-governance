# Agent 工作区管家

多Agent协作工作区治理技能——解决多个AI Agent共用一个工作区时的冲突、安全和协作问题。

## 解决什么问题

当多个AI Agent（Codex、Claude Code、CodeWhale、扣子Agent等）在同一个项目目录下工作：

- **没有共享记忆** — Agent之间不知道彼此在做什么
- **没有协调机制** — 两个Agent可能同时编辑同一个文件
- **没有门禁管控** — Agent不知道正式工作区在哪里
- **没有审计追踪** — 谁进来过、做了什么、什么时候走的，一概不知

本技能通过**基于文件的治理层**解决这些问题：日志、锁、标准目录、协议文件，每个Agent入场时自动读取。

## 快速开始

`powershell
# 1. 初始化工作区
scripts/init_workspace.ps1 -WorkspaceRoot `<workspace-root>`

# 2. 注册Agent入场
scripts/agent_enter.ps1 -WorkspaceRoot `<workspace-root>` -Agent `my-agent` -Role executor -ProjectName `my-project` -Task `setup`

# 3. 编辑前创建写锁
scripts/create_lock.ps1 -WorkspaceRoot `<workspace-root>` -ProjectName `my-project` -Owner `my-agent` -Task `setup`

# 4. 完成后释放锁
scripts/release_lock.ps1 -LockFile `<workspace-root>\_locks\my-project\my-lock.lock.json` -Owner `my-agent`

# 5. 注册出场
scripts/agent_exit.ps1 -WorkspaceRoot `<workspace-root>` -ProjectName `my-project` -SessionId `session-001` -Status completed
`

## 核心概念

| 概念 | 说明 |
|---------|------|
| **工作区根目录** | 包含所有项目的顶层目录 |
| **入场注册** | Agent开始工作前注册身份 (gent_enter.ps1) |
| **角色** | executor(编辑文件), observer(只读), reviewer(审查) |
| **锁** | write-lock互斥; review-lock和read-watch不互斥 |
| **任务队列** | _queue/tasks.jsonl 用于发现工作 |
| **协议文件** | AGENTS.md, WORKSPACE_PROTOCOL.md, WORKSPACE_REGISTRY.md |

## 标准目录

| 目录 | 用途 |
|-----------|------|
| _inbox | 待分类文件，等待用户决定 |
| _tmp/<project> | 临时脚本、探测、一次性输出 |
| _logs/<project> | 审计日志、审查报告、观察笔记、决策包 |
| _locks/<project> | 写锁、活跃会话标记 |
| _backups/<project> | 变更前的备份 |
| _archive/<project> | 旧版本、历史归档 |

## 系统要求

- **操作系统**: Windows 10/11 或 Windows Server 2019+
- **PowerShell**: 5.1+ (内置) 或 PowerShell Core 7+
- **macOS/Linux**: 安装 PowerShell Core (pwsh) 运行 .ps1 脚本，或使用 .sh 脚本

## 测试

`powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests/test_dry_run_core.ps1
`

全部13个核心脚本支持 -DryRun 安全验证。

## 项目结构

`	ext
skill/agent-workspace-governance/
├── SKILL.md                        # 技能入口
├── README.md                       # 本文件
├── scripts/                        # 13个核心脚本 (PowerShell + Bash)
├── references/                     # 策略和参考文档
├── assets/templates/               # 协议文件模板
├── examples/demo-workspace/        # 演示工作区
└── tests/                          # DryRun验证测试
`
