# Review Report Template

> 审查者必须严格按此模板输出审查报告。格式不兼容的报告将被 parser 拒绝。

---

## Meta（必填）

| 字段 | 值 |
|------|-----|
| **Project** | `<项目名>` |
| **Task** | `<任务ID，如 AWG-20260608-001>` |
| **Version** | `<目标版本号，如 1.2.5>` |
| **Reviewer** | `<审查者 display name + agent_id>` |
| **Date** | `<YYYY-MM-DD>` |
| **Conclusion** | `APPROVE` **或** `REQUEST CHANGES` |

> ⚠️ **硬性规则**：
> - `Conclusion` 字段**只能**填写 `APPROVE` 或 `REQUEST CHANGES`。
> - 不得使用别名：`Verdict`、`## Verdict`、`结论`、`Approved`、`pass`、`LGTM` 等写法 parser 将无法识别。
> - 如果审查者无法确定，写入 `REQUEST CHANGES` 并说明不确定性来源。

---

## Findings

### 🔴 Must-Fix（阻塞通过，必须修复）

> 以下问题必须在当前版本中修复，否则审查结论为 REQUEST CHANGES。

- [ ] `<问题1>`
- [ ] `<问题2>`

### 🟡 Should-Fix（建议修复，用户可豁免）

> 以下问题建议修复，但用户可决定推迟到后续版本。

- [ ] `<建议1>`

### 🟢 Later（后续迭代）

> 以下问题不阻塞当前版本，可在后续版本中处理。

- [ ] `<后续1>`

### ✅ Accepted（确认通过）

> 以下检查点已确认无误。

- `<确认点1>`

---

## Summary（一句话总结）

> `<一句话概述审查结论和关键发现>`
