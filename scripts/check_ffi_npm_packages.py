#!/usr/bin/env python3
"""Checks the npm packages of a MapLibre Native FFI release before pin_ffi.sh
pins it (design D480 of the adopt-ffi-0-202612-3 change), without an npm
client.

    check_ffi_npm_packages.py --version 0.202612.3 --tag v0.202612.3 \
        --commit <sha> --output <directory> [--accept-npm-age <version>]

For each package, it checks that

1. the registry has the version;
2. the archive has the registry's SHA-512 hash;
3. the provenance attestation names the FFI's repository, the tag and the
   commit;
4. npm would run no script of the package at installation, and the package
   depends on nothing but, optionally, the FFI's runtime packages;
5. the registry published the version at least 21 days ago, unless
   --accept-npm-age names this version.

It leaves the archives in the output directory, as fetch_web_ffi.sh names
them, and prints the value of MAPLIBRE_FFI_NPM_INTEGRITY. When a check fails,
it prints every failed check with its package to stderr, and exits with
status 1.

FFI_NPM_REGISTRY replaces the registry's URL, for tests of this script.

Requires: Python 3.11, curl and gh.
"""
import argparse
import base64
import datetime
import hashlib
import json
import os
import subprocess
import sys
import tarfile
import tempfile

PACKAGES = (
    "@maplibre/native-ffi",
    "@maplibre/native-ffi-runtime-webgl",
    "@maplibre/native-ffi-runtime-webgpu",
)
RUNTIME_PREFIX = "@maplibre/native-ffi-runtime"
REPOSITORY = "maplibre/maplibre-native-ffi"
MINIMUM_AGE_DAYS = 21
INSTALL_SCRIPTS = (
    "preinstall", "install", "postinstall", "preprepare", "prepare", "postprepare",
)
PROVENANCE = "https://slsa.dev/provenance/v1"


def curl(url, path):
    """Downloads url to path, and returns whether it succeeded."""
    return subprocess.run(
        ["curl", "--fail", "--silent", "--location", "--retry", "3",
         "--output", path, url]).returncode == 0


def integrity_of(path):
    with open(path, "rb") as file:
        digest = hashlib.file_digest(file, "sha512").digest()
    return "sha512-" + base64.b64encode(digest).decode()


def manifest_problems(archive):
    """The failures of check 4 for an archive."""
    with tarfile.open(archive) as tar:
        # npm drops the first directory of each path.
        files = {}
        manifests = []
        for member in tar.getmembers():
            path = member.name.removeprefix("./").partition("/")[2]
            files[path] = member
            if path == "package.json":
                manifests.append(member)
        if len(manifests) != 1 or not manifests[0].isfile():
            return ["the archive doesn't have exactly one package.json"]
        manifest = json.load(tar.extractfile(manifests[0]))
    problems = [
        f"package.json has a {script} script"
        for script in INSTALL_SCRIPTS
        if script in (manifest.get("scripts") or {})
    ]
    if "binding.gyp" in files:
        problems.append("it has a binding.gyp, for which npm runs node-gyp at installation")
    for key in ("dependencies", "optionalDependencies", "bundleDependencies",
                "bundledDependencies"):
        if manifest.get(key):
            problems.append(f"package.json has {key}: {', '.join(manifest[key])}")
    optional = manifest.get("peerDependenciesMeta") or {}
    for name in manifest.get("peerDependencies") or {}:
        if name != RUNTIME_PREFIX and not name.startswith(RUNTIME_PREFIX + "-"):
            problems.append(f"it has a peer dependency on {name}, which isn't an FFI runtime package")
        elif not (optional.get(name) or {}).get("optional"):
            problems.append(f"its peer dependency on {name} isn't optional")
    return problems


def provenance_problem(registry, name, archive, args, work):
    """Why check 3 fails for an archive, or None."""
    response = os.path.join(work, "attestations.json")
    url = f"{registry}/-/npm/v1/attestations/{name.replace('/', '%2f')}@{args.version}"
    if not curl(url, response):
        return "the registry has no attestation for it"
    with open(response) as file:
        bundles = [a["bundle"] for a in json.load(file)["attestations"]
                   if a["predicateType"] == PROVENANCE]
    if not bundles:
        return "it has no provenance attestation"
    bundle = os.path.join(work, "bundle.jsonl")
    with open(bundle, "w") as file:
        file.writelines(json.dumps(b) + "\n" for b in bundles)
    result = subprocess.run(
        ["gh", "attestation", "verify", archive, "--bundle", bundle,
         "--digest-alg", "sha512", "--repo", REPOSITORY,
         "--source-ref", f"refs/tags/{args.tag}", "--source-digest", args.commit],
        capture_output=True, text=True)
    if result.returncode != 0:
        detail = " ".join((result.stderr or result.stdout).split())
        return (f"its provenance isn't {REPOSITORY}, {args.tag}, "
                f"{args.commit}: {detail}")
    return None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--version", required=True)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--commit", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--accept-npm-age", default="")
    args = parser.parse_args()
    registry = os.environ.get("FFI_NPM_REGISTRY", "https://registry.npmjs.org").rstrip("/")
    now = datetime.datetime.now(datetime.timezone.utc)
    problems = []
    integrities = []

    with tempfile.TemporaryDirectory() as work:
        for name in PACKAGES:
            metadata_path = os.path.join(work, "metadata.json")
            if not curl(f"{registry}/{name.replace('/', '%2f')}", metadata_path):
                problems.append(f"{name}: the registry has no such package")
                continue
            with open(metadata_path) as file:
                metadata = json.load(file)
            version = metadata["versions"].get(args.version)
            if version is None:
                problems.append(f"{name}: the registry has no version {args.version}")
                continue

            published = metadata["time"][args.version]
            age = now - datetime.datetime.fromisoformat(published)
            young = age < datetime.timedelta(days=MINIMUM_AGE_DAYS)
            print(f"{name} {args.version} was published on {published}, {age.days} days ago",
                  file=sys.stderr)
            if young and args.accept_npm_age != args.version:
                problems.append(
                    f"{name}: published on {published}, less than {MINIMUM_AGE_DAYS} days ago"
                    + (f"; --accept-npm-age names {args.accept_npm_age}, not {args.version}"
                       if args.accept_npm_age else ""))

            base = name.partition("/")[2]
            archive = os.path.join(args.output, f"{base}-{args.version}.tgz")
            part = archive + ".part"
            if not curl(f"{registry}/{name}/-/{base}-{args.version}.tgz", part):
                problems.append(f"{name}: can't download its archive")
                continue
            expected = version["dist"].get("integrity")
            actual = integrity_of(part)
            if actual != expected:
                os.remove(part)
                problems.append(f"{name}: its archive has the hash {actual}, "
                                f"but the registry states {expected}")
                continue
            os.replace(part, archive)
            integrities.append(f"{name}:{actual}")

            problem = provenance_problem(registry, name, archive, args, work)
            if problem:
                problems.append(f"{name}: {problem}")
            problems += [f"{name}: {p}" for p in manifest_problems(archive)]

    for problem in problems:
        print(problem, file=sys.stderr)
    if problems:
        sys.exit(1)
    print(" ".join(integrities))


if __name__ == "__main__":
    main()
