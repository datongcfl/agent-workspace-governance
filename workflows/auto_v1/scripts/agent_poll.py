"""
agent_poll.py - agent task poller.

Examples:
  python agent_poll.py ashe
  python agent_poll.py ashe --watch
  python agent_poll.py ashe --watch 30
  python agent_poll.py --watch ashe 30
  python agent_poll.py --launch --watch xiaofei 30
"""

import json
import os
import shutil
import subprocess
import sys
import time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)
from _common import TASKS_DIR, normalize_agent, is_active_status

LAUNCH_CMDS = {
    "B_阿设": {
        "commands": [
            ["claude", "-p"],
            ["claude-code", "-p"],
        ],
    },
    "C_阿飞": {
        "commands": [
            ["claude", "-p"],
            ["claude-code", "-p"],
        ],
    },
    "D_小飞": {
        "commands": [
            ["codewhale", "exec"],
        ],
    },
}


def check_task(agent):
    requested = normalize_agent(agent)
    if not os.path.isdir(TASKS_DIR):
        return None

    for task_id in sorted(os.listdir(TASKS_DIR)):
        state_path = os.path.join(TASKS_DIR, task_id, "state.json")
        if not os.path.exists(state_path):
            continue
        with open(state_path, "r", encoding="utf-8") as f:
            state = json.load(f)

        if not is_active_status(state.get("status")):
            continue
        if normalize_agent(state.get("current_agent")) != requested:
            continue

        artifacts = state.get("artifacts", {})
        return {
            "task_id": task_id,
            "product": state.get("product", ""),
            "status": state["status"],
            "agent": requested,
            "rework_round": state.get("rework_round", 0),
            "updated_at": state.get("updated_at", ""),
            "artifacts": artifacts,
            "task_md": os.path.join(TASKS_DIR, task_id, "task.md"),
            "digest_md": os.path.join(TASKS_DIR, task_id, "context_digest.md"),
            "locked_paths": state.get("locked_paths", []),
        }

    return None


def format_prompt(task):
    lines = [
        f"# {task['agent']} 任务",
        "",
        f"- task_id: `{task['task_id']}`",
        f"- product: `{task['product']}`",
        f"- status: `{task['status']}`",
        f"- rework_round: {task['rework_round']}",
    ]
    if task["artifacts"]:
        lines.append(f"- artifacts: {json.dumps(task['artifacts'], ensure_ascii=False)}")

    lines.append("")
    lines.append("## 步骤")
    lines.append("1. 读取 contexts: 你的 L1 -> PRODUCT.md -> 上述 artifacts")
    lines.append("2. 完成你的工作")
    lines.append("3. 调用对应的 MCP submit_* 工具回写结果")
    return "\n".join(lines)


def task_fingerprint(task):
    if not task:
        return None
    return "|".join([
        task.get("task_id", ""),
        task.get("status", ""),
        str(task.get("rework_round", 0)),
        task.get("updated_at", ""),
    ])


def parse_args(argv):
    agent = None
    watch = False
    launch = False
    interval = 30

    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg == "--launch":
            launch = True
        elif arg == "--watch":
            watch = True
            if i + 1 < len(argv) and str(argv[i + 1]).isdigit():
                interval = int(argv[i + 1])
                i += 1
        elif arg.startswith("--"):
            raise ValueError(f"unknown option: {arg}")
        elif agent is None:
            agent = arg
        elif watch and str(arg).isdigit():
            interval = int(arg)
        else:
            raise ValueError(f"unexpected argument: {arg}")
        i += 1

    if not agent:
        raise ValueError("missing agent")

    return {
        "agent": agent,
        "watch": watch,
        "launch": launch,
        "interval": interval,
    }


def launch_agent(agent, prompt, task_id=None, timeout=None):
    """启动 Agent 进程，带超时和完成确认。

    Args:
        agent: Agent 名称
        prompt: 投递给 Agent 的 prompt
        task_id: 当前任务 ID（用于完成确认）
        timeout: 超时秒数（默认 30 分钟，可通过 AUTO_V1_LAUNCH_TIMEOUT 环境变量覆盖）

    Returns:
        bool: 启动并最终确认成功返回 True，否则 False
    """
    import os as _os
    normalized = normalize_agent(agent)
    cmd = resolve_launch_cmd(normalized)
    if not cmd:
        print(prompt)
        return True  # 无法 launch，但 prompt 已打印，算"成功"

    # 超时：环境变量 > 参数 > 默认 30 分钟
    if timeout is None:
        timeout = int(_os.environ.get("AUTO_V1_LAUNCH_TIMEOUT", 30 * 60))

    print(f"# launching: {' '.join(cmd)} \"<prompt>\" (timeout={timeout}s)")

    # 启动前记录状态（用于完成确认）
    pre_status = _read_task_status(task_id) if task_id else None

    try:
        result = subprocess.run(
            cmd + [prompt],
            check=False,
            timeout=timeout,
            capture_output=False,
        )
        rc = result.returncode
    except subprocess.TimeoutExpired:
        print(f"  [error] agent timed out after {timeout}s", file=sys.stderr)
        return False
    except Exception as e:
        print(f"  [error] failed to launch agent: {e}", file=sys.stderr)
        return False

    if rc != 0:
        print(f"  [warn] agent exited with code {rc}", file=sys.stderr)

    # 完成确认：检查任务状态是否推进
    if task_id:
        post_status = _read_task_status(task_id)
        if post_status and post_status == pre_status:
            print(f"  [warn] task {task_id} status unchanged after agent exit: {pre_status}", file=sys.stderr)
            print(f"  [warn] agent may have failed to complete the task", file=sys.stderr)
            return False
        else:
            print(f"  [ok] task {task_id} status: {pre_status} -> {post_status}")

    return True


def _read_task_status(task_id):
    """快速读取任务状态（不拿锁，用于确认）。"""
    try:
        import json as _json
        state_path = _os.path.join(TASKS_DIR, task_id, "state.json")
        if not _os.path.exists(state_path):
            return None
        with open(state_path, "r", encoding="utf-8") as f:
            state = _json.load(f)
        return state.get("status")
    except Exception:
        return None


def resolve_launch_cmd(agent):
    """动态查找 Agent 可执行命令（通过 PATH 搜索，无硬编码路径）。"""
    spec = LAUNCH_CMDS.get(agent)
    if not spec:
        return None

    for cmd_template in spec.get("commands", []):
        exe_name = cmd_template[0]
        resolved = shutil.which(exe_name)
        if resolved:
            return [resolved, *cmd_template[1:]]

    return None


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("usage: agent_poll.py <agent> [--watch <interval>] [--launch]")
        sys.exit(1)

    try:
        options = parse_args(sys.argv[1:])
    except ValueError as e:
        print(f"error: {e}", file=sys.stderr)
        print("usage: agent_poll.py <agent> [--watch <interval>] [--launch]", file=sys.stderr)
        sys.exit(1)

    agent = options["agent"]
    launch = options["launch"]
    watch = options["watch"]
    interval = options["interval"]

    if watch:
        mode = "launch" if launch else "polling"
        print(f"# {agent} {mode} mode, interval={interval}s")
        last_seen = None
        while True:
            task = check_task(agent)
            fingerprint = task_fingerprint(task)
            if task:
                if fingerprint == last_seen:
                    time.sleep(interval)
                    continue
                prompt = format_prompt(task)
                if launch:
                    ok = launch_agent(agent, prompt, task_id=task["task_id"])
                    if ok:
                        # 启动成功，更新指纹；任务状态由 agent 自己推进
                        last_seen = task_fingerprint(task)
                    else:
                        # 启动失败，不更新指纹，下次循环重试
                        print(f"  [warn] launch failed, will retry after {interval}s", file=sys.stderr)
                        time.sleep(interval)
                        continue
                else:
                    print(prompt)
                    sys.exit(0)
            else:
                last_seen = None
            time.sleep(interval)
    else:
        task = check_task(agent)
        if not task:
            print(f"# {agent}: no pending tasks")
            sys.exit(1)
        prompt = format_prompt(task)
        if launch:
            launch_agent(agent, prompt, task_id=task["task_id"])
        else:
            print(prompt)
        sys.exit(0)
