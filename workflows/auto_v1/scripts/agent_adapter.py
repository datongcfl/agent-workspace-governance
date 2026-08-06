"""
agent_adapter.py - mailbox notification adapter.

Reads mailbox/new -> creates mailbox/ready prompt -> archives dispatch.
"""

import json
import os
import signal
import sys
import time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)
from _common import TASKS_DIR, now_iso

MAILBOXES_DIR = os.path.join(os.path.dirname(TASKS_DIR), "mailboxes")

AGENT_PROMPTS = {
    "A_阿科": [
        "1. 读取你的 L1: workflows/auto_v1/agents/A_阿科/CLAUDE.md",
        "2. 读取 PRODUCT.md",
        "3. 调用 MCP get_assigned_task('ake') 领任务",
        "4. 出方案 -> 调用 MCP submit_plan(task_id, plan_text)",
        "5. 等待用户确认 (user_approve)",
    ],
    "B_阿设": [
        "1. 读取你的 L1: workflows/auto_v1/agents/B_阿设/CLAUDE.md",
        "2. 读取 artifacts/A_plan.md (方案)",
        "3. 调用 MCP get_assigned_task('ashe') 领任务",
        "4. UX 审查 -> 调用 MCP submit_ux_review(task_id, ux_fix, fyi_a)",
        "5. 输出 UX_FIX + FYI_A",
    ],
    "C_阿飞": [
        "1. 读取你的 L1: workflows/auto_v1/agents/C_阿飞/CLAUDE.md",
        "2. 读取 artifacts/A_plan.md + B_ux_review.md",
        "3. 调用 MCP get_assigned_task('afei') 领任务",
        "4. 实现 + 测试",
        "5. 调用 MCP submit_for_review(task_id)",
    ],
    "D_小飞": [
        "1. 读取你的 L1: workflows/auto_v1/agents/D_小飞/CLAUDE.md",
        "2. 读取 state.json.artifacts + C 产物",
        "3. 调用 MCP get_assigned_task('xiaofei') 领任务",
        "4. 审查 -> 调用 MCP submit_review(task_id, APPROVE|REQUEST_CHANGES, issues)",
    ],
}


def _ensure_dirs(agent):
    for sub in ("new", "ready", "done", "failed"):
        os.makedirs(os.path.join(MAILBOXES_DIR, agent, sub), exist_ok=True)


def _sanitize_status(status):
    return str(status or "unknown").replace(os.sep, "_")


def _ready_prompt_name(task_id, status):
    return f"{task_id}-{status}-prompt.md"


def _write_text(path, content):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(content)


def _clear_ready_prompts(agent, task_id, keep=None):
    ready_dir = os.path.join(MAILBOXES_DIR, agent, "ready")
    if not os.path.isdir(ready_dir):
        return
    prefix = f"{task_id}-"
    for fname in os.listdir(ready_dir):
        if not fname.endswith(".md"):
            continue
        if not fname.startswith(prefix):
            continue
        if keep and fname == keep:
            continue
        try:
            os.remove(os.path.join(ready_dir, fname))
        except OSError:
            pass


def _move_to(src, base, agent, sub, fname):
    dest_dir = os.path.join(base, agent, sub)
    os.makedirs(dest_dir, exist_ok=True)
    dest = os.path.join(dest_dir, fname)
    if os.path.exists(dest):
        os.remove(dest)
    os.replace(src, dest)


def process_once():
    results = []
    if not os.path.isdir(MAILBOXES_DIR):
        return results

    for agent_dir in sorted(os.listdir(MAILBOXES_DIR)):
        new_dir = os.path.join(MAILBOXES_DIR, agent_dir, "new")
        if not os.path.isdir(new_dir):
            continue

        for fname in sorted(os.listdir(new_dir)):
            if not fname.endswith(".json"):
                continue

            src = os.path.join(new_dir, fname)
            try:
                with open(src, "r", encoding="utf-8") as f:
                    notify = json.load(f)
            except (json.JSONDecodeError, OSError):
                _move_to(src, MAILBOXES_DIR, agent_dir, "failed", fname)
                results.append({"agent": agent_dir, "task_id": fname, "status": "failed_parse"})
                continue

            task_id = notify.get("task_id", "unknown")
            status = _sanitize_status(notify.get("status", "unknown"))
            ready_name = _ready_prompt_name(task_id, status)
            ready_dir = os.path.join(MAILBOXES_DIR, agent_dir, "ready")
            ready_path = os.path.join(ready_dir, ready_name)

            _ensure_dirs(agent_dir)

            if os.path.exists(ready_path):
                _move_to(src, MAILBOXES_DIR, agent_dir, "done", fname)
                results.append({"agent": agent_dir, "task_id": task_id, "status": "skipped_dup"})
                continue

            prompt = AGENT_PROMPTS.get(agent_dir, [
                "1. 读取你的 L1",
                "2. 调用 MCP get_assigned_task() 领任务",
                "3. 执行任务并回写结果",
            ])

            ready_content = f"# {agent_dir} 任务提示\n\n"
            ready_content += f"- task_id: `{task_id}`\n"
            ready_content += f"- status: `{notify.get('status', '?')}`\n"
            ready_content += f"- product: `{notify.get('product', '?')}`\n"
            ready_content += f"- generated: `{now_iso()}`\n\n"
            ready_content += "## 执行步骤\n\n"
            for step in prompt:
                ready_content += f"{step}\n"

            _clear_ready_prompts(agent_dir, task_id, keep=ready_name)
            _write_text(ready_path, ready_content)
            _move_to(src, MAILBOXES_DIR, agent_dir, "done", fname)
            results.append({
                "agent": agent_dir,
                "task_id": task_id,
                "status": "adapted",
                "ready": ready_path,
            })

    _cleanup_stale_ready()
    return results


def _cleanup_stale_ready(max_age_seconds=3600):
    now = time.time()
    if not os.path.isdir(MAILBOXES_DIR):
        return
    for agent_dir in os.listdir(MAILBOXES_DIR):
        ready_dir = os.path.join(MAILBOXES_DIR, agent_dir, "ready")
        if not os.path.isdir(ready_dir):
            continue
        for fname in os.listdir(ready_dir):
            fpath = os.path.join(ready_dir, fname)
            try:
                if now - os.path.getmtime(fpath) > max_age_seconds:
                    os.remove(fpath)
            except OSError:
                pass


_running = True


def _handle_signal(sig, frame):
    global _running
    _running = False


def serve(interval=15):
    if hasattr(signal, "SIGINT"):
        signal.signal(signal.SIGINT, _handle_signal)
    if hasattr(signal, "SIGTERM"):
        signal.signal(signal.SIGTERM, _handle_signal)

    print(f"[{now_iso()}] agent_adapter started (interval={interval}s)")
    while _running:
        try:
            results = process_once()
            if results:
                for r in results:
                    print(f"  {r['agent']} | {r['task_id']} | {r['status']}")
            else:
                print(f"  [{now_iso()}] no pending notifications")
        except Exception as e:
            print(f"  [{now_iso()}] error: {e}", file=sys.stderr)
        if _running:
            time.sleep(interval)
    print(f"[{now_iso()}] agent_adapter stopped")


if __name__ == "__main__":
    if "--once" in sys.argv:
        results = process_once()
        if results:
            for r in results:
                print(f"  {r['agent']} | {r['task_id']} | {r['status']}")
            print(f"\n{len(results)} notification(s) processed")
        else:
            print("no pending notifications")
    elif "--watch" in sys.argv:
        interval = 15
        for i, arg in enumerate(sys.argv):
            if arg == "--interval" and i + 1 < len(sys.argv):
                interval = int(sys.argv[i + 1])
        serve(interval=interval)
    else:
        print("usage: agent_adapter.py [--once | --watch]")
