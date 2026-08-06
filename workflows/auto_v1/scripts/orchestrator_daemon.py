"""
orchestrator_daemon.py - workflow task orchestrator.

Scans active tasks, emits mailbox notifications, and escalates timed-out work.
"""

import json
import os
import signal
import subprocess
import sys
import time
from datetime import datetime

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)

from _common import (
    TASKS_DIR,
    append_event,
    is_active_status,
    load_state,
    notify_mailbox,
    resolve_task_path,
    save_state,
    now_iso,
)

POLL_INTERVAL = 15
TIMEOUT_MINUTES = {
    "PLANNING": 60,
    "UX_REVIEW": 30,
    "IMPLEMENTING": 120,
    "CLARIFYING": 30,
    "REVIEW_READY": 45,
    "IN_REVIEW": 60,
    "REWORK": 60,
    "AWAITING_USER_APPROVAL": 1440,
    "AWAITING_USER_ACCEPTANCE": 10080,
    "A_FINAL_REVIEW": 60,
    "ROLLBACK_REQUESTED": 120,
    "ROLLED_BACK": 0,
}

STATUS_NOTICE = {
    "PLANNING": ("A_阿科", "A 出方案"),
    "AWAITING_USER_APPROVAL": ("用户", "等待用户确认方案"),
    "UX_REVIEW": ("B_阿设", "B 审查 UX / 交互"),
    "CLARIFYING": ("B_阿设", "B 回复澄清"),
    "IMPLEMENTING": ("C_阿飞", "C 实现 + 测试"),
    "REVIEW_READY": ("D_小飞", "D 领任务审查"),
    "IN_REVIEW": ("D_小飞", "D 审查中"),
    "APPROVED": ("A_阿科", "A 最终复核"),
    "A_FINAL_REVIEW": ("A_阿科", "A 复核"),
    "AWAITING_USER_ACCEPTANCE": ("用户", "等待用户验收"),
    "ESCALATED_TO_A": ("A_阿科", "A 决策：重做方案或关单"),
    "ROLLBACK_REQUESTED": ("A_阿科", "A 决策：热修或回滚"),
}

ESCALATABLE = {
    key
    for key in TIMEOUT_MINUTES
    if key not in (
        "AWAITING_USER_APPROVAL",
        "AWAITING_USER_ACCEPTANCE",
        "ESCALATED_TO_A",
        "CLOSED",
        "ROLLED_BACK",
    )
}


def _parse_iso(ts):
    try:
        return datetime.fromisoformat(ts)
    except (ValueError, TypeError):
        return None


def _minutes_since(iso_ts):
    dt = _parse_iso(iso_ts)
    if not dt:
        return 0
    return (datetime.now(CST) - dt).total_seconds() / 60.0


def _rework_notice(rework_round):
    return f"C 修复第 {rework_round} 轮，完成后 submit_for_review"


def _mailbox_dir(agent):
    return os.path.join(os.path.dirname(TASKS_DIR), "mailboxes", agent)


def _dispatch_fingerprint(dispatch):
    return "|".join([
        dispatch["task_id"],
        dispatch["status"],
        dispatch["next_agent"],
        str(dispatch.get("rework_round", 0)),
        "user" if dispatch.get("requires_user") else "agent",
    ])


def _last_dispatch_fingerprint(task_id):
    state = load_state(task_id)
    if not state:
        return None
    return state.get("artifacts", {}).get("last_dispatch_fingerprint")


def _remember_dispatch(dispatch):
    state = load_state(dispatch["task_id"])
    if not state:
        return
    state["artifacts"] = state.get("artifacts", {})
    state["artifacts"]["last_dispatch_fingerprint"] = dispatch["dispatch_fingerprint"]
    state["artifacts"]["last_dispatch_agent"] = dispatch["next_agent"]
    state["artifacts"]["last_dispatch_at"] = now_iso()
    save_state(dispatch["task_id"], state)


def _already_notified(agent, task_id, status):
    new_file = os.path.join(_mailbox_dir(agent), "new", f"{task_id}-dispatch.json")
    if os.path.exists(new_file):
        return True

    ready_name = f"{task_id}-{str(status).replace(os.sep, '_')}-prompt.md"
    ready_file = os.path.join(_mailbox_dir(agent), "ready", ready_name)
    return os.path.exists(ready_file)


def _monitor_script_path():
    return os.path.join(SCRIPT_DIR, "watch_auto_v1_status.ps1")


def _monitor_is_running():
    script = _monitor_script_path()
    command = (
        "$target = [Environment]::GetEnvironmentVariable('AUTO_V1_MONITOR_SCRIPT'); "
        "Get-CimInstance Win32_Process | "
        "Where-Object { "
        "($_.Name -match '^(powershell|pwsh)(\\.exe)?$') -and "
        "($_.CommandLine -like \"*$target*\") "
        "} | Select-Object -First 1 -ExpandProperty ProcessId"
    )
    env = os.environ.copy()
    env["AUTO_V1_MONITOR_SCRIPT"] = script
    try:
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-Command", command],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
            env=env,
        )
    except Exception:
        return False
    return bool(result.stdout.strip())


def _open_monitor():
    if os.name != "nt":
        return
    if os.environ.get("AUTO_V1_ALLOW_PS_MONITOR") != "1":
        return
    script = _monitor_script_path()
    if not os.path.exists(script) or _monitor_is_running():
        return

    creationflags = getattr(subprocess, "CREATE_NEW_CONSOLE", 0)
    try:
        subprocess.Popen(
            [
                "powershell.exe",
                "-NoExit",
                "-ExecutionPolicy",
                "Bypass",
                "-File",
                script,
                "-IntervalSeconds",
                "30",
            ],
            creationflags=creationflags,
            close_fds=True,
        )
    except Exception as exc:
        print(f"  [{now_iso()}] monitor launch skipped: {exc}", file=sys.stderr)


def _dashboard_script_path():
    return os.path.join(SCRIPT_DIR, "workflow_dashboard.py")


def _dashboard_is_running():
    script = _dashboard_script_path()
    command = (
        "$target = [Environment]::GetEnvironmentVariable('AUTO_V1_DASHBOARD_SCRIPT'); "
        "Get-CimInstance Win32_Process | "
        "Where-Object { "
        "($_.Name -match '^pythonw?(\\.exe)?$') -and "
        "($_.CommandLine -like \"*$target*\") "
        "} | Select-Object -First 1 -ExpandProperty ProcessId"
    )
    env = os.environ.copy()
    env["AUTO_V1_DASHBOARD_SCRIPT"] = script
    try:
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-Command", command],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
            env=env,
        )
    except Exception:
        return False
    return bool(result.stdout.strip())


def _focus_dashboard():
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


def _pythonw_executable():
    exe = sys.executable
    if os.name == "nt" and exe.lower().endswith("python.exe"):
        pythonw = exe[:-10] + "pythonw.exe"
        if os.path.exists(pythonw):
            return pythonw
    return exe


def _open_dashboard():
    if os.name != "nt":
        return
    if os.environ.get("AUTO_V1_ALLOW_DASHBOARD") != "1":
        return
    script = _dashboard_script_path()
    if not os.path.exists(script):
        return
    if _dashboard_is_running():
        _focus_dashboard()
        return

    try:
        subprocess.Popen(
            [_pythonw_executable(), script],
            cwd=SCRIPT_DIR,
            close_fds=True,
            creationflags=getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0),
        )
    except Exception as exc:
        print(f"  [{now_iso()}] dashboard launch skipped: {exc}", file=sys.stderr)


def scan():
    dispatches = []
    if not os.path.isdir(TASKS_DIR):
        return dispatches

    for task_id in sorted(os.listdir(TASKS_DIR)):
        dep_path = resolve_task_path(task_id, "DEPRECATED.md")
        if dep_path and os.path.exists(dep_path):
            continue

        state = load_state(task_id)
        if not state or not is_active_status(state.get("status")):
            continue

        status = state["status"]
        agent = state.get("current_agent", "?")
        rework_round = state.get("rework_round", 0)
        minutes_idle = _minutes_since(state.get("updated_at", ""))

        next_agent, suggestion = STATUS_NOTICE.get(status, ("?", "未知"))
        if status == "REWORK":
            suggestion = _rework_notice(rework_round)

        is_timed_out = (
            status in ESCALATABLE
            and TIMEOUT_MINUTES.get(status) is not None
            and minutes_idle >= TIMEOUT_MINUTES[status]
        )

        dispatch = {
            "task_id": task_id,
            "product": state.get("product", ""),
            "status": status,
            "current_agent": agent,
            "next_agent": next_agent,
            "rework_round": rework_round,
            "minutes_idle": round(minutes_idle, 1),
            "suggestion": suggestion,
            "requires_user": status in ("AWAITING_USER_APPROVAL", "AWAITING_USER_ACCEPTANCE"),
            "is_timed_out": is_timed_out,
        }

        if is_timed_out:
            already = state.get("artifacts", {}).get("escalated_by_orchestrator")
            if not already:
                from advance_task import advance

                result = advance(task_id, "ESCALATED_TO_A", from_agent="orchestrator")
                if result.get("ok"):
                    dispatch["escalated"] = True
                    dispatch["status"] = "ESCALATED_TO_A"
                    dispatch["next_agent"] = "A_阿科"
                    dispatch["suggestion"] = "A 决策（超时升级）"
                    dispatch["requires_user"] = False
                    append_event(task_id, "timeout_escalation", "orchestrator", {
                        "status": status,
                        "minutes_idle": round(minutes_idle, 1),
                    })
                    # 通知 A_阿科 mailbox
                    notify_mailbox(task_id, "A_阿科", "ESCALATED_TO_A", state.get("product", ""))

        dispatch["dispatch_fingerprint"] = _dispatch_fingerprint(dispatch)
        dispatches.append(dispatch)

    return dispatches


def generate_notifications(dispatches):
    wrote_notification = False
    for dispatch in dispatches:
        next_agent = dispatch["next_agent"]
        if next_agent in ("?", "用户"):
            continue

        if _last_dispatch_fingerprint(dispatch["task_id"]) == dispatch["dispatch_fingerprint"]:
            continue
        if _already_notified(next_agent, dispatch["task_id"], dispatch["status"]):
            _remember_dispatch(dispatch)
            continue

        notify_dir = os.path.join(_mailbox_dir(next_agent), "new")
        os.makedirs(notify_dir, exist_ok=True)

        payload = {
            "task_id": dispatch["task_id"],
            "status": dispatch["status"],
            "product": dispatch["product"],
            "suggestion": dispatch["suggestion"],
            "generated_at": now_iso(),
            "generated_by": "orchestrator",
        }
        notify_file = os.path.join(notify_dir, f"{dispatch['task_id']}-dispatch.json")
        with open(notify_file, "w", encoding="utf-8") as f:
            json.dump(payload, f, ensure_ascii=False, indent=2)
        _remember_dispatch(dispatch)
        wrote_notification = True

    if wrote_notification:
        _open_dashboard()
        _open_monitor()


_running = True


def _handle_signal(sig, frame):
    global _running
    print(f"\n[{now_iso()}] orchestrator shutting down...")
    _running = False


def serve(interval=POLL_INTERVAL):
    if hasattr(signal, "SIGINT"):
        signal.signal(signal.SIGINT, _handle_signal)
    if hasattr(signal, "SIGTERM"):
        signal.signal(signal.SIGTERM, _handle_signal)

    print(f"[{now_iso()}] orchestrator daemon started (interval={interval}s)")

    while _running:
        try:
            dispatches = scan()
            if dispatches:
                generate_notifications(dispatches)
                for dispatch in dispatches:
                    flags = ""
                    if dispatch.get("escalated"):
                        flags += " ESCALATED"
                    if dispatch.get("requires_user"):
                        flags += " [USER]"
                    print(
                        f"  {dispatch['task_id']:20s} | "
                        f"{dispatch['status']:25s} | "
                        f"-> {dispatch['next_agent']:10s} | "
                        f"idle {dispatch['minutes_idle']:5.0f}m{flags}"
                    )
            else:
                print(f"  [{now_iso()}] no active tasks")
        except Exception as e:
            print(f"  [{now_iso()}] scan error: {e}", file=sys.stderr)
        if _running:
            time.sleep(interval)

    print(f"[{now_iso()}] orchestrator stopped")


if __name__ == "__main__":
    if "--once" in sys.argv:
        dispatches = scan()
        if dispatches:
            generate_notifications(dispatches)
            for dispatch in dispatches:
                flags = ""
                if dispatch.get("escalated"):
                    flags += " ESCALATED"
                print(
                    f"  {dispatch['task_id']} | {dispatch['status']} "
                    f"-> {dispatch['next_agent']} | idle {dispatch['minutes_idle']}m{flags}"
                )
        else:
            print("no active tasks")
    else:
        interval = POLL_INTERVAL
        for i, arg in enumerate(sys.argv):
            if arg == "--interval" and i + 1 < len(sys.argv):
                interval = int(sys.argv[i + 1])
        serve(interval=interval)
