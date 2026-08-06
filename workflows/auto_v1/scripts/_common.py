"""
_common.py — 共享常量与工具（mcp_mock / create_task / advance_task / status / hima 共用）
"""

import json
import os
import re
import time
import portalocker
from datetime import datetime, timezone, timedelta
from contextlib import contextmanager

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
QUEUE_DIR = os.path.join(ROOT, "queue")
TASKS_DIR = os.path.join(QUEUE_DIR, "tasks")
EVENTS_PATH = os.path.join(QUEUE_DIR, "events.jsonl")
MAILBOXES_DIR = os.path.join(os.path.dirname(TASKS_DIR), "mailboxes")
CST = timezone(timedelta(hours=8))

# 文件锁超时（秒）
LOCK_TIMEOUT = 10

AGENT_ALIASES = {
    "ake": "A_阿科", "ak": "A_阿科", "a": "A_阿科",
    "ashe": "B_阿设", "b": "B_阿设",
    "afei": "C_阿飞", "c": "C_阿飞",
    "xiaofei": "D_小飞", "d": "D_小飞",
}

TASK_ID_PATTERN = re.compile(r"^TASK-[A-Za-z0-9][A-Za-z0-9_.-]*$")


def normalize_agent(agent):
    """CLI/MCP agent id → workflow display name."""
    if not agent:
        return agent
    return AGENT_ALIASES.get(str(agent).strip().lower(), agent)


def resolve_task_path(task_id, *parts):
    """拼接任务目录内路径并做沙箱校验。

    Returns:
        str: 解析后的完整路径，若越界则返回 None
    """
    task_id = str(task_id or "").strip()
    if not TASK_ID_PATTERN.fullmatch(task_id):
        return None

    tasks_root = os.path.normpath(TASKS_DIR)
    task_dir = os.path.normpath(os.path.join(TASKS_DIR, task_id))
    if not task_dir.startswith(tasks_root + os.sep):
        return None

    full = os.path.normpath(os.path.join(task_dir, *parts))
    if not full.startswith(task_dir + os.sep) and full != task_dir:
        return None
    return full


def resolve_rework_target(current_round, max_rounds):
    """返回本次 REQUEST_CHANGES 后的轮次和目标状态。"""
    new_round = int(current_round or 0) + 1
    max_rounds = int(max_rounds or 3)
    target_status = "ESCALATED_TO_A" if new_round >= max_rounds else "REWORK"
    return new_round, target_status


def now_iso():
    """当前北京时间 ISO 字符串。"""
    return datetime.now(CST).isoformat(timespec="seconds")


# ─── 共享 I/O ────────────────────────────────────────────────


def load_state(task_id):
    """读取任务 state.json，经沙箱校验。"""
    path = resolve_task_path(task_id, "state.json")
    if not path or not os.path.exists(path):
        return None
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def save_state(task_id, state):
    """写入任务 state.json（原子写入，防止读进程读到损坏文件）。"""
    path = resolve_task_path(task_id, "state.json")
    if not path:
        return False
    os.makedirs(os.path.dirname(path), exist_ok=True)
    # 原子写入：写到临时文件，然后 os.replace
    tmp_path = path + ".tmp"
    try:
        with open(tmp_path, "w", encoding="utf-8") as f:
            json.dump(state, f, ensure_ascii=False, indent=2)
            f.flush()
            os.fsync(f.fileno())  # 确保写入磁盘
        os.replace(tmp_path, path)
        return True
    except OSError:
        if os.path.exists(tmp_path):
            try:
                os.remove(tmp_path)
            except OSError:
                pass
        return False


def append_event(task_id, action, from_agent, extra=None):
    """追加事件到 events.jsonl（已加锁，并发安全）。"""
    record = {
        "timestamp": now_iso(),
        "task_id": task_id,
        "schema": "fuchang.workflow.event.v1",
        "from_agent": from_agent,
        "action": action,
        **(extra or {}),
    }
    _append_event_record(record)


def append_event_dict(task_id, event_dict):
    """从 dict 格式追加事件到 events.jsonl（已加锁，并发安全）。

    Args:
        task_id: 任务 ID
        event_dict: 事件内容 dict（不含 timestamp/schema/task_id，自动添加）

    Returns:
        str: 写入的文件路径
    """
    record = {
        "timestamp": now_iso(),
        "task_id": task_id,
        "schema": "fuchang.workflow.event.v1",
        **event_dict,
    }
    return _append_event_record(record)


# 事件日志归档配置
EVENTS_MAX_BYTES = 1 * 1024 * 1024  # 1 MB 触发归档
EVENTS_MAX_ARCHIVES = 10  # 最多保留归档文件数


def _append_event_record(record):
    """底层写入：加锁 + 原子追加一行 JSONL + 自动归档。"""
    os.makedirs(os.path.dirname(EVENTS_PATH), exist_ok=True)
    with events_lock():
        # 检查是否需要归档
        if os.path.exists(EVENTS_PATH):
            size = os.path.getsize(EVENTS_PATH)
            if size >= EVENTS_MAX_BYTES:
                _rotate_events_locked()
        with open(EVENTS_PATH, "a", encoding="utf-8") as f:
            f.write(json.dumps(record, ensure_ascii=False) + "\n")
    return EVENTS_PATH


def _rotate_events_locked():
    """归档当前 events.jsonl（必须在 events_lock 内调用）。

    重命名为带时间戳的归档文件，并清理过期归档。
    """
    ts = now_iso().replace(":", "-")
    archive_path = f"{EVENTS_PATH}.{ts}"
    try:
        os.rename(EVENTS_PATH, archive_path)
    except OSError:
        # 归档失败则继续写当前文件，不阻塞
        return

    # 清理过期归档
    pattern_prefix = os.path.basename(EVENTS_PATH) + "."
    queue_dir = os.path.dirname(EVENTS_PATH)
    try:
        archives = sorted(
            [f for f in os.listdir(queue_dir) if f.startswith(pattern_prefix)],
        )
        while len(archives) > EVENTS_MAX_ARCHIVES:
            oldest = archives.pop(0)
            try:
                os.remove(os.path.join(queue_dir, oldest))
            except OSError:
                pass
    except OSError:
        pass


def is_active_status(status):
    """非终态 = 活跃任务。"""
    return status not in ("CLOSED", "DEPRECATED")


# ─── 文件锁机制 ───────────────────────────────────────────────

def _lock_path(task_id=None, global_name=None):
    """返回锁文件路径。task_id 锁或全局锁。"""
    if task_id:
        p = resolve_task_path(task_id, ".state.lock")
        if p:
            return p
        return None
    elif global_name:
        return os.path.join(QUEUE_DIR, f".{global_name}.lock")
    return None


@contextmanager
def task_state_lock(task_id, timeout=LOCK_TIMEOUT):
    """任务状态锁（排他锁），覆盖 state.json 的读写。

    用法:
        with task_state_lock(task_id):
            state = load_state(task_id)
            state["status"] = "NEW"
            save_state(task_id, state)
    """
    lock_file = None
    lock_path = _lock_path(task_id=task_id)
    if not lock_path:
        yield
        return
    try:
        os.makedirs(os.path.dirname(lock_path), exist_ok=True)
        lock_file = open(lock_path, "w", encoding="utf-8")
        portalocker.lock(lock_file, portalocker.LOCK_EX)
        yield
    except portalocker.AlreadyLocked as e:
        raise TimeoutError(f"获取任务锁超时: {task_id} ({e})")
    except OSError as e:
        raise TimeoutError(f"获取任务锁失败: {task_id} ({e})")
    finally:
        if lock_file:
            try:
                portalocker.unlock(lock_file)
                lock_file.close()
                # 清理锁文件（可选，不存在也不影响）
                if os.path.exists(lock_path):
                    os.remove(lock_path)
            except OSError:
                pass


@contextmanager
def events_lock(timeout=LOCK_TIMEOUT):
    """events.jsonl 全局锁（排他锁）。"""
    lock_path = _lock_path(global_name="events")
    lock_file = None
    try:
        os.makedirs(os.path.dirname(lock_path), exist_ok=True)
        lock_file = open(lock_path, "w", encoding="utf-8")
        portalocker.lock(lock_file, portalocker.LOCK_EX)
        yield
    except portalocker.AlreadyLocked as e:
        raise TimeoutError(f"获取 events 锁超时 ({e})")
    except OSError as e:
        raise TimeoutError(f"获取 events 锁失败 ({e})")
    finally:
        if lock_file:
            try:
                portalocker.unlock(lock_file)
                lock_file.close()
                if os.path.exists(lock_path):
                    os.remove(lock_path)
            except OSError:
                pass


# ─── Mailbox 通知 ─────────────────────────────────────────────

def notify_mailbox(task_id, next_agent, status, product=""):
    """写 dispatch 文件到下一个 agent 的 mailbox/new/，触发 agent_adapter 通知。

    必须在 state 已更新后调用，确保 agent 读到最新状态。

    Args:
        task_id: 任务 ID
        next_agent: 下一个处理的 agent 名称（如 A_阿科、B_阿设）
        status: 推进后的新状态
        product: 产品/功能名称（可选，用于 prompt 上下文）
    """
    if not next_agent:
        return
    new_dir = os.path.join(MAILBOXES_DIR, next_agent, "new")
    os.makedirs(new_dir, exist_ok=True)
    dispatch_path = os.path.join(new_dir, f"{task_id}-{status}.json")
    dispatch = {
        "task_id": task_id,
        "status": status,
        "product": product,
        "notified_at": now_iso(),
        "schema": "fuchang.workflow.dispatch.v1",
    }
    with open(dispatch_path, "w", encoding="utf-8") as f:
        json.dump(dispatch, f, ensure_ascii=False, indent=2)
