# 常见问题 — Agent 工作区管家

## 安全

**问: 本技能会自动删除文件吗？**
不会。所有清理脚本默认 -DryRun。真正的删除或移动需要用户审批具体的文件列表。

**问: 工作流自动化层安全吗？**
自动化层是可选的。所有脚本默认只读或DryRun；破坏性操作需要 -ConfirmedByUser。

## 协作

**问: 两个Agent同时创建写锁会怎样？**
create_lock.ps1 在创建前检查已有锁。如果同一项目已有写锁，脚本会报告持有者、任务和开始时间，然后退出，不会覆盖。

**问: 会话和锁有什么区别？**
**会话**（通过 gent_enter.ps1）记录存在——告诉其他Agent 我来过。**锁**（通过 create_lock.ps1）声明协调意图——write-lock 是互斥的，阻止其他写者操作同一文件集。

## 平台

**问: 需要特定Agent平台支持吗？**
不需要。核心13个脚本在 scripts/ 目录中独立运行，支持 Codex、Claude Code、CodeWhale、扣子Agent 等任意Agent平台。

**问: 可以在 macOS 或 Linux 上运行吗？**
可以，安装 PowerShell Core (pwsh) 即可运行 .ps1 脚本。同时提供了 .sh 版本的核心脚本。

## 运维

**问: 本技能支持版本控制吗？**
本技能与Git互补。它管理Agent协调（锁、日志、任务队列），Git管理代码版本。_logs/ 和 _locks/ 应加入 gitignore。

**问: 怎么确认工作区设置正确？**
运行 scripts/agent_preflight.ps1 -WorkspaceRoot `<your-root>`。它会检查必需的协议文件、验证当前路径、扫描已有锁。退出码0表示就绪。
