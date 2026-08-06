# Agent 工作区管家 路线图

## V0.1 本机立项版

- 建立项目目录和 Skill 标准骨架
- 写清产品定位、协议、路线图
- 实现 Skill 的核心触发说明
- 准备第一批 PowerShell 脚本模板
- 以 `<workspace_root>` 做本机验证样例

## V0.2 可运行 MVP

- `init_workspace.ps1`：初始化标准工作区
- `agent_enter.ps1`：Agent 进入工作区门禁登记，写入访问日志和活动 session
- `agent_exit.ps1`：Agent 退出工作区登记，记录变更、检查和结果
- `agent_preflight.ps1`：检查当前路径、协议、锁、项目入口
- `scan_workspace.ps1`：只读扫描并输出报告
- `create_lock.ps1` / `release_lock.ps1`：操作锁
- `write_guard_files.ps1`：旧路径 guard 文件
- 本地跑通 dry-run 流程

## V0.3 通用化

- 移除公开版硬编码路径
- 支持配置文件 `.agent-workspace.json`
- 支持项目 allowlist / denylist
- 支持中文和英文模板
- 增加示例工作区

## V0.4 多 Agent 适配

- Codex：`AGENTS.md`
- Claude：`CLAUDE.md`
- Cursor：规则文件模板
- Dify：插件适配方案
- Gemini / 其他 Agent：只提供通用协议模板

## V0.5 安全增强

- 清理风险分级
- 禁删规则检测
- 敏感文件识别
- 审计日志 JSONL
- 门禁日志汇总和异常进入提醒
- 操作前备份建议

## V1.0 公开发布

- Gitee/GitHub 仓库
- SkillHub / ClawHub 发布尝试
- Dify 插件版立项
- 文档和示例完善

---

## 当前版本状态：1.2.7 (2026-06-08)

| 里程碑 | 状态 | 备注 |
|--------|------|------|
| V0.1 本机立项版 | ✅ 已完成 | 立项书、协议、Skill 骨架 |
| V0.2 可运行 MVP | ✅ 已完成 | 13 核心脚本全部 dry-run 可用 |
| V0.3 通用化 | ✅ 已完成 | 配置文件、多语言模板、allowlist |
| V0.4 多 Agent 适配 | ✅ 已完成 | Codex/Claude/Cursor/CodeWhale/Dify 全部适配 |
| V0.5 安全增强 | ✅ 已完成 | 锁互斥、审计日志、dry-run 优先、敏感文件保护 |
| V1.0 公开发布 | ⬜ 待开始 | Gitee/GitHub 仓库、SkillHub/ClawHub/Dify 插件 |
