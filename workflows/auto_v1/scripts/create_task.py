"""
create_task.py — 创建新任务

用法:
  python create_task.py <task_id> <product> [--title "..."]
"""

import json
import os
import sys

from _common import TASKS_DIR, resolve_task_path, append_event, now_iso


def create_task(task_id, product, title="", description="", locked_paths=None):
    """创建任务目录、state.json、task.md、context_digest.md。

    使用 resolve_task_path 沙箱校验，禁止路径越界。
    """
    task_dir = resolve_task_path(task_id)
    if not task_dir:
        return {"ok": False, "error": "task_id escapes sandbox"}
    if os.path.exists(task_dir):
        return {"ok": False, "task_dir": task_dir, "error": "task already exists"}

    os.makedirs(task_dir, exist_ok=True)

    # 子路径全部走沙箱
    art_dir = resolve_task_path(task_id, "artifacts")
    if not art_dir:
        return {"ok": False, "error": "artifacts path escapes sandbox"}
    os.makedirs(art_dir, exist_ok=True)

    # state.json — 沙箱路径
    state_path = resolve_task_path(task_id, "state.json")
    if not state_path:
        return {"ok": False, "error": "state.json path escapes sandbox"}

    state = {
        "schema": "fuchang.workflow.task.v1",
        "task_id": task_id,
        "product": product,
        "title": title,
        "status": "CREATED",
        "current_agent": "A_阿科",
        "rework_round": 0,
        "max_rework_rounds": 3,
        "requires_user": False,
        "locked_paths": locked_paths or [],
        "artifacts": {},
        "created_at": now_iso(),
        "updated_at": now_iso(),
    }
    with open(state_path, "w", encoding="utf-8") as f:
        json.dump(state, f, ensure_ascii=False, indent=2)

    # task.md — 沙箱路径
    tm_path = resolve_task_path(task_id, "task.md")
    if not tm_path:
        return {"ok": False, "error": "task.md path escapes sandbox"}
    with open(tm_path, "w", encoding="utf-8") as f:
        f.write(f"# {task_id}\n\n{description}\n")

    # context_digest.md — 沙箱路径
    cd_path = resolve_task_path(task_id, "context_digest.md")
    if not cd_path:
        return {"ok": False, "error": "context_digest.md path escapes sandbox"}
    with open(cd_path, "w", encoding="utf-8") as f:
        f.write(f"## 任务目标\n{title}\n\n## 当前状态\nCREATED\n\n## 范围\n{product}\n")

    append_event(task_id, "create", "A_阿科", {"product": product, "title": title})

    # auto-advance CREATED → PLANNING
    from advance_task import advance
    advance(task_id, "PLANNING", from_agent="A_阿科")

    return {"ok": True, "task_dir": task_dir, "status": "PLANNING", "next_agent": "A_阿科", "error": None}


if __name__ == "__main__":
    if len(sys.argv) < 3:
        print("usage: create_task.py <task_id> <product> [--title ...]")
        sys.exit(1)

    task_id = sys.argv[1]
    product = sys.argv[2]
    title = ""
    for i, arg in enumerate(sys.argv):
        if arg == "--title" and i + 1 < len(sys.argv):
            title = sys.argv[i + 1]
    result = create_task(task_id, product, title=title)
    print(json.dumps(result, ensure_ascii=False, indent=2))
