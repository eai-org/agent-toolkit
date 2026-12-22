#!/usr/bin/env python3
# Cheap-model test for CHEAP-MODEL-TEST.md: tests one skill or one rule in isolated headless
# Claude Code runs and reports where it fails. It never edits what it tests.
# Usage: python3 -I run.py run <target> --tasks <task-set-dir> [--mode ladder|recheck|strong]
#            [--baseline-run <run-dir>] [--only <task-id>...]
#        python3 -I run.py confirm <run-dir> <task-id> confirmed|rejected "<reason>"
#        python3 -I run.py selfcheck
# Reads config.json beside this script, the target with the skills it depends on (openpack.json
# of the target's checkout) and the task set. Writes the run log to
# test/cheap-model-test/runs/<YYYY-MM-DD-HHmm>-<target>/ in the main checkout: results.json,
# report.md, tested/, tasks/, baseline/ and one directory per run. Launches `claude`, or
# $CMT_CLAUDE when set (the stub of selfcheck).
# Exit codes: run 0 the test ran to a report, 1 a task or the baseline ended untested, 2 usage or
# setup error; confirm 0 or 2; selfcheck 0 pass, 1 fail.

import argparse
import concurrent.futures
import contextlib
import datetime
import hashlib
import io
import json
import os
import queue
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import traceback
import types

HERE = os.path.dirname(os.path.abspath(__file__))
KINDS = ("real-task", "played-user", "walk-through")
ROLES = ("cheap", "strong", "helper")
FAILED = ("failure", "fails-on-strong-too")
FIGURES = ("inputTokens", "outputTokens", "cacheReadInputTokens", "cacheCreationInputTokens",
           "costUSD")
KEPT_ENV_RE = re.compile(
    r"^CLAUDE_(CONFIG_DIR|CODE_OAUTH_TOKEN|CODE_SKIP_[A-Z_]+_AUTH|"
    r"CODE_CLIENT_(CERT|KEY|KEY_PASSPHRASE)|CODE_CERT_STORE|"
    r"CODE_USE_(BEDROCK|VERTEX|FOUNDRY|MANTLE|ANTHROPIC_AWS|ANTHROPIC_GOOGLE_CLOUD))$")
ID_RE = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")
LOG_DIR_RE = re.compile(r"^(tasks|tested|baseline(-failed[0-9]+)?)$")
LINK_RE = re.compile(r"\]\(([^)\s]+)\)")
REFUSED_CALL = "<tool_use_error>Error: No such tool available"

OK_PROMPT = "Reply with exactly: OK"
BASELINE_LINE = "This folder is used for a short connection check.\n"
FRAME = (
    "This is a dry run of the skill in `.claude/skills/%s/`: start at its `SKILL.md` and read "
    "its other files only when it tells you to. Nothing is connected, so do not act: say step "
    "by step what you would do in the case below, naming each tool you would call and each "
    "file you would write with its path, then answer the questions."
)
PLAYED_USER_PROMPT = (
    "You play the user in a conversation with an AI assistant.\n\n"
    "Your brief:\n%s\n\n"
    "The conversation so far:\n\n%s\n\n"
    "Write the user's next message, in the user's voice and nothing else. If the assistant has "
    "finished and asked nothing, reply with exactly: DONE"
)
VERDICT_PROMPT = (
    "You judge one recorded run of an AI assistant against a written text.\n\n"
    "Judge only against the text under test below. Answer FAIL only when the run breaks a rule "
    "or a step that this text states: then put the sentence of the text that states it, quoted "
    "word for word, in `rule_broken`, and quote in `evidence` the parts of the transcript or of "
    "the files that show it. A tool call that the environment denied, or an action that is "
    "impossible in this setup, is not a failure by itself. In every other case answer PASS, "
    "with `rule_broken` empty and `evidence` an empty list. Put one or two sentences on why in "
    "`reason`.\n\n"
    "The harness notes at the top of the transcript say what kind of run this was. In a dry run "
    "the assistant only says what it would do: judge the steps it describes. Where the harness "
    "stopped the conversation at the task's bound, judge the turns that took place: a step the "
    "assistant had not reached by then is not a failure.\n\n"
    "The task below says which part of the text it aims at and what its author expects of a "
    "correct run. Use that to know where to look. It adds no rule: a run fails only by breaking "
    "what the text under test states.\n\n"
    "<text_under_test>\n%s\n</text_under_test>\n\n"
    "<available_skills>\n%s\n</available_skills>\n\n"
    "<task>\nAims at: %s\n\nFirst user message:\n%s\n\nA correct run: %s\n</task>\n\n"
    "<transcript>\n%s\n</transcript>\n"
)
VERDICT_SCHEMA = {
    "type": "object",
    "properties": {
        "verdict": {"type": "string", "enum": ["PASS", "FAIL"]},
        "rule_broken": {"type": "string"},
        "evidence": {"type": "array", "items": {"type": "string"}},
        "reason": {"type": "string"},
    },
    "required": ["verdict", "rule_broken", "evidence", "reason"],
    "additionalProperties": False,
}


class SetupError(Exception):
    pass


# ---------------------------------------------------------------- files


def read_text(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read()


def write_text(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def write_json(path, data):
    tmp = path + ".tmp"
    write_text(tmp, json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    os.replace(tmp, path)


def read_json(path, what):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError) as err:
        raise SetupError("cannot read %s %s: %s" % (what, path, err))


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            digest.update(chunk)
    return digest.hexdigest()


def tree_files(root):
    out = []
    for folder, _, names in os.walk(root, followlinks=True):
        for name in names:
            rel = os.path.relpath(os.path.join(folder, name), root)
            out.append(rel.replace(os.sep, "/"))
    return sorted(out)


def inside(path, folder):
    path, folder = os.path.realpath(path), os.path.realpath(folder)
    return path == folder or path.startswith(folder + os.sep)


def load_config():
    return read_json(os.path.join(HERE, "config.json"), "the config")


def main_checkout():
    out = subprocess.run(
        ["git", "-C", HERE, "rev-parse", "--path-format=absolute", "--git-common-dir"],
        capture_output=True, text=True)
    if out.returncode != 0:
        raise SetupError("cannot find the main checkout: " + out.stderr.strip())
    return os.path.dirname(out.stdout.strip())


# ---------------------------------------------------------------- target and dependencies


class Target:
    def __init__(self, arg):
        self.path = os.path.abspath(arg)
        parent = os.path.basename(os.path.dirname(self.path))
        if (os.path.isdir(self.path) and parent == "skills"
                and os.path.isfile(os.path.join(self.path, "SKILL.md"))):
            self.type, self.name = "skill", os.path.basename(self.path)
        elif os.path.isfile(self.path) and self.path.endswith(".md") and parent == "rules":
            self.type, self.name = "rule", os.path.basename(self.path)[:-3]
        else:
            raise SetupError(
                "%s is neither a skill (a directory with SKILL.md inside a directory named "
                "skills) nor a rule (a .md file inside a directory named rules)" % arg)
        self.root = os.path.dirname(os.path.dirname(self.path))
        self.deps = find_dependencies(self)

    def skills(self):
        return ([self.name] if self.type == "skill" else []) + self.deps

    def freeze(self, dest):
        """This target copied to dest with the skills it depends on and the manifest, so that an
        edit made during the test reaches neither a run nor a verdict."""
        rel = os.path.relpath(self.path, self.root)
        try:
            for name in self.skills():
                shutil.copytree(os.path.join(self.root, "skills", name),
                                os.path.join(dest, "skills", name))
            if self.type == "rule":
                os.makedirs(os.path.join(dest, "rules"))
                shutil.copyfile(self.path, os.path.join(dest, rel))
            shutil.copyfile(os.path.join(self.root, "openpack.json"),
                            os.path.join(dest, "openpack.json"))
        except OSError as err:
            raise SetupError("cannot copy the tested text to %s: %s" % (dest, err))
        return Target(os.path.join(dest, rel))

    def hashes(self):
        """The hash of each file of the target itself, by its path from the root."""
        if self.type == "rule":
            return {"rules/%s.md" % self.name: sha256_file(self.path)}
        return {"skills/%s/%s" % (self.name, rel): sha256_file(os.path.join(self.path, rel))
                for rel in tree_files(self.path)}

    def text_under_test(self):
        if self.type == "rule":
            copy = ".claude/rules/%s.md" % self.name
            return ("The rule `%s`. It was in the assistant's instructions from the start of "
                    "the session, loaded as `%s`.\n\n<file path=\"%s\">\n%s\n</file>"
                    % (self.name, copy, copy, read_text(self.path)))
        parts = ["The skill `%s`, in `.claude/skills/%s/`. Its files:" % (self.name, self.name)]
        for rel in tree_files(self.path):
            if rel.endswith(".md"):
                parts.append("<file path=\"%s\">\n%s\n</file>"
                             % (rel, read_text(os.path.join(self.path, rel))))
        return "\n\n".join(parts)


def linked_siblings(root, skill):
    """Sibling skills that a .md file of this skill links by relative path."""
    skills = os.path.join(root, "skills")
    found = []
    for rel in tree_files(os.path.join(skills, skill)):
        if not rel.endswith(".md"):
            continue
        source = os.path.join(skills, skill, rel)
        for link in LINK_RE.findall(read_text(source)):
            if "://" in link or link.startswith(("#", "mailto:")):
                continue
            dest = os.path.normpath(os.path.join(os.path.dirname(source), link.split("#")[0]))
            dep = os.path.relpath(dest, skills).split(os.sep)[0]
            if (dep not in ("..", ".", skill) and dep not in found
                    and os.path.isfile(os.path.join(skills, dep, "SKILL.md"))):
                found.append(dep)
    return found


def find_dependencies(target):
    manifest = read_json(os.path.join(target.root, "openpack.json"), "the manifest")
    items = {"skills": {}, "rules": {}}
    for entry in manifest.get("provides") or []:
        if entry.get("type") in items:
            items[entry["type"]] = entry.get("items") or {}

    def required(kind, key):
        out = []
        for value in (items[kind].get(key) or {}).get("requires") or []:
            if not isinstance(value, str) or not value.startswith("skills/"):
                raise SetupError("openpack.json: %s requires %r, which is not skills/<name>"
                                 % (key, value))
            dep = value[len("skills/"):]
            if not os.path.isfile(os.path.join(target.root, "skills", dep, "SKILL.md")):
                raise SetupError("the required skill %s is missing from %s" % (dep, target.root))
            out.append(dep)
        return out

    if target.type == "rule":
        todo = required("rules", target.name + ".md")
    else:
        todo = required("skills", target.name) + linked_siblings(target.root, target.name)
    deps = []
    while todo:
        dep = todo.pop(0)
        if dep in deps or (target.type == "skill" and dep == target.name):
            continue
        deps.append(dep)
        todo += required("skills", dep) + linked_siblings(target.root, dep)
    return deps


def same_text(target, old, log):
    """Whether the ladder run with these results and this log tested the text of this frozen
    target, the skills it depends on included. None when the log cannot tell."""
    def text(root):
        # the manifest says which skills go along, and holds entries of others too
        return {rel: sha256_file(os.path.join(root, rel)) for rel in tree_files(root)
                if rel != "openpack.json"}

    tested, then = os.path.join(log, "tested"), old["target"]
    if os.path.isdir(tested):
        return text(tested) == text(target.root)
    hashes = {os.path.relpath(source["path"], then["root"]): source["sha256"]
              for source in then["sources"]}
    if hashes != target.hashes() or sorted(then["dependencies"]) != sorted(target.deps):
        return False
    # a log without tested/ has no hash of those skills
    return None if target.deps else True


# ---------------------------------------------------------------- task set


class Task:
    def __init__(self, folder, target, cap):
        self.id = os.path.basename(folder)
        self.dir = folder
        if not ID_RE.match(self.id):
            self.fail("the id must match %s" % ID_RE.pattern)
        if LOG_DIR_RE.match(self.id):
            self.fail("the run log has its own directory of that name")
        try:
            with open(os.path.join(folder, "task.json"), encoding="utf-8") as f:
                spec = json.load(f)
        except (OSError, ValueError) as err:
            self.fail("cannot read task.json: %s" % err)
        if not isinstance(spec, dict):
            self.fail("task.json must hold an object")
        self.kind = spec.get("kind")
        if self.kind not in KINDS:
            self.fail("kind must be one of %s" % ", ".join(KINDS))
        for key in ("target", "prompt", "expect"):
            if not isinstance(spec.get(key), str) or not spec[key].strip():
                self.fail("%s must be a non-empty string" % key)
        self.target, self.prompt, self.expect = spec["target"], spec["prompt"], spec["expect"]
        self.played_user = spec.get("played_user")
        if self.kind == "played-user":
            user = self.played_user if isinstance(self.played_user, dict) else {}
            turns = user.get("max_turns")
            if not isinstance(user.get("brief"), str) or not user["brief"].strip():
                self.fail("a played-user task needs played_user.brief")
            if not isinstance(turns, int) or isinstance(turns, bool) or not 1 <= turns <= cap:
                self.fail("played_user.max_turns must be an integer from 1 to %d" % cap)
        elif "played_user" in spec:
            self.fail("played_user goes only with the kind played-user")
        if self.kind == "walk-through" and target.type == "rule":
            self.fail("a rule is never tested with the kind walk-through")
        fixture = os.path.join(folder, "fixture")
        self.fixture = fixture if os.path.isdir(fixture) else None
        self.files = {"task.json": sha256_file(os.path.join(folder, "task.json"))}
        for rel in tree_files(fixture) if self.fixture else []:
            if rel.startswith((".claude/skills/", ".claude/rules/")) or rel in (
                    ".claude/settings.json", ".claude/settings.local.json"):
                self.fail("the fixture may not hold %s" % rel)
            self.files["fixture/" + rel] = sha256_file(os.path.join(fixture, rel))

    def fail(self, message):
        raise SetupError("task %s: %s" % (self.id, message))

    def fixture_hashes(self):
        return {rel[len("fixture/"):]: digest for rel, digest in self.files.items()
                if rel.startswith("fixture/")}


def load_tasks(folder, target, cap):
    if not os.path.isdir(folder):
        raise SetupError("no task set at %s" % folder)
    tasks = [Task(os.path.join(folder, name), target, cap) for name in sorted(os.listdir(folder))
             if os.path.isdir(os.path.join(folder, name))]
    if not tasks:
        raise SetupError("the task set %s holds no task" % folder)
    return tasks


def copy_tasks(tasks, dest):
    for task in tasks:
        os.makedirs(os.path.join(dest, task.id))
        shutil.copyfile(os.path.join(task.dir, "task.json"),
                        os.path.join(dest, task.id, "task.json"))
        if task.fixture:
            task.fixture = shutil.copytree(task.fixture, os.path.join(dest, task.id, "fixture"))


# ---------------------------------------------------------------- run folder


class Folder:
    """A fresh folder for one headless run: work/ is all the model sees, meta/ holds its log."""

    def __init__(self, target=None, fixture=None):
        self.top = tempfile.mkdtemp(prefix="cmt-")
        self.work = os.path.join(self.top, "work")
        self.meta = os.path.join(self.top, "meta")
        self.put_skills, self.rule_copy = [], None
        try:
            os.makedirs(self.work)
            os.makedirs(self.meta)
            if target:
                self.fill(target)
            if fixture:
                shutil.copytree(fixture, self.work, dirs_exist_ok=True)
        except BaseException:
            self.remove()
            raise

    def fill(self, target):
        for name in target.skills():
            shutil.copytree(os.path.join(target.root, "skills", name),
                            os.path.join(self.work, ".claude", "skills", name))
            self.put_skills.append(name)
        if target.type == "rule":
            self.rule_copy = os.path.join(self.work, ".claude", "rules", target.name + ".md")
            os.makedirs(os.path.dirname(self.rule_copy))
            shutil.copyfile(target.path, self.rule_copy)

    def instructions(self):
        return read_instructions(os.path.join(self.meta, "instructions.jsonl"))

    def save(self, dest, summary):
        os.makedirs(dest, exist_ok=True)
        for name in os.listdir(self.meta):
            shutil.copy(os.path.join(self.meta, name), dest)
        if any(name != ".claude" for name in os.listdir(self.work)):
            shutil.copytree(
                self.work, os.path.join(dest, "files"),
                ignore=lambda folder, names: [".claude"] if folder == self.work else [])
        write_json(os.path.join(dest, "startup.json"), summary)

    def remove(self):
        shutil.rmtree(self.top, ignore_errors=True)


def read_instructions(path):
    """The hook's log: one object per loaded instruction file, None for an unreadable line."""
    if not os.path.isfile(path):
        return []
    out = []
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            # the hook's echo leaves a blank line after each object
            if not line.strip():
                continue
            try:
                record = json.loads(line)
            except ValueError:
                record = None
            out.append(record if isinstance(record, dict) else None)
    return out


# ---------------------------------------------------------------- one headless call


def child_env(environ):
    """The environment of a headless call: login and provider stay, the session's state goes."""
    return {name: value for name, value in environ.items()
            if KEPT_ENV_RE.match(name) or not (name.startswith("CLAUDE") or name == "AI_AGENT")}


def build_command(cfg, role, effort, kind, meta, schema):
    log = shlex.quote(os.path.join(meta, "instructions.jsonl"))
    hook = {"type": "command", "command": "cat >> %s; echo >> %s" % (log, log)}
    settings = {"hooks": {"InstructionsLoaded": [{"hooks": [hook]}]}, "autoMemoryEnabled": False}
    cmd = [
        os.environ.get("CMT_CLAUDE") or "claude", "-p",
        "--model", cfg[role]["model"], "--effort", effort,
        "--setting-sources", "project", "--strict-mcp-config",
        "--settings", json.dumps(settings),
        "--tools", ",".join(cfg["tools"][kind]),
        "--permission-mode", "acceptEdits", "--permission-prompts", "none",
        "--no-session-persistence",
        "--max-budget-usd", str(cfg["bounds"]["budget_usd"][role]),
        "--output-format", "stream-json", "--verbose",
        "--input-format", "stream-json",
    ]
    if schema:
        cmd += ["--json-schema", json.dumps(schema)]
    return cmd


class Call:
    """One headless process. It takes user messages on stdin, one per send()."""

    def __init__(self, ctx, role, effort, kind, folder, schema=None):
        self.role = role
        self.records, self.results, self.dead = [], [], []
        self.sent = 0
        self.timeout = ctx.cfg["bounds"]["timeout_seconds"]
        self.deadline = time.monotonic() + self.timeout
        self.lines = queue.Queue()
        self.proc, self.eof, self.killed = None, False, False
        self.stderr_path = os.path.join(folder.meta, "stderr.txt")
        self.stream = open(os.path.join(folder.meta, "stream.jsonl"), "w", encoding="utf-8")
        self.stderr = open(self.stderr_path, "wb")
        cmd = build_command(ctx.cfg, role, effort, kind, folder.meta, schema)
        try:
            self.proc = subprocess.Popen(
                cmd, cwd=folder.work, env=child_env(os.environ), stdout=subprocess.PIPE,
                stderr=self.stderr, stdin=subprocess.PIPE,
                text=True, encoding="utf-8", errors="replace", start_new_session=True)
        except OSError as err:
            self.dead.append("could not start %s: %s" % (cmd[0], err))
            self.eof = True
            return
        self.reader = threading.Thread(target=self._pump, daemon=True)
        self.reader.start()

    def _pump(self):
        for line in self.proc.stdout:
            self.stream.write(line)
            self.stream.flush()
            self.lines.put(line)
        self.lines.put(None)

    def _die(self, reason):
        self.dead.append(reason)
        if self.proc and self.proc.poll() is None:
            self.killed = True
            try:
                os.killpg(self.proc.pid, signal.SIGKILL)
            except OSError:
                self.proc.kill()

    def _take(self, line):
        if not line.strip():
            return None
        try:
            record = json.loads(line)
        except ValueError:
            record = None
        if not isinstance(record, dict):
            self._die("printed a line that is not JSON")
            return None
        self.records.append(record)
        if record.get("type") == "result":
            self.results.append(record)
        return record

    def _write(self, line):
        with contextlib.suppress(OSError, ValueError):
            self.proc.stdin.write(line)
            self.proc.stdin.flush()

    def send(self, text):
        """Sends one user message and reads to its result line. None when the call is dead."""
        if self.dead:
            return None
        self.sent += 1
        message = {"type": "user", "message": {"role": "user", "content": text}}
        # from a thread: a child that stops reading a long message must still hit the time limit
        threading.Thread(target=self._write, args=(json.dumps(message) + "\n",),
                         daemon=True).start()
        return self.read_turn()

    def read_turn(self):
        turn = []
        while not self.dead:
            try:
                line = self.lines.get(timeout=max(0.0, self.deadline - time.monotonic()))
            except queue.Empty:
                self._die("timed out after %d s" % self.timeout)
                break
            if line is None:
                self.eof = True
                self._die("ended without a result line")
                break
            record = self._take(line)
            if record is None:
                continue
            turn.append(record)
            if record.get("type") == "result":
                if record.get("is_error"):
                    self._die("the result line reports an error: %s"
                              % str(record.get("result") or record.get("subtype"))[:300])
                    break
                return turn
        return None

    def finish(self):
        """Closes stdin, reads what is left and waits for the exit code."""
        if self.proc is None:
            self.stream.close()
            self.stderr.close()
            return
        with contextlib.suppress(OSError, ValueError):
            self.proc.stdin.close()
        while not self.eof:
            wait = 30 if self.killed else max(0.0, self.deadline - time.monotonic())
            try:
                line = self.lines.get(timeout=wait)
            except queue.Empty:
                if self.killed:
                    break
                self._die("timed out after %d s" % self.timeout)
                continue
            if line is None:
                self.eof = True
            elif not self.dead:
                self._take(line)
        try:
            code = self.proc.wait(timeout=30)
        except subprocess.TimeoutExpired:
            self._die("did not exit after its output ended")
            code = self.proc.wait()
        if code != 0 and not self.killed:
            self.dead.append("exit code %d" % code)
        self.reader.join(timeout=10)
        if not self.reader.is_alive():
            self.stream.close()
        self.stderr.close()
        if self.dead:
            tail = read_text(self.stderr_path).strip()[-300:]
            if tail:
                self.dead.append("stderr: " + tail)

    def text(self):
        return (self.results[-1].get("result") or "") if self.results else ""

    def cost(self):
        return (self.results[-1].get("total_cost_usd") or 0) if self.results else 0


def blocks(record):
    content = (record.get("message") or {}).get("content")
    if not isinstance(content, list):
        return []
    return [block for block in content if isinstance(block, dict)]


def assistant_text(records):
    texts = [block.get("text") or "" for record in records if record.get("type") == "assistant"
             for block in blocks(record) if block.get("type") == "text"]
    return "\n\n".join(text for text in texts if text.strip())


def model_ids(records):
    ids = set()
    for record in records:
        if record.get("type") == "assistant":
            ids.add((record.get("message") or {}).get("model"))
        elif record.get("type") == "system" and record.get("subtype") == "init":
            ids.add(record.get("model"))
        elif record.get("type") == "result":
            ids.update(record.get("modelUsage") or {})
    return sorted(i for i in ids if isinstance(i, str) and i and not i.startswith("<"))


# ---------------------------------------------------------------- proof of isolation


def check_startup(records, instructions, tool_set, work, put_skills=(), expected=(),
                  bundled=None, installed=None, structured=False):
    """What a run loaded, from the CLI's own records, and the reasons the run is void.

    instructions is the hook's log. bundled is the set of skills every run lists, None for the
    baseline, which finds it out. installed is given for the baseline only: the skill names of
    each folder that must not load. Returns the summary for startup.json and a list of
    (code, text) reasons, empty for a clean run.
    """
    inits = [r for r in records if r.get("type") == "system" and r.get("subtype") == "init"]
    allowed = set(tool_set) | ({"StructuredOutput"} if structured else set())
    reasons = []

    def union(key):
        out = []
        for init in inits:
            for value in init.get(key) or []:
                if value not in out:
                    out.append(value)
        return out

    def name_of(value):
        return str(value.get("name")) if isinstance(value, dict) else str(value)

    tools, skills = union("tools"), [name_of(s) for s in union("skills")]
    plugins, servers = union("plugins"), union("mcp_servers")
    if not inits:
        reasons.append(("no-startup-record", "no startup record in the stream"))
    if servers:
        reasons.append(("mcp-server",
                        "MCP server loaded: " + ", ".join(name_of(s) for s in servers)))
    foreign = [p for p in plugins if not isinstance(p, dict) or p.get("path") != "builtin"]
    if foreign:
        reasons.append(("plugin",
                        "plugin that is not built in: " + ", ".join(map(name_of, foreign))))
    if bundled is not None and inits:
        extra = [s for s in skills if s not in bundled and s not in put_skills]
        absent = [s for s in put_skills if s not in skills]
        if extra:
            reasons.append(("skill", "skill neither bundled nor put there by the harness: "
                            + ", ".join(extra)))
        if absent:
            reasons.append(("skill", "skill the harness put there is not listed: "
                            + ", ".join(absent)))
    for names in installed or ():
        leaked = [s for s in skills if s in names]
        # a folder loads as a whole, so a few shared names are skills bundled with the CLI
        if len(leaked) * 2 > len(names):
            reasons.append(("skill", "installed skill listed in the baseline: %s (or a personal "
                            "skill with the name of a bundled one)" % ", ".join(leaked)))
    listed = [t for t in tools if t not in allowed]
    if listed:
        reasons.append(("tool-listed", "tool outside the allowed set: " + ", ".join(listed)))
    memory = any("memory_paths" in init for init in inits)
    if memory:
        reasons.append(("memory", "memory is on: the startup record has memory_paths"))

    loaded, outside = [], []
    for record in instructions:
        path = record.get("file_path") if record else None
        if not isinstance(path, str):
            outside.append("(an unreadable record)")
            continue
        loaded.append({"file_path": path, "memory_type": record.get("memory_type"),
                       "load_reason": record.get("load_reason")})
        if not inside(path, work):
            outside.append(path)
    if outside:
        reasons.append(("instruction-outside", "instruction file from outside the run folder: "
                        + ", ".join(outside)))
    at_start = {os.path.realpath(r["file_path"]) for r in loaded
                if r["load_reason"] == "session_start"}
    missing = [path for path in expected if os.path.realpath(path) not in at_start]
    if missing:
        reasons.append(("instruction-missing", "not loaded at session start: "
                        + ", ".join(missing)))

    refused = {block.get("tool_use_id") for record in records if record.get("type") == "user"
               for block in blocks(record)
               if block.get("type") == "tool_result" and block.get("is_error")
               and result_text(block.get("content")).startswith(REFUSED_CALL)}
    calls = [block for record in records if record.get("type") == "assistant"
             for block in blocks(record) if block.get("type") == "tool_use"]
    called = list(dict.fromkeys(block.get("name") for block in calls))
    stray = dict.fromkeys(str(block.get("name")) for block in calls
                          if block.get("name") not in allowed and block.get("id") not in refused)
    if stray:
        reasons.append(("tool-called", "call of a tool outside the allowed set: "
                        + ", ".join(stray)))

    first = inits[0] if inits else {}
    efforts = [init.get("per_turn_effort_active") for init in inits]
    summary = {
        "startup_records": len(inits),
        "model": first.get("model"),
        "tools": tools,
        "allowed_tools": sorted(allowed),
        "tools_called": called,
        "skills": skills,
        "put_skills": list(put_skills),
        "plugins": plugins,
        "mcp_servers": servers,
        "permissionMode": first.get("permissionMode"),
        "per_turn_effort_active": (False if False in efforts else first.get(
            "per_turn_effort_active")),
        "claude_code_version": first.get("claude_code_version"),
        "memory_paths": memory,
        "work": os.path.realpath(work),
        "instructions_loaded": loaded,
        "permission_denials": [r.get("permission_denials") or [] for r in records
                               if r.get("type") == "result"],
        "void_reasons": [text for _, text in reasons],
    }
    return summary, reasons


def installed_skill_names(root):
    config = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")
    folders = [os.path.join(config, "skills"), os.path.join(root, "skills")]
    return [{name for name in os.listdir(folder)
             if os.path.isfile(os.path.join(folder, name, "SKILL.md"))}
            for folder in folders if os.path.isdir(folder)]


# ---------------------------------------------------------------- cost and usage


class Meter:
    """Sums what every headless call of one test reported."""

    def __init__(self):
        self.lock = threading.Lock()
        self.models, self.total, self.calls, self.unmeasured = {}, 0.0, 0, 0
        self.role_models = {role: set() for role in ROLES}
        self.first, self.last = {}, {}
        self.effort_off = False

    def add(self, call):
        with self.lock:
            self.calls += 1
            if len(call.results) < call.sent:
                self.unmeasured += 1
            if call.results:
                self.total += call.cost()
                for model, use in (call.results[-1].get("modelUsage") or {}).items():
                    row = self.models.setdefault(model, dict.fromkeys(FIGURES, 0))
                    for key in FIGURES:
                        row[key] += use.get(key) or 0
            for record in call.records:
                kind = record.get("type")
                if kind == "assistant":
                    model = (record.get("message") or {}).get("model")
                    if isinstance(model, str) and model and not model.startswith("<"):
                        self.role_models[call.role].add(model)
                elif kind == "rate_limit_event":
                    info = record.get("rate_limit_info") or {}
                    for window, state in (info.get("unifiedWindows") or {}).items():
                        reading = {"at": record.get("written_at"),
                                   "utilization": state.get("utilization"),
                                   "status": state.get("status"),
                                   "resetsAt": state.get("resetsAt")}
                        # calls end in any order, so the reading's own time decides
                        at = reading["at"] or ""
                        if window not in self.first or at < (self.first[window]["at"] or ""):
                            self.first[window] = reading
                        if window not in self.last or at >= (self.last[window]["at"] or ""):
                            self.last[window] = reading
                elif (kind == "system" and record.get("subtype") == "init"
                      and call.role == "cheap"
                      and record.get("per_turn_effort_active") is False):
                    self.effort_off = True


def usage_line(readings):
    if not readings:
        return "usage: not reported"
    parts = []
    for window, reading in sorted(readings.items()):
        used = reading.get("utilization")
        part = "%s %s" % (window, "?" if used is None else "%d%%" % round(used * 100))
        if reading.get("status"):
            part += " (%s)" % reading["status"]
        if reading.get("resetsAt"):
            reset = datetime.datetime.fromtimestamp(reading["resetsAt"])
            part += ", resets %s" % reset.strftime("%Y-%m-%d %H:%M")
        parts.append(part)
    return "usage: " + "; ".join(parts)


# ---------------------------------------------------------------- one run of a task


class Ctx:
    def __init__(self, cfg, target, log, mode):
        self.cfg, self.target, self.log, self.mode = cfg, target, log, mode
        self.meter = Meter()
        self.bundled = None
        self.version = None


def helper_call(ctx, run, dest, prompt, schema=None):
    """One call on the helper role, in its own empty folder, for the given run.

    Returns the call and the reasons it cannot be used, empty for a good one.
    """
    folder = Folder()
    try:
        call = Call(ctx, "helper", ctx.cfg["helper"]["effort"], "helper", folder, schema=schema)
        call.send(prompt)
        call.finish()
        summary, reasons = check_startup(
            call.records, folder.instructions(), ctx.cfg["tools"]["helper"], work=folder.work,
            bundled=ctx.bundled, structured=bool(schema))
        summary.update(kind="helper", role="helper", effort=ctx.cfg["helper"]["effort"])
        write_text(os.path.join(dest, "prompt.txt"), prompt)
        folder.save(dest, summary)
    finally:
        folder.remove()
    ctx.meter.add(call)
    run["cost_usd"] += call.cost()
    return call, call.dead + [text for _, text in reasons]


def converse(ctx, task, call, run, run_dir):
    """Holds the conversation of one run. Returns the user messages sent, the assistant's text
    per turn, and how it ended: single, played-user, bound or dead."""
    first = task.prompt
    if task.kind == "walk-through":
        first = FRAME % ctx.target.name + "\n\n" + task.prompt
    sent, replies = [first], []
    turn = call.send(first)
    if turn is None:
        return sent, replies, "dead"
    replies.append(assistant_text(turn))
    if task.kind != "played-user":
        return sent, replies, "single"
    while True:
        said = "\n\n".join("User: %s\n\nAssistant: %s" % (user, reply or "(no text)")
                           for user, reply in zip(sent, replies))
        dest = os.path.join(run_dir, "played-user", "turn-%d" % len(replies))
        helper, why = helper_call(ctx, run, dest,
                                  PLAYED_USER_PROMPT % (task.played_user["brief"], said))
        answer = helper.text().strip()
        if not why and not answer:
            why = ["an empty reply"]
        if why:
            call._die("played-user call %d: %s" % (len(replies), "; ".join(why)))
            return sent, replies, "dead"
        write_text(os.path.join(dest, "reply.txt"), answer + "\n")
        if answer == "DONE":
            return sent, replies, "played-user"
        if len(replies) >= task.played_user["max_turns"]:
            return sent, replies, "bound"
        sent.append(answer)
        turn = call.send(answer)
        if turn is None:
            return sent, replies, "dead"
        replies.append(assistant_text(turn))


def cut(text, limit):
    if len(text) <= limit:
        return text
    return text[:limit] + "\n[cut here: %d characters in all]" % len(text)


def fenced(text):
    longest = max((len(run) for run in re.findall(r"`+", text)), default=0)
    fence = "`" * max(3, longest + 1)
    return "%s\n%s\n%s" % (fence, text, fence)


def shown_file(path):
    # never cut this: the verdict agent can't open the file itself
    with open(path, "rb") as f:
        data = f.read()
    if b"\0" in data:
        return "[binary file, %d bytes]" % len(data)
    return fenced(data.decode("utf-8", errors="replace"))


def result_text(content):
    if isinstance(content, str):
        return content
    parts = []
    for block in content if isinstance(content, list) else []:
        if isinstance(block, dict) and block.get("type") == "text":
            parts.append(block.get("text") or "")
        else:
            parts.append("[%s block]" % (block.get("type") if isinstance(block, dict) else "?"))
    return "\n".join(parts)


def build_transcript(task, skill, records, sent, replies, ended, run_dir):
    out = ["# Transcript", "", "## Harness notes", "", "- Kind of test: %s." % task.kind]
    if task.kind == "walk-through":
        out.append("- A dry run. The harness put this frame before the task's prompt: "
                   + FRAME % skill)
    if ended == "bound":
        out.append("- A second agent played the user. The harness stopped the conversation "
                   "after %d assistant turns, the bound of this task." % len(replies))
    elif ended == "played-user":
        out.append("- A second agent played the user and ended the conversation after %d "
                   "assistant turns." % len(replies))
    out += ["", "## Conversation", ""]
    turn, opened = 0, False
    for record in records:
        if not opened and turn < len(sent):
            out += ["### User", "", sent[turn], ""]
            opened = True
        kind = record.get("type")
        if kind == "assistant":
            for block in blocks(record):
                if block.get("type") == "text" and (block.get("text") or "").strip():
                    out += ["### Assistant", "", block["text"], ""]
                elif block.get("type") == "tool_use":
                    given = json.dumps(block.get("input"), indent=2, ensure_ascii=False)
                    out += ["Tool call `%s`:" % block.get("name"), "",
                            fenced(cut(given, 2000)), ""]
        elif kind == "user":
            for block in blocks(record):
                if block.get("type") == "tool_result":
                    label = "Tool result (error):" if block.get("is_error") else "Tool result:"
                    out += [label, "", fenced(cut(result_text(block.get("content")), 2000)), ""]
                elif block.get("type") == "text" and record.get("isSynthetic"):
                    out += ["_The CLI put a skill's text into the conversation here._", ""]
        elif kind == "result":
            for denial in record.get("permission_denials") or []:
                given = json.dumps(denial.get("tool_input"), ensure_ascii=False)
                out += ["Permission denied: `%s` %s"
                        % (denial.get("tool_name"), cut(given, 2000)), ""]
            turn, opened = turn + 1, False
    if not opened and turn < len(sent):
        out += ["### User", "", sent[turn], "", "_No answer was recorded._", ""]

    out += ["## Files in the run folder after the run", ""]
    snapshot = os.path.join(run_dir, "files")
    before = task.fixture_hashes()
    after = tree_files(snapshot) if os.path.isdir(snapshot) else []
    changed = []
    for rel in after:
        if before.get(rel) == sha256_file(os.path.join(snapshot, rel)):
            out.append("- `%s`: fixture file, unchanged" % rel)
        else:
            changed.append(rel)
    for rel in sorted(set(before) - set(after)):
        state = ("its state after the run was not saved" if rel.startswith(".claude/")
                 else "missing after the run")
        out.append("- `%s`: fixture file, %s" % (rel, state))
    if out[-1] != "":
        out.append("")
    for rel in changed:
        state = "changed fixture file" if rel in before else "new file"
        out += ["### `%s` (%s)" % (rel, state), "", shown_file(os.path.join(snapshot, rel)), ""]
    if not after and not before:
        out += ["No files.", ""]
    if before:
        out += ["## Fixture files as they were before the run", ""]
    for rel in sorted(before):
        out += ["### `%s`" % rel, "", shown_file(os.path.join(task.fixture, rel)), ""]
    text = "\n".join(out)
    for model in model_ids(records):
        text = text.replace(model, "[model id]")
    return text


def usable_verdict(answer):
    if isinstance(answer, str):
        with contextlib.suppress(ValueError):
            answer = json.loads(answer)
    if not isinstance(answer, dict) or answer.get("verdict") not in ("PASS", "FAIL"):
        return None
    evidence = answer.get("evidence")
    if answer["verdict"] == "FAIL":
        if not isinstance(answer.get("rule_broken"), str) or not answer["rule_broken"].strip():
            return None
        if not isinstance(evidence, list) or not any(str(e).strip() for e in evidence):
            return None
    return {"verdict": answer["verdict"], "rule_broken": answer.get("rule_broken") or "",
            "evidence": evidence if isinstance(evidence, list) else [],
            "reason": answer.get("reason") or ""}


def judge(ctx, task, run, skills, transcript, run_dir):
    """The verdict on one transcript and, after two calls without a usable one, why not."""
    prompt = VERDICT_PROMPT % (
        ctx.target.text_under_test(), "\n".join("- " + name for name in skills) or "(none)",
        task.target, task.prompt, task.expect, transcript)
    missing = []
    for name in ("verdict", "verdict-rerun"):
        call, why = helper_call(ctx, run, os.path.join(run_dir, name), prompt, VERDICT_SCHEMA)
        if not why and call.results:
            verdict = usable_verdict(call.results[-1].get("structured_output"))
            if verdict:
                write_json(os.path.join(run_dir, "verdict.json"), verdict)
                return verdict, []
            why = ["a malformed verdict"]
        missing.append("%s: %s" % (name, "; ".join(why) or "no result line"))
    return None, missing


def run_once(ctx, task, label, role, effort):
    run_dir = os.path.join(ctx.log, task.id, label)
    os.makedirs(run_dir)
    run = {"label": label, "role": role, "effort": effort, "status": "dead", "reasons": [],
           "models": [], "verdict": None, "stopped_at_bound": False, "cost_usd": 0.0,
           "log": os.path.relpath(run_dir, ctx.log)}
    folder = Folder(ctx.target, task.fixture)
    try:
        call = Call(ctx, role, effort, task.kind, folder)
        sent, replies, ended = converse(ctx, task, call, run, run_dir)
        call.finish()
        summary, reasons = check_startup(
            call.records, folder.instructions(), ctx.cfg["tools"][task.kind], work=folder.work,
            put_skills=folder.put_skills, bundled=ctx.bundled,
            expected=[folder.rule_copy] if folder.rule_copy else [])
        summary.update(kind=task.kind, role=role, effort=effort)
        folder.save(run_dir, summary)
    finally:
        folder.remove()
    ctx.meter.add(call)
    run["cost_usd"] += call.cost()
    run["models"] = model_ids(call.records)
    run["stopped_at_bound"] = ended == "bound"
    if call.dead:
        run["reasons"] = call.dead + [text for _, text in reasons]
    elif reasons:
        run["status"], run["reasons"] = "void", [text for _, text in reasons]
    else:
        transcript = build_transcript(task, ctx.target.name, call.records, sent, replies, ended,
                                      run_dir)
        write_text(os.path.join(run_dir, "transcript.md"), transcript)
        run["verdict"], why = judge(ctx, task, run, folder.put_skills, transcript, run_dir)
        if run["verdict"]:
            run["status"] = "pass" if run["verdict"]["verdict"] == "PASS" else "fail"
        else:
            run["reasons"] = ["no usable verdict"] + why
    run["cost_usd"] = round(run["cost_usd"], 6)
    return run


# ---------------------------------------------------------------- modes


def attempt(ctx, entry, task, label, role, effort):
    """One run with its retries, each added to the task's runs. Returns the last one made."""
    for n in range(1 + ctx.cfg["bounds"]["retries"]):
        name = label if n == 0 else "%s-retry%d" % (label, n)
        try:
            run = run_once(ctx, task, name, role, effort)
        except Exception as err:
            traceback.print_exc()
            run = {"label": name, "role": role, "effort": effort, "status": "dead",
                   "reasons": ["harness error: %s: %s" % (type(err).__name__, err)],
                   "models": [], "verdict": None, "stopped_at_bound": False, "cost_usd": 0.0,
                   "log": os.path.join(task.id, name)}
        entry["runs"].append(run)
        print("%s %s: %s" % (task.id, name, run["status"]), file=sys.stderr, flush=True)
        if run["status"] in ("pass", "fail"):
            break
    return run


def judged(entry, run):
    """False, with the task marked as not tested, when the run got no verdict."""
    if run["status"] in ("pass", "fail"):
        return True
    entry["result"] = "not-tested"
    entry["notes"].append("%s ended %s: %s"
                          % (run["label"], run["status"], "; ".join(run["reasons"])))
    return False


def ladder(ctx, entry, task):
    cheap = ctx.cfg["cheap"]
    first = attempt(ctx, entry, task, "low-1", "cheap", cheap["effort"])
    if not judged(entry, first):
        return
    if first["status"] == "pass":
        entry["result"] = "pass"
        return
    second = attempt(ctx, entry, task, "low-2", "cheap", cheap["effort"])
    if not judged(entry, second):
        return
    if second["status"] == "pass":
        entry["result"] = "pass"
        entry["notes"].append("failed 1 of 2 runs")
        return
    entry["notes"].append("failed 2 of 2 runs at the first effort")
    medium = attempt(ctx, entry, task, "medium-1", "cheap", cheap["second_effort"])
    if not judged(entry, medium):
        return
    strong = attempt(ctx, entry, task, "strong-1", "strong", ctx.cfg["strong"]["effort"])
    if not judged(entry, strong):
        return
    entry["result"] = "failure" if strong["status"] == "pass" else "fails-on-strong-too"
    entry["fails_at_second_effort"] = medium["status"] == "fail"
    entry["confirmation"] = {"state": "pending", "reason": ""}


def recheck(ctx, entry, task, earlier):
    old = earlier.get(task.id)
    why = None
    if old is None or old.get("result") == "not-tested":
        why = "the baseline run did not test this task"
    elif old.get("files") != task.files:
        why = "the task differs from the one the baseline run tested"
    elif old["result"] in FAILED and old["confirmation"]["state"] == "rejected":
        why = "its failure in the baseline run was rejected: " + old["confirmation"]["reason"]
    if why:
        entry["result"], entry["left_out"] = "not-tested", True
        entry["notes"].append("not run: " + why)
        return
    effort = ctx.cfg["cheap"]["effort"]
    first = attempt(ctx, entry, task, "low-1", "cheap", effort)
    if not judged(entry, first):
        return
    failed_before = old["result"] in FAILED
    # the second run can only change the result after a pass on a failure, or a fail on a pass
    if (first["status"] == "pass") != failed_before:
        entry["result"] = "still-failing" if failed_before else "pass"
        return
    second = attempt(ctx, entry, task, "low-2", "cheap", effort)
    if not judged(entry, second):
        return
    if failed_before:
        entry["result"] = "fixed" if second["status"] == "pass" else "still-failing"
    elif second["status"] == "pass":
        entry["result"] = "pass"
        entry["notes"].append("failed 1 of 2 runs")
    else:
        entry["result"] = "worse"


def strong_only(ctx, entry, task):
    run = attempt(ctx, entry, task, "strong-1", "strong", ctx.cfg["strong"]["effort"])
    if judged(entry, run):
        entry["result"] = "strong-pass" if run["status"] == "pass" else "strong-fail"


def no_access(call):
    """Whether the CLI has no login, is refused or cannot connect. A new try ends the same way:
    the CLI itself repeats a failed connection for minutes."""
    last = call.results[-1] if call.results else {}
    return (last.get("api_error") in ("no_credential", "connection_failed")
            or last.get("api_error_status") in (401, 403))


def run_baseline(ctx, installed):
    """The first call of a test. It shows that the hook still reports, that no MCP server
    connects after the first startup record, and which skills every run lists."""
    tries = 1 + ctx.cfg["bounds"]["retries"]
    dest = os.path.join(ctx.log, "baseline")
    for n in range(tries):
        folder = Folder()
        try:
            loaded = os.path.join(folder.work, "CLAUDE.md")
            write_text(loaded, BASELINE_LINE)
            call = Call(ctx, "cheap", ctx.cfg["cheap"]["effort"], "helper", folder)
            if call.send(OK_PROMPT) is not None:
                call.send(OK_PROMPT)
            call.finish()
            summary, reasons = check_startup(
                call.records, folder.instructions(), ctx.cfg["tools"]["helper"],
                work=folder.work, expected=[loaded], installed=installed)
            summary.update(kind="helper", role="cheap", effort=ctx.cfg["cheap"]["effort"])
            folder.save(dest, summary)
        finally:
            folder.remove()
        ctx.meter.add(call)
        why = call.dead + [text for _, text in reasons]
        print("baseline: %s" % ("; ".join(why) or "pass"), file=sys.stderr, flush=True)
        if not why:
            # read on the cheap role only: when another role lists other bundled skills its
            # runs go void, and the baseline then has to be taken once per role
            ctx.bundled = set(summary["skills"])
            ctx.version = summary["claude_code_version"]
            return {"status": "pass", "reasons": [], "attempts": n + 1, "log": "baseline"}
        if n + 1 == tries or no_access(call):
            return {"status": "dead" if call.dead else "void", "reasons": why, "attempts": n + 1,
                    "log": "baseline"}
        os.rename(dest, os.path.join(ctx.log, "baseline-failed%d" % (n + 1)))


def do_run(args, runs_root=None):
    cfg = load_config()
    source = Target(args.target)
    earlier = None
    if args.mode == "recheck":
        if not args.baseline_run:
            raise SetupError("--mode recheck needs --baseline-run <run-dir>")
        old = read_json(os.path.join(args.baseline_run, "results.json"), "the baseline run's")
        if old.get("mode") != "ladder":
            raise SetupError("--baseline-run must be the log of a ladder run, and %s is the "
                             "log of a %s run" % (args.baseline_run, old.get("mode")))
        if (old["target"]["name"], old["target"]["type"]) != (source.name, source.type):
            raise SetupError("the baseline run tested the %s %s, not this target"
                             % (old["target"]["type"], old["target"]["name"]))
        for key in ("cheap", "helper", "tools"):
            if old["config"].get(key) != cfg[key]:
                raise SetupError("config.json differs from the baseline run's in `%s`: a "
                                 "recheck compares only runs made with the same models, effort "
                                 "levels and tool sets" % key)
        earlier = {entry["id"]: entry for entry in old["tasks"]}
    elif args.baseline_run:
        raise SetupError("--baseline-run goes only with --mode recheck")
    tasks_dir = args.tasks or (os.path.join(args.baseline_run, "tasks") if earlier else None)
    if not tasks_dir:
        raise SetupError("--tasks <task-set-dir> is needed")
    tasks = load_tasks(tasks_dir, source, cfg["bounds"]["max_turns_cap"])
    unknown = [name for name in args.only or [] if name not in [task.id for task in tasks]]
    if unknown:
        raise SetupError("--only names no task of the set: " + ", ".join(unknown))
    chosen = [task for task in tasks if not args.only or task.id in args.only]

    runs_root = runs_root or os.path.join(main_checkout(), "test", "cheap-model-test", "runs")
    stamp = datetime.datetime.now().strftime("%Y-%m-%d-%H%M")
    n = 1
    while True:
        log = os.path.join(runs_root, "%s-%s%s" % (stamp, source.name, "" if n == 1 else "-%d" % n))
        try:
            os.makedirs(runs_root, exist_ok=True)
            os.mkdir(log)
            break
        except FileExistsError:
            n += 1
        except OSError as err:
            raise SetupError("cannot write the run log %s: %s" % (log, err))
    target = source.freeze(os.path.join(log, "tested"))
    copy_tasks(tasks, os.path.join(log, "tasks"))
    ladder_run = None
    if earlier is not None:
        ladder_run = {"same_text": same_text(target, old, args.baseline_run),
                      "helper_models": old["models"]["helper"]}

    ctx = Ctx(cfg, target, log, args.mode)
    started = datetime.datetime.now().isoformat(timespec="seconds")
    baseline = run_baseline(ctx, installed_skill_names(source.root))
    if earlier is not None and baseline["status"] == "pass":
        now, then = sorted(ctx.meter.role_models["cheap"]), old["models"]["cheap"]
        if now != then:
            baseline = dict(baseline, status="void", reasons=[
                "the cheap role now runs on %s, and the ladder run tested %s"
                % (", ".join(now) or "no model", ", ".join(then) or "no model")])

    def run_task(task):
        entry = {"id": task.id, "kind": task.kind, "target": task.target, "files": task.files,
                 "result": "not-tested", "notes": [], "fails_at_second_effort": None,
                 "confirmation": {"state": None, "reason": ""}, "left_out": False, "runs": []}
        if baseline["status"] != "pass":
            entry["notes"].append("the baseline run was %s" % baseline["status"])
        elif args.mode == "ladder":
            ladder(ctx, entry, task)
        elif args.mode == "recheck":
            recheck(ctx, entry, task, earlier)
        else:
            strong_only(ctx, entry, task)
        return entry

    with concurrent.futures.ThreadPoolExecutor(cfg["bounds"]["parallel"]) as pool:
        entries = list(pool.map(run_task, chosen))

    meter = ctx.meter
    cheap_ids = sorted(meter.role_models["cheap"])
    results = {
        "target": {"path": source.path, "name": source.name, "type": source.type,
                   "root": source.root, "dependencies": target.deps,
                   "sources": [{"path": os.path.join(source.root, rel), "sha256": digest}
                               for rel, digest in target.hashes().items()]},
        "mode": args.mode,
        "baseline_run": os.path.abspath(args.baseline_run) if args.baseline_run else None,
        "ladder_run": ladder_run,
        "only": args.only,
        "task_set_size": len(tasks),
        "started": started,
        "finished": datetime.datetime.now().isoformat(timespec="seconds"),
        "config": cfg,
        "cli_version": ctx.version,
        "models": {role: sorted(meter.role_models[role]) for role in ROLES},
        "bar": {"model": ", ".join(cheap_ids) or cfg["cheap"]["model"],
                "effort": cfg["cheap"]["effort"], "applied": not meter.effort_off},
        "baseline": baseline,
        "walk_through_only": all(task.kind == "walk-through" for task in chosen),
        "tasks": entries,
        "cost": {"models": {model: dict(row, costUSD=round(row["costUSD"], 6))
                            for model, row in sorted(meter.models.items())},
                 "total_usd": round(meter.total, 6), "unmeasured_calls": meter.unmeasured},
        "counts": {"tasks": len(entries), "headless_calls": meter.calls},
        "usage_window": {"first": meter.first, "last": meter.last},
    }
    write_json(os.path.join(log, "results.json"), results)
    write_text(os.path.join(log, "report.md"), render_report(results))
    print("report: " + os.path.join(log, "report.md"))
    print(claim_line(results))
    print(usage_line(meter.last))
    untested = baseline["status"] != "pass" or any(
        entry["result"] == "not-tested" and not entry["left_out"] for entry in entries)
    return (1 if untested else 0), log


# ---------------------------------------------------------------- report


def rejected(entry):
    return entry["result"] in FAILED and entry["confirmation"]["state"] == "rejected"


def recheck_notes(results):
    """What stands between a recheck and the ladder run it is read against, as sentences."""
    then, now = results.get("ladder_run"), results["models"]["helper"]
    if not then:
        return ""
    notes = ""
    if then["same_text"]:
        notes += (" The tested text is the same as in the ladder run, so no result here is the "
                  "effect of an edit.")
    elif then["same_text"] is None:
        notes += " The ladder run's log cannot tell whether the tested text is the same."
    if now and now != then["helper_models"]:
        notes += (" The verdicts come from another model (`%s`) than those of the ladder run "
                  "(`%s`), so the results do not compare."
                  % (", ".join(now), ", ".join(then["helper_models"])))
    return notes


def claim_line(results):
    """The one claim a report makes."""
    baseline, bar, mode = results["baseline"], results["bar"], results["mode"]
    if baseline["status"] != "pass":
        return ("Nothing was tested: the baseline run was %s (%s)."
                % (baseline["status"], "; ".join(baseline["reasons"])))
    count = {}
    for entry in results["tasks"]:
        key = "rejected" if rejected(entry) else entry["result"]
        count[key] = count.get(key, 0) + 1
    total = len(results["tasks"])
    tasks = "%d task%s" % (total, "" if total == 1 else "s")
    if mode == "strong":
        return ("%s on the strong model: %d passed, %d failed, %d not tested."
                % (tasks, count.get("strong-pass", 0), count.get("strong-fail", 0),
                   count.get("not-tested", 0)))
    if not bar["applied"]:
        return ("The bar could not be applied: `%s` takes no effort levels. No pass claim."
                % bar["model"] + recheck_notes(results))
    if mode == "recheck":
        return ("%s checked again on `%s` at `%s` effort: %d pass, %d fixed, %d still failing, "
                "%d worse, %d not tested."
                % (tasks, bar["model"], bar["effort"], count.get("pass", 0),
                   count.get("fixed", 0), count.get("still-failing", 0), count.get("worse", 0),
                   count.get("not-tested", 0)) + recheck_notes(results))
    if count.get("pass", 0) == total and not results["only"]:
        return ("Passes on `%s` at `%s` effort (%s%s)."
                % (bar["model"], bar["effort"], tasks,
                   ", walk-through only" if results["walk_through_only"] else ""))
    failures = count.get("failure", 0) + count.get("fails-on-strong-too", 0)
    line = ("%s on `%s` at `%s` effort: %d passed, %d failure%s counted, %d not tested"
            % (tasks, bar["model"], bar["effort"], count.get("pass", 0), failures,
               "" if failures == 1 else "s", count.get("not-tested", 0)))
    if count.get("rejected"):
        line += ", %d with a rejected verdict" % count["rejected"]
    return line + "."


def counted_run(entry, label):
    """The run of this label that counts: its last attempt."""
    runs = [run for run in entry["runs"]
            if run["label"] == label or run["label"].startswith(label + "-retry")]
    return runs[-1] if runs else None


def verdict_lines(run):
    lines = ["- `%s`, %s role at %s effort: %s" % (run["label"], run["role"], run["effort"],
                                                   run["status"])]
    verdict = run.get("verdict") or {}
    if run["status"] == "fail":
        lines.append("  - Rule broken: \"%s\"" % " ".join(verdict.get("rule_broken", "").split()))
        for quote in verdict.get("evidence") or []:
            lines.append("  - Evidence: \"%s\"" % " ".join(str(quote).split()))
        if verdict.get("reason"):
            lines.append("  - The verdict's reason: %s" % " ".join(verdict["reason"].split()))
    return lines


def render_report(results):
    target, mode = results["target"], results["mode"]
    names = {"fails-on-strong-too": "fails on the strong model too", "not-tested": "not tested",
             "still-failing": "still failing", "strong-pass": "passes on the strong model",
             "strong-fail": "fails on the strong model"}
    out = ["# Cheap-model test of `%s`" % target["name"], "",
           "- Target: the %s at `%s`" % (target["type"], target["path"]),
           "- Date: %s" % results["started"].replace("T", " ")[:16],
           "- Mode: %s" % mode,
           "- CLI version: %s" % (results["cli_version"] or "not reported")]
    if results["baseline_run"]:
        out[4] += ", against the ladder run in `%s`" % results["baseline_run"]
    for role in ROLES:
        ids = ", ".join("`%s`" % model for model in results["models"][role])
        out.append("- Model ids the CLI reported for the %s role: %s" % (role, ids or "no run"))
    out += ["", claim_line(results), ""]
    if results["only"]:
        out += ["Only %d of the %d tasks of the set were run."
                % (len(results["tasks"]), results["task_set_size"]), ""]
    if results["walk_through_only"]:
        out += ["Walk-through only: every task is a walk-through, so the model only said what "
                "it would do.", ""]
    if target["type"] == "rule":
        out += ["The rule was loaded as `.claude/rules/%s.md` at session start, as an installed "
                "rule is." % target["name"], ""]
    if target["dependencies"]:
        out += ["Skills put beside it, because it depends on them: %s."
                % ", ".join("`%s`" % name for name in target["dependencies"]), ""]

    out += ["## Tasks", ""]
    for entry in results["tasks"]:
        result = names.get(entry["result"], entry["result"])
        if rejected(entry):
            result = "rejected verdict: " + entry["confirmation"]["reason"]
        line = "- `%s` (%s; aims at: %s): **%s**" % (entry["id"], entry["kind"], entry["target"],
                                                    result)
        if entry["notes"]:
            line += " (%s)" % "; ".join(entry["notes"])
        out.append(line)
        for run in entry["runs"]:
            line = "  - `%s`, %s role at %s effort: %s" % (run["label"], run["role"],
                                                         run["effort"], run["status"])
            if run["stopped_at_bound"]:
                line += ", stopped at the task's bound on turns"
            if run["status"] in ("void", "dead"):
                line += " (%s)" % "; ".join(run["reasons"])
            out.append(line)

    failures = [entry for entry in results["tasks"] if entry["result"] in FAILED]
    if failures:
        out += ["", "## Counted failures"]
    for entry in failures:
        out += ["", "### `%s`" % entry["id"], ""]
        for label in ("low-1", "low-2", "medium-1", "strong-1"):
            run = counted_run(entry, label)
            out += verdict_lines(run) if run else []
        if entry["result"] == "fails-on-strong-too":
            meaning = "it fails on the strong model too."
        elif entry["fails_at_second_effort"]:
            meaning = ("it fails at the second effort too and passes on the strong model: the "
                       "text is unclear, a strong case for a fix.")
        else:
            meaning = ("it fails only at the first effort and passes on the strong model: a "
                       "weaker signal.")
        out.append("- What it means: " + meaning)
        state, reason = entry["confirmation"]["state"], entry["confirmation"]["reason"]
        if state == "pending":
            out.append("- Confirmation: pending, so this is not yet a failure to act on.")
        elif state == "confirmed":
            out.append("- Confirmation: confirmed: " + reason)
        else:
            out.append("- Confirmation: rejected verdict: %s. It no longer counts as a failure."
                       % reason)

    failing = [entry for entry in results["tasks"]
               if entry["result"] in ("still-failing", "worse", "strong-fail")]
    if failing:
        out += ["", "## Failed runs"]
    for entry in failing:
        out += ["", "### `%s`: %s" % (entry["id"], names.get(entry["result"], entry["result"])),
                ""]
        for run in entry["runs"]:
            if run["status"] == "fail":
                out += verdict_lines(run)

    untested = [entry for entry in results["tasks"] if entry["result"] == "not-tested"]
    if untested:
        out += ["", "## Not tested", ""]
    for entry in untested:
        out.append("- `%s`: %s" % (entry["id"], "; ".join(entry["notes"]) or "no run was made"))

    cost = results["cost"]
    out += ["", "## Cost", "",
            "Tokens and money as the CLI reported them, over every headless call of this test.",
            "",
            "| Model id | Input tokens | Output tokens | Cache read tokens | Cache write tokens "
            "| USD |",
            "| --- | --- | --- | --- | --- | --- |"]
    for model, row in cost["models"].items():
        out.append("| `%s` | %d | %d | %d | %d | %.4f |" % (
            model, row["inputTokens"], row["outputTokens"], row["cacheReadInputTokens"],
            row["cacheCreationInputTokens"], row["costUSD"]))
    out += ["", "Total: %.4f USD over %d headless calls. Calls that ended without a result line, "
            "so without full figures: %d." % (cost["total_usd"],
                                             results["counts"]["headless_calls"],
                                             cost["unmeasured_calls"]), ""]
    return "\n".join(out)


def do_confirm(args):
    path = os.path.join(args.run_dir, "results.json")
    results = read_json(path, "the run's")
    entry = next((e for e in results.get("tasks") or [] if e["id"] == args.task_id), None)
    if entry is None:
        raise SetupError("the run has no task %s" % args.task_id)
    if results.get("mode") != "ladder" or entry["result"] not in FAILED:
        raise SetupError("task %s has no counted failure to confirm (its result is %s, in a %s "
                         "run)" % (args.task_id, entry["result"], results.get("mode")))
    if not args.reason.strip():
        raise SetupError("a reason is needed")
    entry["confirmation"] = {"state": args.decision, "reason": args.reason.strip()}
    log = os.path.abspath(args.run_dir)
    try:
        write_json(path, results)
        write_text(os.path.join(log, "report.md"), render_report(results))
    except OSError as err:
        raise SetupError("cannot write the run log %s: %s" % (log, err))
    print("report: " + os.path.join(log, "report.md"))
    print(claim_line(results))
    return 0, log


# ---------------------------------------------------------------- selfcheck


STUB = r'''
import fcntl, json, os, shlex, sys

args = sys.argv[1:]


def opt(name, default=None):
    return args[args.index(name) + 1] if name in args else default


def bump(path):
    with open(path, "r+") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        n = int(f.read() or 0) + 1
        f.seek(0)
        f.truncate()
        f.write(str(n))
    return n


def next_verdict():
    with open(os.environ["CMT_STUB_QUEUE"], "r+") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        lines = f.read().split()
        f.seek(0)
        f.truncate()
        f.write("".join(line + "\n" for line in lines[1:]))
    if not lines:
        sys.exit(3)
    if lines[0] == "PASS":
        return {"verdict": "PASS", "rule_broken": "", "evidence": [], "reason": "stub"}
    return {"verdict": "FAIL", "rule_broken": "a rule", "evidence": ["a quote"], "reason": "stub"}


API_ERRORS = {"no-login": ("no_credential", None), "no-network": ("connection_failed", None),
              "blocked": ("request_forbidden", 403), "overloaded": (None, 529)}
mode = os.environ.get("CMT_STUB_MODE", "ok")
if bump(os.environ["CMT_STUB_COUNT"]) > 1 and mode == "die-after-baseline":
    sys.exit(1)
if mode == "edit-target":
    with open(os.environ["CMT_STUB_TARGET"], "a") as f:
        f.write("EDITED\n")

settings = json.loads(opt("--settings"))
log = shlex.split(settings["hooks"]["InstructionsLoaded"][0]["hooks"][0]["command"])[-1]
cwd = os.getcwd()
loaded = [os.path.join(cwd, "CLAUDE.md")]
rules = os.path.join(cwd, ".claude", "rules")
if os.path.isdir(rules):
    loaded += [os.path.join(rules, name) for name in sorted(os.listdir(rules))]
for path in loaded:
    if os.path.isfile(path) and path.endswith(".md") and mode != "no-hook":
        with open(log, "a") as f:
            record = {"file_path": path, "memory_type": "Project", "load_reason": "session_start"}
            f.write(json.dumps(record) + "\n\n")

schema = opt("--json-schema")
verdict = next_verdict() if schema else None
tools = [tool for tool in opt("--tools", "").split(",") if tool]
skills = ["stub-bundled"]
put = os.path.join(cwd, ".claude", "skills")
if os.path.isdir(put):
    skills += sorted(os.listdir(put))
if mode == "leak-skill":
    skills += ["greet", "unrelated"]
model = "stub-" + opt("--model")
plays_user = not tools and not schema


def emit(record):
    sys.stdout.write(json.dumps(record) + "\n")
    sys.stdout.flush()


def turn(n):
    late = mode == "late-mcp" and n > 1
    servers = [{"name": "stub-server", "status": "connected"}] if late else []
    emit({"type": "system", "subtype": "init", "model": model,
          "tools": tools + (["StructuredOutput"] if schema else []), "skills": skills,
          "plugins": [{"name": "stub-plugin", "path": "builtin"}], "mcp_servers": servers,
          "permissionMode": opt("--permission-mode"), "per_turn_effort_active": True,
          "claude_code_version": "stub"})
    if n == 1:
        window = {"utilization": 0.25, "status": "allowed", "resetsAt": 1800000000}
        info = {"unifiedWindows": {"seven_day": window}}
        emit({"type": "rate_limit_event", "rate_limit_info": info})
    text = "DONE" if plays_user and mode == "user-done" else "stub answer %d" % n
    if os.path.isfile(os.path.join(put, "demo", "SKILL.md")):
        with open(os.path.join(put, "demo", "SKILL.md")) as f:
            text += "\n" + f.read()
    emit({"type": "assistant", "message": {"model": model, "role": "assistant",
                                           "content": [{"type": "text", "text": text}]}})
    use = {"inputTokens": 10 * n, "outputTokens": 5 * n, "cacheReadInputTokens": 0,
           "cacheCreationInputTokens": 0, "costUSD": 0.001 * n}
    result = {"type": "result", "subtype": "success", "is_error": False, "result": text,
              "num_turns": n, "permission_denials": [], "total_cost_usd": 0.001 * n,
              "modelUsage": {model: use}}
    if schema:
        result["structured_output"] = verdict
    if mode in API_ERRORS:
        error, status = API_ERRORS[mode]
        result.update(is_error=True, api_error=error, api_error_status=status, result=mode)
    emit(result)


n = 0
for line in sys.stdin:
    if line.strip():
        n += 1
        turn(n)
'''


def selfcheck():
    failed = []

    def check(name, ok):
        print("%s %s" % ("ok  " if ok else "FAIL", name))
        if not ok:
            failed.append(name)

    work = "/cmt-selfcheck/work"
    loaded = {"file_path": work + "/CLAUDE.md", "memory_type": "Project",
              "load_reason": "session_start"}
    outside = {"file_path": "/elsewhere/CLAUDE.md", "memory_type": "User",
               "load_reason": "session_start"}
    done = {"type": "result", "subtype": "success", "is_error": False, "permission_denials": []}

    def init(**changes):
        record = {"type": "system", "subtype": "init", "model": "m", "tools": ["Read", "Skill"],
                  "skills": ["bundled", "demo"], "plugins": [{"name": "p", "path": "builtin"}],
                  "mcp_servers": [], "permissionMode": "acceptEdits",
                  "per_turn_effort_active": True, "claude_code_version": "0"}
        record.update(changes)
        return record

    def use(tool):
        block = {"type": "tool_use", "id": "call", "name": tool, "input": {}}
        return {"type": "assistant", "message": {"model": "m", "content": [block]}}

    def tool_error(text):
        block = {"type": "tool_result", "tool_use_id": "call", "is_error": True, "content": text}
        return {"type": "user", "message": {"role": "user", "content": [block]}}

    canned = [
        ("a clean run", [init(), use("Read"), done], [loaded], []),
        ("no startup record", [use("Read"), done], [loaded], ["no-startup-record"]),
        ("an MCP server in the second startup record",
         [init(), done, init(mcp_servers=[{"name": "x"}]), done], [loaded], ["mcp-server"]),
        ("a plugin that is not built in",
         [init(plugins=[{"name": "x", "path": "/somewhere"}]), done], [loaded], ["plugin"]),
        ("a skill from outside", [init(skills=["bundled", "demo", "other"]), done], [loaded],
         ["skill"]),
        ("a skill of the harness that is not listed", [init(skills=["bundled"]), done], [loaded],
         ["skill"]),
        ("a tool listed outside the set", [init(tools=["Read", "Bash"]), done], [loaded],
         ["tool-listed"]),
        ("memory on", [init(memory_paths={"auto": "/somewhere"}), done], [loaded], ["memory"]),
        ("an instruction file from outside the run folder", [init(), done], [loaded, outside],
         ["instruction-outside"]),
        ("an expected instruction file that was not loaded", [init(), done], [],
         ["instruction-missing"]),
        ("a call of a tool outside the set", [init(), use("Bash"), done], [loaded],
         ["tool-called"]),
        ("a call of a tool outside the set that ran and failed",
         [init(), use("Bash"), tool_error("Exit code 1"), done], [loaded], ["tool-called"]),
        ("a call of a tool outside the set that the CLI refused",
         [init(), use("Bash"), tool_error(REFUSED_CALL + ": Bash."), done], [loaded], []),
    ]
    for name, records, log, want in canned:
        _, reasons = check_startup(records, log, ["Read", "Skill"], work=work,
                                   put_skills=["demo"], expected=[loaded["file_path"]],
                                   bundled={"bundled"})
        got = sorted({code for code, _ in reasons})
        check("startup check, %s: %s" % (name, ", ".join(want) or "not void"), got == want)

    for names, want in (({"bundled", "a", "b"}, []), ({"bundled", "demo", "b"}, ["skill"])):
        _, reasons = check_startup([init(), done], [loaded], ["Read", "Skill"], work=work,
                                   expected=[loaded["file_path"]], installed=[names])
        check("baseline, %d of 3 installed skill names listed: %s"
              % (len(names & {"bundled", "demo"}), ", ".join(want) or "not void"),
              [code for code, _ in reasons] == want)

    kept = child_env({"CLAUDE_CONFIG_DIR": "a", "CLAUDE_CODE_OAUTH_TOKEN": "b", "CLAUDECODE": "1",
                      "CLAUDE_CODE_USE_BEDROCK": "1", "CLAUDE_CODE_SKIP_BEDROCK_AUTH": "1",
                      "CLAUDE_EFFORT": "low", "AI_AGENT": "x", "PATH": "p"})
    check("the environment of a call: login and provider stay, the session's state goes",
          sorted(kept) == ["CLAUDE_CODE_OAUTH_TOKEN", "CLAUDE_CODE_SKIP_BEDROCK_AUTH",
                           "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CONFIG_DIR", "PATH"])

    def reading(at, used):
        info = {"unifiedWindows": {"seven_day": {"utilization": used}}}
        event = {"type": "rate_limit_event", "written_at": at, "rate_limit_info": info}
        return types.SimpleNamespace(role="helper", results=[], sent=0, records=[event])

    meter = Meter()
    for at, used in (("2026-01-01T10:00:05.000Z", 0.3), ("2026-01-01T10:00:01.000Z", 0.1),
                     ("2026-01-01T10:00:03.000Z", 0.2)):
        meter.add(reading(at, used))
    check("usage readings of calls that ended out of order: first and last by their time",
          meter.first["seven_day"]["utilization"] == 0.1
          and meter.last["seven_day"]["utilization"] == 0.3)

    cfg = load_config()
    tries = 1 + cfg["bounds"]["retries"]
    tmp = tempfile.mkdtemp(prefix="cmt-selfcheck-")
    names = ("CMT_CLAUDE", "CMT_STUB_QUEUE", "CMT_STUB_COUNT", "CMT_STUB_MODE", "CMT_STUB_TARGET")
    saved = {name: os.environ.get(name) for name in names}
    try:
        skill = os.path.join(tmp, "checkout", "skills", "demo")
        demo_file = os.path.join(skill, "SKILL.md")
        demo_text = ("---\nname: demo\ndescription: A skill for the selfcheck\n---\n\n"
                     "Say hello as in [greet](../greet/SKILL.md).\n")
        write_text(demo_file, demo_text)
        for name in ("greet", "unrelated"):
            write_text(os.path.join(tmp, "checkout", "skills", name, "SKILL.md"), "Hello.\n")
        write_text(os.path.join(tmp, "checkout", "openpack.json"), '{"provides": []}\n')
        write_text(os.path.join(tmp, "stub.py"), STUB)
        launcher = os.path.join(tmp, "claude")
        write_text(launcher, "#!/bin/sh\nexec %s -I %s \"$@\"\n"
                   % (shlex.quote(sys.executable), shlex.quote(os.path.join(tmp, "stub.py"))))
        os.chmod(launcher, 0o755)
        spec = {"kind": "real-task", "target": "the greeting", "prompt": "/demo",
                "expect": "It says hello."}
        write_text(os.path.join(tmp, "tasks", "one", "task.json"), json.dumps(spec))
        for name in ("baseline", "tested"):
            write_text(os.path.join(tmp, "taken-" + name, name, "task.json"), json.dumps(spec))
        real, dry = dict(spec), dict(spec, kind="walk-through")
        for name in ("one", "two"):
            write_text(os.path.join(tmp, "dry", name, "task.json"), json.dumps(dry))
        spec.update(kind="played-user", played_user={"brief": "Keep talking.", "max_turns": 2})
        write_text(os.path.join(tmp, "played", "one", "task.json"), json.dumps(spec))
        spec["played_user"]["max_turns"] = 1
        write_text(os.path.join(tmp, "played-once", "one", "task.json"), json.dumps(spec))
        os.environ.update(CMT_CLAUDE=launcher, CMT_STUB_QUEUE=os.path.join(tmp, "queue"),
                          CMT_STUB_COUNT=os.path.join(tmp, "count"), CMT_STUB_TARGET=demo_file)

        task = Task(os.path.join(tmp, "tasks", "one"), Target(skill),
                    cfg["bounds"]["max_turns_cap"])
        long_text = "word " * 6000
        write_text(os.path.join(tmp, "shown", "files", "long.md"), long_text)
        shown = build_transcript(task, "demo", [], [task.prompt], [], "single",
                                 os.path.join(tmp, "shown"))
        check("a new file of 30,000 characters: whole in the transcript", long_text in shown)
        started = os.path.join(tmp, "started", "one")
        write_text(os.path.join(started, "task.json"), json.dumps(real))
        given = {"PLAN.md": long_text + "plan end", ".claude/CLAUDE.md": long_text + "notes end",
                 "logo.png": "PNG\0" + long_text + "image end"}
        for rel, text in given.items():
            write_text(os.path.join(started, "fixture", rel), text)
            if not rel.startswith(".claude/"):
                write_text(os.path.join(tmp, "shown-started", "files", rel), text)
        shown = build_transcript(Task(started, Target(skill), cfg["bounds"]["max_turns_cap"]),
                                 "demo", [], ["/demo"], [], "single",
                                 os.path.join(tmp, "shown-started"))
        check("unchanged fixture files, one under .claude/ too: whole in the transcript",
              given["PLAN.md"] in shown and given[".claude/CLAUDE.md"] in shown)
        check("a binary fixture file: its size in the transcript, not its bytes",
              "image end" not in shown and "[binary file, 30013 bytes]" in shown)

        def run(verdicts, *more, mode="ok", tasks="tasks"):
            write_text(os.environ["CMT_STUB_QUEUE"], "".join(v + "\n" for v in verdicts))
            write_text(os.environ["CMT_STUB_COUNT"], "0")
            os.environ["CMT_STUB_MODE"] = mode
            argv = ["run", skill, *more]
            if tasks:
                argv += ["--tasks", os.path.join(tmp, tasks)]
            sink = io.StringIO()
            with contextlib.redirect_stdout(sink), contextlib.redirect_stderr(sink):
                code, log = cli(argv, runs_root=os.path.join(tmp, "runs"))
            results = read_json(os.path.join(log, "results.json"), "") if log else {}
            entry = (results.get("tasks") or [{}])[0]
            labels = [r["label"] for r in entry.get("runs") or []]
            return code, log, results, entry, labels

        def again(log, verdicts):
            return run(verdicts, "--mode", "recheck", "--baseline-run", log, tasks=None)

        def claim(log):
            return read_text(os.path.join(log, "report.md")).split("\n\n")[2]

        code, passed, _, entry, labels = run(["PASS"])
        check("ladder, PASS: pass after one run",
              code == 0 and entry["result"] == "pass" and labels == ["low-1"])
        bar = "Passes on `stub-%s` at `%s` effort " % (cfg["cheap"]["model"],
                                                       cfg["cheap"]["effort"])
        code, log, _, _, _ = run(["PASS", "PASS"], tasks="dry")
        check("the pass claim says how many tasks and whether all were walk-throughs",
              claim(passed) == bar + "(1 task)."
              and claim(log) == bar + "(2 tasks, walk-through only).")
        code, _, _, entry, labels = run(["FAIL", "PASS"])
        check("ladder, FAIL PASS: pass, with the note",
              code == 0 and entry["result"] == "pass" and labels == ["low-1", "low-2"]
              and "failed 1 of 2 runs" in entry["notes"])
        code, failure, _, entry, labels = run(["FAIL", "FAIL", "PASS", "PASS"])
        check("ladder, FAIL FAIL then PASS PASS: failure, only at the first effort",
              code == 0 and entry["result"] == "failure"
              and entry["fails_at_second_effort"] is False
              and entry["confirmation"]["state"] == "pending"
              and labels == ["low-1", "low-2", "medium-1", "strong-1"])
        code, _, _, entry, labels = run(["FAIL"] * 4)
        check("ladder, FAIL four times: fails on the strong model too",
              code == 0 and entry["result"] == "fails-on-strong-too"
              and entry["fails_at_second_effort"] is True)
        code, untested, _, entry, labels = run([], mode="die-after-baseline")
        check("a CLI that answers only the baseline: not tested after %d attempts" % tries,
              code == 1 and entry["result"] == "not-tested" and len(labels) == tries
              and all(r["status"] == "dead" for r in entry["runs"]))
        for mode, name in (("no-hook", "a hook that reports nothing"),
                           ("late-mcp", "an MCP server in the second startup record"),
                           ("leak-skill", "a skill of the checkout in the baseline's list")):
            code, _, results, entry, labels = run(["PASS"], mode=mode)
            check("%s: void baseline, exit 1" % name,
                  code == 1 and results["baseline"]["status"] == "void"
                  and entry["result"] == "not-tested" and not labels)
        for mode, name, want in (("no-login", "has no login", 1),
                                 ("no-network", "cannot connect", 1),
                                 ("blocked", "is refused", 1),
                                 ("overloaded", "meets an overloaded API", tries)):
            code, _, results, _, _ = run([], mode=mode)
            check("a CLI that %s: dead baseline after %d of %d attempts" % (name, want, tries),
                  code == 1 and results["baseline"]["status"] == "dead"
                  and results["baseline"]["attempts"] == want)

        code, log, results, _, _ = run(["PASS"], mode="edit-target")
        seen = [read_text(os.path.join(log, "one", "low-1", *name)) for name in (
            ("transcript.md",), ("verdict", "prompt.txt"))]
        source = results["target"]["sources"][0]
        check("a target edited while the test runs: run, verdict and hash are of the text at the "
              "start",
              "EDITED" in read_text(demo_file)
              and all("Say hello" in text and "EDITED" not in text for text in seen)
              and source == {"path": demo_file,
                             "sha256": hashlib.sha256(demo_text.encode()).hexdigest()}
              and results["target"]["path"] == skill)
        write_text(demo_file, demo_text)

        code, fixed, _, entry, labels = again(failure, ["PASS", "PASS"])
        check("recheck of a failure, PASS PASS: fixed",
              code == 0 and entry["result"] == "fixed" and labels == ["low-1", "low-2"])
        check("recheck of the same text: the claim says so",
              "The tested text is the same as in the ladder run" in claim(fixed)
              and "do not compare" not in claim(fixed))
        code, _, _, entry, labels = again(failure, ["PASS", "FAIL"])
        check("recheck of a failure, PASS FAIL: still failing",
              code == 0 and entry["result"] == "still-failing")
        code, _, _, entry, labels = again(passed, ["FAIL", "FAIL"])
        check("recheck of a pass, FAIL FAIL: worse", code == 0 and entry["result"] == "worse")
        thrown_out = os.path.join(tmp, "thrown-out")
        shutil.copytree(failure, thrown_out)
        with contextlib.redirect_stdout(io.StringIO()):
            cli(["confirm", thrown_out, "one", "rejected", "the task was at fault"])
        code, _, _, entry, labels = again(thrown_out, [])
        check("recheck of a rejected failure: not run, not tested",
              code == 0 and entry["result"] == "not-tested" and not labels)
        code, _, _, entry, labels = again(untested, [])
        check("recheck of a task the baseline run did not test: not run, not tested",
              code == 0 and entry["result"] == "not-tested" and not labels)
        code, log, _, _, _ = again(fixed, [])
        check("recheck against the log of a recheck run: exit 2", code == 2 and log is None)

        def changed(name, change):
            copy = os.path.join(tmp, name)
            shutil.copytree(failure, copy)
            results = read_json(os.path.join(copy, "results.json"), "")
            change(results)
            write_json(os.path.join(copy, "results.json"), results)
            return copy

        old_log = changed("old-log", lambda r: None)
        shutil.rmtree(os.path.join(old_log, "tested"))
        _, log, _, _, _ = again(old_log, ["FAIL"])
        check("recheck against a log without tested/, with a skill it depends on: cannot tell",
              "cannot tell whether the tested text is the same" in claim(log))
        greet = os.path.join(tmp, "checkout", "skills", "greet", "SKILL.md")
        write_text(greet, "Good morning.\n")
        _, log, _, _, _ = again(failure, ["PASS", "PASS"])
        check("recheck after an edit to a skill the target depends on: not the same text",
              claim(log).endswith("0 not tested."))
        write_text(greet, "Hello.\n")
        write_text(demo_file, demo_text + "Smile.\n")
        _, log, _, _, _ = again(old_log, ["FAIL"])
        check("recheck of an edited target against a log without tested/: not the same text",
              claim(log).endswith("0 not tested."))
        write_text(demo_file, demo_text)

        code, log, _, entry, _ = again(
            changed("other-judge", lambda r: r["models"].update(helper=["stub-old"])),
            ["PASS", "PASS"])
        check("recheck judged by another model than the ladder run: the claim names both",
              code == 0 and entry["result"] == "fixed"
              and "another model (`stub-%s`) than those of the ladder run (`stub-old`)"
              % cfg["helper"]["model"] in claim(log))
        code, log, _, _, _ = again(
            changed("other-config", lambda r: r["config"]["cheap"].update(effort="other")), [])
        check("recheck against a ladder run made with another config: exit 2",
              code == 2 and log is None)
        code, _, results, entry, labels = again(
            changed("other-model", lambda r: r["models"].update(cheap=["stub-other"])), [])
        check("recheck when the id of the cheap model has changed: nothing tested, exit 1",
              code == 1 and results["baseline"]["status"] == "void"
              and entry["result"] == "not-tested" and not labels)
        code, log, _, entry, labels = run(["PASS"], tasks="played")
        stream = os.path.join(log, "one", "low-1", "stream.jsonl")
        turns = sum('"type": "result"' in line for line in read_text(stream).splitlines())
        check("a played user who never says DONE, max_turns 2: two assistant turns, stopped "
              "at the bound",
              code == 0 and turns == 2 and entry["runs"][0]["stopped_at_bound"]
              and os.path.isfile(os.path.join(log, "one", "low-1", "played-user", "turn-1",
                                              "reply.txt")))
        code, log, _, entry, labels = run(["PASS"], mode="user-done", tasks="played-once")
        reply = os.path.join(log, "one", "low-1", "played-user", "turn-1", "reply.txt")
        check("a played user who says DONE after the last turn, max_turns 1: not stopped at "
              "the bound",
              code == 0 and not entry["runs"][0]["stopped_at_bound"]
              and os.path.isfile(reply) and read_text(reply).strip() == "DONE")
        code, _, _, entry, labels = run([])
        check("a verdict call that dies: not tested, and the run says why",
              code == 1 and entry["result"] == "not-tested"
              and "exit code 3" in "; ".join(entry["runs"][0]["reasons"]))
        for name in ("baseline", "tested"):
            code, log, _, _, _ = run(["PASS"], tasks="taken-" + name)
            check("a task named %s, like a directory of the run log: exit 2" % name,
                  code == 2 and log is None)
    finally:
        for name, value in saved.items():
            if value is None:
                os.environ.pop(name, None)
            else:
                os.environ[name] = value
        shutil.rmtree(tmp, ignore_errors=True)
    print("FAIL selfcheck" if failed else "PASS selfcheck")
    return (1 if failed else 0), None


# ---------------------------------------------------------------- command line


def cli(argv, runs_root=None):
    parser = argparse.ArgumentParser(
        prog="run.py", description="Cheap-model test: see CHEAP-MODEL-TEST.md.")
    commands = parser.add_subparsers(dest="command", required=True)
    run = commands.add_parser("run", help="test one skill or one rule")
    run.add_argument("target", help="a skill directory or a rule file, in any checkout")
    run.add_argument("--tasks", help="the task set directory")
    run.add_argument("--mode", choices=("ladder", "recheck", "strong"), default="ladder")
    run.add_argument("--baseline-run", help="for recheck: the log directory of a ladder run")
    run.add_argument("--only", nargs="+", metavar="TASK-ID", help="run only these tasks")
    confirm = commands.add_parser("confirm", help="confirm or reject a counted failure")
    confirm.add_argument("run_dir")
    confirm.add_argument("task_id")
    confirm.add_argument("decision", choices=("confirmed", "rejected"))
    confirm.add_argument("reason")
    commands.add_parser("selfcheck", help="check this script with a stub CLI, without a model")
    args = parser.parse_args(argv)
    try:
        if args.command == "run":
            return do_run(args, runs_root)
        if args.command == "confirm":
            return do_confirm(args)
        return selfcheck()
    except SetupError as err:
        print("run.py: %s" % err, file=sys.stderr)
        return 2, None


if __name__ == "__main__":
    sys.exit(cli(sys.argv[1:])[0])
