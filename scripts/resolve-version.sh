#!/usr/bin/env bash
set -euo pipefail

if [ -z "${GITHUB_OUTPUT:-}" ]; then
  printf 'error: GITHUB_OUTPUT is not set\n' >&2
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  printf 'error: required command not found: python3\n' >&2
  exit 1
fi

OS_RAW="${RUNNER_OS_VAL:-$(uname -s)}"
ARCH_RAW="${RUNNER_ARCH_VAL:-$(uname -m)}"

case "${OS_RAW}" in
  Linux|linux)
    ;;
  *)
    printf 'error: unsupported runner OS %s; temzunari currently provides linux-x86_64 releases only\n' "${OS_RAW}" >&2
    exit 1
    ;;
esac

case "${ARCH_RAW}" in
  X64|x86_64|amd64)
    TARGET_ARCH="linux-x86_64"
    ;;
  *)
    printf 'error: unsupported runner architecture %s; temzunari currently provides linux-x86_64 releases only\n' "${ARCH_RAW}" >&2
    exit 1
    ;;
esac

export TARGET_ARCH

python3 - <<'PY'
import json
import os
import re
import ssl
import sys
import urllib.error
import urllib.parse
import urllib.request

SEMVER_RE = re.compile(
    r"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-[0-9A-Za-z.-]+)?$"
)
SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
REPO_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")

def die(msg: str, code: int = 1) -> None:
    sys.stderr.write(f"error: {msg}\n")
    sys.exit(code)

input_version = os.environ.get("INPUT_VERSION", "").strip()
input_version_file = os.environ.get("INPUT_VERSION_FILE", "").strip()
input_sha256 = os.environ.get("INPUT_SHA256", "").strip().lower()
workspace_dir = os.environ.get("WORKSPACE_DIR", "") or os.getcwd()
runner_temp = os.environ.get("RUNNER_TEMP_DIR", "") or "/tmp"
target_arch = os.environ["TARGET_ARCH"]
github_output = os.environ["GITHUB_OUTPUT"]
api_base = (os.environ.get("UPSTREAM_API_BASE", "") or "https://api.github.com").rstrip("/")
upstream_repo = os.environ.get("UPSTREAM_REPO", "") or "temzunari/temzunari"
allow_file_url = os.environ.get("TMZ_ALLOW_FILE_URL", "") == "1"

if not REPO_RE.match(upstream_repo):
    die(f"invalid upstream repository identifier: {upstream_repo!r}", 2)

if input_version and input_version_file:
    die("specify either 'version' or 'version-file', not both", 2)

if input_sha256 and not SHA256_RE.match(input_sha256):
    die("invalid 'sha256' input (expected 64-character hexadecimal SHA-256 digest)", 2)

lock_archive_sha = ""
lock_bin_sha = ""
raw_version = ""

if input_version_file:
    ws_real = os.path.realpath(workspace_dir)
    candidate = os.path.join(ws_real, input_version_file) if not os.path.isabs(input_version_file) else input_version_file
    file_real = os.path.realpath(candidate)
    try:
        common = os.path.commonpath([ws_real, file_real])
    except ValueError:
        common = ""
    if common != ws_real:
        die(f"version-file {input_version_file!r} resolves outside workspace {ws_real!r}", 2)
    if not os.path.isfile(file_real):
        die(f"version-file not found: {input_version_file!r}", 1)

    with open(file_real, "r", encoding="utf-8") as fh:
        lines = fh.read().splitlines()

    kv = {}
    first_plain = ""
    for raw in lines:
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if not first_plain:
            first_plain = line
        if "=" in line:
            k, v = line.split("=", 1)
            k = k.strip()
            v = v.strip()
            if len(v) >= 2 and ((v[0] == '"' and v[-1] == '"') or (v[0] == "'" and v[-1] == "'")):
                v = v[1:-1]
            kv[k] = v

    if "BOOTSTRAP_VERSION" in kv:
        raw_version = kv["BOOTSTRAP_VERSION"].strip()
        lock_archive_sha = kv.get("BOOTSTRAP_ARCHIVE_SHA256", "").strip().lower()
        lock_bin_sha = kv.get("BOOTSTRAP_BIN_SHA256", "").strip().lower()
        if lock_archive_sha and not SHA256_RE.match(lock_archive_sha):
            die(f"invalid BOOTSTRAP_ARCHIVE_SHA256 in {input_version_file!r}", 2)
        if lock_bin_sha and not SHA256_RE.match(lock_bin_sha):
            die(f"invalid BOOTSTRAP_BIN_SHA256 in {input_version_file!r}", 2)
    else:
        if "=" in first_plain:
            die(f"unrecognized key-value format in version-file {input_version_file!r}", 2)
        raw_version = first_plain

    if not raw_version:
        die(f"version-file {input_version_file!r} does not contain a version", 2)
else:
    raw_version = input_version or "latest"

if raw_version == "latest":
    latest_url = f"{api_base}/repos/{upstream_repo}/releases/latest"
    parsed_url = urllib.parse.urlparse(latest_url)
    if parsed_url.scheme == "https":
        ctx = ssl.create_default_context()
        ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    elif parsed_url.scheme == "file" and allow_file_url:
        ctx = None
    else:
        die(f"refusing non-HTTPS API URL: {latest_url!r}", 2)

    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "setup-temzunari",
        "X-GitHub-Api-Version": "2022-11-28",
    }
    token = os.environ.get("GH_TOKEN", "").strip()
    if token and parsed_url.scheme == "https":
        headers["Authorization"] = f"Bearer {token}"

    req = urllib.request.Request(latest_url, headers=headers)
    try:
        if ctx is not None:
            resp_cm = urllib.request.urlopen(req, timeout=30, context=ctx)
        else:
            resp_cm = urllib.request.urlopen(req, timeout=30)
        with resp_cm as resp:
            payload = json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        die(f"failed to resolve latest Temzunari release from GitHub API (HTTP {exc.code})")
    except Exception as exc:
        die(f"failed to resolve latest Temzunari release: {exc}")

    tag_name = str(payload.get("tag_name", "")).strip()
    if not tag_name:
        die("GitHub API latest release response missing tag_name")
    raw_version = tag_name

version = raw_version[1:] if raw_version.startswith("v") else raw_version
if not SEMVER_RE.match(version):
    die(f"invalid SemVer version {raw_version!r} (expected X.Y.Z or X.Y.Z-prerelease)", 2)

if input_sha256 and lock_archive_sha and input_sha256 != lock_archive_sha:
    die(
        f"conflicting archive SHA-256 between 'sha256' input ({input_sha256}) "
        f"and {input_version_file!r} ({lock_archive_sha})",
        2,
    )

expected_archive_sha = input_sha256 or lock_archive_sha
tag = f"v{version}"
cache_dir = os.path.join(os.path.realpath(runner_temp), "setup-temzunari-cache", "v1", f"{version}-{target_arch}")
os.makedirs(os.path.dirname(cache_dir), exist_ok=True)
cache_key = f"setup-temzunari-v1-{target_arch}-{version}"

with open(github_output, "a", encoding="utf-8") as out:
    out.write(f"version={version}\n")
    out.write(f"tag={tag}\n")
    out.write(f"arch={target_arch}\n")
    out.write(f"cache_dir={cache_dir}\n")
    out.write(f"cache_key={cache_key}\n")
    out.write(f"expected_archive_sha256={expected_archive_sha}\n")
    out.write(f"expected_bin_sha256={lock_bin_sha}\n")

sys.stderr.write(f"==> [setup-temzunari] Resolved Temzunari {tag} ({target_arch})\n")
PY
