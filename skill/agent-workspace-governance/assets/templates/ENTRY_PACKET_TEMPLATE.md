# Entry Packet Template

> Coordinator 按此模板生成入场包。Agent 接单后只读必读部分即可开工，参考部分按需查阅。

---

## 身份核对（必读）

| 字段 | 值 |
|------|-----|
| **Display Name** | `<agent 显示名>` |
| **Agent ID** | `<agent_id>` |
| **Platform** | `<Codex / CodeWhale / Claude Code>` |
| **Model** | `<模型名>` |
| **Role** | `<executor / reviewer / observer>` |
| **Position** | `<main-executor / code-reviewer / ...>` |

> ⚠️ 如果上述身份与你当前身份不匹配，**立即停止**并联系 coordinator（阿科）。

---

## 本次任务（必读）

| 字段 | 值 |
|------|-----|
| **Task ID** | `<任务ID>` |
| **标题** | `<任务标题>` |
| **目标版本** | `<版本号>` |
| **项目** | `<项目名>` |
| **优先级** | `<P0 / P1 / P2 / P3>` |

### 变更范围

```
<文件路径1>
<文件路径2>
```

### 验收标准

- [ ] `<标准1>`
- [ ] `<标准2>`

---

## 开工步骤（必读）

1. **登记岗位**：运行 `agent_enter.ps1`，声明 role、position、project、task
2. **建写锁**：运行 `create_lock.ps1`，声明目标文件
3. **备份**：将目标文件备份到 `_backups/<项目>/`
4. **执行**：按变更范围修改文件
5. **验证**：运行项目要求的验证（pytest / syntax check / dry-run）
6. **交审**：将任务状态更新为 `review_ready`

---

## 参考资料（按需查阅）

| 文件 | 用途 | 何时读 |
|------|------|--------|
| `AGENTS.md` | 项目完整规则 | 新项目首次进入 |
| `VERSION_PLAN.md` | 版本升级计划 | 需要了解版本目标 |
| `VERSION_RECORDS/<最新>.md` | 最近变更记录 | 需要了解历史 |
| `TASK_ARCHIVE.md` | 历史任务 | 需要参考类似任务 |
| `OPERATIONS_LOG.md` | 最近操作 | 怀疑状态不一致 |
| `TEAM.md` | 团队名册（角色+身份+运行画像） | 不确定其他 agent 职责 |

> 💡 连续工作期内，重入项目时优先读 `CURRENT_STATE.md` 和 `STATE_DIGEST.json`，避免重复消耗 token。
