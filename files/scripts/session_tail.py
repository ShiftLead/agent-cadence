#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/session_tail.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""The last messages of a past session, whole, and the list of steps its tool kept (TD-510).

`list_sessions.py --tail N` prints what read_tail() gives here: the deep stranded-work sweep reads work
left undone in it. One reader a tool, for each backend of agent_sessions.py, which says where the
transcripts are and what their format is; this file adds what that one does not read:

- claude: TodoWrite's list, and TaskCreate / TaskUpdate, the list that replaced it. A reply the API
  refused is an assistant record marked isApiErrorMessage.
- gemini (0.68.0's own reader and a live run, 2026-12-31): a message is written again, whole, under its
  id as it grows, and `$patch` changes one in place. `write_todos` carries its whole list each time.
  `$rewindTo`, `$patch`'s removeIds and a `$set` of the messages take messages back, and are not obeyed:
  a run that is stopped rewinds the prompt it had not answered, which is just what a sweep looks for.
  The experimental tracker keeps its tasks outside the session, and they are not read.
- codex: update_plan's whole list each time, as a call of its own. No plan was seen live. The code
  mode of 0.163.0 runs every tool from the JavaScript of an `exec` call, so a plan made there is given
  as that call's text.
- grok (1.0.92, a live run, 2026-12-31): a `plan` update with the whole list each time; a `retry_state`
  of `failed` or `exhausted` is a prompt that got only an error.

Stdlib only; imported by list_sessions.py.
"""

import json
import re
from collections.abc import Callable, Iterator
from dataclasses import dataclass, field
from pathlib import Path

from agent_sessions import CODEX_PREAMBLE_RE, _codex_text, _gemini_text, _grok_text

USER, AGENT, ERROR = "user", "agent", "error"
DONE = {"completed", "cancelled"}


@dataclass
class Step:
    """One step of the tool's list; `status` is the tool's own word, or "?" where it gives none."""
    status: str
    text: str


@dataclass
class Tail:
    """A session's messages, oldest first, each (who, text), and its steps as they last stood."""
    messages: list[tuple[str, str]] = field(default_factory=list)
    steps: list[Step] = field(default_factory=list)

    def say(self, who: str, text: object) -> None:
        """Add a message that has words, unless the last one is the same: Codex writes its closing one twice."""
        if isinstance(text, str) and text.strip() and self.messages[-1:] != [(who, text)]:
            self.messages.append((who, text))


def is_harness_noise(text: str) -> bool:
    """Whether a Claude Code user message was written by the harness: a slash command's wrapper, a hook's output."""
    return bool(re.match(r"\s*(<command-|<local-command|<system-remind|<task-notification|\[SYSTEM NOTIFICATION)", text))


def _dict(v: object) -> dict:
    return v if isinstance(v, dict) else {}


def _dicts(v: object) -> list[dict]:
    return [x for x in v if isinstance(x, dict)] if isinstance(v, list) else []


def _records(path: Path, *marks: str) -> Iterator[dict]:
    """The file's JSON objects, of the lines that hold one of `marks` where any is given. A line that does not
    parse is left out: a live session's last one is half written. An unreadable file raises OSError."""
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if marks and not any(m in line for m in marks):
                continue
            try:
                obj = json.loads(line)
            except ValueError:
                continue
            if isinstance(obj, dict):
                yield obj


def _steps(rows: object, text_key: str) -> list[Step]:
    """A tool's whole list, as its rows give it."""
    return [Step(str(r.get("status") or "?"), str(r.get(text_key) or "")) for r in _dicts(rows)]


# --- Claude Code ------------------------------------------------------------------------

class _ClaudeTasks:
    """Claude Code's steps: TodoWrite's list, and the tasks made one at a time. A task's id is in the
    result of its TaskCreate, so a task is held by its call until then."""

    def __init__(self) -> None:
        self.todos: list[Step] = []
        self.tasks: dict[str, Step] = {}
        self.calls: dict[str, str] = {}  # task id -> the key in `tasks`

    def called(self, block: dict) -> None:
        name, args = block.get("name"), _dict(block.get("input"))
        if name == "TodoWrite":
            self.todos = _steps(args.get("todos"), "content")
        elif name == "TaskCreate":
            self.tasks[str(block.get("id"))] = Step("pending", str(args.get("subject") or ""))
        elif name == "TaskUpdate":
            task = str(args.get("taskId"))
            key = self.calls.setdefault(task, f"task {task}")
            step = self.tasks.setdefault(key, Step("?", key))
            step.status = str(args.get("status") or step.status)
            step.text = str(args.get("subject") or step.text)
            if step.status == "deleted":
                del self.tasks[key]

    def answered(self, block: dict, result: dict) -> None:
        call = str(block.get("tool_use_id"))
        if call not in self.tasks:
            return
        if block.get("is_error"):
            del self.tasks[call]
            return
        said = re.search(r"Task #(\S+) created", json.dumps(block.get("content")))
        task = _dict(result.get("task")).get("id") or (said.group(1) if said else None)
        if task is not None:
            self.calls[str(task)] = call

    def steps(self) -> list[Step]:
        return self.todos + list(self.tasks.values())


def _claude(path: Path) -> Tail:
    out, tasks = Tail(), _ClaudeTasks()
    for rec in _records(path, '"type":"user"', '"type":"assistant"'):
        kind = rec.get("type")
        if kind not in ("user", "assistant") or rec.get("isSidechain") or rec.get("isMeta") or rec.get("isCompactSummary"):
            continue
        content = _dict(rec.get("message")).get("content")
        blocks = [{"type": "text", "text": content}] if isinstance(content, str) else _dicts(content)
        for b in blocks:
            if b.get("type") == "tool_use":
                tasks.called(b)
            elif b.get("type") == "tool_result":
                tasks.answered(b, _dict(rec.get("toolUseResult")))
        text = "\n".join(str(b.get("text") or "") for b in blocks if b.get("type") == "text")
        if kind == "assistant":
            out.say(ERROR if rec.get("isApiErrorMessage") else AGENT, text)
        elif not is_harness_noise(text):
            out.say(USER, text)
    out.steps = tasks.steps()
    return out


# --- Gemini CLI -------------------------------------------------------------------------

def _gemini_messages(path: Path) -> list[dict]:
    """Each message once, as it was last written, the ones a rewind took back too."""
    messages: dict[str, dict] = {}
    for rec in _records(path):
        patch = _dict(rec.get("$patch"))
        for p in [patch, *_dicts(patch.get("updates"))]:
            if p.get("id") in messages and p.get("content") is not None:
                messages[p["id"]] = {**messages[p["id"]], "content": p["content"]}
        for m in [rec, *_dicts(_dict(rec.get("$set")).get("messages"))]:
            if isinstance(m.get("id"), str) and "type" in m:
                messages[m["id"]] = m
    return list(messages.values())


def _gemini(path: Path) -> Tail:
    out, who = Tail(), {"user": USER, "gemini": AGENT, "error": ERROR}
    for m in _gemini_messages(path):
        for call in _dicts(m.get("toolCalls")):
            if call.get("name") == "write_todos":
                out.steps = _steps(_dict(call.get("args")).get("todos"), "description")
        content = m.get("content")
        if isinstance(content, list):  # a patch leaves the model's thinking among the parts
            content = [p for p in _dicts(content) if not p.get("thought")]
        text = _gemini_text(content)
        if m.get("type") in who and not text.lstrip().startswith("<session_context>"):
            out.say(who[m["type"]], text)
    return out


# --- Codex ------------------------------------------------------------------------------

def _codex_plan(p: dict) -> "list[Step] | None":
    """The steps a tool call sets, or None where it is no plan."""
    if p.get("type") == "function_call" and p.get("name") == "update_plan":
        try:
            return _steps(_dict(json.loads(p.get("arguments") or "")).get("plan"), "step")
        except (TypeError, ValueError):
            return [Step("?", str(p.get("arguments")))]
    if p.get("type") == "custom_tool_call" and "update_plan(" in str(p.get("input")):
        return [Step("?", str(p["input"]))]
    return None


def _codex_event(out: Tail, p: dict) -> None:
    kind = p.get("type")
    if kind == "task_complete":
        out.say(AGENT, p.get("last_agent_message"))
    elif kind == "error":
        out.say(ERROR, p.get("message"))
    elif kind == "turn_aborted":
        out.say(ERROR, f"turn aborted: {p.get('reason') or 'no reason given'}")


def _codex(path: Path) -> Tail:
    out = Tail()
    for rec in _records(path, '"response_item"', '"event_msg"'):
        p = _dict(rec.get("payload"))
        if rec.get("type") == "event_msg":
            _codex_event(out, p)
        elif rec.get("type") == "response_item" and p.get("type") == "message":
            text = _codex_text(p.get("content"))
            if p.get("role") == "assistant":
                out.say(AGENT, text)
            elif p.get("role") == "user" and not CODEX_PREAMBLE_RE.match(text.lstrip()):
                out.say(USER, text)
        elif rec.get("type") == "response_item":
            plan = _codex_plan(p)
            out.steps = out.steps if plan is None else plan
    return out


# --- Grok Build -------------------------------------------------------------------------

def _grok(path: Path) -> Tail:
    out, reply = Tail(), ""
    for rec in _records(path):
        up = _dict(_dict(rec.get("params")).get("update"))
        kind = up.get("sessionUpdate")
        if kind == "agent_message_chunk":
            reply += _grok_text(up.get("content"))
            continue
        out.say(AGENT, reply)  # any other update ends the reply its chunks made
        reply = ""
        if kind == "user_message_chunk":
            out.say(USER, _grok_text(up.get("content")))
        elif kind == "plan":
            out.steps = _steps(up.get("entries"), "content")
        elif kind == "retry_state" and up.get("type") in ("failed", "exhausted"):
            out.say(ERROR, up.get("message") or up.get("reason") or "the request failed")
    out.say(AGENT, reply)
    return out


READERS: dict[str, Callable[[Path], Tail]] = {"claude": _claude, "codex": _codex, "gemini": _gemini, "grok": _grok}


def read_tail(tool: str, path: Path) -> Tail:
    """A session's messages and steps. An unreadable transcript raises OSError, and a tool with no reader ValueError:
    neither is a session that said nothing."""
    if tool not in READERS:
        raise ValueError(f"no reader for {tool}'s messages")
    return READERS[tool](path)


def tail_lines(tool: str, path: Path, n: int) -> list[str]:
    """What `list_sessions.py --tail` prints under a session's head: its last n messages and its steps, whole.
    Each line of a message opens with a bar, so that no text in one reads as the head of another session."""
    try:
        tail = read_tail(tool, path)
    except (OSError, ValueError) as e:
        return [f"  NOT READ: {e}"]
    last = tail.messages[-n:]
    out = [f"  last {len(last)} of {len(tail.messages)} message(s):"]
    for who, text in last:
        out += [f"  {who}:", *_barred(text)]
    if tail.steps:
        undone = sum(s.status not in DONE for s in tail.steps)
        out.append(f"  steps ({undone} of {len(tail.steps)} not done):")
        for s in tail.steps:
            out += _barred(f"[{s.status}] {s.text}")
    return out


def _barred(text: str) -> list[str]:
    printable = text.strip().encode("utf-8", "replace").decode()  # half a surrogate pair cannot be printed
    return [f"  | {line}" for line in printable.splitlines()]
