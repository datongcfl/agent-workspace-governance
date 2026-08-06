"""
mcp_server.py — MCP Server (stdio JSON-RPC 2.0)

暴露 auto_v1 V1.2 工具:
  get_assigned_task(agent)   — 返回指定 agent 的审查包
  submit_plan(task_id, plan_text, decision_note) — A 写入方案
  submit_review(task_id, conclusion, issues_json) — 写回审查结果
  get_state(task_id)         — 读取任务状态
  submit_ux_review(task_id, ux_fix_json, fyi_a_json, note) — B 写回 UX 审查
  c_request_clarify(task_id, issue, reason, alternative) — C 发起澄清
  b_respond_clarify(task_id, response, note) — B 回复澄清
  submit_for_review(task_id, implementation_note, test_result) — C 提交审查
  append_event(task_id, event_json) — 追加事件

用法:
  python mcp_server.py          # stdio 模式，由 MCP 客户端启动
  python mcp_server.py --test   # test 请求模拟

MCP 协议:
  initialize → initialized → tools/list → tools/call
"""

import json
import os
import sys
import io
import re

# 强制 UTF-8，防止 Windows 编码问题导致 MCP 客户端解析失败
if sys.stdout.encoding != "utf-8":
    sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", line_buffering=True)
if sys.stderr.encoding != "utf-8":
    sys.stderr = io.TextIOWrapper(sys.stderr.buffer, encoding="utf-8", line_buffering=True)

# 确保能找到 _common
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from _common import ROOT, normalize_agent, append_event_dict as append_event, now_iso

# 延迟导入，避免循环
_mcp_functions = None


def _load_functions():
    global _mcp_functions
    if _mcp_functions is None:
        from mcp_mock import (get_state, get_assigned_task,
            submit_plan, submit_review, submit_for_review, submit_ux_review,
            user_approve, c_request_clarify, b_respond_clarify)
        _mcp_functions = {
            "get_state": get_state,
            "get_assigned_task": get_assigned_task,
            "submit_plan": submit_plan,
            "submit_review": submit_review,
            "submit_for_review": submit_for_review,
            "submit_ux_review": submit_ux_review,
            "user_approve": user_approve,
            "c_request_clarify": c_request_clarify,
            "b_respond_clarify": b_respond_clarify,
        }
    return _mcp_functions


# ─── JSON-RPC 2.0 ──────────────────────────────────────────

def _rpc_response(id, result):
    return {"jsonrpc": "2.0", "id": id, "result": result}


def _rpc_error(id, code, message):
    return {"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message}}


def _send(msg):
    sys.stdout.write(json.dumps(msg, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def _read():
    line = sys.stdin.readline()
    if not line:
        return None
    try:
        return json.loads(line)
    except json.JSONDecodeError:
        return None


# ─── MCP Handlers ──────────────────────────────────────────


def _handle_initialize(id, params):
    return _rpc_response(id, {
        "protocolVersion": "2024-11-05",
        "capabilities": {
            "tools": {}
        },
        "serverInfo": {
            "name": "auto_v1-workflow",
            "version": "0.2.0",
        },
    })


def _handle_tools_list(id, params):
    tools = [
        {
            "name": "get_assigned_task",
            "description": "返回指定 agent 当前待处理的审查包列表",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "agent": {
                        "type": "string",
                        "description": "agent 标识，如 xiaofei / afei / ashe / ake"
                    }
                },
                "required": ["agent"],
            },
        },
        {
            "name": "submit_plan",
            "description": "A 提交方案到任务 artifacts/A_plan.md，并推进 PLANNING → AWAITING_USER_APPROVAL",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "task_id": {"type": "string", "description": "任务 ID"},
                    "plan_text": {"type": "string", "description": "方案正文"},
                    "decision_note": {"type": "string", "description": "决策备注（可选）"},
                },
                "required": ["task_id", "plan_text"],
            },
        },
        {
            "name": "user_approve",
            "description": "用户确认 A 方案，推进 AWAITING_USER_APPROVAL → UX_REVIEW",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "task_id": {"type": "string", "description": "任务 ID"},
                    "note": {"type": "string", "description": "确认备注（可选）"},
                },
                "required": ["task_id"],
            },
        },
        {
            "name": "submit_review",
            "description": "写回审查结果，推进状态。conclusion 为 APPROVE 或 REQUEST_CHANGES",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "task_id": {"type": "string", "description": "任务 ID"},
                    "conclusion": {"type": "string", "enum": ["APPROVE", "REQUEST_CHANGES"]},
                    "issues_json": {
                        "type": "string",
                        "description": "问题清单 JSON 字符串，格式 [{\"file\":...,\"line\":...,\"priority\":...,\"risk\":...,\"fix\":...}]"
                    },
                },
                "required": ["task_id", "conclusion"],
            },
        },
        {
            "name": "get_state",
            "description": "读取任务当前 state.json",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "task_id": {"type": "string", "description": "任务 ID"}
                },
                "required": ["task_id"],
            },
        },
        {
            "name": "submit_ux_review",
            "description": "B 提交 UX 审查报告。输出 UX_FIX（C必须改）和 FYI_A（A判断）。推进 UX_REVIEW → IMPLEMENTING",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "task_id": {"type": "string", "description": "任务 ID"},
                    "ux_fix_json": {"type": "string", "description": "UX_FIX JSON 字符串 [{\"issue\":...,\"location\":...,\"suggestion\":...}]"},
                    "fyi_a_json": {"type": "string", "description": "FYI_A JSON 字符串 [{\"suggestion\":...,\"reason\":...}]"},
                    "note": {"type": "string", "description": "审查备注（可选）"},
                },
                "required": ["task_id"],
            },
        },
        {
            "name": "c_request_clarify",
            "description": "C 发起澄清请求：B 的 UX_FIX 技术不可行。状态 IMPLEMENTING → CLARIFYING",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "task_id": {"type": "string", "description": "任务 ID"},
                    "issue": {"type": "string", "description": "不可行的 UX_FIX 描述"},
                    "reason": {"type": "string", "description": "技术原因"},
                    "alternative": {"type": "string", "description": "建议替代方案（可选）"},
                },
                "required": ["task_id", "issue", "reason"],
            },
        },
        {
            "name": "b_respond_clarify",
            "description": "B 回复 C 的澄清请求。response: KEEP/ADJUST/WITHDRAW。状态 CLARIFYING → IMPLEMENTING",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "task_id": {"type": "string", "description": "任务 ID"},
                    "response": {"type": "string", "enum": ["KEEP", "ADJUST", "WITHDRAW"], "description": "KEEP=必须实现, ADJUST=替代方案, WITHDRAW=撤回"},
                    "note": {"type": "string", "description": "回复说明（可选）"},
                },
                "required": ["task_id", "response"],
            },
        },
        {
            "name": "submit_for_review",
            "description": "C 提交代码到审查队列。将状态推进到 REVIEW_READY，通知 D 审查",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "task_id": {"type": "string", "description": "任务 ID"},
                    "implementation_note": {"type": "string", "description": "实现说明（可选）"},
                    "test_result": {"type": "string", "description": "测试结果摘要（可选）"},
                },
                "required": ["task_id"],
            },
        },
        {
            "name": "append_event",
            "description": "追加一条事件到 events.jsonl",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "task_id": {"type": "string", "description": "任务 ID"},
                    "event_json": {"type": "string", "description": "事件 JSON 字符串"},
                },
                "required": ["task_id", "event_json"],
            },
        },
    ]
    return _rpc_response(id, {"tools": tools})


def _validate_event(event, task_id):
    """验证事件 dict 的结构合法性。

    必须包含 from_agent 和 action 字段，且 task_id 必须合法。
    """
    if not isinstance(event, dict):
        return "event must be a JSON object"
    if "from_agent" not in event:
        return "event missing required field: from_agent"
    if "action" not in event:
        return "event missing required field: action"
    if not isinstance(event["from_agent"], str) or len(event["from_agent"]) > 100:
        return "event.from_agent must be a string (max 100 chars)"
    if not isinstance(event["action"], str) or len(event["action"]) > 100:
        return "event.action must be a string (max 100 chars)"
    if len(json.dumps(event, ensure_ascii=False)) > 4096:
        return "event too large (max 4096 bytes)"
    return None


def _validate_task_id(task_id):
    """验证 task_id 格式。"""
    if not task_id or not isinstance(task_id, str):
        return "task_id is required and must be a string"
    if not re.fullmatch(r"^TASK-[A-Za-z0-9][A-Za-z0-9_.-]*$", task_id):
        return f"invalid task_id format: {task_id}"
    return None


def _handle_tools_call(id, params):
    name = params.get("name", "")
    arguments = params.get("arguments", {})
    funcs = _load_functions()

    if name not in funcs:
        return _rpc_error(id, -32601, f"unknown tool: {name}")

    # 通用 task_id 格式验证
    if "task_id" in arguments:
        err = _validate_task_id(arguments["task_id"])
        if err:
            return _rpc_error(id, -32602, err)

    try:
        if name == "get_assigned_task":
            result = funcs[name](arguments.get("agent", ""))
        elif name == "submit_plan":
            result = funcs[name](
                arguments["task_id"],
                arguments["plan_text"],
                arguments.get("decision_note", ""),
            )
        elif name == "user_approve":
            result = funcs[name](
                arguments["task_id"],
                arguments.get("note", ""),
            )
        elif name == "submit_review":
            issues = json.loads(arguments.get("issues_json", "[]"))
            result = funcs[name](
                arguments["task_id"],
                arguments["conclusion"],
                issues,
            )
        elif name == "submit_for_review":
            result = funcs[name](
                arguments["task_id"],
                arguments.get("implementation_note", ""),
                arguments.get("test_result", ""),
            )
        elif name == "submit_ux_review":
            ux_fix = json.loads(arguments.get("ux_fix_json", "[]"))
            fyi_a = json.loads(arguments.get("fyi_a_json", "[]"))
            result = funcs[name](arguments["task_id"], ux_fix, fyi_a, arguments.get("note", ""))
        elif name == "c_request_clarify":
            result = funcs[name](
                arguments["task_id"],
                arguments["issue"],
                arguments["reason"],
                arguments.get("alternative", ""),
            )
        elif name == "b_respond_clarify":
            result = funcs[name](
                arguments["task_id"],
                arguments["response"],
                arguments.get("note", ""),
            )
        elif name == "get_state":
            result = funcs[name](arguments["task_id"])
        elif name == "append_event":
            event = json.loads(arguments.get("event_json", "{}"))
            err = _validate_event(event, arguments["task_id"])
            if err:
                return _rpc_error(id, -32602, err)
            result = funcs[name](arguments["task_id"], event)

        content = json.dumps(result, ensure_ascii=False)
        return _rpc_response(id, {
            "content": [{"type": "text", "text": content}],
        })
    except Exception as e:
        return _rpc_error(id, -32000, str(e))


# ─── Message Router ────────────────────────────────────────


METHOD_MAP = {
    "initialize": _handle_initialize,
    "tools/list": _handle_tools_list,
    "tools/call": _handle_tools_call,
}


def _dispatch(msg):
    method = msg.get("method")
    id = msg.get("id")
    params = msg.get("params", {})

    if method == "initialized":
        # notification, no response
        return None

    if method not in METHOD_MAP:
        return _rpc_error(id, -32601, f"unknown method: {method}")

    return METHOD_MAP[method](id, params)


# ─── Main Loop ─────────────────────────────────────────────


def serve():
    """stdio JSON-RPC 主循环"""
    while True:
        msg = _read()
        if msg is None:
            break
        response = _dispatch(msg)
        if response is not None:
            _send(response)


# ─── Test Mode ─────────────────────────────────────────────


def test_handshake():
    """模拟 MCP 客户端握手 + 只读工具调用。

    这个自测必须无副作用，不能写 events.jsonl，也不能依赖固定任务存在。
    """
    test_id = 1

    def call(method, params=None):
        nonlocal test_id
        msg = {"jsonrpc": "2.0", "id": test_id, "method": method, "params": params or {}}
        print(f"\n→ {method}")
        resp = _dispatch(msg)
        if resp:
            print(f"← {json.dumps(resp, ensure_ascii=False)[:200]}")
        test_id += 1
        return resp

    # 握手
    init = call("initialize")
    assert init["result"]["protocolVersion"] == "2024-11-05"
    call("initialized")

    # 工具列表
    tools = call("tools/list")
    tool_names = [t["name"] for t in tools["result"]["tools"]]
    print(f"  tools: {tool_names}")
    expected_tools = {
        "get_assigned_task",
        "submit_plan",
        "user_approve",
        "submit_review",
        "get_state",
        "submit_ux_review",
        "c_request_clarify",
        "b_respond_clarify",
        "submit_for_review",
        "append_event",
    }
    assert expected_tools == set(tool_names), f"tool mismatch: expected 10, got {len(tool_names)}: {tool_names}"

    # get_assigned_task 是只读调用；没有任务时也应返回空列表。
    print("\n--- get_assigned_task ---")
    tasks = call("tools/call", {"name": "get_assigned_task", "arguments": {"agent": "xiaofei"}})
    content = json.loads(tasks["result"]["content"][0]["text"])
    print(f"  xiaofei tasks: {len(content)}")

    print("\nALL TESTS PASSED")


if __name__ == "__main__":
    if "--test" in sys.argv:
        test_handshake()
    else:
        serve()
