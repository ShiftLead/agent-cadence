#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/session_tail.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""The last messages of a past session, whole, and the list of steps its tool kept (TD-510).

`list_sessions.py --tail N` prints what read_tail() gives here: the deep stranded-work sweep reads work
left undone in it. One reader a tool, for each backend of agent_sessions.py, which says where the
transcripts are and what their format is. Its scans (and list_sessions.scan_session) read the same records
for the index's blurbs, in one pass that keeps the first and last text: a change of a format goes into both
(files/docs/parity-pairs.md). This file adds what those do not read. A question the agent asks through a
tool, or a plan it puts up for approval, is a message of the agent's, and what came back one of the user's.

- claude: TodoWrite's list, and TaskCreate / TaskUpdate, the list that replaced it. A reply the API
  refused is an assistant record marked isApiErrorMessage. A prompt typed while a turn ran is an attachment,
  `queued_command`, and most often a user record as well: it is printed once where no reply is between
  the two. Another agent's message comes the same ways, and is not marked as the user's.
- gemini (0.68.0's own reader and a live run, 2026-12-31): a message is written again, whole, under its
  id as it grows, and `$patch` changes one in place or gives the messages a new order. `write_todos`
  carries its whole list each time. `$rewindTo`, `$patch`'s removeIds and a `$set` of the messages take
  messages back: those are kept and marked *taken back*, since a run that is stopped rewinds the prompt it
  had not answered, which is just what a sweep looks for.
  ask_user, and exit_plan_mode, which names the plan's file, are read off its source and were not seen live.
  The experimental tracker keeps its tasks outside the session, and they are not read.
- codex: update_plan's whole list each time, as a call of its own. No plan was seen live. The code
  mode of 0.163.0 runs every tool from the JavaScript of an `exec` call, so a plan made there is given
  as that call's text. Its request_user_input was not seen live either.
- grok (1.0.92, a live run, 2026-12-31): a `plan` update with the whole list each time; a `retry_state`
  of `failed` or `exhausted` is a prompt that got only an error. ask_user_question is read by the tool's own
  definition, and exit_plan_mode by its name alone: neither was seen live.

Stdlib only; imported by list_sessions.py.
"""

import json
import os
import re
from collections.abc import Callable, Iterator
from dataclasses import dataclass, field
from pathlib import Path

from agent_sessions import (
    CODEX_PREAMBLE_RE,
    GEMINI_PREAMBLE,
    _claude_dirs,
    _codex_text,
    _codex_unreadable,
    _gemini_dir,
    _gemini_text,
    _grok_text,
    _unreadable,
    grok_groups,
)

USER, AGENT, ERROR, OTHER = "user", "agent", "error", "another agent"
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
        """Add a message that has words."""
        if isinstance(text, str) and text.strip():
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


def _asked(args: dict, name: str = "") -> str:
    """The questions a tool call puts to the person, each with its options, or the plan it asks them to approve; ""
    where it does neither."""
    out = []
    for q in _dicts(args.get("questions")):
        out.append(f"asks: {q.get('question') or ''}")
        out += [f"  - {o.get('label') or ''}" for o in _dicts(q.get("options"))]
    if args.get("plan") and isinstance(args["plan"], str):
        out.append(f"asks for a yes to this plan:\n{args['plan']}")
    elif name == "exit_plan_mode":
        out.append(f"asks for a yes to its plan{', in the file ' + str(args['plan_filename']) if args.get('plan_filename') else ''}")
    return "\n".join(out)


def _args(raw: object) -> dict:
    """A call's arguments, which Codex writes as JSON in a string."""
    try:
        return _dict(json.loads(raw)) if isinstance(raw, str) else _dict(raw)
    except ValueError:
        return {}


def _plain(result: object) -> str:
    """What a tool gave back, as text."""
    if isinstance(result, list) and any(isinstance(b, dict) and "text" in b for b in result):
        return _codex_text(result)
    return result if isinstance(result, str) else json.dumps(result, ensure_ascii=False)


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


CLAUDE_ASKS = {"AskUserQuestion", "ExitPlanMode"}


def _claude_queued(rec: dict) -> str:
    """The prompt a queued_command attachment holds, or ""."""
    a = _dict(rec.get("attachment"))
    if a.get("type") != "queued_command" or a.get("commandMode") != "prompt":
        return ""
    prompt = a.get("prompt")
    text = prompt if isinstance(prompt, str) else _codex_text(prompt)
    return "" if is_harness_noise(text) else text


def _claude_said(out: Tail, text: str, queued: "set[str] | None" = None) -> bool:
    """Add a prompt, unless it is the second record of one typed mid-turn. `queued` holds the prompts printed from
    their attachment, and is given for a user record; None says this is the attachment.
    True where it was added."""
    who = OTHER if re.match(r"\s*<(agent-message|cross-session-message)\b", text) else USER
    since = 0  # the messages since the last reply, among which the other record is
    while since < len(out.messages) and out.messages[-1 - since][0] in (USER, OTHER):
        since += 1
    if (who, text) in out.messages[len(out.messages) - since:] and (queued is None or text in queued):
        if queued is not None:
            queued.discard(text)
        return False
    out.say(who, text)
    return True


def _claude_calls(out: Tail, rec: dict, blocks: list[dict], tasks: _ClaudeTasks, asked: set[str]) -> None:
    """The record's tool calls and results: its steps, and what it put to the person and got back."""
    for b in blocks:
        if b.get("type") == "tool_use":
            tasks.called(b)
            if b.get("name") in CLAUDE_ASKS:
                asked.add(str(b.get("id")))
                out.say(AGENT, _asked(_dict(b.get("input"))))
        elif b.get("type") == "tool_result":
            tasks.answered(b, _dict(rec.get("toolUseResult")))
            if str(b.get("tool_use_id")) in asked:
                out.say(USER, _plain(b.get("content")))


def _claude(path: Path) -> Tail:
    out, tasks = Tail(), _ClaudeTasks()
    asked: set[str] = set()   # the calls that put something to the person
    queued: set[str] = set()
    for rec in _records(path, '"type":"user"', '"type":"assistant"', '"queued_command"'):
        if rec.get("isSidechain") or rec.get("isMeta") or rec.get("isCompactSummary"):
            continue
        content = _dict(rec.get("message")).get("content")
        blocks = [{"type": "text", "text": content}] if isinstance(content, str) else _dicts(content)
        text = "\n".join(str(b.get("text") or "") for b in blocks if b.get("type") == "text")
        waiting = _claude_queued(rec)
        if waiting and _claude_said(out, waiting):
            queued.add(waiting)
        elif rec.get("type") == "assistant":
            out.say(ERROR if rec.get("isApiErrorMessage") else AGENT, text)
        elif rec.get("type") == "user" and not is_harness_noise(text):
            _claude_said(out, text, queued)
        _claude_calls(out, rec, blocks, tasks, asked)
    out.steps = tasks.steps()
    return out


# --- Gemini CLI -------------------------------------------------------------------------

class _GeminiChat:
    """A chat's messages by id, each as it was last written, and the ids of those taken back."""

    def __init__(self) -> None:
        self.messages: dict[str, dict] = {}
        self.taken: set[str] = set()

    def put(self, m: dict) -> None:
        if isinstance(m.get("id"), str) and "type" in m:
            self.messages[m["id"]] = m
            self.taken.discard(m["id"])

    def patch(self, patch: dict) -> None:
        for p in [patch, *_dicts(patch.get("updates"))]:
            if p.get("id") in self.messages and p.get("content") is not None:
                self.messages[p["id"]] = {**self.messages[p["id"]], "content": p["content"]}
        self.taken |= {i for i in patch.get("removeIds") or [] if i in self.messages}
        for i in patch.get("orderIds") or []:  # the ones it names go last, in its order, as Gemini CLI has it
            if i in self.messages:
                self.messages[i] = self.messages.pop(i)

    def rewind(self, to: str) -> None:
        ids = list(self.messages)
        self.taken |= set(ids[ids.index(to):] if to in self.messages else ids)

    def read(self, rec: dict) -> None:
        self.put(rec)
        self.patch(_dict(rec.get("$patch")))
        if isinstance(rec.get("$rewindTo"), str):
            self.rewind(rec["$rewindTo"])
        history = _dict(rec.get("$set")).get("messages")
        if isinstance(history, list):
            self.taken |= set(self.messages)
            for m in _dicts(history):
                self.put(m)


def _gemini_calls(out: Tail, m: dict, back: str, lists: dict[str, list[Step]]) -> None:
    for call in _dicts(m.get("toolCalls")):
        args = _dict(call.get("args"))
        if call.get("name") == "write_todos":
            lists[back] = _steps(args.get("todos"), "description")
        elif call.get("name") in ("ask_user", "exit_plan_mode"):
            out.say(AGENT + back, _asked(args, str(call["name"])))
            if call.get("result"):
                out.say(USER + back, _plain(call["result"]))


def _gemini(path: Path) -> Tail:
    out, who, chat = Tail(), {"user": USER, "gemini": AGENT, "error": ERROR}, _GeminiChat()
    lists: dict[str, list[Step]] = {}  # the last step list that stands (""), and the last one taken back
    for rec in _records(path):
        chat.read(rec)
    for i, m in chat.messages.items():
        back = " (taken back)" if i in chat.taken else ""
        content = m.get("content")
        if isinstance(content, list):  # a patch leaves the model's thinking among the parts
            content = [p for p in _dicts(content) if not p.get("thought")]
        text = _gemini_text(content)
        if m.get("type") in who and not text.lstrip().startswith(GEMINI_PREAMBLE):
            out.say(who[m["type"]] + back, text)
        _gemini_calls(out, m, back, lists)
    out.steps = lists[""] if "" in lists else next(iter(lists.values()), [])  # one emptied stands too
    return out


# --- Codex ------------------------------------------------------------------------------

def _codex_plan(p: dict) -> "list[Step] | None":
    """The steps a tool call sets, or None where it is no plan."""
    if p.get("type") == "function_call" and p.get("name") == "update_plan":
        try:
            return _steps(_dict(json.loads(p.get("arguments") or "")).get("plan"), "step")
        except (TypeError, ValueError):
            return [Step("?", str(p.get("arguments")))]
    if p.get("type") == "custom_tool_call" and "tools.update_plan(" in str(p.get("input")):
        return [Step("?", str(p["input"]))]
    return None


def _codex_event(out: Tail, p: dict) -> None:
    kind = p.get("type")
    if kind == "task_complete":  # the closing message again, or the only copy of it
        if out.messages[-1:] != [(AGENT, p.get("last_agent_message"))]:
            out.say(AGENT, p.get("last_agent_message"))
    elif kind == "error":
        out.say(ERROR, p.get("message"))
    elif kind == "turn_aborted":
        out.say(ERROR, f"turn aborted: {p.get('reason') or 'no reason given'}")


def _codex_call(out: Tail, p: dict, asked: set[str]) -> None:
    """A tool call or its answer: the plan it sets, or the question it asks."""
    plan = _codex_plan(p)
    if plan is not None:
        out.steps = plan
    elif p.get("name") == "request_user_input":
        asked.add(str(p.get("call_id")))
        out.say(AGENT, _asked(_args(p.get("arguments"))))
    elif p.get("type") == "function_call_output" and str(p.get("call_id")) in asked:
        out.say(USER, _plain(p.get("output")))


def _codex(path: Path) -> Tail:
    out = Tail()
    asked: set[str] = set()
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
            _codex_call(out, p, asked)
    return out


# --- Grok Build -------------------------------------------------------------------------

def _grok_call(out: Tail, up: dict, asked: set[str]) -> None:
    """A tool call that asks the person something, or the answer to one."""
    call = str(up.get("toolCallId"))
    if up.get("sessionUpdate") == "tool_call" and up.get("title") in ("ask_user_question", "exit_plan_mode"):
        asked.add(call)
        out.say(AGENT, _asked(_dict(up.get("rawInput")), str(up["title"])))
    elif call in asked and up.get("status") in ("completed", "failed"):
        out.say(USER, _grok_text(up.get("content")) or _plain(up.get("rawOutput")))


def _grok(path: Path) -> Tail:
    out, reply = Tail(), ""
    asked: set[str] = set()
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
        elif kind in ("tool_call", "tool_call_update"):
            _grok_call(out, up, asked)
    out.say(AGENT, reply)
    return out


READERS: dict[str, Callable[[Path], Tail]] = {"claude": _claude, "codex": _codex, "gemini": _gemini, "grok": _grok}


def read_tail(tool: str, path: Path) -> Tail:
    """A session's messages and steps. An unreadable transcript raises OSError, and a tool with no reader ValueError:
    neither is a session that said nothing."""
    if tool not in READERS:
        raise ValueError(f"no reader for {tool}'s messages")
    return READERS[tool](path)


def stores_unread() -> list[str]:
    """Each tool whose transcripts are there and cannot all be found, with why. history_dirs() says it only of a tool
    the repo lists; a tool that is not installed ("no <its folder>") is nothing to say here."""
    stores = {"claude": _claude_dirs("projects")[1], "codex": _codex_unreadable(),
              "gemini": _unreadable(_gemini_dir("tmp")), "grok": grok_groups()[1]}
    return [f"{tool} {why}" for tool, why in stores.items() if why and not why.startswith("no ")]


def unreadable(tool: str, d: Path, files: list[Path]) -> list[str]:
    """Each file of one history_dirs() item that cannot be opened, and each directory of it that cannot be listed,
    with why: the index's own look (a glob, a scan) takes one for nothing there. Gone meanwhile is not unreadable."""
    out = []
    dirs = [] if tool == "codex" else [d]  # Codex's item is the sessions' working directory
    try:
        dirs += [s for s in d.iterdir() if s.is_dir()] if tool == "grok" else []
    except OSError:
        pass  # d itself is asked below, and named there
    for p in [*dirs, *files]:
        try:
            if p in dirs:
                os.listdir(p)
            else:
                p.open("rb").close()
        except FileNotFoundError:
            continue
        except OSError as e:
            out.append(f"{tool} {p}: {e.strerror or e}")
    return out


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
