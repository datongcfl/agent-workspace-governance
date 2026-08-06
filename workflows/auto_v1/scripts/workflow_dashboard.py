"""
workflow_dashboard.py - visible auto_v1 workflow dashboard.

This is a read-only monitor. It does not advance tasks or mutate workflow state.
"""

import json
import os
import atexit
import ctypes
import subprocess
import sys
from datetime import datetime, timezone, timedelta
from tkinter import BOTH, LEFT, RIGHT, X, Y, Tk, StringVar
from tkinter import ttk

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(SCRIPT_DIR)
QUEUE_DIR = os.path.join(ROOT, "queue")
TASKS_DIR = os.path.join(QUEUE_DIR, "tasks")
MAILBOXES_DIR = os.path.join(QUEUE_DIR, "mailboxes")

DASHBOARD_TITLE = "auto_v1 workflow dashboard"
CST = timezone(timedelta(hours=8))
REFRESH_SECONDS = 30
LOCK_PATH = os.path.join(ROOT, "workflow_dashboard.lock")
MUTEX_HANDLE = None
ERROR_ALREADY_EXISTS = 183

AGENTS = [
    ("A_阿科", "方案 / 调度 / 终审 / 用户确认"),
    ("B_阿设", "UX / 交互审查 / 澄清"),
    ("C_阿飞", "实现 / 改代码 / 测试"),
    ("D_小飞", "复核 / 质检 / 验收建议"),
]

STATUS_AGENT = {
    "PLANNING": "A_阿科",
    "AWAITING_USER_APPROVAL": "A_阿科",
    "UX_REVIEW": "B_阿设",
    "CLARIFYING": "B_阿设",
    "IMPLEMENTING": "C_阿飞",
    "REWORK": "C_阿飞",
    "REVIEW_READY": "D_小飞",
    "IN_REVIEW": "D_小飞",
    "APPROVED": "A_阿科",
    "A_FINAL_REVIEW": "A_阿科",
    "AWAITING_USER_ACCEPTANCE": "A_阿科",
    "ESCALATED_TO_A": "A_阿科",
}

STATUS_NEXT = {
    "PLANNING": "A -> user",
    "AWAITING_USER_APPROVAL": "user -> B",
    "UX_REVIEW": "B -> C",
    "CLARIFYING": "B -> C",
    "IMPLEMENTING": "C -> D",
    "REWORK": "C -> D",
    "REVIEW_READY": "D review",
    "IN_REVIEW": "D -> A",
    "APPROVED": "A final",
    "A_FINAL_REVIEW": "A -> user",
    "AWAITING_USER_ACCEPTANCE": "user close",
    "ESCALATED_TO_A": "A decision",
}

STATUS_BUDGET_MINUTES = {
    "PLANNING": 60,
    "UX_REVIEW": 30,
    "CLARIFYING": 30,
    "IMPLEMENTING": 120,
    "REVIEW_READY": 45,
    "IN_REVIEW": 60,
    "REWORK": 60,
    "A_FINAL_REVIEW": 60,
}

RUNTIME_PATTERNS = {
    "orchestrator": "orchestrator_daemon.py --interval",
    "adapter": "agent_adapter.py --watch --interval",
    "B_阿设": "agent_poll.py ashe --launch --watch",
    "C_阿飞": "agent_poll.py afei --launch --watch",
    "D_小飞": "agent_poll.py xiaofei --launch --watch",
}


def focus_existing_dashboard():
    if os.name != "nt":
        return
    command = r"""
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class Win32 {
  [DllImport("user32.dll", SetLastError=true)] public static extern IntPtr FindWindow(string lpClassName, string lpWindowName);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
}
"@
$h = [Win32]::FindWindow($null, "auto_v1 workflow dashboard")
if ($h -ne [IntPtr]::Zero) {
  [Win32]::ShowWindow($h, 9) | Out-Null
  [Win32]::SetForegroundWindow($h) | Out-Null
}
"""
    try:
        subprocess.run(
            ["powershell.exe", "-NoProfile", "-Command", command],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
    except Exception:
        return


def process_exists(pid):
    if not pid:
        return False
    try:
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-Command", f"Get-Process -Id {int(pid)} -ErrorAction SilentlyContinue"],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
    except Exception:
        return False
    return bool(result.stdout.strip())


def acquire_single_instance():
    global MUTEX_HANDLE
    if os.name == "nt":
        MUTEX_HANDLE = ctypes.windll.kernel32.CreateMutexW(
            None,
            False,
            "Local\\FuchangAutoV1WorkflowDashboard",
        )
        if ctypes.windll.kernel32.GetLastError() == ERROR_ALREADY_EXISTS:
            focus_existing_dashboard()
            return False

    try:
        if os.path.exists(LOCK_PATH):
            with open(LOCK_PATH, "r", encoding="utf-8") as handle:
                existing_pid = handle.read().strip()
            if process_exists(existing_pid):
                focus_existing_dashboard()
                return False
            os.remove(LOCK_PATH)

        fd = os.open(LOCK_PATH, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(str(os.getpid()))

        def cleanup():
            try:
                with open(LOCK_PATH, "r", encoding="utf-8") as handle:
                    if handle.read().strip() == str(os.getpid()):
                        os.remove(LOCK_PATH)
            except OSError:
                pass

        atexit.register(cleanup)
        return True
    except OSError:
        focus_existing_dashboard()
        return False


def now():
    return datetime.now(CST)


def parse_time(value):
    if not value:
        return None
    try:
        parsed = datetime.fromisoformat(value)
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=CST)
        return parsed
    except (TypeError, ValueError):
        return None


def minutes_since(value):
    parsed = parse_time(value)
    if not parsed:
        return 0.0
    return max(0.0, (now() - parsed).total_seconds() / 60.0)


def format_minutes(value):
    value = float(value or 0)
    if value < 1:
        return "<1m"
    if value < 120:
        return f"{value:.0f}m"
    return f"{value / 60:.1f}h"


def agent_for_state(state):
    status = state.get("status", "")
    return STATUS_AGENT.get(status, display_agent(state.get("current_agent", "?")))


def display_agent(raw):
    text = str(raw or "?")
    if text.startswith("A_"):
        return "A_阿科"
    if text.startswith("B_"):
        return "B_阿设"
    if text.startswith("C_"):
        return "C_阿飞"
    if text.startswith("D_"):
        return "D_小飞"
    return text


def token_summary(task_dir, state):
    artifacts = state.get("artifacts", {}) or {}
    exact = artifacts.get("token_usage") or artifacts.get("tokens")
    if exact:
        return f"exact {exact}"

    chars = 0
    for name in ("task.md", "context_digest.md"):
        path = os.path.join(task_dir, name)
        if os.path.exists(path):
            try:
                with open(path, "r", encoding="utf-8") as handle:
                    chars += len(handle.read())
            except OSError:
                pass

    artifacts_dir = os.path.join(task_dir, "artifacts")
    if os.path.isdir(artifacts_dir):
        for name in os.listdir(artifacts_dir):
            if not name.lower().endswith((".md", ".txt", ".json")):
                continue
            path = os.path.join(artifacts_dir, name)
            try:
                with open(path, "r", encoding="utf-8") as handle:
                    chars += len(handle.read())
            except OSError:
                pass

    if chars:
        return f"est prompt {max(1, chars // 4)}"
    return "unknown"


def progress_for(status, elapsed_minutes):
    budget = STATUS_BUDGET_MINUTES.get(status)
    if not budget:
        return 0, "unknown"
    percent = min(100, int((elapsed_minutes / budget) * 100))
    remaining = budget - elapsed_minutes
    if remaining >= 0:
        return percent, f"est {format_minutes(remaining)} left"
    return 100, f"overdue {format_minutes(abs(remaining))}"


def load_tasks():
    rows = []
    if not os.path.isdir(TASKS_DIR):
        return rows

    for task_id in sorted(os.listdir(TASKS_DIR)):
        task_dir = os.path.join(TASKS_DIR, task_id)
        state_path = os.path.join(task_dir, "state.json")
        if not os.path.exists(state_path):
            continue
        try:
            with open(state_path, "r", encoding="utf-8") as handle:
                state = json.load(handle)
        except (OSError, json.JSONDecodeError):
            continue

        status = state.get("status", "?")
        created_elapsed = minutes_since(state.get("created_at", ""))
        stage_elapsed = minutes_since(state.get("updated_at", ""))
        progress, eta = progress_for(status, stage_elapsed)
        rows.append({
            "task_id": state.get("task_id", task_id),
            "status": status,
            "agent": agent_for_state(state),
            "next": STATUS_NEXT.get(status, "?"),
            "total": format_minutes(created_elapsed),
            "stage": format_minutes(stage_elapsed),
            "progress": progress,
            "eta": eta,
            "tokens": token_summary(task_dir, state),
            "updated": state.get("updated_at", ""),
            "last_dispatch": (state.get("artifacts", {}) or {}).get("last_dispatch_at", ""),
        })

    rows.sort(key=lambda item: item.get("updated", ""), reverse=True)
    return rows


def mailbox_counts():
    counts = {}
    for agent, _role in AGENTS:
        counts[agent] = {"new": 0, "ready": 0, "done": 0, "failed": 0}
        agent_dir = os.path.join(MAILBOXES_DIR, agent)
        for box in counts[agent]:
            path = os.path.join(agent_dir, box)
            if os.path.isdir(path):
                try:
                    counts[agent][box] = len([
                        name for name in os.listdir(path)
                        if os.path.isfile(os.path.join(path, name))
                    ])
                except OSError:
                    counts[agent][box] = 0
    return counts


def running_process_counts():
    command = "Get-CimInstance Win32_Process | Select-Object Name,CommandLine"
    try:
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-Command", command],
            capture_output=True,
            text=True,
            timeout=8,
            check=False,
        )
    except Exception:
        return {key: "unknown" for key in RUNTIME_PATTERNS}

    text = result.stdout or ""
    return {
        key: "online" if pattern in text else "offline"
        for key, pattern in RUNTIME_PATTERNS.items()
    }


class Dashboard:
    def __init__(self):
        self.root = Tk()
        self.root.title(DASHBOARD_TITLE)
        self.root.geometry("1120x720")
        self.root.minsize(980, 620)
        self.status_var = StringVar(value="Loading...")
        self.progress_var = StringVar(value="")

        style = ttk.Style()
        try:
            style.theme_use("clam")
        except Exception:
            pass
        style.configure("Header.TLabel", font=("Microsoft YaHei UI", 12, "bold"))
        style.configure("Big.TLabel", font=("Microsoft YaHei UI", 11, "bold"))

        self._build()
        self.refresh()

    def _build(self):
        outer = ttk.Frame(self.root, padding=12)
        outer.pack(fill=BOTH, expand=True)

        top = ttk.Frame(outer)
        top.pack(fill=X)
        ttk.Label(top, text="auto_v1 workflow dashboard", style="Header.TLabel").pack(side=LEFT)
        ttk.Label(top, textvariable=self.status_var).pack(side=RIGHT)

        current = ttk.LabelFrame(outer, text="Current task", padding=10)
        current.pack(fill=X, pady=(10, 8))
        self.current_labels = {}
        for idx, key in enumerate(("task_id", "status", "agent", "next", "total", "stage", "eta", "tokens")):
            ttk.Label(current, text=key).grid(row=0, column=idx, sticky="w", padx=(0, 14))
            label = ttk.Label(current, text="-", style="Big.TLabel")
            label.grid(row=1, column=idx, sticky="w", padx=(0, 14))
            self.current_labels[key] = label
        self.progress = ttk.Progressbar(current, maximum=100, mode="determinate")
        self.progress.grid(row=2, column=0, columnspan=8, sticky="ew", pady=(10, 0))
        current.columnconfigure(7, weight=1)
        ttk.Label(current, textvariable=self.progress_var).grid(row=3, column=0, columnspan=8, sticky="w")

        body = ttk.Frame(outer)
        body.pack(fill=BOTH, expand=True)

        left = ttk.Frame(body)
        left.pack(side=LEFT, fill=BOTH, expand=True, padx=(0, 8))
        ttk.Label(left, text="Recent tasks", style="Header.TLabel").pack(anchor="w")
        self.tasks = ttk.Treeview(
            left,
            columns=("status", "agent", "next", "stage", "eta", "tokens"),
            show="headings",
            height=12,
        )
        for col, width in (
            ("status", 120),
            ("agent", 90),
            ("next", 100),
            ("stage", 80),
            ("eta", 110),
            ("tokens", 130),
        ):
            self.tasks.heading(col, text=col)
            self.tasks.column(col, width=width, anchor="w")
        self.tasks.pack(fill=BOTH, expand=True, pady=(4, 0))

        right = ttk.Frame(body)
        right.pack(side=RIGHT, fill=Y)
        ttk.Label(right, text="Agents", style="Header.TLabel").pack(anchor="w")
        self.agents = ttk.Treeview(
            right,
            columns=("role", "runtime", "new", "ready", "done", "failed"),
            show="tree headings",
            height=7,
        )
        self.agents.heading("#0", text="agent")
        self.agents.column("#0", width=80, anchor="w")
        for col, width in (
            ("role", 210),
            ("runtime", 70),
            ("new", 42),
            ("ready", 48),
            ("done", 48),
            ("failed", 48),
        ):
            self.agents.heading(col, text=col)
            self.agents.column(col, width=width, anchor="w")
        self.agents.pack(fill=X, pady=(4, 12))

        ttk.Label(right, text="Runtime", style="Header.TLabel").pack(anchor="w")
        self.runtime = ttk.Treeview(right, columns=("status",), show="tree headings", height=5)
        self.runtime.heading("#0", text="process")
        self.runtime.heading("status", text="status")
        self.runtime.column("#0", width=140, anchor="w")
        self.runtime.column("status", width=80, anchor="w")
        self.runtime.pack(fill=X, pady=(4, 0))

        foot = ttk.Label(
            outer,
            text="ETA and tokens are exact only when runtime data is available; otherwise values are labeled estimated or unknown.",
        )
        foot.pack(fill=X, pady=(8, 0))

    def refresh(self):
        tasks = load_tasks()
        boxes = mailbox_counts()
        runtimes = running_process_counts()
        self._render_tasks(tasks)
        self._render_agents(boxes, runtimes)
        self._render_runtime(runtimes)
        self.status_var.set(f"Updated {now().strftime('%Y-%m-%d %H:%M:%S')} | refresh {REFRESH_SECONDS}s")
        self.root.after(REFRESH_SECONDS * 1000, self.refresh)

    def _render_tasks(self, rows):
        for child in self.tasks.get_children():
            self.tasks.delete(child)

        current = rows[0] if rows else None
        if current:
            for key, label in self.current_labels.items():
                label.configure(text=str(current.get(key, "-")))
            self.progress.configure(value=current.get("progress", 0))
            self.progress_var.set(f"Current stage progress: {current.get('progress', 0)}% | {current.get('eta', 'unknown')}")
        else:
            for label in self.current_labels.values():
                label.configure(text="-")
            self.progress.configure(value=0)
            self.progress_var.set("No active task")

        for item in rows[:15]:
            self.tasks.insert(
                "",
                "end",
                text=item["task_id"],
                values=(item["status"], item["agent"], item["next"], item["stage"], item["eta"], item["tokens"]),
            )

    def _render_agents(self, boxes, runtimes):
        for child in self.agents.get_children():
            self.agents.delete(child)
        for agent, role in AGENTS:
            counts = boxes.get(agent, {})
            self.agents.insert(
                "",
                "end",
                text=agent,
                values=(
                    role,
                    runtimes.get(agent, "n/a"),
                    counts.get("new", 0),
                    counts.get("ready", 0),
                    counts.get("done", 0),
                    counts.get("failed", 0),
                ),
            )

    def _render_runtime(self, runtimes):
        for child in self.runtime.get_children():
            self.runtime.delete(child)
        for key in ("orchestrator", "adapter", "B_阿设", "C_阿飞", "D_小飞"):
            self.runtime.insert("", "end", text=key, values=(runtimes.get(key, "unknown"),))

    def run(self):
        self.root.mainloop()


if __name__ == "__main__":
    if not acquire_single_instance():
        sys.exit(0)
    Dashboard().run()
