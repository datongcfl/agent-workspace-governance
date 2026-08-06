"""
advance_task.py — 状态推进 + 合法迁移校验 + 路径沙箱

用法:
  python advance_task.py <task_id> <target_status> [--from <agent>] [--round <n>]
"""

import json
import os
import sys

from _common import (
    resolve_task_path, resolve_rework_target,
    load_state, save_state, append_event, now_iso,
    task_state_lock,
)

VALID_TRANSITIONS = {
    "CREATED":    ["PLANNING"],
    "PLANNING":   ["AWAITING_USER_APPROVAL"],
    "AWAITING_USER_APPROVAL": ["UX_REVIEW"],
    "UX_REVIEW":  ["IMPLEMENTING", "CLARIFYING"],
    "CLARIFYING": ["IMPLEMENTING"],
    "IMPLEMENTING": ["REVIEW_READY", "CLARIFYING"],
    "REVIEW_READY": ["IN_REVIEW"],
    "IN_REVIEW":  ["APPROVED", "REWORK", "ESCALATED_TO_A"],
    "REWORK":     ["REVIEW_READY"],
    "APPROVED":   ["A_FINAL_REVIEW", "ESCALATED_TO_A"],
    "A_FINAL_REVIEW": ["AWAITING_USER_ACCEPTANCE", "ESCALATED_TO_A"],
    "AWAITING_USER_ACCEPTANCE": ["CLOSED"],
    "ESCALATED_TO_A": ["PLANNING", "CLOSED", "ROLLBACK_REQUESTED", "AWAITING_USER_APPROVAL"],
    "CLOSED":     ["ROLLBACK_REQUESTED"],
    "ROLLBACK_REQUESTED": ["ROLLED_BACK", "CLOSED"],
    "ROLLED_BACK": ["CLOSED"],
}

STATUS_TO_AGENT = {
    "PLANNING": "A_阿科",
    "AWAITING_USER_APPROVAL": "A_阿科",
    "UX_REVIEW": "B_阿设",
    "CLARIFYING": "B_阿设",
    "IMPLEMENTING": "C_阿飞",
    "REVIEW_READY": "D_小飞",
    "IN_REVIEW": "D_小飞",
    "APPROVED": "A_阿科",
    "A_FINAL_REVIEW": "A_阿科",
    "AWAITING_USER_ACCEPTANCE": "A_阿科",
    "REWORK": "C_阿飞",
    "ESCALATED_TO_A": "A_阿科",
    "CLOSED": "A_阿科",
    "ROLLBACK_REQUESTED": "A_阿科",
}


def _update_digest(task_id, state, old_status, new_status, from_agent):
    """更新 context_digest.md，追加状态迁移记录。"""
    path = resolve_task_path(task_id, "context_digest.md")
    if not path:
        return

    title = state.get("title", task_id)
    product = state.get("product", "")

    # 读现有文件，提取已有历史
    existing_history = []
    header = ""
    if os.path.exists(path):
        with open(path, "r", encoding="utf-8") as f:
            content = f.read()
        for line in content.split("\n"):
            if line.startswith("|") and "→" in line:
                existing_history.append(line)

    # 重建文件
    with open(path, "w", encoding="utf-8") as f:
        f.write(f"## 任务目标\n{title}\n\n")
        f.write(f"## 范围\n{product}\n\n")
        f.write(f"## 当前状态\n{new_status} ({state['current_agent']})\n")
        f.write(f"## 更新时间\n{now_iso()}\n\n")
        f.write("## 状态历史\n\n")
        f.write("| 时间 | 迁移 | 操作人 |\n")
        f.write("|------|------|--------|\n")
        for line in existing_history:
            f.write(line + "\n")
        agent_label = from_agent or "system"
        f.write(f"| {now_iso()} | {old_status} → {new_status} | {agent_label} |\n")


def advance(task_id, target_status, from_agent=None, rework_round=None):
    """推进任务状态，校验合法迁移。全部路径走沙箱。

    使用 task_state_lock 防止并发读写 state.json。

    Returns:
        dict: {"ok": bool, "from": str, "to": str, "next_agent": str, "error": str|None}
    """
    if not resolve_task_path(task_id):
        return {"ok": False, "error": "task_id escapes sandbox"}

    # 用锁包裹整个 read-modify-write 序列
    try:
        with task_state_lock(task_id):
            return _advance_inner(task_id, target_status, from_agent, rework_round)
    except TimeoutError as e:
        return {"ok": False, "error": str(e)}


def _advance_inner(task_id, target_status, from_agent=None, rework_round=None):
    """advance 的内部实现，必须在 task_state_lock 内调用。"""
    state = load_state(task_id)
    if not state:
        return {"ok": False, "error": f"task {task_id} not found"}

    current_status = state.get("status")
    allowed = VALID_TRANSITIONS.get(current_status, [])

    if target_status not in allowed:
        return {
            "ok": False,
            "error": f"illegal transition: {current_status} → {target_status}. allowed: {allowed}",
            "from": current_status,
            "to": target_status,
        }

    if target_status == "REWORK":
        if rework_round is not None:
            state["rework_round"] = int(rework_round)
        else:
            state["rework_round"], target_status = resolve_rework_target(
                state.get("rework_round", 0),
                state.get("max_rework_rounds", 3),
            )
        if rework_round is not None and state["rework_round"] >= state.get("max_rework_rounds", 3):
            target_status = "ESCALATED_TO_A"

    state["status"] = target_status
    state["current_agent"] = STATUS_TO_AGENT.get(target_status, state.get("current_agent"))
    state["updated_at"] = now_iso()

    save_state(task_id, state)
    append_event(task_id, "advance", from_agent or "system", {
        "from_status": current_status,
        "to_status": target_status,
        "next_agent": state["current_agent"],
        "rework_round": state.get("rework_round", 0),
    })

    # 更新 context_digest.md，让 Agent 入场时读到最新状态
    _update_digest(task_id, state, current_status, target_status, from_agent)

    # 如果是 orchestrator 触发的超时升级，顺带标记（在锁内完成）
    if from_agent == "orchestrator" and target_status == "ESCALATED_TO_A":
        state["artifacts"] = state.get("artifacts", {})
        state["artifacts"]["escalated_by_orchestrator"] = now_iso()
        save_state(task_id, state)

    return {
        "ok": True,
        "from": current_status,
        "to": target_status,
        "next_agent": state["current_agent"],
        "rework_round": state.get("rework_round", 0),
        "error": None,
    }


if __name__ == "__main__":
    if len(sys.argv) < 3:
        print("usage: advance_task.py <task_id> <target_status> [--from <agent>] [--round <n>]")
        print("valid statuses:", sorted(set(VALID_TRANSITIONS.keys())))
        sys.exit(1)

    task_id = sys.argv[1]
    target = sys.argv[2]
    from_agent = None
    round_num = None

    for i, arg in enumerate(sys.argv):
        if arg == "--from" and i + 1 < len(sys.argv):
            from_agent = sys.argv[i + 1]
        if arg == "--round" and i + 1 < len(sys.argv):
            round_num = int(sys.argv[i + 1])

    result = advance(task_id, target, from_agent=from_agent, rework_round=round_num)
    print(json.dumps(result, ensure_ascii=False, indent=2))
