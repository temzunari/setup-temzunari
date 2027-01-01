#!/usr/bin/env bash
set -euo pipefail
umask 0022

MINISIGN_URL_DEFAULT="https://github.com/jedisct1/minisign/releases/download/0.12/minisign-0.12-linux.tar.gz"
MINISIGN_TAR_SHA256="9a599b48ba6eb7b1e80f12f36b94ceca7c00b7a5173c95c3efc88d9822957e73"

normalize_bool() {
  local name="$1"
  local raw="${2:-}"
  case "${raw}" in
    true|TRUE|True)
      printf 'true'
      ;;
    false|FALSE|False)
      printf 'false'
      ;;
    *)
      printf 'error: invalid boolean value for %s: %s (expected true or false)\n' "${name}" "${raw}" >&2
      exit 2
      ;;
  esac
}

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    printf 'error: required command not found: %s\n' "$1" >&2
    exit 1
  fi
}

if [ -z "${GITHUB_OUTPUT:-}" ] || [ -z "${GITHUB_PATH:-}" ]; then
  printf 'error: GITHUB_OUTPUT and GITHUB_PATH must be set\n' >&2
  exit 1
fi

if [ -z "${TMZ_ACTION_PATH:-}" ] || [ ! -d "${TMZ_ACTION_PATH}" ]; then
  printf 'error: TMZ_ACTION_PATH is missing or invalid\n' >&2
  exit 1
fi

VERIFY_ATTESTATION="$(normalize_bool verify-attestation "${INPUT_VERIFY_ATTESTATION:-true}")"
VERIFY_MINISIGN="$(normalize_bool verify-minisign "${INPUT_VERIFY_MINISIGN:-true}")"
USE_CACHE="$(normalize_bool cache "${INPUT_CACHE:-true}")"

VERSION="${TMZ_VERSION:-}"
TAG="${TMZ_TAG:-}"
ARCH="${TMZ_ARCH:-}"
CACHE_DIR="${TMZ_CACHE_DIR:-}"
EXPECTED_ARCHIVE_SHA256="${TMZ_EXPECTED_ARCHIVE_SHA256:-}"
EXPECTED_BIN_SHA256="${TMZ_EXPECTED_BIN_SHA256:-}"

if ! printf '%s' "${VERSION}" | grep -Eq '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?$'; then
  printf 'error: invalid resolved version: %s\n' "${VERSION}" >&2
  exit 2
fi

if [ "${TAG}" != "v${VERSION}" ]; then
  printf 'error: mismatched tag %s for version %s\n' "${TAG}" "${VERSION}" >&2
  exit 2
fi

if [ "${ARCH}" != "linux-x86_64" ]; then
  printf 'error: unsupported architecture %s\n' "${ARCH}" >&2
  exit 2
fi

if [ -z "${CACHE_DIR}" ]; then
  printf 'error: TMZ_CACHE_DIR is empty\n' >&2
  exit 2
fi

if [ -n "${EXPECTED_ARCHIVE_SHA256}" ] && ! printf '%s' "${EXPECTED_ARCHIVE_SHA256}" | grep -Eq '^[0-9a-f]{64}$'; then
  printf 'error: invalid expected archive SHA-256\n' >&2
  exit 2
fi

if [ -n "${EXPECTED_BIN_SHA256}" ] && ! printf '%s' "${EXPECTED_BIN_SHA256}" | grep -Eq '^[0-9a-f]{64}$'; then
  printf 'error: invalid expected binary SHA-256\n' >&2
  exit 2
fi

require_cmd sha256sum
require_cmd tar
require_cmd python3
require_cmd curl

if ! command -v zstd >/dev/null 2>&1; then
  if [ "$(id -u)" = "0" ] && command -v apt-get >/dev/null 2>&1; then
    apt-get update
    apt-get install -y --no-install-recommends zstd
  elif command -v sudo >/dev/null 2>&1 && command -v apt-get >/dev/null 2>&1; then
    sudo -n apt-get update
    sudo -n apt-get install -y --no-install-recommends zstd
  else
    printf 'error: zstd is required to extract Temzunari release archives\n' >&2
    exit 1
  fi
fi

RUNNER_TMP="${RUNNER_TEMP_DIR:-/tmp}"
mkdir -p "${RUNNER_TMP}"
WORK_DIR="$(mktemp -d "${RUNNER_TMP}/setup-temzunari-work-XXXXXX")"
trap 'rm -rf "${WORK_DIR}"' EXIT INT TERM

VERIFY_DIR="${WORK_DIR}/verify"
TOOLS_DIR="${WORK_DIR}/tools"
EXTRACT_DIR="${WORK_DIR}/extract"
mkdir -p "${VERIFY_DIR}" "${TOOLS_DIR}/bin" "${EXTRACT_DIR}"

fetch_url() {
  local url="$1"
  local dest="$2"
  case "${url}" in
    https://*)
      curl --proto '=https' --tlsv1.2 -fsSL --retry 3 -o "${dest}" "${url}"
      ;;
    file://*)
      if [ "${TMZ_ALLOW_FILE_URL:-0}" != "1" ]; then
        printf 'error: refusing file:// URL outside test mode: %s\n' "${url}" >&2
        exit 2
      fi
      curl --proto '=file' -fsSL -o "${dest}" "${url}"
      ;;
    *)
      printf 'error: refusing insecure URL: %s\n' "${url}" >&2
      exit 2
      ;;
  esac
}

if [ "${VERIFY_MINISIGN}" = "true" ] && ! command -v minisign >/dev/null 2>&1; then
  MINISIGN_URL="${TMZ_MINISIGN_URL:-${MINISIGN_URL_DEFAULT}}"
  CACHED_MS_TAR="${CACHE_DIR}/tools/minisign-0.12-linux.tar.gz"
  MS_TAR="${WORK_DIR}/minisign.tar.gz"
  HAVE_MS_TAR="false"
  if [ -f "${CACHED_MS_TAR}" ] && [ ! -L "${CACHED_MS_TAR}" ]; then
    cp "${CACHED_MS_TAR}" "${MS_TAR}"
    GOT_MS_SHA="$(sha256sum "${MS_TAR}" | awk '{print $1}')"
    if [ "${GOT_MS_SHA}" = "${MINISIGN_TAR_SHA256}" ]; then
      HAVE_MS_TAR="true"
    else
      printf 'error: cached minisign archive SHA-256 mismatch (expected %s, got %s)\n' "${MINISIGN_TAR_SHA256}" "${GOT_MS_SHA}" >&2
      exit 1
    fi
  fi
  if [ "${HAVE_MS_TAR}" = "false" ]; then
    printf '==> [setup-temzunari] Fetching SHA-256-pinned minisign 0.12\n' >&2
    fetch_url "${MINISIGN_URL}" "${MS_TAR}"
    GOT_MS_SHA="$(sha256sum "${MS_TAR}" | awk '{print $1}')"
    if [ "${GOT_MS_SHA}" != "${MINISIGN_TAR_SHA256}" ]; then
      printf 'error: minisign archive SHA-256 mismatch (expected %s, got %s)\n' "${MINISIGN_TAR_SHA256}" "${GOT_MS_SHA}" >&2
      exit 1
    fi
  fi
  tar --no-same-owner --no-same-permissions -xzf "${MS_TAR}" -C "${TOOLS_DIR}"
  install -m 0755 "${TOOLS_DIR}/minisign-linux/x86_64/minisign" "${TOOLS_DIR}/bin/minisign"
  export PATH="${TOOLS_DIR}/bin:${PATH}"
fi

PKG_NAME="temzunari-${VERSION}-${ARCH}"
ARCHIVE_NAME="${PKG_NAME}.tar.zst"
UPSTREAM_REPO_VAL="${UPSTREAM_REPO:-temzunari/temzunari}"
RELEASE_BASE="${UPSTREAM_RELEASE_BASE:-https://github.com/${UPSTREAM_REPO_VAL}/releases/download}"
RELEASE_BASE="${RELEASE_BASE%/}"
SIGNER_WORKFLOW="${UPSTREAM_SIGNER_WORKFLOW:-${UPSTREAM_REPO_VAL}/.github/workflows/_build-release.yml}"

if [ -L "${CACHE_DIR}" ]; then
  printf 'error: cache directory %s is a symbolic link (refusing potential cache tampering)\n' "${CACHE_DIR}" >&2
  exit 1
fi

BUNDLE_FROM_CACHE="false"
if [ -d "${CACHE_DIR}" ] \
  && [ -f "${CACHE_DIR}/${ARCHIVE_NAME}" ] \
  && [ -f "${CACHE_DIR}/SHA256SUMS" ] \
  && { [ "${VERIFY_MINISIGN}" != "true" ] || [ -f "${CACHE_DIR}/SHA256SUMS.minisig" ]; }; then
  for fname in "${ARCHIVE_NAME}" "SHA256SUMS" "SHA256SUMS.minisig"; do
    if [ -L "${CACHE_DIR}/${fname}" ]; then
      printf 'error: cached file %s is a symbolic link (refusing potential cache tampering)\n' "${CACHE_DIR}/${fname}" >&2
      exit 1
    fi
  done
  cp "${CACHE_DIR}/${ARCHIVE_NAME}" "${VERIFY_DIR}/${ARCHIVE_NAME}"
  cp "${CACHE_DIR}/SHA256SUMS" "${VERIFY_DIR}/SHA256SUMS"
  if [ -f "${CACHE_DIR}/SHA256SUMS.minisig" ]; then
    cp "${CACHE_DIR}/SHA256SUMS.minisig" "${VERIFY_DIR}/SHA256SUMS.minisig"
  fi
  BUNDLE_FROM_CACHE="true"
  printf '==> [setup-temzunari] Re-verifying cached release bundle for %s\n' "${TAG}" >&2
else
  printf '==> [setup-temzunari] Downloading Temzunari %s (%s)\n' "${TAG}" "${ARCH}" >&2
  fetch_url "${RELEASE_BASE}/${TAG}/${ARCHIVE_NAME}" "${VERIFY_DIR}/${ARCHIVE_NAME}"
  fetch_url "${RELEASE_BASE}/${TAG}/SHA256SUMS" "${VERIFY_DIR}/SHA256SUMS"
  if [ "${VERIFY_MINISIGN}" = "true" ]; then
    fetch_url "${RELEASE_BASE}/${TAG}/SHA256SUMS.minisig" "${VERIFY_DIR}/SHA256SUMS.minisig"
  fi
fi

python3 - "${VERIFY_DIR}/SHA256SUMS" "${VERIFY_DIR}/${ARCHIVE_NAME}" "${ARCHIVE_NAME}" "${EXPECTED_ARCHIVE_SHA256}" <<'PY'
import hashlib
import re
import sys

sums_path, archive_path, archive_name, pinned_sha = sys.argv[1:5]
HEX64 = re.compile(r"^[0-9a-f]{64}$")

matched_digests = []
with open(sums_path, "r", encoding="utf-8") as fh:
    for lineno, raw in enumerate(fh, 1):
        line = raw.strip()
        if not line:
            continue
        parts = line.split(None, 1)
        if len(parts) != 2:
            sys.stderr.write(f"error: malformed line {lineno} in SHA256SUMS\n")
            sys.exit(1)
        digest, name = parts[0].lower(), parts[1].lstrip("*").strip()
        if not HEX64.match(digest):
            sys.stderr.write(f"error: invalid SHA-256 digest on line {lineno} in SHA256SUMS\n")
            sys.exit(1)
        if name == archive_name:
            matched_digests.append(digest)

if not matched_digests:
    sys.stderr.write(f"error: {archive_name} not found in SHA256SUMS\n")
    sys.exit(1)
if len(set(matched_digests)) > 1:
    sys.stderr.write(f"error: conflicting entries for {archive_name} in SHA256SUMS\n")
    sys.exit(1)

sums_digest = matched_digests[0]
h = hashlib.sha256()
with open(archive_path, "rb") as af:
    while True:
        chunk = af.read(1024 * 1024)
        if not chunk:
            break
        h.update(chunk)
actual_digest = h.hexdigest().lower()

if actual_digest != sums_digest:
    sys.stderr.write(
        f"error: archive SHA-256 mismatch against SHA256SUMS (expected {sums_digest}, got {actual_digest})\n"
    )
    sys.exit(1)

if pinned_sha and actual_digest != pinned_sha:
    sys.stderr.write(
        f"error: archive SHA-256 mismatch against pinned digest (expected {pinned_sha}, got {actual_digest})\n"
    )
    sys.exit(1)

sys.stderr.write(f"  [OK] Archive SHA-256 verified ({actual_digest})\n")
PY

if [ "${VERIFY_MINISIGN}" = "true" ]; then
  KEYRING_PATH="${TMZ_KEYRING_PATH:-${TMZ_ACTION_PATH}/keys/minisign/keyring.json}"
  if [ ! -f "${KEYRING_PATH}" ]; then
    printf 'error: Minisign public keyring not found: %s\n' "${KEYRING_PATH}" >&2
    exit 1
  fi
  python3 "${TMZ_ACTION_PATH}/scripts/verify-minisign-keyring.py" \
    --keyring "${KEYRING_PATH}" \
    --tag "${TAG}" \
    --sums "${VERIFY_DIR}/SHA256SUMS" \
    --sig "${VERIFY_DIR}/SHA256SUMS.minisig"
fi

if [ "${VERIFY_ATTESTATION}" = "true" ]; then
  require_cmd gh
  gh attestation verify "${VERIFY_DIR}/${ARCHIVE_NAME}" \
    --repo "${UPSTREAM_REPO_VAL}" \
    --signer-workflow "${SIGNER_WORKFLOW}" \
    --deny-self-hosted-runners >&2
  gh attestation verify "${VERIFY_DIR}/SHA256SUMS" \
    --repo "${UPSTREAM_REPO_VAL}" \
    --signer-workflow "${SIGNER_WORKFLOW}" \
    --deny-self-hosted-runners >&2
  printf '  [OK] SLSA Build Level 2 provenance verified for archive and SHA256SUMS\n' >&2

  if gh release verify-asset --help >/dev/null 2>&1; then
    gh release verify-asset "${TAG}" "${VERIFY_DIR}/${ARCHIVE_NAME}" --repo "${UPSTREAM_REPO_VAL}" >&2
    gh release verify-asset "${TAG}" "${VERIFY_DIR}/SHA256SUMS" --repo "${UPSTREAM_REPO_VAL}" >&2
    printf '  [OK] GitHub Immutable Release asset attestation verified\n' >&2
  fi
fi

if [ "${USE_CACHE}" = "true" ]; then
  mkdir -p "${CACHE_DIR}"
  if [ "${BUNDLE_FROM_CACHE}" = "false" ]; then
    cp "${VERIFY_DIR}/${ARCHIVE_NAME}" "${CACHE_DIR}/${ARCHIVE_NAME}"
    cp "${VERIFY_DIR}/SHA256SUMS" "${CACHE_DIR}/SHA256SUMS"
    if [ -f "${VERIFY_DIR}/SHA256SUMS.minisig" ]; then
      cp "${VERIFY_DIR}/SHA256SUMS.minisig" "${CACHE_DIR}/SHA256SUMS.minisig"
    fi
  fi
  if [ -f "${WORK_DIR}/minisign.tar.gz" ] && [ ! -f "${CACHE_DIR}/tools/minisign-0.12-linux.tar.gz" ]; then
    mkdir -p "${CACHE_DIR}/tools"
    cp "${WORK_DIR}/minisign.tar.gz" "${CACHE_DIR}/tools/minisign-0.12-linux.tar.gz"
  fi
fi

zstd -d -q -c "${VERIFY_DIR}/${ARCHIVE_NAME}" > "${WORK_DIR}/archive.tar"

python3 - "${WORK_DIR}/archive.tar" "${PKG_NAME}" <<'PY'
import os
import sys
import tarfile

tar_path, expected_root = sys.argv[1:3]
prefix = expected_root + "/"

with tarfile.open(tar_path, "r:") as tf:
    members = tf.getmembers()
    if not members:
        sys.stderr.write("error: release archive is empty\n")
        sys.exit(1)
    for m in members:
        norm = os.path.normpath(m.name)
        if m.name.startswith("/") or norm == ".." or norm.startswith("../"):
            sys.stderr.write(f"error: unsafe path in release archive: {m.name!r}\n")
            sys.exit(1)
        if norm != expected_root and not norm.startswith(prefix):
            sys.stderr.write(f"error: unexpected archive entry outside {expected_root}/: {m.name!r}\n")
            sys.exit(1)
        if m.issym() or m.islnk():
            sys.stderr.write(f"error: unexpected link entry in release archive: {m.name!r}\n")
            sys.exit(1)
        if not (m.isfile() or m.isdir()):
            sys.stderr.write(f"error: unexpected special file in release archive: {m.name!r}\n")
            sys.exit(1)
PY

tar --no-same-owner --no-same-permissions -xf "${WORK_DIR}/archive.tar" -C "${EXTRACT_DIR}"

EXTRACTED_ROOT="${EXTRACT_DIR}/${PKG_NAME}"
if [ ! -f "${EXTRACTED_ROOT}/bin/temzunari" ] || [ ! -f "${EXTRACTED_ROOT}/bin/temzunari-lsp" ]; then
  printf 'error: extracted archive missing bin/temzunari or bin/temzunari-lsp\n' >&2
  exit 1
fi
if [ ! -d "${EXTRACTED_ROOT}/lib/std" ]; then
  printf 'error: extracted archive missing lib/std sysroot\n' >&2
  exit 1
fi

chmod 0755 "${EXTRACTED_ROOT}/bin/temzunari" "${EXTRACTED_ROOT}/bin/temzunari-lsp"

if [ -n "${EXPECTED_BIN_SHA256}" ]; then
  ACTUAL_BIN_SHA="$(sha256sum "${EXTRACTED_ROOT}/bin/temzunari" | awk '{print $1}')"
  if [ "${ACTUAL_BIN_SHA}" != "${EXPECTED_BIN_SHA256}" ]; then
    printf 'error: extracted temzunari binary SHA-256 mismatch (expected %s, got %s)\n' "${EXPECTED_BIN_SHA256}" "${ACTUAL_BIN_SHA}" >&2
    exit 1
  fi
  printf '  [OK] Extracted binary SHA-256 matches bootstrap.lock (%s)\n' "${ACTUAL_BIN_SHA}" >&2
fi

INSTALL_BASE="${RUNNER_TMP}/setup-temzunari-install"
mkdir -p "${INSTALL_BASE}"
INSTALL_CONTAINER="$(mktemp -d "${INSTALL_BASE}/temzunari-${VERSION}-XXXXXX")"
SYSROOT_DIR="${INSTALL_CONTAINER}/${PKG_NAME}"
mv "${EXTRACTED_ROOT}" "${SYSROOT_DIR}"

GOT_VER="$("${SYSROOT_DIR}/bin/temzunari" version)"
WANT_VER="temzunari ${VERSION}"
if [ "${GOT_VER}" != "${WANT_VER}" ]; then
  printf 'error: smoke check failed (expected %s, got %s)\n' "${WANT_VER}" "${GOT_VER}" >&2
  exit 1
fi

CACHE_HIT_OUT="false"
if [ "${STEP_CACHE_HIT:-}" = "true" ] || [ "${BUNDLE_FROM_CACHE}" = "true" ]; then
  CACHE_HIT_OUT="true"
fi

printf '%s\n' "${SYSROOT_DIR}/bin" >> "${GITHUB_PATH}"
{
  printf 'cache_hit=%s\n' "${CACHE_HIT_OUT}"
  printf 'temzunari_path=%s\n' "${SYSROOT_DIR}/bin/temzunari"
  printf 'temzunari_lsp_path=%s\n' "${SYSROOT_DIR}/bin/temzunari-lsp"
  printf 'sysroot_path=%s\n' "${SYSROOT_DIR}"
} >> "${GITHUB_OUTPUT}"

printf '==> [setup-temzunari] Installed %s at %s (cache-hit=%s)\n' "${GOT_VER}" "${SYSROOT_DIR}" "${CACHE_HIT_OUT}" >&2
