# ADR-001 — Cleanup: one home per fact, behavior-preserving refactor

- Status: accepted (implemented on `refactor/opencode-cleanup`, PR pending review)
- Date: 2026-12-10
- Supersedes: none

## Context
- `opencode/` was 1,585 lines: docs 1,040 (66%), `Dockerfile` 304 (~110 comment lines)
- Same rationale (eMudhra, `/opt/pi` off-volume, Rust/Laravel/browser quirks) repeated in
  `Dockerfile` + `COMMANDS.md` + `SANDBOXING.md`; copies had drifted (stale Alpine 3.24
  refs, `Dockerfile:NN` line refs wrong after every edit)
- Small code duplication: installer retry loop ×4, `GH_TOKEN` export ×2, git identity ×2

## Decisions
1. **One home per fact:** `COMMANDS.md` = how to run, `SANDBOXING.md` = threats/controls,
   `Dockerfile` comments = load-bearing "why" only (≤3 lines/block), `docs/SPEC.md` = flows.
   Elsewhere: link, don't restate.
2. **No line-number references** in docs — cite file + feature/section. Line refs rot silently.
3. **History → short appendix + git log.** Superseded chains (Alpine re-pins, `noexec`→`exec`)
   collapse to one-line dated bullets in `SANDBOXING.md` appendix.
4. **`retry` helper** (`retry 3 <label> "<cmd-string>"`): string API because installs are
   pipelines/`&&` chains. Arch `case` ×2 intentionally kept — outputs differ, a helper would obscure.
5. **Single-source secrets/identity:** `sandbox-entry` sources `gh-bash-env.sh` (one `GH_TOKEN`
   implementation); git identity lives only in image `git config --system`, compose `GIT_*` env dropped.
6. **Behavior-preserving:** pins, versions, ports, volumes, secrets, symlink targets unchanged.
   No renames/moves — paths are muscle memory and referenced by scripts/docs.
7. **Static verification only** (`compose config`, `sh -n`/`shellcheck`, local `retry` tests,
   diff audit) — deliberately no image build: a `--no-cache` build floats all tools to
   latest-at-build, which would confound "no behavior change" proof. Build risk accepted;
   first real build must be watched (CA-floor + `--version` checks fail loudly by design).

## Rejected
- Deep restructure (merge docs into one README, `scripts/` dir): breaks referenced paths for marginal gain
- Multi-stage build / slimming layers: changes image contents — out of scope for a cleanup
- Keeping the four retry loops inline but shorter: still 4 copies to drift

## Consequences
- Docs shrink ~40%; future edits touch one place per fact
- New `retry` enters image at `/usr/local/bin/retry` (also usable interactively)
- `docs/` added to `.dockerignore` (specs are not build context)
