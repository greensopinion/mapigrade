import io
import json
import unittest
from contextlib import redirect_stdout
from unittest.mock import patch

import session_results

PASSED = {"resultType": "PASSED"}


def result(kind, cause=None):
    summary = {"type": cause, "reason": "REASON", "message": "message"}
    return {"resultType": kind, "cause": {"summary": summary}}


def session(jobs):
    """A session with a job for each device ID and result. A job whose result
    is None has no report. The reports aren't in the order of the jobs."""
    return {
        "sessionConfig": {
            "jobConfigs": [
                {
                    "displayName": f"job-{i:03}",
                    "allocationConfig": {
                        "deviceConfigs": [{"requirement": {"deviceId": device}}]
                    },
                }
                for i, (device, _) in enumerate(jobs)
            ]
        },
        "sessionReport": {
            "jobReports": [
                {"displayName": f"job-{i:03}", "result": job_result}
                for i, (_, job_result) in reversed(list(enumerate(jobs)))
                if job_result is not None
            ]
        },
    }


class SessionResultsTest(unittest.TestCase):
    def check(self, status, results, session_json):
        """Expects the exit status, and the results of devices a and b."""
        output = io.StringIO()
        with (
            patch("sys.stdin", io.StringIO(json.dumps(session_json))),
            redirect_stdout(output),
        ):
            actual = session_results.main(["a", "b"])
        lines = output.getvalue().splitlines()
        self.assertEqual([line[:20].strip() for line in lines], ["a", "b"])
        self.assertEqual([line[21:31].strip() for line in lines], results)
        self.assertEqual(actual, status)

    def test_all_passed(self):
        self.check(0, ["passed", "passed"], session([("a", PASSED), ("b", PASSED)]))

    def test_one_failed(self):
        self.check(
            1,
            ["passed", "failed"],
            session([("a", PASSED), ("b", result("FAILED", "CUSTOMER"))]),
        )

    def test_one_timed_out(self):
        self.check(
            1,
            ["timed out", "passed"],
            session([("a", result("TIMED_OUT", "CUSTOMER")), ("b", PASSED)]),
        )

    def test_error_that_the_tests_caused(self):
        self.check(
            1,
            ["passed", "failed"],
            session([("a", PASSED), ("b", result("ERROR", "CUSTOMER"))]),
        )

    def test_error_of_the_service(self):
        for kind in ("ERROR", "FAILED", "TIMED_OUT"):
            with self.subTest(kind):
                self.check(
                    2,
                    ["passed", "no result"],
                    session([("a", PASSED), ("b", result(kind, "INFRA"))]),
                )

    def test_cancelled_job(self):
        self.check(
            2,
            ["passed", "no result"],
            session([("a", PASSED), ("b", result("CANCELLED"))]),
        )

    def test_device_missing_from_the_session(self):
        self.check(2, ["passed", "no result"], session([("a", PASSED)]))

    def test_job_without_a_report(self):
        self.check(
            2, ["passed", "no result"], session([("a", PASSED), ("b", None)])
        )

    def test_failure_and_a_missing_device(self):
        self.check(1, ["failed", "no result"], session([("a", result("FAILED"))]))

    def test_empty_session(self):
        self.check(2, ["no result", "no result"], {})


if __name__ == "__main__":
    unittest.main()
