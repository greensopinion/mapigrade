"""Prints a Markdown table of the WEB_BENCHMARK_RESULT lines in report files
of the run scripts.

    python3 -I tool/web/table.py <report file>...
"""

import json
import re
import sys


def browser(agent):
    if "Firefox/" in agent:
        return "Firefox " + re.search(r"Firefox/(\d+)", agent).group(1)
    if "Chrome/" in agent:
        return "Chrome " + re.search(r"Chrome/(\d+)", agent).group(1)
    if "Version/" in agent:
        return "Safari " + re.search(r"Version/([\d.]+)", agent).group(1)
    return agent


def renderer(result):
    name = result["renderer"]
    if name == "skwasm" and result["crossOriginIsolated"]:
        return "skwasm (isolated)"
    return name


def f(value, digits=1):
    return "" if value is None else f"{value:.{digits}f}"


def main():
    rows = []
    for path in sys.argv[1:]:
        for line in open(path):
            if "WEB_BENCHMARK_RESULT " in line:
                rows.append(json.loads(line.split("WEB_BENCHMARK_RESULT ", 1)[1]))
    print(
        "| Browser | Renderer | Backend | Scenario | Flutter fps | Missed | Flutter interval ms p50/p95/p99 "
        "| Map fps | Map interval ms p50/p95/p99 | Render ms | Build/raster ms p95 |"
    )
    print("|" + " --- |" * 11)
    for r in rows:
        flutter = r["flutterFrames"]
        interval = flutter["intervalMs"]
        intervals = f"{f(interval['p50'])}/{f(interval['p95'])}/{f(interval['p99'])}"
        head = (
            f"| {browser(r['userAgent'])} | {renderer(r)} | {r['backend'] if r['scenario'] != 'empty' else ''} "
            f"| {r['scenario']} | {f(flutter['fps'])} | {flutter.get('missed', '')} | {intervals} "
        )
        if r["scenario"] == "empty":
            print(head + "|" * 4 + " |")
            continue
        m = r["mapFrameIntervalMs"]
        timing = r["frameTimingMs"]
        print(
            head
            + f"| {f(r['mapFps'])} | {f(m['p50'])}/{f(m['p95'])}/{f(m['p99'])} | {f(r['renderMs'])} "
            f"| {f(timing['build']['p95'])}/{f(timing['raster']['p95'])} |"
        )


if __name__ == "__main__":
    main()
