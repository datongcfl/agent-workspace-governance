# Agent工作区管家 协作入口

## 项目定位

本项目用于研发和发布 `agent-workspace-governance` Skill。目标是让 Codex、Claude Code、CodeWhale、Continue 等 Agent 在本地工作前先识别正式工作区，并把备份、日志、锁、临时文件、归档文件放到固定位置。

## 当前事实

- 正式工作区：`<workspace_root>`
- 正式项目目录：`<project_root>`
- Skill 包目录：`<project_root>\skill\agent-workspace-governance`
- 当前版本：以 `VERSION` 文件为准
- 本项目不属于综合对账系统，也不属于彩票系统
- 当前生效角色以 `TEAM.md` 为准（原 AGENT_ROSTER + IDENTITY_REGISTRY + RUNTIME_PROFILE 已合并）

## 当前协作分工

- `阿科 / codex / Codex / Codex`：`role=coordinator`，`position=workflow-coordinator`，负责任务编排、入场包、决策包、收口、用户决策落账和归档。
- `阿设 / ashe / Claude / UX-reviewer`：`role=ux-reviewer`，`position=interaction-reviewer`，负责 A 方案后的 UX / 信息架构审查；可输出 `UX_FIX`、`FYI_A`，并在 C 发起 `CLARIFYING` 时给出 `KEEP / ADJUST / WITHDRAW`。
- `阿飞 / afei / Claude Code / deepseek-chat`：`role=executor`，`position=main-executor`，负责实现任务、修改允许范围内的文件、运行验证并提交执行结果。
- `小飞 / xiaofei / CodeWhale / deepseek V4`：`role=reviewer`，`position=code-reviewer`，只负责代码审查和给出意见；可以输出 `APPROVE` 或 `REQUEST CHANGES`，但不改代码、不做巡检、不关单、不替用户拍板。
- `MCP / hima_monitor / orchestrator`：`role=dispatcher`，`position=workflow-router`，只负责读取 `state.json`、识别下一站、记录 `events.jsonl` 和提供任务领取接口；不执行代码、不审查代码、不替用户拍板。
- `Hermes / hermes / Hermes Agent / local-resident`：`status=disabled-by-default`，旧方案中的可选调度桥。今天的新自动工作流默认不启用 Hermes；只有用户明确重新启用时才参与调度。
- `小查 / xiaocha / Continue / QWEN3.7-MAX`：`status=inactive`，`position=removed-from-core-workflow`，默认不领取正式 executor / reviewer / observer / closer 任务；只有用户明确重新启用时，才可提供非阻塞意见。

## 固定工作流

```text
用户提出需求 -> 阿科出方案 -> 用户确认 -> 阿设审查 -> 阿飞实现 -> 小飞审查 -> 阿科最终复核 -> 用户验收 -> 阿科关单
```

含义：

1. 阿科创建或更新任务，输出方案并等待用户确认。
2. 用户确认后，任务进入 `UX_REVIEW`，阿设做 UX / 信息架构审查。
3. 阿飞按 A 方案和 B 审查意见实现；如果 B 的 `UX_FIX` 技术不可行，进入 `CLARIFYING` 让阿设回复。
4. 小飞只做代码审查和意见输出，审查文件必须落到正式 reviews 目录后才算正式证据。
5. 小飞通过则回到阿科最终复核，再等待用户验收；不通过则回阿飞修复，最多 3 轮。
6. 阿科按用户决定更新任务、决策记录、版本记录和归档。

> 今天的新方案以 MCP / hima_monitor / orchestrator 为调度层。Hermes 当前默认禁用，不属于默认执行链。

## 产物落点硬规则

1. 任务级 `workflows\auto_v1\queue\tasks\<task_id>\artifacts\` 是 MCP 主路径。
2. 任何需要下一站 Agent 读取的产物，必须落到任务级 `artifacts\`，并登记到同任务 `state.json` 的 `artifacts` 字段。
3. Agent 自己工作区、`_logs`、VPS `logs`、mailbox 只作为副本、审计留存或调度通知，不作为 MCP 主路径。
4. `mailboxes\<agent>\new\` 只放派发通知，不放唯一业务产物。

## 开工硬规则

1. 新会话先读工作区总协议：`<workspace_root>\WORKSPACE_PROTOCOL.md`。
2. 再读本项目：`AGENTS.md`、`WORKSPACE_PROTOCOL.md`、`VERSION`。
3. Agent 开工必须先读自己的 L1 角色记忆，再读 L2 产品身份证、L3 任务摘要，最后才读目标代码或报告：
   - A 阿科：`workflows\auto_v1\agents\A_阿科\CLAUDE.md`
   - B 阿设：`workflows\auto_v1\agents\B_阿设\CLAUDE.md`
   - C 阿飞：`workflows\auto_v1\agents\C_阿飞\CLAUDE.md`
   - D 小飞：`workflows\auto_v1\agents\D_小飞\CLAUDE.md`
4. L2 固定读：`workflows\auto_v1\products\<产品名>\PRODUCT.md`；L3 固定读：`workflows\auto_v1\queue\tasks\<task_id>\context_digest.md` 和 `state.json`。
5. 如存在 `CURRENT_STATE.md`、`STATE_DIGEST.json`，优先读当前状态摘要，避免重复消耗 token。
6. 任务状态以 `workflows\auto_v1\queue\tasks\<task_id>\state.json` 和 `events.jsonl` 为准，不靠聊天记忆判断。
7. 领取任务必须使用完整身份：`display name + agent id + platform + model + role + position + task id`。
8. 执行者领取任务后，先登记岗位、建写锁、备份，再修改文件；完成后记录验证结果并交到 `review_ready`。
9. reviewer 当前默认是小飞。小飞只读任务相关文件和执行日志，审查意见写入 `<workspace_root>\_logs\Agent工作区管家\reviews`。
10. 如果 reviewer 不能直接写 `_logs`，可按 fallback landing 规则先写到项目目录；只有 coordinator 转存到正式 reviews 目录后才算正式审查事实。
11. 小查默认 inactive。不要把小查当作当前默认 reviewer，也不要让小查阻塞正式闭环。
12. 修改 Skill 本体前，保持 `SKILL.md` 精简，详细规则放入 `references/`。
13. 脚本默认必须支持 dry-run 或只读扫描；破坏性动作必须人工确认。
14. 不要把产物放到 `D:\新建文件夹`、桌面或其他散乱目录。
15. 不要硬编码 `<workspace_root>` 到公开版 Skill；本机示例可以写入 examples 或 docs。
16. MCP / hima_monitor / orchestrator 只能作为调度层使用，不能替代阿科、阿设、阿飞、小飞或用户决策。
17. Hermes 当前默认禁用；不要把旧 Hermes 方案混入今天的新自动工作流，除非用户明确重新启用。

## 固定目录

```text
skill\agent-workspace-governance\     正式 Skill 包
VERSION_RECORDS\                      版本方案和发布记录
VERSION_PLAN.md                       当前升级计划
TEAM.md                               团队名册（角色+身份+运行画像合并）
TASK_QUEUE.md                         [已废弃归档，任务状态见 _queue/tasks.jsonl]
docs\                                 产品方案、市场调研、设计记录
examples\                             示例工作区和测试素材
tests\                                验证用脚本或测试说明
```

正式日志、审查、决策包、健康状态、备份、临时文件不放在项目根目录，按工作区协议放到：

```text
<workspace_root>\_logs\Agent工作区管家
<workspace_root>\_backups\Agent工作区管家
<workspace_root>\_tmp\Agent工作区管家
<workspace_root>\_archive\Agent工作区管家
```

## 发布边界

- 第一阶段：本机验证，不发布市场
- 第二阶段：Gitee/GitHub 仓库分发
- 第三阶段：SkillHub / ClawHub / Dify 插件适配

## 禁止事项

- 禁止默认删除用户文件
- 禁止清理 `.env`、数据库、密钥、原始数据、备份、依赖目录
- 禁止绕过 dry-run 直接移动或删除
- 禁止把用户电脑的真实路径写死为公开默认值
- 禁止用聊天口头声明代替正式 review 文件、decision package 或 task status
