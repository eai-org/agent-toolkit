#!/usr/bin/env python3
# The two lists a quality sweep keeps across sweeps (QUALITY-SWEEP.md): ideas.md and waiting.md
# in test/quality-sweep/runs/ of the main checkout.
# Usage: python3 -I records.py fold <prefix> <item>...
#        python3 -I records.py wait <item> <line>
#        python3 -I records.py idea <item>/<id> <high | medium | low> <what> <where> <why> <from>
# fold reads runs/<prefix>/items/<item>.json, whose `name` must be <item>. In ideas.md it removes
# the entries that `ideas_settled` names and adds each of `ideas` under the section of its value,
# unless an entry with the same key <item>/<id> is already there. In waiting.md it replaces the
# item's lines with `waiting`; an item file without that field leaves them alone. wait adds one
# line under an item in waiting.md, unless it is already there. idea adds one idea, as fold does.
# What somebody wrote into ideas.md by hand stays: another section, lines above the ideas of one.
# Prints one line per entry: ADDED, LISTED (already there), SETTLED or WAITING.
# Exit codes: 0 done, 2 usage error, or a file that cannot be read or used.

import contextlib
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
VALUES = ("high", "medium", "low")
PREFIX = re.compile(r"quality-sweep-[0-9]{8}-[0-9]{4}\Z")
NAME = re.compile(r"[a-z0-9]+(-[a-z0-9]+)*\Z")
IDEAS_HEAD = ["# Ideas", "",
              "What no quality sweep applies (QUALITY-SWEEP.md), most useful first.", ""]
WAITING_HEAD = ["# Waiting", "",
                "What waits for a later quality sweep (QUALITY-SWEEP.md), by item.", ""]


def fail(message):
    print("records.py: " + message, file=sys.stderr)
    sys.exit(2)


def main_checkout():
    def rev_parse(folder, *what):
        return subprocess.run(("git", "-C", folder, "rev-parse") + what, capture_output=True,
                              text=True)

    out = rev_parse(HERE, "--path-format=absolute", "--git-common-dir")
    if out.returncode != 0:
        fail("cannot find the main checkout: " + out.stderr.strip())
    common = out.stdout.strip()
    main = os.path.dirname(common)
    # in a submodule, or with the git directory elsewhere, that folder is not the main checkout
    top = rev_parse(main, "--show-toplevel")
    if (os.path.basename(common) != ".git" or top.returncode != 0
            or not os.path.samefile(top.stdout.rstrip("\n"), main)):
        fail("%s is not the .git folder of a main checkout: a sweep cannot run in a submodule "
             "or with the git directory elsewhere" % common)
    return main


def runs_folder():
    return os.path.join(main_checkout(), "test", "quality-sweep", "runs")


def one_line(text):
    return " ".join(str(text).split())


def read_sections(path, head):
    """The lines before the first `## ` heading, and the lines under each such heading."""
    if not os.path.exists(path):
        return list(head), {}
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.read().splitlines()
    except (OSError, ValueError) as err:
        fail("cannot read %s: %s" % (path, err))
    top, sections, current = [], {}, None
    for line in lines:
        if line.startswith("## "):
            current = sections.setdefault(line[3:].strip(), [])
        elif current is None:
            top.append(line)
        else:
            current.append(line)
    return top, sections


def write_sections(path, top, sections, order):
    out = list(top)
    while out and not out[-1].strip():
        out.pop()
    for name in order:
        body = list(sections.get(name, []))
        while body and not body[-1].strip():
            body.pop()
        while body and not body[0].strip():
            body.pop(0)
        out += ["", "## " + name] + ([""] + body if body else [])
    # the list is in a file of another name until all of it is written: git keeps no copy of
    # the list, so a write that stops halfway must not have emptied it. A list that is a link
    # stays one
    path = os.path.realpath(path)
    unfinished = path + ".tmp"
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        if os.path.exists(path):
            # the rename below would replace a read-only list too
            open(path, "a").close()
        with open(unfinished, "w", encoding="utf-8") as f:
            f.write("\n".join(out) + "\n")
        os.replace(unfinished, path)
    except OSError as err:
        with contextlib.suppress(OSError):
            os.remove(unfinished)
        fail("cannot write %s: %s" % (path, err))


def filled(sections):
    return [name for name, lines in sections.items() if any(line.strip() for line in lines)]


def entries(lines):
    """The ideas of one section: (key, the lines of the entry) in order. Lines above the first
    idea come first, under the key None."""
    found = []
    for line in lines:
        match = re.match(r"- \*\*([^*]+)\*\*", line)
        if match:
            found.append((match.group(1), [line]))
        elif line.strip():
            if not found:
                found.append((None, []))
            found[-1][1].append(line)
    return found


def load_item(path, name):
    try:
        with open(path, encoding="utf-8") as f:
            item = json.load(f)
    except (OSError, ValueError) as err:
        fail("cannot read %s: %s" % (path, err))
    # under another name the fold would replace the waiting lines of that other item
    if not isinstance(item, dict) or item.get("name") != name:
        fail("cannot use %s: its name must be %s" % (path, name))
    for key in ("ideas", "ideas_settled", "waiting"):
        # an empty value has to be a list too: an empty text as `waiting` would remove the
        # item's lines
        if item.get(key) is not None and not isinstance(item[key], list):
            fail("cannot use %s: %s must be a list" % (path, key))
    for key in ("ideas_settled", "waiting"):
        if not all(isinstance(entry, str) and entry.strip() for entry in item.get(key) or []):
            fail("cannot use %s: each entry of %s must be a text" % (path, key))
    for idea in item.get("ideas") or []:
        if not usable(idea):
            fail("cannot use %s: an idea needs a kebab-case id, a value among %s, and the "
                 "texts what, where, why and from" % (path, ", ".join(VALUES)))
    return item


def usable(idea):
    return (isinstance(idea, dict) and NAME.match(str(idea.get("id") or ""))
            and idea.get("value") in VALUES
            and all(isinstance(idea.get(key), str) and idea[key].strip()
                    for key in ("what", "where", "why", "from")))


def fold(prefix, names):
    runs = runs_folder()
    items = [load_item(os.path.join(runs, prefix, "items", name + ".json"), name)
             for name in names]
    add_ideas(runs, items)

    waiting_path = os.path.join(runs, "waiting.md")
    top, sections = read_sections(waiting_path, WAITING_HEAD)
    for item in items:
        if item.get("waiting") is None:
            continue
        lines = ["- " + one_line(line) for line in item["waiting"]]
        if lines:
            sections[item["name"]] = lines
            for line in lines:
                print("WAITING %s: %s" % (item["name"], line[2:]))
        else:
            sections.pop(item["name"], None)
    write_sections(waiting_path, top, sections, filled(sections))


def add_ideas(runs, items):
    ideas_path = os.path.join(runs, "ideas.md")
    top, sections = read_sections(ideas_path, IDEAS_HEAD)
    titles = [value.capitalize() for value in VALUES]
    listed = {title: entries(sections.get(title, [])) for title in titles}
    settled = {key for item in items for key in item.get("ideas_settled") or []}
    for title in titles:
        for key, _ in listed[title]:
            if key in settled:
                print("SETTLED " + key)
        listed[title] = [entry for entry in listed[title] if entry[0] not in settled]
    for item in items:
        for idea in item.get("ideas") or []:
            key = "%s/%s" % (item["name"], idea["id"])
            if any(key == have for title in titles for have, _ in listed[title]):
                print("LISTED " + key)
                continue
            listed[idea["value"].capitalize()].append((key, [
                "- **%s**: %s" % (key, one_line(idea["what"])),
                "  - Where: " + one_line(idea["where"]),
                "  - Why: " + one_line(idea["why"]),
                "  - From: " + one_line(idea["from"])]))
            print("ADDED " + key)
    for title in titles:
        sections[title] = [line for key, lines in listed[title]
                           for line in lines + ([""] if key is None else [])]
    others = [name for name in filled(sections) if name not in titles]
    write_sections(ideas_path, top, sections, titles + others)


def wait(name, line):
    path = os.path.join(runs_folder(), "waiting.md")
    top, sections = read_sections(path, WAITING_HEAD)
    entry = "- " + one_line(line)
    have = [old for old in sections.get(name, []) if old.strip()]
    if entry not in have:
        have.append(entry)
    sections[name] = have
    write_sections(path, top, sections, filled(sections))
    print("WAITING %s: %s" % (name, entry[2:]))


def main(argv):
    # a text may hold what the caller's locale cannot print
    sys.stdout.reconfigure(encoding="utf-8")
    if len(argv) >= 3 and argv[0] == "fold" and PREFIX.match(argv[1]) and all(
            NAME.match(name) for name in argv[2:]):
        fold(argv[1], argv[2:])
    elif len(argv) == 3 and argv[0] == "wait" and NAME.match(argv[1]) and argv[2].strip():
        wait(argv[1], argv[2])
    elif len(argv) == 7 and argv[0] == "idea" and argv[1].count("/") == 1:
        name, ident = argv[1].split("/")
        idea = dict(zip(("id", "value", "what", "where", "why", "from"), [ident] + argv[2:]))
        if not NAME.match(name) or not usable(idea):
            fail("an idea needs <item>/<id> in kebab-case, a value among %s, and the texts "
                 "what, where, why and from" % ", ".join(VALUES))
        add_ideas(runs_folder(), [{"name": name, "ideas": [idea]}])
    else:
        fail("usage: records.py fold <quality-sweep-YYYYMMDD-HHmm> <item>... | "
             "wait <item> <line> | idea <item>/<id> <value> <what> <where> <why> <from>")


if __name__ == "__main__":
    main(sys.argv[1:])
