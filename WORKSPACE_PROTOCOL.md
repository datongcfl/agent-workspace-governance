# Agent工作区管家 本地工作协议

## 目标

把“多 Agent 工作区治理”做成可复用 Skill。任何 Agent 参与本项目时，都要围绕三个结果交付：

1. Agent 能知道哪里是正式工作区
2. 文件、备份、日志、锁、临时产物有固定归属
3. 清理和归档必须先扫描、再报告、再确认

## 项目结构

```text
<project_root>
├── AGENTS.md
├── WORKSPACE_PROTOCOL.md
├── VERSION
├── PRODUCT_BRIEF.md
├── ROADMAP.md
├── OPERATIONS_LOG.md
├── HANDOFF-未完成任务.md
├── docs\
├── examples\
├── tests\
├── VERSION_RECORDS\
└── skill\agent-workspace-governance\
```

## Skill 本体约束

`skill\agent-workspace-governance` 是要给其他 Agent 安装的包，必须遵守：

- `SKILL.md` 只放核心触发和流程
- 复杂规则放 `references/`
- 可重复、易错、危险的操作放 `scripts/`
- 模板放 `assets/templates/`
- 不放项目 README、市场文案、聊天记录

## 第一版验收标准

- 能初始化一个标准工作区
- 能生成 `AGENTS.md`、`WORKSPACE_PROTOCOL.md`、`WORKSPACE_REGISTRY.md`
- 能执行 agent preflight，判断当前路径是否在允许工作区内
- 能 dry-run 扫描并分类文件
- 能创建和释放 lock 文件
- 能生成旧路径 guard 文件
- 所有清理默认不执行删除，只输出报告

## 任务与版本流转

当项目存在 `TASK_QUEUE.md` 和 `VERSION_PLAN.md` 时：

1. 执行者进项目后必须读取它们，确认当前任务、目标版本、验收标准和审核入口。
2. 新任务统一写入 `TASK_QUEUE.md`，目标版本统一写入 `VERSION_PLAN.md`。
3. 执行者领取任务后把状态推进到 `in_progress`，完成文件修改和验证后推进到 `review_ready`。
4. `review_ready` 不是完成，表示等待 reviewer（当前默认小飞）进行代码审查；小查已设为 inactive，不参与正式审查闭环。
5. reviewer 只写审核报告到 `_logs\<项目名>\reviews`，不直接改源码或版本文件。
6. observer 只写观察记录到 `_logs\<项目名>\watch_notes`，不直接改源码、不写版本文件、不生成审批结论。
7. 用户确认后，协调者再把任务推进到 `approved` / `done`，或改成 `changes_requested` / `deferred`。

## 安全原则

- 默认只读
- 默认 dry-run
- 先报告再动作
- 删除必须人工确认
- 任何未知文件进入 `_inbox` 或报告，不擅自判断
- `.env`、数据库、密钥、原始资料、历史备份、依赖目录默认禁止删除

## 本机示例

本机正式工作区是：

```text
<workspace_root>
```

但公开 Skill 只能把它作为示例，不能作为默认强制路径。
