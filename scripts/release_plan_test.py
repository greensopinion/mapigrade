import io
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

import release_plan
from release_plan import PlanError, apply_changelog, needs_confirmation, next_version

FIX = "- Fixed: a map disappeared."
BREAKING = "- **BREAKING**: `zoom` is now a `double`."


class Repo:
    """A repository root with the CHANGELOGs of both packages."""

    def __init__(self, mapigrade, flutter_mapigrade):
        self._dir = tempfile.TemporaryDirectory()
        self.root = Path(self._dir.name)
        for package, text in [
            ("mapigrade", mapigrade),
            ("flutter_mapigrade", flutter_mapigrade),
        ]:
            path = self.path(package)
            path.parent.mkdir(parents=True)
            path.write_text(text)

    def path(self, package):
        return self.root / "packages" / package / "CHANGELOG.md"

    def read(self, package):
        return self.path(package).read_text()

    def close(self):
        self._dir.cleanup()


def changelog(*unreleased, released="1.0.3"):
    head = "## Unreleased\n\n" + "".join(f"{e}\n" for e in unreleased) + "\n"
    return head + f"## {released}\n\n- Earlier.\n"


class VersionTest(unittest.TestCase):
    def test_patch_release(self):
        self.assertEqual(next_version("1.0.3"), "1.0.4")

    def test_minor_version(self):
        self.assertEqual(next_version("1.0.3", minor=True), "1.1.0")

    def test_first_prerelease(self):
        self.assertEqual(
            next_version("1.0.3", minor=True, prerelease=True), "1.1.0-beta.1"
        )

    def test_next_prerelease(self):
        self.assertEqual(
            next_version("1.1.0-beta.1", minor=True, prerelease=True),
            "1.1.0-beta.2",
        )
        self.assertEqual(
            next_version("1.0.4-beta.2", prerelease=True), "1.0.4-beta.3"
        )

    def test_stable_version_after_prereleases(self):
        self.assertEqual(next_version("1.1.0-beta.2"), "1.1.0")
        self.assertEqual(next_version("1.1.0-beta.2", minor=True), "1.1.0")

    def test_prerelease_of_a_patch_version(self):
        self.assertEqual(next_version("1.0.3", prerelease=True), "1.0.4-beta.1")

    def test_not_a_version(self):
        with self.assertRaises(PlanError):
            next_version("1.0")


class ChangelogTest(unittest.TestCase):
    def setUp(self):
        self.repos = []

    def tearDown(self):
        for repo in self.repos:
            repo.close()

    def repo(self, mapigrade, flutter_mapigrade):
        repo = Repo(mapigrade, flutter_mapigrade)
        self.repos.append(repo)
        return repo

    def test_patch_release(self):
        repo = self.repo(changelog(FIX), changelog(FIX))
        apply_changelog(repo.root, "1.0.4")
        for package in release_plan.PACKAGES:
            self.assertEqual(
                repo.read(package), f"## 1.0.4\n\n{FIX}\n\n## 1.0.3\n\n- Earlier.\n"
            )

    def test_nothing_to_release(self):
        repo = self.repo(changelog(), changelog())
        before = repo.read("mapigrade"), repo.read("flutter_mapigrade")
        with self.assertRaises(PlanError):
            apply_changelog(repo.root, "1.0.4")
        self.assertEqual((repo.read("mapigrade"), repo.read("flutter_mapigrade")), before)

    def test_nothing_to_release_without_heading(self):
        repo = self.repo("## 1.0.3\n\n- Earlier.\n", "## 1.0.3\n\n- Earlier.\n")
        with self.assertRaises(PlanError):
            apply_changelog(repo.root, "1.0.4")

    def test_package_without_changes(self):
        repo = self.repo(changelog(FIX), "## 1.0.3\n\n- Earlier.\n")
        apply_changelog(repo.root, "1.0.4")
        self.assertEqual(
            repo.read("flutter_mapigrade"),
            "## 1.0.4\n\n- No changes; released with `mapigrade` 1.0.4.\n\n"
            "## 1.0.3\n\n- Earlier.\n",
        )
        self.assertTrue(repo.read("mapigrade").startswith(f"## 1.0.4\n\n{FIX}\n"))

    def test_package_with_empty_unreleased_section(self):
        repo = self.repo(changelog(), changelog(FIX))
        apply_changelog(repo.root, "1.0.4")
        self.assertEqual(
            repo.read("mapigrade"),
            "## 1.0.4\n\n- No changes; released with `flutter_mapigrade` 1.0.4.\n\n"
            "## 1.0.3\n\n- Earlier.\n",
        )

    def test_prerelease_entries_stay(self):
        repo = self.repo(
            changelog(FIX, released="1.1.0-beta.1"),
            changelog(FIX, released="1.1.0-beta.1"),
        )
        apply_changelog(repo.root, "1.1.0")
        self.assertEqual(
            repo.read("mapigrade"),
            f"## 1.1.0\n\n{FIX}\n\n## 1.1.0-beta.1\n\n- Earlier.\n",
        )


class BreakingTest(unittest.TestCase):
    def setUp(self):
        self.repo = Repo(changelog(BREAKING, FIX), changelog(FIX))

    def tearDown(self):
        self.repo.close()

    def test_breaking_change_in_a_patch_version(self):
        self.assertEqual(
            release_plan.breaking_entries(self.repo.root),
            [f"mapigrade: {BREAKING}"],
        )
        self.assertTrue(needs_confirmation(self.repo.root, "1.0.4"))
        self.assertTrue(needs_confirmation(self.repo.root, "1.0.4-beta.1"))

    def test_breaking_change_in_a_minor_version(self):
        self.assertFalse(needs_confirmation(self.repo.root, "1.1.0"))
        self.assertFalse(needs_confirmation(self.repo.root, "1.1.0-beta.1"))
        self.assertFalse(needs_confirmation(self.repo.root, "2.0.0"))

    def test_no_breaking_change(self):
        repo = Repo(changelog(FIX), changelog(FIX))
        try:
            self.assertFalse(needs_confirmation(repo.root, "1.0.4"))
        finally:
            repo.close()

    def test_breaking_entry_of_a_released_version_is_ignored(self):
        repo = Repo(
            f"## Unreleased\n\n{FIX}\n\n## 1.0.3\n\n{BREAKING}\n",
            changelog(FIX),
        )
        try:
            self.assertFalse(needs_confirmation(repo.root, "1.0.4"))
        finally:
            repo.close()

    def test_exit_status(self):
        for version, status in [("1.0.4", 3), ("1.1.0", 0)]:
            out = io.StringIO()
            with redirect_stdout(out):
                code = release_plan.main(["breaking", str(self.repo.root), version])
            self.assertEqual(code, status)
            self.assertEqual(out.getvalue(), f"mapigrade: {BREAKING}\n")


if __name__ == "__main__":
    unittest.main()
