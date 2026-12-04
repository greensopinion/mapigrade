#!/usr/bin/env bash
# Builds core_tests with clang source-based coverage, runs it, and checks the
# coverage of each file in packages/mapigrade/src/core/ against
# packages/mapigrade/test/native/coverage_thresholds.txt (design D310 of the
# extract-core-units change).
#
#   scripts/native_coverage.sh
#
# The script fails when a file is below one of its thresholds, when a file in
# src/core/ has no line in the threshold file, and when a line names a file
# that doesn't exist. It prints each file's coverage as a Markdown table, and
# appends the table to $GITHUB_STEP_SUMMARY when that is set.
#
# It needs the FFI framework that the native tests use (see
# packages/mapigrade/test/native/CMakeLists.txt). BUILD_DIR overrides the
# build directory, packages/mapigrade/build/native-coverage.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
package_dir=$repo_root/packages/mapigrade
core_dir=$package_dir/src/core
thresholds=$package_dir/test/native/coverage_thresholds.txt
build_dir=${BUILD_DIR:-$package_dir/build/native-coverage}

if command -v xcrun >/dev/null; then
  llvm_profdata=(xcrun llvm-profdata)
  llvm_cov=(xcrun llvm-cov)
else
  llvm_profdata=(llvm-profdata)
  llvm_cov=(llvm-cov)
fi

cmake -S "$package_dir/test/native" -B "$build_dir" -DMAPIGRADE_COVERAGE=ON >/dev/null
cmake --build "$build_dir" --target core_tests >/dev/null

rm -f "$build_dir"/core_tests.profraw
(cd "$build_dir" && LLVM_PROFILE_FILE=core_tests.profraw ./core_tests >/dev/null)
"${llvm_profdata[@]}" merge -sparse "$build_dir/core_tests.profraw" \
  -o "$build_dir/core_tests.profdata"
"${llvm_cov[@]}" export "$build_dir/core_tests" \
  -instr-profile="$build_dir/core_tests.profdata" -summary-only "$core_dir" \
  >"$build_dir/coverage.json"

python3 - "$build_dir/coverage.json" "$thresholds" "$core_dir" <<'EOF'
import json
import os
import sys

coverage_path, thresholds_path, core_dir = sys.argv[1:]

coverage = {}
for entry in json.load(open(coverage_path))["data"][0]["files"]:
    summary = entry["summary"]
    coverage[os.path.basename(entry["filename"])] = {
        kind: (100.0 if summary[kind]["count"] == 0 else summary[kind]["percent"])
        for kind in ("lines", "functions", "branches")
    }

errors = []
thresholds = {}
excluded = {}
for number, raw in enumerate(open(thresholds_path), 1):
    line = raw.split("#", 1)[0].strip()
    if not line:
        continue
    fields = line.split(None, 2)
    name = fields[0]
    if name in thresholds or name in excluded:
        errors.append(f"{thresholds_path}:{number}: {name} is listed twice")
    elif len(fields) >= 2 and fields[1] == "excluded":
        if len(fields) < 3:
            errors.append(f"{thresholds_path}:{number}: {name} is excluded without a reason")
        excluded[name] = fields[2] if len(fields) == 3 else ""
    else:
        values = line.split()
        if len(values) != 4:
            errors.append(f"{thresholds_path}:{number}: expected a file and three percentages")
            continue
        try:
            thresholds[name] = dict(zip(("lines", "functions", "branches"),
                                        map(float, values[1:])))
        except ValueError:
            errors.append(f"{thresholds_path}:{number}: a threshold is not a number")

files = sorted(f for f in os.listdir(core_dir) if f.endswith((".h", ".cpp")))
for name in files:
    if name not in thresholds and name not in excluded:
        errors.append(f"{name} has no line in {thresholds_path}")
for name in sorted(set(thresholds) | set(excluded)):
    if name not in files:
        errors.append(f"{thresholds_path} names {name}, which is not in src/core/")

rows = ["| File | Lines | Functions | Branches |", "|------|-------|-----------|----------|"]
for name in files:
    if name in excluded:
        rows.append(f"| `{name}` | excluded: {excluded[name]} | | |")
        continue
    if name not in thresholds:
        continue
    if name not in coverage:
        errors.append(f"core_tests doesn't build {name}")
        continue
    cells = []
    for kind in ("lines", "functions", "branches"):
        actual = coverage[name][kind]
        minimum = thresholds[name][kind]
        cells.append(f"{actual:.1f}%")
        if actual < minimum:
            errors.append(f"{name}: {kind} {actual:.2f}% is below the threshold {minimum}%")
    rows.append(f"| `{name}` | " + " | ".join(cells) + " |")

table = "\n".join(["Coverage of src/core/ by core_tests", ""] + rows) + "\n"
print(table)
summary = os.environ.get("GITHUB_STEP_SUMMARY")
if summary:
    with open(summary, "a") as out:
        out.write(table)

for error in errors:
    print(f"error: {error}", file=sys.stderr)
sys.exit(1 if errors else 0)
EOF
