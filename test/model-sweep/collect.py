#!/usr/bin/env python3
# Word counts and report tables of a sweep. The prefix says which sweep it is:
# sweep-<YYYYMMDD-HHmm> is a model sweep (MODEL-SWEEP.md), quality-sweep-<YYYYMMDD-HHmm> a quality
# sweep (QUALITY-SWEEP.md).
# Usage: python3 -I collect.py words <skill-dir | rule-file>
#        python3 -I collect.py report <prefix>
# words prints one number: the words that ASCII whitespace keeps apart in every .md file of the
# skill's directory, or in the rule's file. report reads the items/*.json of the sweep's run log
# in the main checkout, test/model-sweep/runs/<prefix>/ or test/quality-sweep/runs/<prefix>/, and
# the results.json of each cheap-model test run they name, and prints the tables Changed, Cost
# and Usage window as markdown. An item of a quality sweep may also have the type workflow-band,
# and report skips the fields of an item that it does not use. It writes no file.
# Exit codes: 0 done, 2 usage error, or an item file or results.json that cannot be read or used.

import glob
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TYPES = ("skill", "rule", "docs", "defect-fix", "install-scripts")
# per kind of sweep: how its prefix starts, its folder under test/, the types of its items
SWEEPS = (("sweep-", "model-sweep", TYPES),
          ("quality-sweep-", "quality-sweep", TYPES + ("workflow-band",)))
FAILED = ("failure", "fails-on-strong-too")
FIGURES = ("inputTokens", "outputTokens", "cacheReadInputTokens", "cacheCreationInputTokens",
           "costUSD")


def fail(message):
    print("collect.py: " + message, file=sys.stderr)
    sys.exit(2)


def count_words(path):
    if os.path.isdir(path):
        files = sorted(os.path.join(folder, name) for folder, _, names in os.walk(path)
                       for name in names if name.endswith(".md"))
    elif os.path.isfile(path):
        files = [path]
    else:
        fail("neither a skill directory nor a rule file: " + path)
    texts = []
    for name in files:
        try:
            with open(name, "rb") as f:
                texts.append(f.read())
        except OSError as err:
            fail("cannot read %s: %s" % (name, err))
    # the newline keeps the last word of a file apart from the first word of the next one.
    # `wc -w` would count differently from one locale and one machine to the next
    return len(b"\n".join(texts).split())


def sweep_of(prefix):
    """The folder under test/ that holds the run logs of this sweep, and the types of its items."""
    for start, folder, types in SWEEPS:
        if re.fullmatch(re.escape(start) + "[0-9]{8}-[0-9]{4}", prefix):
            return folder, types
    fail("the prefix must look like sweep-YYYYMMDD-HHmm or quality-sweep-YYYYMMDD-HHmm: "
         + prefix)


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


def load(path, check):
    """The JSON object in a file. check returns what is wrong with it, or None."""
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError) as err:
        fail("cannot read %s: %s" % (path, err))
    wrong = "it does not hold an object" if not isinstance(data, dict) else check(data)
    if wrong:
        fail("cannot use %s: %s" % (path, wrong))
    return data


def run_folders(runs):
    folders = [runs.get("before"), runs.get("after")] + (runs.get("other") or [])
    return [folder for folder in folders if folder]


def check_item(item, types):
    if not isinstance(item.get("name"), str) or item.get("type") not in types:
        return "it needs a name and a type among " + ", ".join(types)
    if item["type"] in ("skill", "rule"):
        for key in ("words_before", "words_after"):
            if not isinstance(item.get(key), int):
                return "a %s needs the number %s" % (item["type"], key)
    runs = item.get("test_runs") or {}
    if not isinstance(runs, dict) or not isinstance(runs.get("other") or [], list):
        return "test_runs must be an object, and its field other a list"
    if not all(isinstance(folder, str) for folder in run_folders(runs)):
        return "a run in test_runs must be the path of its run log"
    if not isinstance(item.get("agent_usage") or {}, dict):
        return "agent_usage must be an object or null"
    return None


def number(value):
    """Whether a figure is missing, which is fine, or a number that can be added and printed:
    one far beyond any real figure would overflow there."""
    return value is None or (isinstance(value, (int, float)) and not isinstance(value, bool)
                             and -1e15 < value < 1e15)


def check_results(results):
    for key in ("tasks", "task_set_size", "cost", "counts", "usage_window", "started"):
        if key not in results:
            return "it has no " + key
    tasks, cost, window = results["tasks"], results["cost"], results["usage_window"]
    if not isinstance(tasks, list) or not all(
            isinstance(task, dict) and isinstance(task.get("id"), str)
            and isinstance(task.get("result"), str)
            and isinstance(task.get("confirmation") or {}, dict) for task in tasks):
        return "tasks must be a list, and each task an object with an id and a result"
    if not isinstance(results["task_set_size"], int) or not isinstance(results["started"], str):
        return "task_set_size must be a number and started a time"
    if not isinstance(cost, dict) or not isinstance(cost.get("models"), dict) or not all(
            isinstance(row, dict) for row in cost["models"].values()):
        return "cost must be an object, and its field models one object per model id"
    if not isinstance(results["counts"], dict) or not isinstance(results.get("bar") or {}, dict):
        return "counts and bar must be objects"
    figures = [cost.get("total_usd"), cost.get("unmeasured_calls"),
               results["counts"].get("headless_calls")]
    figures += [row.get(key) for row in cost["models"].values() for key in FIGURES]
    if not all(number(figure) for figure in figures):
        return "each figure of cost and counts that the report adds up must be a number"
    if not isinstance(window, dict):
        return "usage_window must be an object"
    for end in ("first", "last"):
        readings = window.get(end) or {}
        if not isinstance(readings, dict) or not all(
                isinstance(reading, dict) for reading in readings.values()):
            return "%s in usage_window must hold one reading per window" % end
        if not all(isinstance(reading.get("at") or "", str)
                   and number(reading.get("utilization")) for reading in readings.values()):
            return "in a reading of usage_window, at must be a time and utilization a number"
    return None


def passing(results):
    """'x of y tasks pass' for one test run, y being the whole task set, with what is missing."""
    if results is None:
        return "not tested"
    if not results:
        return "test did not finish"
    if not (results.get("bar") or {}).get("applied", True):
        return "the bar could not be applied"
    passed, untested = 0, []
    for task in results["tasks"]:
        thrown_out = (task["result"] in FAILED
                      and (task.get("confirmation") or {}).get("state") == "rejected")
        if task["result"] in ("pass", "fixed"):
            passed += 1
        elif task["result"] == "not-tested" or thrown_out:
            untested.append(task["id"])
    size = results["task_set_size"]
    missing = []
    if size > len(results["tasks"]):
        missing.append("%d not run" % (size - len(results["tasks"])))
    if untested:
        missing.append("not tested: " + ", ".join(untested))
    text = "%d of %d tasks pass" % (passed, size)
    if missing:
        text += " (%s)" % "; ".join(missing)
    return text


def add_cost(total, results):
    for model, row in results["cost"]["models"].items():
        mine = total.setdefault(model, dict.fromkeys(FIGURES, 0))
        for key in FIGURES:
            mine[key] += row.get(key) or 0


def cost_cell(models):
    cells = ["`%s`: %d in, %d out, %d cache read, %d cache write, %.4f USD" % (
        model, row["inputTokens"], row["outputTokens"], row["cacheReadInputTokens"],
        row["cacheCreationInputTokens"], row["costUSD"]) for model, row in sorted(models.items())]
    return "<br>".join(cells) or "no test run"


def report(prefix):
    sweep, types = sweep_of(prefix)
    main = main_checkout()
    item_files = os.path.join(main, "test", sweep, "runs", prefix, "items")
    paths = sorted(glob.glob(os.path.join(glob.escape(item_files), "*.json")))
    if not paths:
        fail("no item file under test/%s/runs/%s/items/ in %s" % (sweep, prefix, main))
    items = [load(path, lambda item: check_item(item, types)) for path in paths]
    runs = {}

    def where(folder):
        """One spelling per run log, however an item file names it."""
        return os.path.realpath(os.path.join(main, folder))

    def results_of(folder):
        """None for no folder, an empty object for the log of a killed test."""
        if not folder:
            return None
        folder = where(folder)
        if folder not in runs:
            path = os.path.join(folder, "results.json")
            if os.path.isdir(folder) and not os.path.exists(path):
                return {}
            runs[folder] = load(path, check_results)
        return runs[folder]

    unfinished = []
    for item in items:
        named = item.get("test_runs") or {}
        item["before"], item["after"] = results_of(named.get("before")), results_of(
            named.get("after"))
        item["runs"], seen = [], set()
        for folder in run_folders(named):
            if where(folder) in seen:
                continue
            seen.add(where(folder))
            results = results_of(folder)
            if not results:
                unfinished.append("`%s`: %s" % (item["name"], folder))
            else:
                item["runs"].append(results)

    out = ["## Changed", ""]
    tested = [item for item in items if item.get("changed") and item["type"] in ("skill", "rule")]
    tested.sort(key=lambda item: item["words_before"] - item["words_after"])
    for item in tested:
        line = "- `%s`: %d → %d words (%+d); cheap-model test: %s → %s" % (
            item["name"], item["words_before"], item["words_after"],
            item["words_after"] - item["words_before"], passing(item["before"]),
            passing(item["after"]))
        if item.get("walk_through_only"):
            line += "; walk-through only"
        out.append("%s; %s" % (line, item.get("pr") or "no PR"))
    for item in items:
        if item.get("changed") and item["type"] not in ("skill", "rule"):
            out.append("- `%s`: %s" % (item["name"], item.get("pr") or "no PR"))
    if out[-1] == "":
        out.append("Nothing changed.")

    out += ["", "## Cost", "",
            "Tokens and money as the CLI reported them for the test runs. The agent's own use "
            "is the figure its item file holds.", "",
            "| Item | Tasks | Headless calls | Per model id | Total USD | Agent tokens |",
            "| --- | --- | --- | --- | --- | --- |"]
    unmeasured = []
    for item in items:
        models, calls, total, missing = {}, 0, 0.0, 0
        for results in item["runs"]:
            add_cost(models, results)
            calls += results["counts"].get("headless_calls") or 0
            total += results["cost"].get("total_usd") or 0
            missing += results["cost"].get("unmeasured_calls") or 0
        if missing:
            unmeasured.append("%s %d" % (item["name"], missing))
        tasks = {task["id"] for results in item["runs"] for task in results["tasks"]}
        agent = (item.get("agent_usage") or {}).get("tokens")
        out.append("| `%s` | %d | %d | %s | %.4f | %s |" % (
            item["name"], len(tasks), calls, cost_cell(models), total,
            agent if isinstance(agent, int) else "not measured"))
    # a run that two items name counts once in the totals
    models = {}
    for results in runs.values():
        add_cost(models, results)
    agents = [(item.get("agent_usage") or {}).get("tokens") for item in items]
    measured = [tokens for tokens in agents if isinstance(tokens, int)]
    agent_total = str(sum(measured)) if measured else "not measured"
    if measured and len(measured) < len(agents):
        agent_total += " (%d not measured)" % (len(agents) - len(measured))
    out.append("| Total | | %d | %s | %.4f | %s |" % (
        sum(results["counts"].get("headless_calls") or 0 for results in runs.values()),
        cost_cell(models),
        sum(results["cost"].get("total_usd") or 0 for results in runs.values()), agent_total))
    out += ["", "Calls that ended without a result line, so without full figures: %s."
            % (", ".join(unmeasured) or "none")]
    if unfinished:
        out += ["", "Tests that did not finish, so without any figures: %s."
                % ", ".join(dict.fromkeys(unfinished))]

    out += ["", "## Usage window", ""]
    ordered = sorted(runs.values(), key=lambda results: results["started"])
    first, last = {}, {}

    def at(reading):
        return reading.get("at") or ""

    # runs overlap, so the reading's own time decides, not the order the runs started in
    for results in ordered:
        for window, reading in (results["usage_window"].get("first") or {}).items():
            if window not in first or at(reading) < at(first[window]):
                first[window] = reading
        for window, reading in (results["usage_window"].get("last") or {}).items():
            if window not in last or at(reading) >= at(last[window]):
                last[window] = reading
    if not first and not last:
        out.append("Not reported.")
    else:
        def used(reading):
            if not reading or reading.get("utilization") is None:
                return "not reported"
            return "%d%%" % round(reading["utilization"] * 100)

        out += ["| Window | Earliest reading | Latest reading |", "| --- | --- | --- |"]
        for window in sorted(set(first) | set(last)):
            out.append("| %s | %s | %s |" % (window, used(first.get(window)),
                                             used(last.get(window))))
    print("\n".join(out))


def main(argv):
    if len(argv) == 2 and argv[0] == "words":
        print(count_words(argv[1]))
    elif len(argv) == 2 and argv[0] == "report":
        # report.md is UTF-8, whatever the caller's locale is
        sys.stdout.reconfigure(encoding="utf-8")
        report(argv[1])
    else:
        fail("usage: collect.py words <skill-dir | rule-file> | report <prefix>")


if __name__ == "__main__":
    main(sys.argv[1:])
