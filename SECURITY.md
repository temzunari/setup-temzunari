# Security Policy

## Scope & Disclaimer

This repository (`temzunari/setup-temzunari`) and the Temzunari project are personal hobby and experimental projects maintained solely by their author (`drumato`). They are **not intended for production or commercial use**, come with no security guarantees or SLA, and do not operate a bug bounty program.

## Supply-Chain Verification & Hardening Model

`setup-temzunari` enforces a defense-in-depth verification pipeline whenever installing a Temzunari release:

1. **SLSA Build Level 2 Provenance & Immutable Release Attestations**: By default (`verify-attestation: "true"`), both `temzunari-<version>-linux-x86_64.tar.zst` and `SHA256SUMS` are verified with `gh attestation verify` against `--repo temzunari/temzunari --signer-workflow temzunari/temzunari/.github/workflows/_build-release.yml --deny-self-hosted-runners`, and with `gh release verify-asset` when supported by the runner's `gh` CLI.
2. **Offline Minisign Signatures & Keyring Policy**: By default (`verify-minisign: "true"`), `SHA256SUMS.minisig` is verified against the in-repository public keyring ([`keys/minisign/keyring.json`](./keys/minisign/keyring.json)), enforcing tag validity ranges, rotation boundaries, and unconditional rejection of `revoked` keys. When `minisign` is not pre-installed on the runner, `minisign 0.12` is verified against its pinned SHA-256 digest (`9a599b48ba6eb7b1e80f12f36b94ceca7c00b7a5173c95c3efc88d9822957e73`) before execution.
3. **Cache-Poisoning Resistance**: `actions/cache` stores only the unextracted release bundle (`*.tar.zst`, `SHA256SUMS`, `SHA256SUMS.minisig`). All enabled cryptographic verifications and archive path-traversal checks execute **even on cache hits** prior to extracting into a fresh `$RUNNER_TEMP` directory.
4. **Zero-npm Composite Action & Template-Injection Prevention**: `action.yml` contains zero npm dependencies and zero `${{ ... }}` template interpolations inside `run:` blocks; all external action references are pinned to full 40-character commit SHAs and audited continuously by `zizmor`, `CodeQL (actions)`, and `OpenSSF Scorecard`.
5. **Immutable Releases & Permanent Tag Protection**: All tags on `temzunari/setup-temzunari` are protected against deletion and force-updates (`protect-tags`, zero bypass actors), and releases are published as GitHub Immutable Releases.

## Reporting a Security Issue

Because this repository is a personal project with public Issues and Pull Requests restricted, formal vulnerability response is provided on a best-effort basis only.

If you discover a security vulnerability (for example, an accidental credential exposure or repository supply-chain issue), please avoid disclosing exploit details publicly and report it via **GitHub Private Vulnerability Reporting**:

- Private vulnerability report form: <https://github.com/temzunari/setup-temzunari/security/advisories/new>
- Repository security overview and advisories: <https://github.com/temzunari/setup-temzunari/security>

### Disclosure Process & Expectations

- **Initial acknowledgment**: Best-effort target within 7 days of receiving a private report.
- **Coordinated vulnerability disclosure**: Please allow up to 90 days for investigation, remediation, or confirmation before public disclosure, following standard coordinated vulnerability disclosure guidelines (<https://github.com/ossf/oss-vulnerability-guide/blob/main/maintainer-guide.md>).
