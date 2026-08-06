"""
mcp_mock.py — auto_v1 V1.2 工作流工具 mock

核心函数：
  get_state(task_id)              → 读取 state.json
  get_assigned_task(agent)        → 返回指定 agent 的任务包
  submit_plan(task_id, ...)       → A 写入方案，推进到用户确认
  user_approve(task_id, ...)      → 用户确认方案，推进到 B
  submit_review(task_id, ...)     → D 写回审查结果，推进状态
  submit_ux_review(task_id, ...)  → B 写回 UX 审查，推进到 C
  c_request_clarify(task_id, ...) → C 发起 B/C 澄清
  b_respond_clarify(task_id, ...) → B 回复澄清，推进到 C
  submit_for_review(task_id, ...) → C 提交给 D 审查
  append_event(task_id, event)    → 追加 events.jsonl

用法：
  python mcp_mock.py get_state TASK-20260609-001
  python mcp_mock.py get_assigned_task xiaofei
  python mcp_mock.py submit_review TASK-20260609-001 APPROVE '[]'
  python mcp_mock.py append_event TASK-20260609-001 '{"from":"D_小飞","action":"audit"}'
"""

import json
import os
import sys

from _common import (
    ROOT, QUEUE_DIR, TASKS_DIR,
    normalize_agent, resolve_task_path, resolve_rework_target,
    notify_mailbox,
    task_state_lock, load_state, save_state, now_iso,
    append_event_dict,
)


def _register_artifact(task_id, key, artifact_path):
    """把产物登记到 state.artifacts，让 MCP/调度器有稳定索引。（带锁写入）"""
    try:
        with task_state_lock(task_id):
            state = load_state(task_id)
            if not state:
                return False
            state["artifacts"] = state.get("artifacts", {})
            state["artifacts"][key] = artifact_path
            state["updated_at"] = now_iso()
            return save_state(task_id, state)
    except TimeoutError:
        return False


# ─── get_state ───────────────────────────────────────────────

def get_state(task_id):
    """读取任务当前状态。

    Args:
        task_id: 任务 ID，如 TASK-20260609-001

    Returns:
        dict: state.json 内容，不存在则返回 None
    """
    path = resolve_task_path(task_id, "state.json")
    if not path or not os.path.exists(path):
        return None
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


# ─── get_assigned_task ───────────────────────────────────────

def get_assigned_task(agent):
    """返回指定 agent 当前待处理的任务审查包。

    扫描所有 tasks/，找到 current_agent 匹配且状态为 REVIEW_READY 或 IN_REVIEW 的任务。
    返回包含任务摘要、产物路径的审查包 dict。

    Args:
        agent: agent 标识，如 "D_小飞"

    Returns:
        list[dict]: 审查包列表，无任务时为空
    """
    packets = []
    requested_agent = normalize_agent(agent)
    if not os.path.isdir(TASKS_DIR):
        return packets

    for task_id in sorted(os.listdir(TASKS_DIR)):
        task_dir = os.path.join(TASKS_DIR, task_id)
        state_path = os.path.join(task_dir, "state.json")
        if not os.path.isdir(task_dir) or not os.path.exists(state_path):
            continue
        state = get_state(task_id)
        if not state:
            continue
        if normalize_agent(state.get("current_agent")) != requested_agent:
            continue

        # 按 agent 角色匹配可处理的状态
        agent_statuses = {
            "A_阿科": ("PLANNING", "AWAITING_USER_APPROVAL", "A_FINAL_REVIEW",
                        "AWAITING_USER_ACCEPTANCE", "ESCALATED_TO_A"),
            "B_阿设": ("UX_REVIEW", "CLARIFYING"),
            "C_阿飞": ("IMPLEMENTING", "REWORK"),
            "D_小飞": ("REVIEW_READY", "IN_REVIEW"),
        }
        allowed = agent_statuses.get(requested_agent, ())
        if allowed and state.get("status") not in allowed:
            continue

        # 收集产物
        artifacts_dir = os.path.join(task_dir, "artifacts")
        artifact_files = []
        if os.path.isdir(artifacts_dir):
            artifact_files = sorted(os.listdir(artifacts_dir))

        packets.append({
            "task_id": task_id,
            "product": state.get("product", ""),
            "status": state.get("status"),
            "requested_agent": agent,
            "assigned_agent": requested_agent,
            "rework_round": state.get("rework_round", 0),
            "max_rework_rounds": state.get("max_rework_rounds", 3),
            "locked_paths": state.get("locked_paths", []),
            "artifact_index": state.get("artifacts", {}),
            "artifacts": artifact_files,
            "artifacts_dir": os.path.relpath(artifacts_dir, ROOT) if os.path.isdir(artifacts_dir) else "",
            "task_md": os.path.relpath(os.path.join(task_dir, "task.md"), ROOT),
            "context_digest": os.path.relpath(os.path.join(task_dir, "context_digest.md"), ROOT),
        })

    return packets


# ─── submit_plan (A 专用) ──────────────────────────────────

def submit_plan(task_id, plan_text, decision_note=""):
    """A 提交方案到任务 artifacts，并推进 PLANNING → AWAITING_USER_APPROVAL。"""
    from advance_task import advance

    state = get_state(task_id)
    if not state:
        return {"ok": False, "error": f"task {task_id} not found"}
    if state.get("status") != "PLANNING":
        return {"ok": False, "error": f"A can only submit plan from PLANNING, current: {state.get('status')}"}

    artifacts_dir = resolve_task_path(task_id, "artifacts")
    plan_path = resolve_task_path(task_id, "artifacts", "A_plan.md")
    if not artifacts_dir or not plan_path:
        return {"ok": False, "error": "artifact path sandbox failed"}
    os.makedirs(artifacts_dir, exist_ok=True)

    with open(plan_path, "w", encoding="utf-8") as f:
        f.write(f"# A 阿科方案 · {task_id}\n\n")
        f.write(f"- submitted_at: `{now_iso()}`\n")
        f.write("- artifact_role: `MCP_PRIMARY`\n\n")
        f.write("## Plan\n\n")
        f.write((plan_text or "No plan text provided.").strip() + "\n")
        if decision_note:
            f.write("\n## Decision Note\n\n")
            f.write(decision_note.strip() + "\n")

    result = advance(task_id, "AWAITING_USER_APPROVAL", from_agent="A_阿科")
    if not result["ok"]:
        return result
    _register_artifact(task_id, "plan", "artifacts/A_plan.md")

    append_event_dict(task_id, {
        "from_agent": "A_阿科",
        "action": "submit_plan",
        "plan_artifact": "artifacts/A_plan.md",
    })

    return {
        "ok": True,
        "task_id": task_id,
        "status": "AWAITING_USER_APPROVAL",
        "next_agent": "用户",
        "plan_artifact": "artifacts/A_plan.md",
        "message": "plan submitted, waiting user approval",
    }


# ─── submit_review ──────────────────────────────────────────

def submit_review(task_id, conclusion, issues_list, report_path=None, next_action=None):
    """写回审查结果。

    1. 写审查报告到 artifacts/
    2. 更新 state.json 的 status（APPROVE→APPROVED, REQUEST_CHANGES→REWORK）
    3. 追加 events.jsonl

    round_num 从 state.json 的 rework_round 自动推算（本轮 = rework_round + 1）。

    Args:
        task_id: 任务 ID
        conclusion: "APPROVE" 或 "REQUEST_CHANGES"
        issues_list: 问题清单 [{"file":..., "line":..., "priority":..., "risk":..., "fix":...}]
        report_path: 审查报告文件路径（相对 artifacts/），默认自动生成

    Returns:
        dict: {"ok": bool, "new_status": str, "error": str|None}
    """
    state = get_state(task_id)
    if not state:
        return {"ok": False, "error": f"task {task_id} not found"}

    # 从 state 推算本轮审查号，不信任外部入参
    rework_round = state.get("rework_round", 0)
    round_num = rework_round + 1

    task_dir = resolve_task_path(task_id)
    artifacts_dir = resolve_task_path(task_id, "artifacts")
    if not task_dir or not artifacts_dir:
        return {"ok": False, "error": "task_id escapes sandbox"}
    os.makedirs(artifacts_dir, exist_ok=True)

    # 默认报告路径
    if not report_path:
        report_path = f"artifacts/D_review_round{round_num}.md"

    next_round, rework_target = resolve_rework_target(
        state.get("rework_round", 0),
        state.get("max_rework_rounds", 3),
    )

    if conclusion == "REQUEST_CHANGES" and rework_target == "ESCALATED_TO_A":
        next_action = "escalate"
    elif next_action is None:
        next_action = "final_review" if conclusion == "APPROVE" else "fix"

    # 1. 写审查报告 — 路径沙箱校验（在锁外，独立文件）
    report_full = resolve_task_path(task_id, report_path)
    if not report_full:
        return {"ok": False, "error": "report_path escapes task directory"}

    os.makedirs(os.path.dirname(report_full), exist_ok=True)
    with open(report_full, "w", encoding="utf-8") as f:
        f.write(f"# D 小飞审查报告 · {task_id} · Round {round_num}\n\n")
        f.write(f"- conclusion: `{conclusion}`\n")
        f.write(f"- next_action: `{next_action}`\n")
        f.write(f"- reviewed_at: `{now_iso()}`\n")
        f.write("- reviewer: `D_小飞`\n\n")
        f.write("## Issues\n\n")
        if issues_list:
            for index, issue in enumerate(issues_list, start=1):
                f.write(f"{index}. `{issue.get('priority', 'P?')}` {issue.get('risk', '')}\n")
                if issue.get("file"):
                    f.write(f"   - file: `{issue.get('file')}`\n")
                if issue.get("line"):
                    f.write(f"   - line: `{issue.get('line')}`\n")
                if issue.get("fix"):
                    f.write(f"   - fix: {issue.get('fix')}\n")
        else:
            f.write("No blocking issues.\n")

    # 2. 带锁更新 state.json
    try:
        with task_state_lock(task_id):
            state = load_state(task_id)
            if not state:
                return {"ok": False, "error": f"task {task_id} lost during review"}

            if conclusion == "APPROVE":
                state["status"] = "APPROVED"
                state["current_agent"] = "A_阿科"
            else:  # REQUEST_CHANGES
                if rework_target == "ESCALATED_TO_A":
                    state["status"] = "ESCALATED_TO_A"
                    state["current_agent"] = "A_阿科"
                else:
                    state["status"] = "REWORK"
                    state["current_agent"] = "C_阿飞"
                state["rework_round"] = next_round

            state["artifacts"] = state.get("artifacts", {})
            state["artifacts"][f"review_round{round_num}"] = report_path
            state["updated_at"] = now_iso()

            if not save_state(task_id, state):
                return {"ok": False, "error": "state save failed"}
    except TimeoutError:
        return {"ok": False, "error": "获取任务锁超时"}

    # 3. 追加事件（append_event_dict 内部自带 events_lock）
    append_event_dict(task_id, {
        "from_agent": "D_小飞",
        "action": "audit",
        "result": conclusion,
        "round": round_num,
        "next_action": next_action,
        "report": report_path,
    })

    # 4. 通知下一个 agent mailbox
    next_agent = state.get("current_agent")
    new_status = state.get("status")
    if next_agent and new_status:
        notify_mailbox(task_id, next_agent, new_status, state.get("product", ""))

    return {
        "ok": True,
        "new_status": state["status"],
        "next_action": next_action,
        "round": round_num,
        "report_path": report_path,
        "error": None,
    }


def _load_json_arg(raw, default):
    if raw is None or raw == "":
        return default
    if raw.startswith("@"):
        with open(raw[1:], "r", encoding="utf-8") as f:
            return json.load(f)
    return json.loads(raw)

def user_approve(task_id, note=""):
    """用户确认方案，推进 AWAITING_USER_APPROVAL → UX_REVIEW。

    仅用户可调用；推进后任务进入 B 的 UX 审查阶段。
    """
    from advance_task import advance

    state = get_state(task_id)
    if not state:
        return {"ok": False, "error": f"task {task_id} not found"}
    if state.get("status") != "AWAITING_USER_APPROVAL":
        return {"ok": False, "error": f"user_approve only from AWAITING_USER_APPROVAL, current: {state.get('status')}"}

    result = advance(task_id, "UX_REVIEW", from_agent="用户")
    if not result["ok"]:
        return result

    append_event_dict(task_id, {"from_agent": "用户", "action": "user_approve", "note": note[:200] if note else ""})

    # 通知 B_阿设 mailbox
    state = get_state(task_id)
    if state:
        notify_mailbox(task_id, "B_阿设", "UX_REVIEW", state.get("product", ""))

    return {
        "ok": True, "task_id": task_id,
        "status": "UX_REVIEW", "next_agent": "B_阿设",
        "message": "user approved, advancing to B",
    }


# ─── submit_ux_review (B 专用) ─────────────────────────────

def submit_ux_review(task_id, ux_fix_list=None, fyi_a_list=None, note=""):
    """B 提交 UX 审查，推进 UX_REVIEW → IMPLEMENTING。

    Args:
        task_id: 任务 ID
        ux_fix_list: UX_FIX 清单 [{"issue":..., "location":..., "suggestion":...}]
        fyi_a_list: FYI_A 清单 [{"suggestion":..., "reason":...}]
        note: 审查备注

    Returns:
        dict: {"ok": bool, ...}
    """
    from advance_task import advance

    state = get_state(task_id)
    if not state:
        return {"ok": False, "error": f"task {task_id} not found"}
    if state.get("status") != "UX_REVIEW":
        return {"ok": False, "error": f"B can only submit from UX_REVIEW, current: {state.get('status')}"}

    # 写 UX 审查报告
    report_path = resolve_task_path(task_id, "artifacts", "B_ux_review.md")
    if not report_path:
        return {"ok": False, "error": "report path sandbox failed"}
    with open(report_path, "w", encoding="utf-8") as f:
        f.write(f"# B 阿设 UX 审查报告 · {task_id}\n\n")
        f.write(f"- reviewed_at: `{now_iso()}`\n")
        f.write(f"- reviewer: `B_阿设`\n")
        if note:
            f.write(f"- note: {note}\n")
        f.write("\n## UX_FIX (C 必须处理)\n\n")
        if ux_fix_list:
            for i, item in enumerate(ux_fix_list, start=1):
                f.write(f"{i}. **{item.get('issue', '?')}**\n")
                f.write(f"   - location: `{item.get('location', '?')}`\n")
                f.write(f"   - suggestion: {item.get('suggestion', '?')}\n")
        else:
            f.write("(无)\n")
        f.write("\n## FYI_A (A 最终判断)\n\n")
        if fyi_a_list:
            for i, item in enumerate(fyi_a_list, start=1):
                f.write(f"{i}. {item.get('suggestion', '?')}\n")
                f.write(f"   - reason: {item.get('reason', '?')}\n")
        else:
            f.write("(无)\n")

    # 推进到 IMPLEMENTING
    result = advance(task_id, "IMPLEMENTING", from_agent="B_阿设")
    if not result["ok"]:
        return result
    _register_artifact(task_id, "ux_review", "artifacts/B_ux_review.md")

    append_event_dict(task_id, {
        "from_agent": "B_阿设",
        "action": "submit_ux_review",
        "ux_fix_count": len(ux_fix_list or []),
        "fyi_a_count": len(fyi_a_list or []),
        "report": "artifacts/B_ux_review.md",
    })

    # 通知 C_阿飞 mailbox
    notify_mailbox(task_id, "C_阿飞", "IMPLEMENTING", state.get("product", ""))

    return {
        "ok": True,
        "task_id": task_id,
        "status": "IMPLEMENTING",
        "next_agent": "C_阿飞",
        "ux_fix_count": len(ux_fix_list or []),
        "fyi_a_count": len(fyi_a_list or []),
        "message": "UX review submitted, advancing to C",
    }


# ─── B/C 澄清通道 ─────────────────────────────────────────

def c_request_clarify(task_id, issue, reason, alternative=""):
    """C 发起澄清请求：B 的 UX_FIX 技术不可行。

    状态: IMPLEMENTING → CLARIFYING / B_阿设
    """
    from advance_task import advance

    state = get_state(task_id)
    if not state:
        return {"ok": False, "error": f"task {task_id} not found"}
    if state.get("status") != "IMPLEMENTING":
        return {"ok": False, "error": f"clarify only from IMPLEMENTING, current: {state.get('status')}"}

    # 写澄清请求 — Markdown
    path = resolve_task_path(task_id, "artifacts", "C_clarify.md")
    if not path:
        return {"ok": False, "error": "path sandbox failed"}
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(f"# C 阿飞澄清请求 · {task_id}\n\n")
        f.write(f"- from: `C_阿飞`\n")
        f.write(f"- requested_at: `{now_iso()}`\n\n")
        f.write(f"## 问题\n\n{issue}\n\n")
        f.write(f"## 技术原因\n\n{reason}\n\n")
        if alternative:
            f.write(f"## 替代方案\n\n{alternative}\n")

    result = advance(task_id, "CLARIFYING", from_agent="C_阿飞")
    if not result["ok"]:
        return result
    _register_artifact(task_id, "clarify_request", "artifacts/C_clarify.md")

    append_event_dict(task_id, {"from_agent": "C_阿飞", "action": "request_clarify", "issue": issue})

    # 通知 B_阿设 mailbox
    notify_mailbox(task_id, "B_阿设", "CLARIFYING", state.get("product", ""))

    return {"ok": True, "task_id": task_id, "status": "CLARIFYING", "next_agent": "B_阿设", "message": "clarification requested"}


def b_respond_clarify(task_id, response, note=""):
    """B 回复澄清。response: KEEP / ADJUST / WITHDRAW。

    状态: CLARIFYING → IMPLEMENTING / C_阿飞
    """
    from advance_task import advance

    state = get_state(task_id)
    if not state:
        return {"ok": False, "error": f"task {task_id} not found"}
    if state.get("status") != "CLARIFYING":
        return {"ok": False, "error": f"clarify response only from CLARIFYING, current: {state.get('status')}"}

    if response not in ("KEEP", "ADJUST", "WITHDRAW"):
        return {"ok": False, "error": f"response must be KEEP/ADJUST/WITHDRAW, got: {response}"}

    # 写澄清回复 — Markdown
    path = resolve_task_path(task_id, "artifacts", "B_clarify_response.md")
    if not path:
        return {"ok": False, "error": "path sandbox failed"}
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(f"# B 阿设澄清回复 · {task_id}\n\n")
        f.write(f"- from: `B_阿设`\n")
        f.write(f"- response: `{response}`\n")
        f.write(f"- responded_at: `{now_iso()}`\n\n")
        if note:
            f.write(f"## 备注\n\n{note}\n")

    result = advance(task_id, "IMPLEMENTING", from_agent="B_阿设")
    if not result["ok"]:
        return result
    _register_artifact(task_id, "clarify_response", "artifacts/B_clarify_response.md")

    append_event_dict(task_id, {"from_agent": "B_阿设", "action": "clarify_response", "response": response})

    # 通知 C_阿飞 mailbox
    notify_mailbox(task_id, "C_阿飞", "IMPLEMENTING", state.get("product", ""))

    return {"ok": True, "task_id": task_id, "status": "IMPLEMENTING", "next_agent": "C_阿飞", "response": response, "message": f"clarify resolved: {response}"}


# ─── submit_for_review (C 专用) ────────────────────────────

def submit_for_review(task_id, implementation_note="", test_result=""):
    """C 提交代码到审查队列。

    将状态从 IMPLEMENTING/REWORK 推进到 REVIEW_READY，并把实现说明和测试结果写入任务 artifacts。
    """
    from advance_task import advance

    state = get_state(task_id)
    if not state:
        return {"ok": False, "error": f"task {task_id} not found"}

    status = state.get("status")
    if status not in ("IMPLEMENTING", "REWORK"):
        return {"ok": False, "error": f"C cannot submit from status {status}"}

    artifacts_dir = resolve_task_path(task_id, "artifacts")
    implementation_path = resolve_task_path(task_id, "artifacts", "C_implementation.md")
    test_path = resolve_task_path(task_id, "artifacts", "C_test_result.md")
    if not artifacts_dir or not implementation_path or not test_path:
        return {"ok": False, "error": "artifact path sandbox failed"}
    os.makedirs(artifacts_dir, exist_ok=True)

    with open(implementation_path, "w", encoding="utf-8") as f:
        f.write(f"# C 阿飞实现说明 · {task_id}\n\n")
        f.write(f"- submitted_at: `{now_iso()}`\n")
        f.write("- artifact_role: `MCP_PRIMARY`\n\n")
        f.write("## Implementation\n\n")
        f.write((implementation_note or "No implementation note provided.").strip() + "\n")

    with open(test_path, "w", encoding="utf-8") as f:
        f.write(f"# C 阿飞测试结果 · {task_id}\n\n")
        f.write(f"- submitted_at: `{now_iso()}`\n")
        f.write("- artifact_role: `MCP_PRIMARY`\n\n")
        f.write("## Test Result\n\n")
        f.write((test_result or "No test result provided.").strip() + "\n")

    # 推进到 REVIEW_READY
    result = advance(task_id, "REVIEW_READY", from_agent="C_阿飞")
    if not result["ok"]:
        return result
    _register_artifact(task_id, "implementation", "artifacts/C_implementation.md")
    _register_artifact(task_id, "test_result", "artifacts/C_test_result.md")

    # 追加事件
    append_event_dict(task_id, {
        "from_agent": "C_阿飞",
        "action": "submit_for_review",
        "implementation_note": implementation_note[:200] if implementation_note else "",
        "test_result": test_result[:200] if test_result else "",
        "implementation_artifact": "artifacts/C_implementation.md",
        "test_result_artifact": "artifacts/C_test_result.md",
    })

    # 通知 D_小飞 mailbox
    notify_mailbox(task_id, "D_小飞", "REVIEW_READY", state.get("product", ""))

    return {
        "ok": True,
        "task_id": task_id,
        "status": "REVIEW_READY",
        "next_agent": "D_小飞",
        "message": "submitted for review",
    }


# ─── CLI ────────────────────────────────────────────────────

def _cli_get_state(args):
    if len(args) < 1:
        print("error: missing task_id", file=sys.stderr)
        return 1
    result = get_state(args[0])
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0


def _cli_get_assigned_task(args):
    if len(args) < 1:
        print("error: missing agent", file=sys.stderr)
        return 1
    result = get_assigned_task(args[0])
    print(json.dumps(result, ensure_ascii=False, indent=2))
    print(f"\n{len(result)} task(s) assigned to {args[0]}")
    return 0


def _cli_submit_review(args):
    if len(args) < 3:
        print("error: submit_review requires <task_id> <APPROVE|REQUEST_CHANGES> <issues_json> [report_path] [next_action]",
              file=sys.stderr)
        return 1
    task_id = args[0]
    conclusion = args[1]
    if conclusion not in ("APPROVE", "REQUEST_CHANGES"):
        print(f"error: conclusion must be APPROVE or REQUEST_CHANGES, got {conclusion}", file=sys.stderr)
        return 1
    try:
        issues = _load_json_arg(args[2], []) if len(args) > 2 else []
    except json.JSONDecodeError as e:
        print(f"error: issues_json parse failed: {e}", file=sys.stderr)
        return 1
    except OSError as e:
        print(f"error: issues_json read failed: {e}", file=sys.stderr)
        return 1
    report_path = args[3] if len(args) > 3 else None
    next_action = args[4] if len(args) > 4 else None
    result = submit_review(task_id, conclusion, issues, report_path, next_action)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0 if result.get("ok") else 1


def _cli_submit_plan(args):
    if len(args) < 2:
        print("error: submit_plan requires <task_id> <plan_text> [decision_note]",
              file=sys.stderr)
        return 1
    result = submit_plan(
        args[0],
        args[1],
        args[2] if len(args) > 2 else "",
    )
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0 if result.get("ok") else 1


def _cli_user_approve(args):
    if len(args) < 1:
        print("error: user_approve requires <task_id> [note]",
              file=sys.stderr)
        return 1
    result = user_approve(
        args[0],
        args[1] if len(args) > 1 else "",
    )
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0 if result.get("ok") else 1


def _cli_submit_ux_review(args):
    if len(args) < 1:
        print("error: submit_ux_review requires <task_id> [ux_fix_json] [fyi_a_json] [note]",
              file=sys.stderr)
        return 1
    task_id = args[0]
    try:
        ux_fix = _load_json_arg(args[1], []) if len(args) > 1 else []
        fyi_a = _load_json_arg(args[2], []) if len(args) > 2 else []
    except json.JSONDecodeError as e:
        print(f"error: review json parse failed: {e}", file=sys.stderr)
        return 1
    except OSError as e:
        print(f"error: review json read failed: {e}", file=sys.stderr)
        return 1
    note = args[3] if len(args) > 3 else ""
    result = submit_ux_review(task_id, ux_fix, fyi_a, note)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0 if result.get("ok") else 1


def _cli_c_request_clarify(args):
    if len(args) < 3:
        print("error: c_request_clarify requires <task_id> <issue> <reason> [alternative]",
              file=sys.stderr)
        return 1
    result = c_request_clarify(
        args[0],
        args[1],
        args[2],
        args[3] if len(args) > 3 else "",
    )
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0 if result.get("ok") else 1


def _cli_b_respond_clarify(args):
    if len(args) < 2:
        print("error: b_respond_clarify requires <task_id> <KEEP|ADJUST|WITHDRAW> [note]",
              file=sys.stderr)
        return 1
    result = b_respond_clarify(
        args[0],
        args[1],
        args[2] if len(args) > 2 else "",
    )
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0 if result.get("ok") else 1


def _cli_submit_for_review(args):
    if len(args) < 1:
        print("error: submit_for_review requires <task_id> [implementation_note] [test_result]",
              file=sys.stderr)
        return 1
    result = submit_for_review(
        args[0],
        args[1] if len(args) > 1 else "",
        args[2] if len(args) > 2 else "",
    )
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0 if result.get("ok") else 1


def _cli_append_event(args):
    if len(args) < 2:
        print("error: append_event requires <task_id> <event_json>", file=sys.stderr)
        return 1
    task_id = args[0]
    try:
        event = _load_json_arg(args[1], {})
    except json.JSONDecodeError as e:
        print(f"error: event_json parse failed: {e}", file=sys.stderr)
        return 1
    except OSError as e:
        print(f"error: event_json read failed: {e}", file=sys.stderr)
        return 1
    path = append_event_dict(task_id, event)
    print(f"appended to {path}")
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("usage: mcp_mock.py <cmd> [args...]")
        print("  get_state <task_id>")
        print("  get_assigned_task <agent>")
        print("  submit_plan <task_id> <plan_text> [decision_note]")
        print("  user_approve <task_id> [note]")
        print("  submit_review <task_id> <APPROVE|REQUEST_CHANGES> <issues_json> [report_path] [next_action]")
        print("  submit_ux_review <task_id> [ux_fix_json] [fyi_a_json] [note]")
        print("  c_request_clarify <task_id> <issue> <reason> [alternative]")
        print("  b_respond_clarify <task_id> <KEEP|ADJUST|WITHDRAW> [note]")
        print("  submit_for_review <task_id> [implementation_note] [test_result]")
        print("  append_event <task_id> <event_json>")
        sys.exit(0)

    cmd = sys.argv[1]
    rest = sys.argv[2:]

    handlers = {
        "get_state": _cli_get_state,
        "get_assigned_task": _cli_get_assigned_task,
        "submit_plan": _cli_submit_plan,
        "user_approve": _cli_user_approve,
        "submit_review": _cli_submit_review,
        "submit_ux_review": _cli_submit_ux_review,
        "c_request_clarify": _cli_c_request_clarify,
        "b_respond_clarify": _cli_b_respond_clarify,
        "submit_for_review": _cli_submit_for_review,
        "append_event": _cli_append_event,
    }

    handler = handlers.get(cmd)
    if handler:
        code = handler(rest)
        sys.exit(code)
    else:
        print(f"unknown command: {cmd}", file=sys.stderr)
        sys.exit(1)
