# setup-temzunari

GitHub Action to install the **Temzunari** (`/te.mɯ.zɯ.na.ɾi/`) compiler (`temzunari`), language server (`temzunari-lsp`), and standard library sysroot (`lib/std`) with multi-layer cryptographic verification.

## Features

- **Zero-npm Composite Action**: Pure `bash` + Python 3 standard library with zero external npm dependencies or opaque bundled JavaScript artifacts.
- **4-Layer Cryptographic Supply-Chain Verification (Fail-Closed by Default)**:
  1. **GitHub Immutable Release Attestation** (`gh release verify-asset`)
  2. **SLSA Build Level 2 Provenance** (`gh attestation verify --signer-workflow temzunari/temzunari/.github/workflows/_build-release.yml --deny-self-hosted-runners`)
  3. **Offline Minisign Signature & Keyring Policy** (`keys/minisign/keyring.json` enforcing tag validity boundaries and revocation checks)
  4. **SHA-256 Checksum & Cache-Poisoning Defense** (caches only the raw release bundle and re-runs all cryptographic checks on every cache hit before extracting to an isolated `$RUNNER_TEMP` directory)
- **Sysroot-Ready Installation**: Preserves `<sysroot>/bin/{temzunari,temzunari-lsp}` and `<sysroot>/lib/std` so `temzunari` resolves the standard library automatically without requiring `TEMZUNARI_STD_DIR`.

## Usage

> **Supply-Chain Best Practice**: Always pin `temzunari/setup-temzunari` to its full-length 64-character SHA-256 commit hash (e.g. via [`pinact`](https://github.com/suzuki-shunsuke/pinact)).

### Install Latest Release

```yaml
steps:
  - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
    with:
      persist-credentials: false

  - uses: temzunari/setup-temzunari@9cd490ce07f1f71f6f861984ff0ddc16ff22063055ac636731c1ee9352b45025 # v0.1.0

  - run: |
      temzunari version
      temzunari test --mode=release-safe
```

### Pin an Exact Version & Archive SHA-256

```yaml
  - uses: temzunari/setup-temzunari@9cd490ce07f1f71f6f861984ff0ddc16ff22063055ac636731c1ee9352b45025 # v0.1.0
    with:
      version: "2.6.0"
      sha256: "eb3c6fa6a42bfdf0cea6ca6f64f85c6d55e044edf55b029c1e2148393c75a0ec"
```

### Read Version from `bootstrap.lock` or `.temzunari-version`

When pointing `version-file` at a `bootstrap.lock`, `setup-temzunari` automatically enforces `BOOTSTRAP_VERSION`, `BOOTSTRAP_ARCHIVE_SHA256`, and `BOOTSTRAP_BIN_SHA256`:

```yaml
  - uses: temzunari/setup-temzunari@9cd490ce07f1f71f6f861984ff0ddc16ff22063055ac636731c1ee9352b45025 # v0.1.0
    with:
      version-file: "bootstrap.lock"
```

## Inputs

| Name | Required | Default | Description |
| :--- | :---: | :---: | :--- |
| `version` | No | `""` | Temzunari version (`"latest"`, `"2.6.0"`, `"v2.6.0"`). Defaults to `"latest"` when `version-file` is unset. |
| `version-file` | No | `""` | Workspace-relative path to `bootstrap.lock` or `.temzunari-version` (mutually exclusive with `version`). |
| `sha256` | No | `""` | Optional expected 64-character hex SHA-256 digest of `temzunari-<version>-linux-x86_64.tar.zst`. |
| `verify-attestation` | No | `"true"` | Verify SLSA Build Level 2 provenance and GitHub Immutable Release attestations via `gh`. |
| `verify-minisign` | No | `"true"` | Verify offline Minisign signature (`SHA256SUMS.minisig`) against [`keys/minisign/keyring.json`](./keys/minisign/keyring.json). |
| `cache` | No | `"true"` | Cache downloaded release bundle via `actions/cache` (cryptographic checks still run on every cache hit). |
| `github-token` | No | `${{ github.token }}` | Token for authenticated GitHub Releases and Attestations API requests (`contents: read` is sufficient). |

## Outputs

| Name | Description |
| :--- | :--- |
| `version` | Resolved semantic version without leading `v` (e.g. `2.6.0`). |
| `tag` | Resolved Git release tag (e.g. `v2.6.0`). |
| `cache-hit` | Whether the release bundle was restored from `actions/cache` (`"true"` or `"false"`). |
| `temzunari-path` | Absolute path to `<sysroot>/bin/temzunari`. |
| `temzunari-lsp-path` | Absolute path to `<sysroot>/bin/temzunari-lsp`. |
| `sysroot-path` | Absolute path to `<sysroot>` containing `bin/` and `lib/std/`. |

## Platform Support

`temzunari/temzunari` currently publishes native Static-PIE toolchains for **`linux-x86_64`** (`ubuntu-latest` / Linux `x86_64` runners).

## Security

- [Security Policy](./SECURITY.md) — Multi-layer verification architecture and vulnerability reporting via GitHub Private Vulnerability Reporting

## Development & Contributions

This project is developed solely by `drumato` as a personal hobby project. **External contributions (issues, pull requests, patches, and feature requests) are not accepted.** See [CONTRIBUTING.md](./CONTRIBUTING.md) for details.

AI coding agents are used as needed in the development of this project.

## Disclaimer

This repository and the Temzunari project as a whole are a personal hobby and toy project. It is **not intended for production or commercial use**, and makes no guarantees regarding quality, correctness, behavior, stability, security, or ongoing maintenance.

All code, documentation, and related materials in this project are provided **"as is," without warranty of any kind, express or implied**, including but not limited to the warranties of merchantability, fitness for a particular purpose, and non-infringement.

**Use at your own risk.** In no event shall the author or copyright holders be liable for any claim, damages, losses, or other liability arising from, out of, or in connection with this project or its use.

## License

This project is licensed under the [MIT License](./LICENSE).
