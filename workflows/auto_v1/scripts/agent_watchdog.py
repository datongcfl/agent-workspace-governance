"""
agent_watchdog.py — Agent 文件监听器（零 token）

监听 queue/mailboxes/<agent>/ready/ 目录。
新 prompt 出现 → 打印到 stdout → Agent 读到 → 执行。
等待期间不消耗任何 LLM token。

用法:
  python agent_watchdog.py <agent_id>           # 前台监听
  python agent_watchdog.py xiaofei              # 小飞等待审查任务
  python agent_watchdog.py afei                 # 阿飞等待开发任务
"""

import os
import sys
import time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)
from _common import normalize_agent

MAILBOXES_DIR = os.path.join(os.path.dirname(os.path.join(SCRIPT_DIR, "..")), "queue", "mailboxes")


def watch(agent_id, interval=10):
    agent = normalize_agent(agent_id)
    ready_dir = os.path.join(MAILBOXES_DIR, agent, "ready")

    print(f"# {agent} watchdog started")
    print(f"# watching: {ready_dir}")
    print(f"# 等待期间零 token 消耗\n")

    seen = set()
    while True:
        if os.path.isdir(ready_dir):
            for fname in sorted(os.listdir(ready_dir)):
                if not fname.endswith(".md"):
                    continue
                if fname in seen:
                    continue
                seen.add(fname)

                path = os.path.join(ready_dir, fname)
                with open(path, "r", encoding="utf-8") as f:
                    content = f.read()

                print(f"\n{'='*60}")
                print(f"# {agent} 收到新任务")
                print(f"{'='*60}\n")
                print(content)
                print(f"\n{'='*60}")
                print(f"# 请按上述步骤执行，完成后调用 MCP submit_* 回写结果")
                print(f"{'='*60}\n")
                sys.stdout.flush()

        time.sleep(interval)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("usage: agent_watchdog.py <agent_id>  (xiaofei / afei / ashe / ake)")
        sys.exit(1)
    watch(sys.argv[1])
