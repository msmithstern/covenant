# Covenant — Data Contract DSL (CSCI 1730 Capstone)

Covenant is a language for data contracts between services: what a payload must look like (including rules that relate fields to each other), how contracts change between versions, and how old data migrates to new versions. Static checks use Z3; properties of the language are proved in Lean.

**Deadline: Monday, Jan 4, 2027.** Prioritize a correct core over extras.

## Sources of truth
- `docs/approved-proposal.md`: the approved proposal. The baseline for `DEVIATIONS.md`.
- **This file**: the working spec. Where it differs from the proposal, this file wins and the difference is logged in `DEVIATIONS.md`.
- `docs/private/capstone-requirements.md`, `docs/private/expectations.md`: the professor's requirements. Gitignored: read them locally, never commit or quote them into committed files. Essentials if they are missing:
  - Lean component proving theorems about the language; Z3 component proving properties of programs.
  - Graded by inspecting the repo plus an hour-long call.
  - The design is the user's. The agent may implement, but the user must confirm every stage is what he intended and be able to explain how he confirmed it. So every stage has a verification step (see Build order).
- `reference/final-dsl-assignment.md`: the final-project handout (expectations are similar).

## Working rules for the agent
- Never run in auto mode. Propose a plan before each build stage and wait for approval.
- Rhombus is niche: do not guess APIs. Check the Rhombus docs and the course examples (`reference/dsl1-starter/`, Liquid Shplait). If unsure, say so.
- **Ask whenever a question comes up.** If the spec is ambiguous or silent, a design choice is needed, a result is surprising, or a test fails for a reason you can't explain: stop and ask. Never invent semantics or guess.
- **Every keyword or syntax choice not written in this file must be run by the user first.**
- Write tests alongside every feature: at least one passing program and one program that triggers each error/warning.
- Every example program in this file must exist as a test and must pass.
- Commit to git after each working stage. Keep this file consistent when decisions change: update it in the same commit.
- Update `README.md` at the end of every stage so it describes what currently works (see README below). Never describe features that don't exist yet as working.
- When an implementation choice differs from the approved proposal, log it in `DEVIATIONS.md` (what changed and why).
- Use synthetic data only. Never read or commit anything in `private/`.
- Timeboxes: if a stage runs well past its estimate, stop and report rather than pushing on.

## Toolchain (verified 2026-12-20)
- Racket v9.3 [cs] with Rhombus, at `/Applications/Racket v9.3/` (**the path has a space; quote it**).
- Z3 5.4.1 at `/opt/homebrew/bin/z3`. Override with `COVENANT_Z3=/path/to/z3`.
- Lean 4.37.1 via elan (`~/.elan/bin`), no Mathlib. `lean/lean-toolchain` pins it.
- lean, lake, z3 and racket are all on PATH in non-login shells.
- Racket's `json` library reads `12.34` as a float (checked). Do not use it for payloads; see Stage 0.

## Repo layout
```
Makefile  README.md  CLAUDE.md  DEVIATIONS.md  .gitignore
covenant/        the language, installed as package "covenant" (--link)
  info.rkt main.rkt (reader + #%module-begin; currently a stub)
  z3.rkt         Z3 subprocess, SMT-LIB strings, exact model values (from Tally)
  errors.rkt     static_error / run_error / data_error / warn (from Tally)
  json.rkt       JSON reader: exact numbers, line:col for every value (stage 0)
tests/
  spec/          tests written by the user (the agent never edits these)
    json/ok/ json/error/ positions.txt   stage 0 (see tests/spec/json/README.md)
  json/          the agent's JSON tests, same layout as spec/json/
  unit/          unit tests (raco test)
  programs/pass/ fail/ runfail/   with .expected / .expected-error / .expected-warnings
  fixtures/      payloads, fake z3 scripts
  run-tests.rkt  test runner (from Tally)
tools/install.rkt  tools/check-setup.rkt
lean/            Lean model and proofs
docs/            proposal (+ docs/private/, gitignored)
reference/       course materials; reference/tally/ is READ ONLY
```
`make`, `make test`, `make check`, `make lean`, `make clean`, `make uninstall`.

**Reuse from Tally.** `covenant/z3.rkt`, `errors.rkt`, `main.rkt`, the tools, the Makefile and the test runner were copied from Tally (github.com/msmithstern/tally) and renamed. `reference/tally/` holds Tally files to *read* for patterns (see its README): splitting `||` into cases for Z3, retrying `unknown` with other seeds, replaying models through the interpreter, skipping Z3 in DrRacket's background expansion. Tally's semantics do not apply to Covenant.

## Syntax
A file is `#lang covenant`, parsed as Shrubbery (checked 2026-12-21: every form below parses). Keywords: lowercase for structure, UPPERCASE inside rules. Comma-separated lists must be inside `{}` or `()`.

```
#lang covenant

closed contract Payment v1:
  fields:
    id: string
    status: enum("authorized", "captured", "refunded", "failed")
    amount_captured: int
    fee: int
    net: int
    captured_at: timestamp?
    refunded_at: timestamp?
    optional note: string
    card: object?
    bank_account: object?
  rules:
    fee + net == amount_captured
    refund_time: IF status == "refunded" THEN refunded_at IS NOT NULL AND captured_at IS NOT NULL
                                             AND refunded_at >= captured_at
    id MATCHES "pay_.*"
    EXACTLY ONE OF {card, bank_account}

migrate Order v1 -> v2:
  shipments = ...
  remove {carrier, tracking_number, shipped_at}

connect Vendor.Order v3 -> Billing.Order v1
```

- **Contracts:** `[closed] contract Name vN:` with a `fields:` block and a `rules:` block. Versions are `v1`, `v2`, ... (one identifier; the parser reads the number).
- **Fields:** `name: T` (present, not null); `name: T?` (present, may be null); `optional name: T` (may be absent); `optional name: T?` (may be absent or null).
- **Rules:** one per line, optionally named: `name: rule`. A named rule is a single identifier directly followed by a block. Names appear in error messages.
- **Migrations:** `migrate Name vN -> vM:` followed by a block of `field = expr` lines and `remove {…}`.
- **Connections:** `connect Producer vN -> Consumer vM`.

## Types
`int`, `decimal`, `decimal(n)` (at most n digits after the point), `string`, `bool`, `timestamp`, `timestamp(assume "-05:00")`, `duration`, `enum(...)`, `object`, `list`, and `T?`.
- `int` may be used where `decimal` is expected, not the reverse.
- Decimals are **exact** at runtime (never floats) and map to Z3 `Real`.
- Timestamps are ISO 8601 and must carry a zone (`Z` or `±hh:mm`); they are stored as UTC instants. `timestamp(assume "<offset>")` accepts zoneless values and applies that fixed offset. Only fixed offsets; no named zones.
- Durations are literals like `7 days` or `2 hours`, stored as seconds (no months or years).

## JSON payloads
Decided 2026-12-22 (stage 0).
- **Numbers** keep their exact value and their original text. All semantics use the value only: `12.340` satisfies `decimal(2)` and `5.0` is an `int`. The text is for error messages.
- **Exponents** beyond ±1000 are an error (`1e1000000000` would need a billion digits). Digits written out are not limited.
- **Duplicate keys** in one object are an error, reported at the second occurrence, naming the first. Keys are compared after decoding escapes.
- **Positions** count lines and columns from 1. A column is one character (a tab is one column); LF, CRLF and a lone CR end a line.
- **Where errors point:** a missing `,` or `:` just after the previous token; an unclosed bracket or string where it opens (the innermost); a trailing comma at the comma; anything else at the offending token.
- Any JSON value may be the top level. Unpaired surrogate escapes and invalid UTF-8 are errors; a leading byte-order mark is ignored.

## Rules language
Notation: `p` field path, `x` bound name, `l` list, `e` expression, `c` constraint.
- **Field paths:** `field`, `obj.field`; inside `FOR EACH` / `SUM`, `x.field`.
- **Arithmetic:** `+ - *`, including field × field (nonlinear: Z3 may return unknown; report it honestly). `timestamp ± duration`.
- **Comparisons:** `== != < <= > >=`. Chains (`a <= b <= c`) mean `a <= b AND b <= c`.
- **Booleans:** `AND OR NOT`.
- **Aggregates:** `SUM(x IN l WHERE c: e)` (the `WHERE c` is optional), `COUNT(l)`.
- **Constraint forms:** relations (boolean expressions); `IF c THEN c`; `p IS NULL`; `p IS MISSING`; `p IN {…}`; `p MATCHES "regex"`; `EXACTLY ONE OF {…}`; `FOR EACH x IN l: c` (nestable).

**Core vs sugar.** The parser desugars immediately; everything after it (type checker, validator, Z3 encoding, Lean model) sees only the core.
- `p IS NOT NULL` → `NOT (p IS NULL)`
- `p IS PRESENT` → `NOT (p IS MISSING)`
- comparison chains → `AND` of comparisons

## Semantics
- **Open vs closed:** contracts are open by default (extra fields are allowed and ignored). A `closed` contract rejects fields it does not list.
- **Null vs missing are distinct.** `"x": null` is null; leaving `x` out is missing.
- **Strict typing of null/missing.** Using a field that may be null or missing is a type error unless guarded. Guards narrow the type:
  - inside `THEN` of `IF p IS NOT NULL THEN …` (and `IS PRESENT`);
  - to the right of `AND`: `p IS NOT NULL AND p > 3`;
  - inside a `FOR EACH` body after a guard on the element.
  These are the only narrowing positions.
- **Regex:** a documented subset (literals, `.`, character classes, `* + ?`, `{m,n}`, `|`, groups), matched against the whole string. No backreferences or lookaround. Each regex is translated to both a Racket regexp and a Z3 regex term; the two must agree (test this).
- **Lists:** `FOR EACH` whose body mentions only its own element is verified for lists of any length. Aggregates, nested quantifiers that relate elements, and anything else relating list elements are verified only up to a bound N (default 5, configurable). Every report states the bound it used.

## Checks by notion of time
From the approved proposal's Errors section. There are three notions of time; each has a static point (checks before the program runs) and a dynamic point (when the program runs).

1. **Writing a contract.** The program is the contract itself.
   - Static errors:
     - type errors in declarations or rules (comparing incompatible types, arithmetic on non-numbers, unknown fields, etc.); the error names the expression and the types that did not match;
     - a set of rules that cannot all hold at once; the error reports the conflicting rules (by name where named).
   - Static warning: a redundant rule.
   - Dynamic errors (validating a payload): malformed input, or a violated rule. The error says what violated the contract: which part of the input is malformed, or which rule was violated. Point at the payload path (`items[1].price`) and its line:col.
2. **Connecting services.** The program is the `connect` declaration, which names the producer's and the consumer's contracts. The static check: does every payload the producer's contract allows also satisfy the consumer's contract?
   - Static errors:
     - errors in the declaration: a contract or version that does not exist, or a type mismatch between the two contracts. The error names the missing contract or the mismatched field;
     - a compatibility failure (the producer allows a payload the consumer's contract rejects). The error gives a counterexample payload;
     - *(addition, not in the proposal)* a closed consumer with an open producer. An open producer may send extra fields, so the connection can never be guaranteed.
   - Dynamic: each service validates payloads against its own contract, as in notion 1. A payload that passes the producer's contract but fails the consumer's should never happen once the static check passes.
3. **Changing versions.** The program is a pair of contract versions (v1 and v2) and, if defined, the migration between them.
   - Static check 1, compatibility: does v2 accept every valid v1 record as-is? If not and there is no migration, static error: a migration is required, with a counterexample v1 record that v2 rejects.
   - Static check 2, preservation (if a migration is defined): does every valid v1 record satisfy v2 once migrated? If not, static error with a counterexample v1 record.
   - Static errors: type errors in the migration.
   - Static warning: a migration defined between versions that are already compatible.
   - Dynamic: running the migration on stored v1 data. This should produce no errors once the static checks pass.

**Implementation note (not in the proposal; discuss with the user when building stages 4–5).** A run-time failure after a passing check is still possible when: a list exceeds the verified bound N; a contract version changed after the check ran (version drift); a producer doesn't actually validate its output; or the Z3 encoding doesn't match the validator. Tests should cover the cases that can be tested.

**Every Z3 counterexample is replayed through the real validator before it is reported.** If the validator disagrees, that is a bug in the encoding: report it as an internal error, never as a user error.

Z3 `unknown` (after retrying other seeds) or a timeout is reported as "could not be decided", never as passed.

Static errors print as `file:line:col: message` with no Racket stack trace.

## Build order
Each stage: plan → user approval → implement with tests → **user verifies** → commit.

**Tests and who writes them.**
- Before each stage is implemented, the user writes its key tests, including their **expected outputs** (e.g. which rule fails, at which path), in **`tests/spec/`**. Wait for these tests before implementing the stage.
- **`tests/spec/` belongs to the user. Read it, run it, but never create, edit, rename or delete anything in it.** Agent-written tests go elsewhere in `tests/` (same formats; e.g. `tests/json/` next to `tests/spec/json/`). The test runner runs both.
- The agent then adds more tests (edge cases). List every new test with its expected result in the stage report, so the user can review each expectation, not just that it passes.
- If a user-written test seems wrong, say so and ask; don't "fix" it.
- The user runs the full suite himself before approving the stage.

| # | Stage | Est. days | Verification (user) |
|---|---|---|---|
| 0 | JSON reader: exact numbers, line:col for every value, clear errors on malformed input | 0.5 | Unit tests: `12.34` is exact; bad JSON reports the right position |
| 1 | Parser, desugaring, type checker | 2.5 | `pass`/`fail` programs for every type error; inspect the desugared core for a few examples |
| 2 | Runtime validation | 1 | The proposal's payloads pass; hand-broken payloads fail naming the right rule and path |
| 3 | Z3 for one contract: satisfiability, conflicting rules, redundancy | 2.5 | Counterexamples replayed through the validator; contradictory contracts in `fail` tests |
| 4 | Versions: compatibility, migration language, preservation check | 2.5 | Order v1→v2 passes; the forgotten-`tracking_number` bug is caught; random migrated v1 payloads all pass v2 |
| 5 | Connections; then imports across files | 1 | Producer/consumer pairs, including closed consumer + open producer |
| 6 | CLI (`covenant check`, `validate`, `migrate`) and error polish | 0.5 | Run the proposal's CLI example |
| 7 | Lean | 2 | No `sorry`; `#print axioms`; small examples that match the tests |
| | Buffer | 1.5 | |

**Random testing.** When Z3 says two contracts are compatible (or a migration preserves validity), generate many payloads and confirm the validator agrees.

If time runs short: cut imports across files first, then trim the Lean theorems to the core ones.

**Alongside the build (user):** collecting documented constraints from real API docs. They feed test cases and the limits section.

## Lean (deferred)
Planned theorems, from the proposal:
- validation always terminates with accept, or reject with a reason;
- migrations are total and deterministic;
- composing two sound migrations gives a sound migration;
- type soundness;
- candidate: if a connection check passes and the producer accepts a payload, the consumer accepts it.

**Before stage 7, show the user the formal statements and the definitions they depend on, and wait for approval before writing proofs.** The model covers the core only (after desugaring). The Lean model does not prove the Z3 encoding faithful; say so in the README and `DEVIATIONS.md`.

## README
The README is part of what gets graded (the professor inspects the repo). It should contain:
- what Covenant is (2–3 sentences) and a short example contract;
- install and build (`make`, requirements: Racket 9.3 with Rhombus, Z3, optionally Lean);
- how to run things: `make test`, `make lean`, and the CLI once it exists;
- what works now, stage by stage, with pointers to example programs;
- how correctness is checked: the tests, counterexample replay, random testing, the Lean theorems, and the limits (the list bound N, and that Lean does not prove the Z3 encoding faithful);
- known limitations and pointers to `DEVIATIONS.md`;
- attribution: infrastructure adapted from Tally, which adapted it from the CSCI 1730 Pricing Rules starter kit.

The README is user-facing prose, and the professor is allergic to AI-written prose. Keep it short and factual, and flag it for the user to review and rewrite in his own words before the final submission.

## Open questions (decide with the user before the stage that needs them)
- **Migrations:** are fields a migration does not mention copied unchanged? (Stage 4.) Exact syntax for building objects and lists, `MAP(x IN l: e)` and `IF c THEN e ELSE e`.
- **Nested structure:** syntax for `object` and `list` field types with their own fields (e.g. `items: list:` plus an indented block?). Needs a parse test. (Stage 1.)
- **`enum(...)` vs `enum {…}`:** the parse test used parentheses. (Stage 1.)
- **Durations in payloads:** how a `duration` field appears in JSON, if at all. (Stage 1.)
- **Imports:** syntax for referring to contracts in other files. (Stage 5.)
- **Whether `SUM(x IN l WHERE c: e)` parses as written** inside parentheses. (Stage 1.)

## Known deviations to log in DEVIATIONS.md
- `==` for equality (the proposal uses `=`).
- Versions written `v1` (the proposal uses `VERSION 1`); contract bodies are `fields:` / `rules:` blocks rather than `MUST CONTAIN {…}`.
- `p IS NOT NULL` replaces `MUST NOT NULL p`; added `IS MISSING` / `IS PRESENT`, `optional`, `closed`.
- Added `decimal(n)`, `duration`, `timestamp ± duration`, `timestamp(assume …)`, `SUM … WHERE`, `COUNT`.
- Patterns use full-string regex via `MATCHES "…"` (the proposal's examples used `LIKE`).
- Added a static error for a closed consumer connected to an open producer.
- Z3 `unknown` and timeouts are reported as "could not be decided" (the proposal doesn't cover them).
