#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)"

bash -n \
  "${REPO_ROOT}/scripts/resolve-version.sh" \
  "${REPO_ROOT}/scripts/install-temzunari.sh" \
  "${REPO_ROOT}/tests/run-local-tests.sh"

python3 "${REPO_ROOT}/scripts/verify-minisign-keyring.py" --self-test

TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/setup-temzunari-test-XXXXXX")"
trap 'rm -rf "${TEST_TMP}"' EXIT INT TERM

expect_fail() {
  if "$@" >/dev/null 2>&1; then
    printf 'error: expected command to fail: %s\n' "$*" >&2
    exit 1
  fi
}

OUT_1="${TEST_TMP}/out1"
: > "${OUT_1}"
INPUT_VERSION="v2.6.0" \
INPUT_VERSION_FILE="" \
INPUT_SHA256="EB3C6FA6A42BFDF0CEA6CA6F64F85C6D55E044EDF55B029C1E2148393C75A0EC" \
RUNNER_OS_VAL="Linux" \
RUNNER_ARCH_VAL="X64" \
RUNNER_TEMP_DIR="${TEST_TMP}/rt" \
WORKSPACE_DIR="${TEST_TMP}" \
GITHUB_OUTPUT="${OUT_1}" \
  bash "${REPO_ROOT}/scripts/resolve-version.sh"

grep -Fxq "version=2.6.0" "${OUT_1}"
grep -Fxq "tag=v2.6.0" "${OUT_1}"
grep -Fxq "arch=linux-x86_64" "${OUT_1}"
grep -Fxq "expected_archive_sha256=eb3c6fa6a42bfdf0cea6ca6f64f8393c75a0ec" "${OUT_1}" && exit 1 || true
grep -Fxq "expected_archive_sha256=eb3c6fa6a42bfdf0cea6ca6f64f85c6d55e044edf55b029c1e2148393c75a0ec" "${OUT_1}"

expect_fail env \
  INPUT_VERSION="2.6.0; id" \
  RUNNER_OS_VAL="Linux" \
  RUNNER_ARCH_VAL="X64" \
  GITHUB_OUTPUT="${TEST_TMP}/bad1" \
  bash "${REPO_ROOT}/scripts/resolve-version.sh"

expect_fail env \
  INPUT_VERSION="2.6.0" \
  INPUT_VERSION_FILE=".temzunari-version" \
  RUNNER_OS_VAL="Linux" \
  RUNNER_ARCH_VAL="X64" \
  GITHUB_OUTPUT="${TEST_TMP}/bad2" \
  bash "${REPO_ROOT}/scripts/resolve-version.sh"

expect_fail env \
  INPUT_VERSION="" \
  INPUT_VERSION_FILE="../escape" \
  WORKSPACE_DIR="${TEST_TMP}/ws" \
  RUNNER_OS_VAL="Linux" \
  RUNNER_ARCH_VAL="X64" \
  GITHUB_OUTPUT="${TEST_TMP}/bad3" \
  bash "${REPO_ROOT}/scripts/resolve-version.sh"

expect_fail env \
  INPUT_VERSION="2.6.0" \
  RUNNER_OS_VAL="macOS" \
  RUNNER_ARCH_VAL="ARM64" \
  GITHUB_OUTPUT="${TEST_TMP}/bad4" \
  bash "${REPO_ROOT}/scripts/resolve-version.sh"

mkdir -p "${TEST_TMP}/ws"
printf '%s\n%s\n' '# ignored line' 'v2.5.0' > "${TEST_TMP}/ws/.temzunari-version"

OUT_VF="${TEST_TMP}/out_vf"
: > "${OUT_VF}"
INPUT_VERSION="" \
INPUT_VERSION_FILE=".temzunari-version" \
WORKSPACE_DIR="${TEST_TMP}/ws" \
RUNNER_OS_VAL="Linux" \
RUNNER_ARCH_VAL="X64" \
RUNNER_TEMP_DIR="${TEST_TMP}/rt" \
GITHUB_OUTPUT="${OUT_VF}" \
  bash "${REPO_ROOT}/scripts/resolve-version.sh"
grep -Fxq "version=2.5.0" "${OUT_VF}"
grep -Fxq "tag=v2.5.0" "${OUT_VF}"

mkdir -p "${TEST_TMP}/mock-api/repos/temzunari/temzunari/releases"
printf '{"tag_name":"v2.6.0"}\n' > "${TEST_TMP}/mock-api/repos/temzunari/temzunari/releases/latest"
OUT_LATEST="${TEST_TMP}/out_latest"
: > "${OUT_LATEST}"
TMZ_ALLOW_FILE_URL="1" \
UPSTREAM_API_BASE="file://${TEST_TMP}/mock-api" \
INPUT_VERSION="latest" \
RUNNER_OS_VAL="Linux" \
RUNNER_ARCH_VAL="X64" \
RUNNER_TEMP_DIR="${TEST_TMP}/rt" \
GITHUB_OUTPUT="${OUT_LATEST}" \
  bash "${REPO_ROOT}/scripts/resolve-version.sh"
grep -Fxq "version=2.6.0" "${OUT_LATEST}"

MOCK_VER="9.9.9"
MOCK_PKG="temzunari-${MOCK_VER}-linux-x86_64"
MOCK_STAGE="${TEST_TMP}/stage/${MOCK_PKG}"
mkdir -p "${MOCK_STAGE}/bin" "${MOCK_STAGE}/lib/std"
cat > "${MOCK_STAGE}/bin/temzunari" <<EOF
#!/usr/bin/env sh
if [ "\${1:-}" = "version" ]; then
  printf 'temzunari %s\n' "${MOCK_VER}"
  exit 0
fi
exit 0
EOF
cat > "${MOCK_STAGE}/bin/temzunari-lsp" <<'EOF'
#!/usr/bin/env sh
exit 0
EOF
printf 'public const OK: Int32 = 1i32;\n' > "${MOCK_STAGE}/lib/std/io.tmznr"
chmod 0755 "${MOCK_STAGE}/bin/temzunari" "${MOCK_STAGE}/bin/temzunari-lsp"

MOCK_REL_DIR="${TEST_TMP}/releases/v${MOCK_VER}"
mkdir -p "${MOCK_REL_DIR}"
tar -cf - -C "${TEST_TMP}/stage" "${MOCK_PKG}" | zstd -q -f -o "${MOCK_REL_DIR}/${MOCK_PKG}.tar.zst"
MOCK_AR_SHA="$(sha256sum "${MOCK_REL_DIR}/${MOCK_PKG}.tar.zst" | awk '{print $1}')"
MOCK_BIN_SHA="$(sha256sum "${MOCK_STAGE}/bin/temzunari" | awk '{print $1}')"
printf '%s  %s.tar.zst\n' "${MOCK_AR_SHA}" "${MOCK_PKG}" > "${MOCK_REL_DIR}/SHA256SUMS"

cat > "${TEST_TMP}/ws/bootstrap.lock" <<EOF
BOOTSTRAP_VERSION="${MOCK_VER}"
BOOTSTRAP_ARCHIVE_SHA256="${MOCK_AR_SHA}"
BOOTSTRAP_BIN_SHA256="${MOCK_BIN_SHA}"
EOF

OUT_LOCK="${TEST_TMP}/out_lock"
: > "${OUT_LOCK}"
INPUT_VERSION="" \
INPUT_VERSION_FILE="bootstrap.lock" \
WORKSPACE_DIR="${TEST_TMP}/ws" \
RUNNER_OS_VAL="Linux" \
RUNNER_ARCH_VAL="X64" \
RUNNER_TEMP_DIR="${TEST_TMP}/rt" \
GITHUB_OUTPUT="${OUT_LOCK}" \
  bash "${REPO_ROOT}/scripts/resolve-version.sh"

grep -Fxq "expected_archive_sha256=${MOCK_AR_SHA}" "${OUT_LOCK}"
grep -Fxq "expected_bin_sha256=${MOCK_BIN_SHA}" "${OUT_LOCK}"

INST_OUT="${TEST_TMP}/inst_out"
INST_PATH="${TEST_TMP}/inst_path"
: > "${INST_OUT}"
: > "${INST_PATH}"
CACHE_MOCK="${TEST_TMP}/cache-dir"

TMZ_ALLOW_FILE_URL="1" \
UPSTREAM_RELEASE_BASE="file://${TEST_TMP}/releases" \
TMZ_ACTION_PATH="${REPO_ROOT}" \
TMZ_VERSION="${MOCK_VER}" \
TMZ_TAG="v${MOCK_VER}" \
TMZ_ARCH="linux-x86_64" \
TMZ_CACHE_DIR="${CACHE_MOCK}" \
TMZ_EXPECTED_ARCHIVE_SHA256="${MOCK_AR_SHA}" \
TMZ_EXPECTED_BIN_SHA256="${MOCK_BIN_SHA}" \
INPUT_VERIFY_ATTESTATION="false" \
INPUT_VERIFY_MINISIGN="false" \
INPUT_CACHE="true" \
RUNNER_TEMP_DIR="${TEST_TMP}/rt" \
GITHUB_OUTPUT="${INST_OUT}" \
GITHUB_PATH="${INST_PATH}" \
  bash "${REPO_ROOT}/scripts/install-temzunari.sh"

grep -Fxq "cache_hit=false" "${INST_OUT}"
INSTALLED_BIN="$(awk -F= '/^temzunari_path=/{print $2}' "${INST_OUT}")"
[ "$("${INSTALLED_BIN}" version)" = "temzunari ${MOCK_VER}" ]

printf 'tampered' >> "${CACHE_MOCK}/${MOCK_PKG}.tar.zst"
expect_fail env \
  TMZ_ALLOW_FILE_URL="1" \
  UPSTREAM_RELEASE_BASE="file://${TEST_TMP}/releases" \
  TMZ_ACTION_PATH="${REPO_ROOT}" \
  TMZ_VERSION="${MOCK_VER}" \
  TMZ_TAG="v${MOCK_VER}" \
  TMZ_ARCH="linux-x86_64" \
  TMZ_CACHE_DIR="${CACHE_MOCK}" \
  TMZ_EXPECTED_ARCHIVE_SHA256="${MOCK_AR_SHA}" \
  TMZ_EXPECTED_BIN_SHA256="${MOCK_BIN_SHA}" \
  INPUT_VERIFY_ATTESTATION="false" \
  INPUT_VERIFY_MINISIGN="false" \
  INPUT_CACHE="true" \
  STEP_CACHE_HIT="true" \
  RUNNER_TEMP_DIR="${TEST_TMP}/rt" \
  GITHUB_OUTPUT="${TEST_TMP}/poison_out" \
  GITHUB_PATH="${TEST_TMP}/poison_path" \
  bash "${REPO_ROOT}/scripts/install-temzunari.sh"

python3 - "${REPO_ROOT}" <<'PY'
import glob
import os
import re
import sys

root = sys.argv[1]
yaml_files = [os.path.join(root, "action.yml")] + sorted(
    glob.glob(os.path.join(root, ".github", "workflows", "*.yml"))
)

uses_re = re.compile(r"^\s*-?\s*uses:\s*([^\s#]+)")
sha_pin_re = re.compile(r"^[^@]+@(?:[0-9a-f]{40}|[0-9a-f]{64})$")

for path in yaml_files:
    with open(path, "r", encoding="utf-8") as fh:
        lines = fh.read().splitlines()
    in_run = False
    run_indent = 0
    for idx, line in enumerate(lines, 1):
        m = uses_re.match(line)
        if m:
            ref = m.group(1)
            if not ref.startswith("./") and not ref.startswith("$/"):
                if not sha_pin_re.match(ref):
                    sys.stderr.write(f"error: unpinned uses in {path}:{idx}: {ref}\n")
                    sys.exit(1)
        stripped = line.lstrip()
        indent = len(line) - len(stripped)
        if in_run:
            if stripped and indent <= run_indent:
                in_run = False
            elif "${{" in line:
                sys.stderr.write(f"error: forbidden template expression inside run block at {path}:{idx}\n")
                sys.exit(1)
        if not in_run and re.match(r"^\s*-?\s*run:\s*(\||>|$)", line):
            in_run = True
            run_indent = indent
        elif not in_run and re.match(r"^\s*-?\s*run:\s*\S", line):
            if "${{" in line:
                sys.stderr.write(f"error: forbidden template expression inside inline run at {path}:{idx}\n")
                sys.exit(1)

sys.stderr.write("  [OK] YAML static security invariants verified (zero unpinned uses, zero run-block expressions)\n")
PY

printf '==> All local setup-temzunari unit & security tests passed!\n'
