"""Reads the output of a flutter test call with the JSON reporter, for
integration_test_runs.sh (designs D360 and D361 of the faster-ci-runs change).

    python3 -I -u scripts/integration_test_results.py show < <output>
    python3 -I scripts/integration_test_results.py sort <output> <test-file>...

show prints the output as people read it: each finished test with its
outcome, each error with its stack trace, each print of a test, and the lines
that aren't JSON events, except the tool's verbose lines. It reads standard
input line by line, so that it can follow a call while it runs.

sort prints one line per test file, "<outcome> <test-file>", for the test
files of one call. With one test file, every test of the call belongs to it;
with several, the call ran a bundle, in which each file's tests are in a group
named after the file. The outcome is:

- failed: a test of the file failed, or set-up or tear-down of the file failed,
  or a test of the file had started and not finished, while another test of
  the file had passed;
- rerun: no test of the file passed or failed;
- passed: otherwise.

A test counts as failed only with an error event. When the app ends during a
call, the tool reports each test that hadn't finished as an error without an
error event, and each skipped test as skipped; such a test counts as not
finished, and a skipped test as neither passed nor failed.
"""

import json
import os
import re
import sys

VERBOSE = re.compile(r"^\[[ +0-9]*( ms)?\]")


def events(lines):
    for line in lines:
        if line.startswith("{"):
            try:
                event = json.loads(line)
            except ValueError:
                continue
            if isinstance(event, dict) and "type" in event:
                yield event


def is_loading(name):
    return name.startswith("loading ")


def elapsed(event):
    seconds = int(event.get("time", 0)) // 1000
    return f"{seconds // 60:02d}:{seconds % 60:02d}"


def show(stream):
    names = {}
    for line in stream:
        if line.startswith("{"):
            event = next(events([line]), None)
            if event is None:
                print(line, end="")
                continue
            kind = event["type"]
            if kind == "testStart":
                names[event["test"]["id"]] = event["test"]["name"]
            elif kind == "testDone":
                name = names.get(event["testID"], "?")
                if event.get("result") != "success":
                    print(f"{elapsed(event)} FAILED {name}")
                elif event.get("hidden"):
                    continue
                elif event.get("skipped"):
                    print(f"{elapsed(event)} skipped {name}")
                else:
                    print(f"{elapsed(event)} passed {name}")
            elif kind == "error":
                name = names.get(event["testID"], "?")
                print(f"{elapsed(event)} error in {name}:")
                print(event.get("error", ""))
                print(event.get("stackTrace", ""))
            elif kind == "print":
                print(event.get("message", ""))
            elif kind == "done":
                print("All tests passed." if event.get("success") else "Some tests failed.")
        elif not VERBOSE.match(line):
            print(line, end="")
        sys.stdout.flush()


def file_of(name, files):
    """The test file in files whose group contains the test called name."""
    for file in files:
        if name == file or name.startswith(file + " "):
            return file
    return None


def sort(output, paths):
    files = sorted((os.path.basename(path) for path in paths), key=len, reverse=True)
    single = len(paths) == 1
    tests = {}
    done = {}
    errors = set()
    with open(output, encoding="utf-8", errors="replace") as stream:
        for event in events(stream):
            if event["type"] == "testStart":
                tests[event["test"]["id"]] = event["test"]["name"]
            elif event["type"] == "testDone":
                done[event["testID"]] = event
            elif event["type"] == "error":
                errors.add(event["testID"])
    finished = {file: False for file in files}
    failed = {file: False for file in files}
    running = {file: False for file in files}
    for test_id, name in tests.items():
        if is_loading(name):
            continue
        file = files[0] if single else file_of(name, files)
        if file is None:
            continue
        event = done.get(test_id)
        if event is None or (event.get("result") != "success" and test_id not in errors):
            running[file] = True
        elif event.get("result") != "success":
            failed[file] = True
        elif not event.get("hidden") and not event.get("skipped"):
            finished[file] = True
    for path in paths:
        file = os.path.basename(path)
        if failed[file] or (running[file] and finished[file]):
            outcome = "failed"
        elif not finished[file]:
            outcome = "rerun"
        else:
            outcome = "passed"
        print(f"{outcome} {path}")


def main(args):
    if args[:1] == ["show"] and len(args) == 1:
        show(sys.stdin)
    elif args[:1] == ["sort"] and len(args) >= 3:
        sort(args[1], args[2:])
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
