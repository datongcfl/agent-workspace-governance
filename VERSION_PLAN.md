# Agent工作区管家 VERSION_PLAN

Current Version: 1.2.7
Next Version: 1.2.8
Upgrade Status: closed
Coordinator: 阿科 / codex / Codex / Codex / coordinator / workflow-coordinator
Executor: 阿飞 / afei / Claude Code / deepseek-chat / executor / main-executor
Reviewer: 小飞 / xiaofei / CodeWhale / deepseek V4 / reviewer / code-reviewer
User Decision Needed: no

## Closed Version

### V1.2.7 — Skill 上架整改

P0 阻塞项全部修复：

| # | 整改项 | 状态 |
|---|--------|:----:|
| 1 | openai.yaml 编码损坏 | ✅ 重写为 UTF-8 |
| 2 | 硬编码路径清零（Administrator、D:\） | ✅ 参数化/自动检测 |
| 3 | INSTALL.md 安装文档 | ✅ 新建 |
| 4 | 核心脚本 dry-run 测试 26/26 通过 | ✅ 新建 tests/ |
| 5 | SKILL.md Trigger + Verification + FAQ | ✅ 补全 |
| 6 | Workflow 步骤改为可执行命令 | ✅ 描述→步骤 |
| 7 | SKILL.md description 精简到 105 字符 | ✅ |
| 8 | platform_adapters 补全 CodeWhale/Continue | ✅ |
| 9 | README.md + examples/demo-workspace/ | ✅ 新建 |
| 10 | 自动化链路修复（计划任务路径） | ✅ |
| 11 | 13 个核心脚本全部统一 -DryRun | ✅ |
| 12 | 测试覆盖率报告 COVERAGE.md | ✅ 新建 |
| 13 | AGENT_ROSTER/IDENTITY/RUNTIME 标记已合并 | ✅ |

### V1.2.6 — Token 优化

合并角色文件、SKILL.md 精简、CURRENT_STATE.md 加厚、workflow 脚本分离。

### V1.2.5 — P0 整改

hima_monitor.py、status.py 打回回路、版本号统一。

### V1.2.4 — P1 归档

废弃 PENDING_ASSIGNMENTS.md 和 TASK_QUEUE.md，统一到 _queue/tasks.jsonl。

### V1.2.3 — Hermes Controlled Launch Policy

Hermes launch 默认禁用，多层保护。

## Next Candidate Work

- #8 接入自动测试门禁（test_gate.py）
- 跨平台 .sh 脚本版本
