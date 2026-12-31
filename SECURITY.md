# Security

Only supported branch is `main`. There is no security bounty.

Report a vulnerability in the H core (`src/*.hln`), V Fast-RT core/bindings/CLI (`src/verglas_pt.v`, `bindings/v/verglas/`, `tools/verglas_cli.v`), Corbel IR shader emitter (`.cbir`), or HV verifier and guest policy (`tools/verglas_verify.hlv`, `tools/verglas_guest_policy.hlv`) through [GitHub private vulnerability reporting](https://github.com/hlangdev/Verglas/security/advisories/new). Do not open a public issue for a vulnerability.

External dependencies (`h-lang`, `hv-lang`, `corbel`, and V) follow their upstream security advisories.

A crash, rendering artifact, or build failure on non-sensitive input is a normal bug. Use a public issue for that.
