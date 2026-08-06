"""
hima_monitor.py — 轻量任务状态扫描（非守护模式，不启动 Agent）

用法:
  python hima_monitor.py              # 扫描所有活跃任务，输出下一步建议
  python hima_monitor.py --task <id>  # 只看单个任务
"""

import json
import os
import sys

from _common import TASKS_DIR, normalize_agent


def _is_active(status):
    return status not in ("CLOSED", "DEPRECATED")


def _load_state(task_id):
    path = os.path.join(TASKS_DIR, task_id, "state.json")
    if not os.path.exists(path):
        return None
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def scan(task_id=None):
    suggestions = []
    if not os.path.isdir(TASKS_DIR):
        return suggestions

    targets = [task_id] if task_id else sorted(os.listdir(TASKS_DIR))
    for tid in targets:
        state = _load_state(tid)
        if not state:
            continue
        if not task_id and not _is_active(state.get("status")):
            continue

        status = state.get("status", "?")
        agent = state.get("current_agent", "?")
        suggestion = ""

        if status == "CREATED":
            suggestion = "A 出方案，advance → PLANNING"
        elif status == "PLANNING":
            suggestion = "A 完成方案后 advance → AWAITING_USER_APPROVAL（需用户确认）"
        elif status == "AWAITING_USER_APPROVAL":
            suggestion = "等待用户确认，确认后 advance → UX_REVIEW"
        elif status == "UX_REVIEW":
            suggestion = "B 审查 A 方案，完成后 advance → IMPLEMENTING 或 CLARIFYING"
        elif status == "CLARIFYING":
            suggestion = "B 回复澄清，advance → IMPLEMENTING"
        elif status == "IMPLEMENTING":
            suggestion = "C 实现 + 测试，完成后 advance → REVIEW_READY"
        elif status == "REVIEW_READY":
            suggestion = "由用户手动启动 D_小飞进行审查（小飞不自动触发）"
        elif status == "IN_REVIEW":
            suggestion = "D 审查中。等待 D 输出 APPROVE 或 REQUEST_CHANGES"
        elif status == "APPROVED":
            suggestion = "A 最终复核，advance → A_FINAL_REVIEW"
        elif status == "A_FINAL_REVIEW":
            suggestion = "A 复核通过后 advance → AWAITING_USER_ACCEPTANCE（需用户验收）"
        elif status == "AWAITING_USER_ACCEPTANCE":
            suggestion = "等待用户验收，通过后 advance → CLOSED"
        elif status == "REWORK":
            suggestion = f"C 修复（第 {state.get('rework_round', 0)} 轮），完成后 advance → REVIEW_READY"
        elif status == "ESCALATED_TO_A":
            suggestion = "A 决策：重新方案或关单"
        elif status == "ROLLBACK_REQUESTED":
            suggestion = "A 决策：热修（新建任务）或回滚"

        suggestions.append({
            "task_id": tid,
            "status": status,
            "current_agent": agent,
            "rework_round": state.get("rework_round", 0),
            "product": state.get("product", ""),
            "requires_user": status in ("AWAITING_USER_APPROVAL", "AWAITING_USER_ACCEPTANCE", "REVIEW_READY"),
            "suggestion": suggestion,
        })

    return suggestions


if __name__ == "__main__":
    single_task = None
    for i, arg in enumerate(sys.argv):
        if arg == "--task" and i + 1 < len(sys.argv):
            single_task = sys.argv[i + 1]

    results = scan(task_id=single_task)

    if not results:
        print("no active tasks found")
        sys.exit(0)

    for r in results:
        user_flag = " [需用户]" if r["requires_user"] else ""
        print(f"{r['task_id']} | {r['status']:25s} | {r['current_agent']}{user_flag}")
        print(f"  → {r['suggestion']}")
        print()

    print(f"{len(results)} active task(s)")
