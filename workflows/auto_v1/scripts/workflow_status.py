"""
workflow_status.py — 任务状态查询

用法:
  python workflow_status.py show <task_id>        # 单个任务详情
  python workflow_status.py agent <agent>          # 该 agent 当前任务
  python workflow_status.py list                   # 所有非 CLOSED/废弃任务
  python workflow_status.py list --all             # 全部任务（含 CLOSED/废弃）
"""

import json
import os
import sys

from _common import TASKS_DIR, normalize_agent, load_state, is_active_status


def show(task_id):
    state = load_state(task_id)
    if not state:
        return {"task_id": task_id, "error": "not found"}
    task_dir = os.path.join(TASKS_DIR, task_id)
    deprecated = os.path.exists(os.path.join(task_dir, "DEPRECATED.md"))
    return {"task_id": task_id, "state": state, "deprecated": deprecated}


def agent_tasks(agent):
    requested = normalize_agent(agent)
    results = []
    if not os.path.isdir(TASKS_DIR):
        return results
    for task_id in sorted(os.listdir(TASKS_DIR)):
        state = load_state(task_id)
        if not state:
            continue
        if normalize_agent(state.get("current_agent")) != requested:
            continue
        if not is_active_status(state.get("status")):
            continue
        results.append({"task_id": task_id, "status": state["status"], "product": state.get("product", "")})
    return results


def list_tasks(include_closed=False):
    results = []
    if not os.path.isdir(TASKS_DIR):
        return results
    for task_id in sorted(os.listdir(TASKS_DIR)):
        state = load_state(task_id)
        if not state:
            continue
        if not include_closed and not is_active_status(state.get("status")):
            continue
        task_dir = os.path.join(TASKS_DIR, task_id)
        deprecated = os.path.exists(os.path.join(task_dir, "DEPRECATED.md"))
        results.append({
            "task_id": task_id,
            "status": state["status"],
            "product": state.get("product", ""),
            "current_agent": state.get("current_agent", ""),
            "rework_round": state.get("rework_round", 0),
            "deprecated": deprecated,
            "title": state.get("title", ""),
        })
    return results


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("usage: workflow_status.py <show|agent|list> [args...]")
        sys.exit(1)

    cmd = sys.argv[1]

    if cmd == "show":
        result = show(sys.argv[2])
        print(json.dumps(result, ensure_ascii=False, indent=2))

    elif cmd == "agent":
        result = agent_tasks(sys.argv[2])
        print(json.dumps(result, ensure_ascii=False, indent=2))
        print(f"\n{len(result)} active task(s) for {sys.argv[2]}")

    elif cmd == "list":
        include_closed = "--all" in sys.argv
        result = list_tasks(include_closed=include_closed)
        for r in result:
            dflag = " [DEPRECATED]" if r.get("deprecated") else ""
            print(f"  {r['task_id']} | {r['status']:20s} | {r['current_agent']} | {r['product']}{dflag}")
        print(f"\n{len(result)} task(s)")
