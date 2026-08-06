# 测试覆盖报告

生成时间: 2026-06-16
脚本总数: 13 (全部为核心脚本)

## 覆盖概览

| 类别 | 总数 | 已测试 | 覆盖率 | 状态 |
|------|:-----:|:------:|:--------:|:------:|
| 核心脚本 (scripts/) | 13 | 13 | **100%** | ✅ |

## 核心脚本覆盖 (100% ✅)

全部13个核心脚本均支持 -DryRun，由 	est_dry_run_core.ps1 覆盖（26项测试：13项存在性 + 13项DryRun）。

| # | 脚本 | 已测试 | 覆盖内容 |
|---|--------|:------:|:--------:|
| 1 | scripts/workspace_locate.ps1 | ✅ | DryRun返回含start_path的JSON |
| 2 | scripts/init_workspace.ps1 | ✅ | DryRun记录所有目录但不创建 |
| 3 | scripts/agent_enter.ps1 | ✅ | DryRun返回JSON，不写文件 |
| 4 | scripts/agent_exit.ps1 | ✅ | DryRun返回出场JSON，不释放会话 |
| 5 | scripts/agent_preflight.ps1 | ✅ | DryRun返回含ok/fail状态的JSON |
| 6 | scripts/agent_position_register.ps1 | ✅ | DryRun返回预览JSON |
| 7 | scripts/agent_access_report.ps1 | ✅ | DryRun返回预览JSON |
| 8 | scripts/agent_stale_scan.ps1 | ✅ | DryRun返回预览JSON |
| 9 | scripts/create_lock.ps1 | ✅ | DryRun返回锁预览，不创建文件 |
| 10 | scripts/release_lock.ps1 | ✅ | 优雅处理不存在的锁 |
| 11 | scripts/scan_workspace.ps1 | ✅ | DryRun提前退出，无文件扫描输出 |
| 12 | scripts/write_agent_note.ps1 | ✅ | DryRun返回预览JSON |
| 13 | scripts/write_guard_files.ps1 | ✅ | DryRun记录守护文件路径但不写入 |

## 参考文档覆盖 (6/6 ✅)

| 文档 | 状态 |
|----------|:------:|
| references/directory_policy.md | ✅ |
| references/cleanup_safety_policy.md | ✅ |
| references/multi_agent_protocol.md | ✅ |
| references/task_version_review_workflow.md | ✅ |
| references/permission_profile.md | ✅ |
| references/platform_adapters.md | ✅ |

## 模板文件覆盖 (5/5 ✅)

| 模板 | 状态 |
|----------|:------:|
| assets/templates/AGENTS.md | ✅ |
| assets/templates/CLAUDE.md | ✅ |
| assets/templates/WORKSPACE_PROTOCOL.md | ✅ |
| assets/templates/ENTRY_PACKET_TEMPLATE.md | ✅ |
| assets/templates/REVIEW_REPORT_TEMPLATE.md | ✅ |

## 运行测试

`powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests/test_dry_run_core.ps1
# 预期: 26/26 Passed, 0 Failed
`

## 后续目标

- V2.0: 为核心脚本添加参数边界测试和错误处理测试
