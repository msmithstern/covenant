# Agent working rules carried over from Tally's CLAUDE.md

Starting point for Covenant's CLAUDE.md. Edit before use.

- Never run in auto mode. Propose a plan before each build stage and wait for approval.
- Rhombus is niche: do not guess APIs. Check the Rhombus docs and the course examples (Pricing Rules DSL in `reference/dsl1-starter/`, Liquid Shplait). If unsure, say so.
- Write tests alongside every feature: at least one passing program and one program that triggers each error/warning.
- Commit to git after each working stage.
- Use synthetic data only. Never commit real data.
- When an implementation choice differs from the approved proposal, log it in `DEVIATIONS.md` (what changed and why).
- If the spec is ambiguous, ask instead of inventing semantics.
- Static checks run at COMPILE TIME (in `#%module-begin`), so `raco make` fails and errors point to source locations. Timebox getting this working; if it isn't working by then, stop and say so.
- Lean: show the theorem statements (and the definitions they depend on) BEFORE writing proofs. Timebox proofs; if not done, report which are proved, which are `sorry`, and why.
- The Lean model does not prove the Z3 encoding faithful; say so in DEVIATIONS/README.

Toolchain notes from Tally:
- Racket lives at `/Applications/Racket v9.3/` (the path has a space; quote it in scripts).
- DrRacket launched from the Dock has no shell PATH: Z3 lookup falls back to fixed install paths (see `covenant/z3.rkt`).
- Lean, Lake, Z3 and Racket are on PATH in non-login shells on this machine (checked 2026-12-20).
