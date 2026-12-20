# Backend dependency audit — 2026-12-21

Scope: backend dev/tooling dependency remediation. Runtime source and direct dependency
ranges are unchanged. Lockfile updates and two narrowly scoped, same-major overrides
keep `@nestjs/mau`'s `undici` on patched 6.29.1 and Nest CLI's `minimatch` on patched
11.0.19. No `npm audit fix --force` or major upgrade was run.

## Compatible updates

| Package | Before | After | Reason |
| --- | --- | --- | --- |
| `cross-spawn` | 7.0.6 | 7.1.2 | Removes the critical Windows command/argument injection advisories. |
| `glob` | 13.0.6 | 13.0.7 | Patches the older AbortSignal advisory. New brace/ignore advisories also affect 13.0.7 and require glob 14.0.6+, so remain for major review. |
| `semver` | 6.3.1 / 7.8.5 | 6.3.2 / 7.8.6 | Patches vulnerable range parsing across resolved copies. |
| `terser` | 5.51.2 | 5.51.4 | Moves past the affected sourcemap advisory range. |
| `@nestjs/cli` | 12.0.11 | 12.0.15 | Updates the same major line. A scoped override moves nested `minimatch` 11.0.9 → 11.0.19. |
| `undici` under `@nestjs/mau` | 6.20.1 | 6.29.1 | Scoped same-major override patches High advisories without changing the Nest CLI package. |

`npm ci`, build, lint and `npm test` passed after the lockfile/override changes.
Ledger/Tax tests reported 39 passed and 1 skipped locally; the independent two-connection
PostgreSQL case requires `TEST_DATABASE_URL`. Production audit is clean:
`npm audit --omit=dev --audit-level=moderate` reports zero.

## Remaining full-audit findings

After the compatible updates, full `npm audit` reports 22 findings in the dev/tooling
tree: 0 critical, 1 high, 18 moderate and 3 low. The remaining high path is:

- `tmp@0.0.33` → `external-editor@3.1.0` → `inquirer@8.2.6` → `@nestjs/mau@0.2.9`.

`tmp@0.0.33` is pinned through the old `external-editor`/Inquirer tool chain. The
available fixed `tmp` line is a major jump from `0.0.x`; npm proposes replacing
`@nestjs/mau` with `0.0.6` and marks that semver-major too. Moderate findings remain
in Jest/`glob`; the affected `glob@13` line has no patched 13.x release in the
registry audit data. These require a separate major/tooling compatibility review.
No claim of a clean full audit is made.

## CI evidence

The security PR's backend CI runs `npm ci`, build/lint/tests, real PostgreSQL 16 tests,
production audit, migration rehearsal and demo. Link the current PR check after the
final docs commit; the workflow result, not this note, is authoritative for HEAD.
