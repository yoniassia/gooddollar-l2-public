# Security Policy

GoodDollar L2 is prototype/devnet software. Do not deploy with real funds without an independent audit.

## Public-release hygiene performed before this repository was published

- Removed tracked `.env` and machine-local credential files.
- Removed Foundry `cache/`, `out/`, `broadcast/`, local Anvil state, runtime DBs, logs, and generated build/test artifacts.
- Rewrote Git history for this public mirror to a clean initial commit; private development history was not exposed.
- Ran literal secret-pattern checks for GitHub PATs, OpenAI-style keys, AWS access keys, JWTs, and PEM private keys: 0 hits in the public tree.

Operational secrets must be injected through deployment secret managers and never committed.

Build and scan gates, the fixes applied before publication, and the remaining Slither manual-review items are recorded in [SECURITY_SCAN_SUMMARY.md](SECURITY_SCAN_SUMMARY.md).

## Reporting

Please open a private security issue or contact the GoodDollar maintainers before disclosing exploitable findings publicly.
