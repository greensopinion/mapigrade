"""Prints the result of each device of a Device Run session.

    session_results.py <device id>... < session.json

Reads the session as `gcloud beta device-run sessions describe --full
--format=json` prints it. Exits with 0 when every named device passed; 1 when
the tests failed or timed out on one; and 2 when none failed, but one has no
result.
"""

import json
import sys


def job_result(report):
    """The result of a job report: passed, failed, timed out or no result."""
    result = report.get("result", {})
    summary = result.get("cause", {}).get("summary", {})
    kind = result.get("resultType", "unknown")
    detail = ": ".join(
        [kind] + [summary[k] for k in ("reason", "message") if summary.get(k)]
    )
    if kind == "PASSED":
        return "passed", ""
    if summary.get("type") != "INFRA":
        if kind == "TIMED_OUT":
            return "timed out", detail
        if kind == "FAILED" or (kind == "ERROR" and summary.get("type") == "CUSTOMER"):
            return "failed", detail
    return "no result", detail


def device_results(session):
    """The job name and the result of each device ID of a session."""
    reports = {
        report.get("displayName"): report
        for report in session.get("sessionReport", {}).get("jobReports", [])
    }
    results = {}
    for i, config in enumerate(session.get("sessionConfig", {}).get("jobConfigs", [])):
        name = config.get("displayName") or f"job-{i:03}"
        for device in config.get("allocationConfig", {}).get("deviceConfigs", []):
            device_id = device.get("requirement", {}).get("deviceId")
            # A job is for one device, so its report is the device's.
            if name in reports:
                results[device_id] = (name, *job_result(reports[name]))
    return results


def main(device_ids):
    results = device_results(json.load(sys.stdin))
    outcomes = set()
    for device_id in device_ids:
        job, outcome, detail = results.get(
            device_id, ("-", "no result", "the session has no report for it")
        )
        outcomes.add(outcome)
        print(f"{device_id:20} {outcome:10} {job}  {detail}".rstrip())
    if outcomes & {"failed", "timed out"}:
        return 1
    return 2 if "no result" in outcomes else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
