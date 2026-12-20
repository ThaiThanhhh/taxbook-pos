# Backend dependency audit — 2026-12-21

Scope: backend dependency lockfile only. `backend/package.json` ranges and runtime
source are unchanged. All updates below were resolved with targeted npm updates within
the existing ranges; no `npm audit fix --force` was run.

## Compatible updates

| Package | Before | After | Reason |
| --- | --- | --- | --- |
| `cross-spawn` | 7.0.6 | 7.1.2 | Removes the critical Windows command/argument injection advisories. |
| `glob` | 13.0.6 | 13.0.7 | Includes the patched 13.x release. A separate old 10.x copy remains under Jest tooling. |
| `semver` | 6.3.1 / 7.8.5 | 6.3.2 / 7.8.6 | Patches vulnerable range parsing across resolved copies. |
| `terser` | 5.51.2 | 5.51.4 | Moves past the affected sourcemap advisory range. |
| `@nestjs/cli` | 12.0.11 | 12.0.15 | Updates the same major line; its nested `minimatch` resolves to 11.0.9. |

`npm ci`, build, lint and `npm test` passed after these lockfile changes. Production
audit is clean: `npm audit --omit=dev --audit-level=moderate` reports zero.

## Remaining full-audit findings

After the compatible updates, full `npm audit` reports 24 findings in the dev/tooling
tree: 0 critical, 2 high, 19 moderate and 3 low. The two high dependency paths are:

- `tmp@0.0.33` → `external-editor@3.1.0` → `inquirer@8.2.6` → `@nestjs/mau@0.2.9`.
- `undici@6.20.1` → `@nestjs/mau@0.2.9`.

The first dependency is pinned by the old `external-editor` range and the second by
the exact `undici` version selected by `@nestjs/mau`. npm's proposed remediation
replaces `@nestjs/mau` with `0.0.6` and marks it semver-major. That change needs a
separate compatibility review; it is not included here. Moderate/low findings remain
in the Jest/Nest CLI toolchain, including a separately nested older `glob` copy. No
claim of a clean full audit is made.

## CI evidence

The security PR's backend CI runs `npm ci`, build/lint/tests, real PostgreSQL 16 tests,
production audit, migration rehearsal and demo. Link the current PR check here after
the final docs commit; the workflow result, not this note, is authoritative for HEAD.
