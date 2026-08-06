# Agent工作区管家

## 定位
给多 Agent 协作提供本地工作区门禁、文件归类、备份日志、操作锁、清理安全护栏和自动工作流调度。
目标用户：同时使用 Codex、Claude Code、CodeWhale 等多 Agent 工具的人。

## 当前状态
- 版本: 0.2.0
- 状态: 开发中
- 地址: `<project_root>\`

## 技术栈
- 语言: Python 3.11+, PowerShell
- 调度器: hima_monitor.py（文件事件驱动，无模型依赖）
- 状态格式: JSON（state.json + events.jsonl）
- 无数据库、无外部 API Key 依赖

## 目录结构
```
Agent工作区管家/
  workflows/auto_v1/     ← 工作流引擎（scripts/ queue/ agents/ products/）
  skill/                 ← agent-workspace-governance Skill
  AGENTS.md              ← Agent 入口协议
  TEAM.md                ← 团队名册
  PRODUCT_BRIEF.md       ← 产品立项书
```

## 关键约束
- 工作流基础设施不污染 `<workspace_root>` 根目录
- 调度器只做机械路由，不做模型判断
- Agent 输出末尾必须带 JSON 路由块
- 禁止未经用户确认就启动 B/C/D
- 触碰 VPS、飞书、`.env`、密钥、数据库、删除文件 → 升级给用户

## 必跑检查
- Python 语法: `python -m py_compile scripts/mcp_mock.py`
- MCP 链路: `python scripts/mcp_mock.py get_state TASK-...`

## 团队
- A 阿科: 方案/架构/协调，记忆 `agents/A_阿科/CLAUDE.md`
- B 阿设: UX/交互审查，记忆 `agents/B_阿设/CLAUDE.md`
- C 阿飞: 开发实现，记忆 `agents/C_阿飞/CLAUDE.md`
- D 小飞: 代码审查，记忆 `agents/D_小飞/CLAUDE.md`
