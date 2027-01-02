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
- `core`, `parse`, `types` and `regex` are written in Rhombus, because the user has to explain them; the reader (`read.rkt`) and the infrastructure are in Racket.
- **Stop and report** (what was tried, and the options) when: the same problem survives two different fixes; a Rhombus feature can't be confirmed from its docs, the reference code or a small experiment; passing would need a change to a test, an expected result, a message or the spec; the next step is a workaround (a special case for one test, a caught-and-ignored error, moving logic from Rhombus to Racket); or Rhombus and Racket values don't match up and a plain conversion in one place doesn't fix it.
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
  info.rkt main.rkt (reader + #%module-begin; checks run at compile time)
  z3.rkt         Z3 subprocess, SMT-LIB strings, exact model values (from Tally)
  errors.rkt     static_error / run_error / data_error / warn (from Tally)
  json.rkt       JSON reader: exact numbers, line:col and original text for every value (stage 0)
  read.rkt       Shrubbery reader; turns its errors into Covenant errors (stage 1)
  core.rhm       the core language, and printing it in core notation (stage 1)
  parse.rhm      Shrubbery -> core, including desugaring (stage 1)
  regex.rhm      MATCHES patterns -> a tree (stage 1), and matching it (stage 2)
  types.rhm      names, types and narrowing (stage 1)
  timestamp.rhm  timestamp text -> an exact instant (stage 2)
  validate.rhm   checks a payload: fields, then rules (stage 2)
  encode.rhm     questions about rules -> Z3 formulas, and Z3's answers -> payloads (stage 3)
  check.rhm      conflicts, empty lists, redundancy; replays every payload (stage 3)
  migrate.rhm    runs a migration on a payload (stage 4)
  rewrite.rhm    v2's rules and what it requires of its fields, in terms of v1 (stage 4)
  versions.rhm   compatibility and preservation; replays every payload (stage 4)
  connect.rhm    connections between services; runs every check that uses Z3 (stage 5)
  imports.rhm    reads the contracts of imported files; finds cycles (stage 5)
  imports.rkt    finds and compiles imported files (stage 5)
tests/
  spec/          tests written by the user (the agent never edits these)
    json/ok/ json/error/ positions.txt   stage 0 (see tests/spec/README.md)
    programs/stage1/  one folder per stage
      ok/             NAME.rhm + NAME.expected: the desugared core, compared as Racket values
      error/          NAME.rhm + NAME.expected-error: the exact message
    programs/stage2/CONTRACT/  contract.rhm, ok/ and error/ payloads (see Stage 2 validation)
    programs/stage3/  ok/, warning/ and error/ programs (see Stage 3 checks)
    programs/stage4/  the same, and migrate/ (see Stage 4 versions and migrations)
    programs/stage5/  ok/, warning/, error/ and import/ (see Stage 5 connections and imports)
  json/          the agent's JSON tests, same layout as spec/json/
  unit/          unit tests (raco test); helpers/ holds code they share
  programs/stage1/ stage2/ stage3/ stage4/ stage5/  the agent's tests, same layout as in spec/programs/
  programs/pass/ fail/ runfail/   with .expected / .expected-error / .expected-warnings
  fixtures/      payloads, fake z3 scripts
  run-tests.rkt  test runner (from Tally); its parts run at the same time, or one: `racket tests/run-tests.rkt stage4/ok`
tools/install.rkt  tools/check-setup.rkt
lean/            Lean model and proofs
docs/            proposal (+ docs/private/, gitignored)
reference/       course materials; reference/tally/ is READ ONLY
```
`make`, `make test`, `make check`, `make lean`, `make clean`, `make uninstall`.

**Reuse from Tally.** `covenant/z3.rkt`, `errors.rkt`, `main.rkt`, the tools, the Makefile and the test runner were copied from Tally (github.com/msmithstern/tally) and renamed. `reference/tally/` holds Tally files to *read* for patterns (see its README): splitting `||` into cases for Z3, retrying `unknown` with other seeds, replaying models through the interpreter, skipping Z3 in DrRacket's background expansion. Tally's semantics do not apply to Covenant.

## Syntax
A file is `#lang covenant`, parsed as Shrubbery (the examples in this section were run through the Shrubbery parser on 2026-12-22). Keywords: lowercase for structure, UPPERCASE inside rules. Comma-separated lists must be inside `{}` or `()`. Braces are for sets of values (`enum {…}`, `IN {…}`, `EXACTLY ONE OF {…}`, `remove {…}`) and, in migrations, for building objects (`{name: value}`).

```
#lang covenant

closed contract Payment v1:
  fields:
    id: string
    status: enum {"authorized", "captured", "refunded", "failed"}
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
    refund_time: IF status == "refunded" THEN refunded_at IS NOT NULL AND captured_at IS NOT NULL \
                 AND refunded_at >= captured_at
    id MATCHES "pay_.*"
    EXACTLY ONE OF {card, bank_account}

migrate Order v1 -> v2:
  shipments = ...
  remove {carrier, tracking_number, shipped_at}

connect Vendor.Order v3 -> Billing.Order v1
```

- **Contracts:** `[closed] contract Name vN:` with a `fields:` block and an optional `rules:` block. Versions are `v1`, `v2`, ... (one identifier; the parser reads the number).
- **Fields:** `name: T` (present, not null); `name: T?` (present, may be null); `optional name: T` (may be absent); `optional name: T?` (may be absent or null).
- **Nested fields:** the type goes on its own line under the field name, with its fields indented below it. This is the only way to write them.
  ```
  items:
    list:
      sku: string
      price: int
  optional card:
    object?:
      brand: string
  tags: list(string)
  ```
  `list:` with fields under it is shorthand for a list of objects, so the core has one list form. Plain `object` and `list` are allowed for contents that are not described.
- **Rules:** one per line, optionally named: `name: rule`. Several rules indented under one name are joined with `AND`. A long rule is split by ending the line with `\`. A named rule is a single identifier directly followed by a block. Names appear in error messages.
- **Keywords:** the uppercase words, and `true`, `false` and `null`, cannot be used as names.
- **Migrations:** `migrate Name vN -> vM:` followed by a block of `field = value` lines and `remove {…}`. See Stage 4 versions and migrations.
- **Connections:** `connect Producer vN -> Consumer vM`, and `import "vendor.rhm" as Vendor` for contracts in other files. See Stage 5 connections and imports.

- **No semicolons:** Shrubbery uses `;` to put several things on one line; Covenant rejects it everywhere outside strings and comments (decided 2026-12-26).

**Shrubbery traps** (found by parse tests, 2026-12-22):
- A file ending in `;` makes Shrubbery's parser fail with an internal error, so the reader looks for `;` before parsing.
- `items: list:` with the fields on the next lines is an error ("empty block not allowed"), because a block must be indented further than the word before its `:`. Put `list:` on its own line. The reader should catch this and show the correct layout.
- For the same reason, `qty: FOR EACH item IN items:` cannot have its body on the next line. Put the body on the same line, or `FOR EACH` on its own line under `qty:`.
- A rule cannot continue on the next line without `\`, even if the line ends or starts with `AND`.
- Backslashes in strings are doubled: `MATCHES "\\d+"`. `"\d+"` is a read error, which the reader should turn into a hint. Shrubbery accepts `"\b"` as a backspace character, so Covenant rejects a backspace in a `MATCHES` pattern itself.
- `fee -5` reads as `fee` followed by the literal `-5`. The parser treats it as subtraction, like `fee - 5`.
- Number literals are read as floats. The original text is in the syntax property `raw`; exact values must come from there.
- Shrubbery and Racket count columns from 0; Covenant reports them from 1.

## Types
`int`, `decimal`, `string`, `bool`, `timestamp`, `timestamp(assume "-05:00")`, `enum {…}`, `object`, `list`, `list(T)`, and `T?`.
- `int` may be used where `decimal` is expected, not the reverse. In rules, a literal such as `5.0` is an int, as in payloads, and ints and decimals can be compared (also in `IN`).
- An enum can be used wherever a string can. A literal compared with an enum must be one of its values.
- Decimals are **exact** at runtime (never floats) and map to Z3 `Real`. Decimal literals in rules are read from their original text, never from the float.
- Timestamps are ISO 8601 and must carry a zone (`Z` or `±hh:mm`); they are stored as UTC instants. `timestamp(assume "<offset>")` accepts zoneless values and applies that fixed offset. Only fixed offsets; no named zones.

## JSON payloads
Decided 2026-12-22 (stage 0).
- **Numbers** keep their exact value and their original text. All semantics use the value only: `12.340` equals `12.34` and `5.0` is an `int`. The text is for error messages.
- **Strings and keys** also keep their original text, for error messages.
- **Exponents** beyond ±1000 are an error (`1e1000000000` would need a billion digits). Digits written out are not limited.
- **Duplicate keys** in one object are an error, reported at the second occurrence, naming the first. Keys are compared after decoding escapes.
- **Positions** count lines and columns from 1. A column is one character (a tab is one column); LF, CRLF and a lone CR end a line.
- **Where errors point:** a missing `,` or `:` just after the previous token; an unclosed bracket or string where it opens (the innermost); a trailing comma at the comma; anything else at the offending token.
- Any JSON value may be the top level. Unpaired surrogate escapes and invalid UTF-8 are errors; a leading byte-order mark is ignored.

## Rules language
Notation: `p` field path, `x` bound name, `l` list, `e` expression, `c` constraint.
- **Field paths:** `field`, `obj.field`; inside `FOR EACH` / `SUM`, `x.field`.
- **Arithmetic:** `+ - *`, including field × field (nonlinear: Z3 may return unknown; report it honestly). Numbers only. `-` before a field is not allowed (`-5` is).
- **Literals:** numbers, strings, `true` and `false`. Booleans are written `true` / `false` everywhere a user sees them (source, errors, warnings, counterexamples); `#t` / `#f` appear only in the core notation.
- **Comparisons:** `== != < <= > >=`. Ordering is only for numbers and timestamps. Objects and lists cannot be compared. Chains (`a <= b <= c`) mean `a <= b AND b <= c`.
- **Booleans:** `AND OR NOT`.
- **Precedence:** arithmetic, comparisons, `NOT`, `AND`, `OR`, tightest first. `IF` and `FOR EACH` cover everything after them. They stand without parentheses only at the start of a rule, after `THEN` and in a `FOR EACH` body.
- **Aggregates:** `SUM(x IN l WHERE c: e)` (the `WHERE c` is optional), `COUNT(l)`.
- **Constraint forms:** relations (boolean expressions); `IF c THEN c`; `p IS NULL`; `p IS MISSING`; `p IN {…}`; `p MATCHES "regex"`; `EXACTLY ONE OF {…}`; `FOR EACH x IN l: c` (nestable; several indented constraints are joined with `AND`). `EXACTLY ONE OF` counts the fields that are present and not null. `EXACTLY ONE OF` accepts fields that can never be null; stage 3 catches rules that can never hold. A bound name cannot reuse the name of a top-level field or of an enclosing bound name.

**Core vs sugar.** The parser desugars immediately; everything after it (type checker, validator, Z3 encoding, Lean model) sees only the core.
- `p IS NOT NULL` → `NOT (p IS NULL)`
- `p IS PRESENT` → `NOT (p IS MISSING)`
- comparison chains → `AND` of comparisons
- `list:` with fields → a list of objects with those fields

## Semantics
- **Open vs closed:** contracts are open by default (extra fields are allowed and ignored). A `closed` contract rejects fields it does not list. `closed` applies to every nested object that lists its fields, including objects inside lists; plain `object` and `list` stay unrestricted (decided 2026-12-27).
- **Validation runs in two steps** (decided 2026-12-27). First the fields are checked (missing, null, wrong type, extra) and every problem is reported. Only if there are none do the rules run, and every rule that fails is reported. Errors are ordered by position in the payload.
- **Null vs missing are distinct.** `"x": null` is null; leaving `x` out is missing.
- **Strict typing of null/missing.** Using a field that may be null or missing is a type error unless guarded. Guards narrow the type:
  - inside `THEN` of `IF p IS NOT NULL THEN …` (and `IS PRESENT`);
  - to the right of `AND`: `p IS NOT NULL AND p > 3`;
  - inside a `FOR EACH` body after a guard on the element;
  - in the `e` of `SUM(x IN l WHERE c: e)`, from guards in `c`.
  These are the only narrowing positions. A condition with several guards joined by `AND` narrows all of them; `OR` narrows nothing.
- **Pointless checks are errors.** `IS NULL` on a field that can never be null, and `IS MISSING` on one that can never be missing, are type errors. This goes by the declared type, so repeating a guard is not an error.
- **`optional x: T?`** needs `x IS PRESENT` before even `x IS NULL`.
- **Regex:** a documented subset (literals, `.`, character classes, `* + ?`, `{m,n}`, `|`, groups), matched against the whole string, so `^` and `$` are not needed and not allowed. No backreferences, lookaround or word boundaries. The validator matches the parsed pattern directly, following every possible match at once (decided 2026-12-27): Racket's regexps reject patterns such as `(a*)*` and can take exponential time. Stage 3 translates the same tree to a Z3 regex term. The matcher is tested against Racket's regexps, and must agree with Z3 (test this).
- **Lists:** Z3 checks list elements individually only up to a bound N (default 5, set with `COVENANT_LIST_BOUND`). Many results still hold for every length; Stage 3 checks says which. A result that was only checked up to N is reported as "could not decide", with the bound.

## Checks by notion of time
From the approved proposal's Errors section. There are three notions of time; each has a static point (checks before the program runs) and a dynamic point (when the program runs).

1. **Writing a contract.** The program is the contract itself.
   - Static errors:
     - type errors in declarations or rules (comparing incompatible types, arithmetic on non-numbers, unknown fields, etc.); the error names the expression and the types that did not match;
     - a set of rules that cannot all hold at once; the error reports the conflicting rules (by name where named).
   - Static warnings: a redundant rule; *(addition, not in the proposal)* a list that `FOR EACH` rules force to be empty.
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

**Implementation note (not in the proposal; discussed 2026-12-31, see the end of Stage 5).** A run-time failure after a passing check is still possible when: a list exceeds the verified bound N; a contract version changed after the check ran (version drift); a producer doesn't actually validate its output; or the Z3 encoding doesn't match the validator. Tests should cover the cases that can be tested.

**Every Z3 counterexample is replayed through the real validator before it is reported.** If the validator disagrees, that is a bug in the encoding: report it as an internal error, never as a user error.

Z3 `unknown` (after retrying other seeds) or a timeout is reported as "could not decide", never as passed. It is a warning, so the contract still compiles.

Static errors print as `FILE:LINE:COL: message`, with lines and columns from 1 and no Racket stack trace. The first error is reported and checking stops, like the JSON reader.

## Core notation
Approved 2026-12-23. What the parser produces, printed as Racket data. The `.expected` files in `programs/stage1/ok/` use it. `Payment` above becomes:

```racket
(program
 (contract Payment 1 closed
  (fields
   (field id required string)
   (field status required (enum "authorized" "captured" "refunded" "failed"))
   (field amount_captured required int)
   (field fee required int)
   (field net required int)
   (field captured_at required (nullable timestamp))
   (field refunded_at required (nullable timestamp))
   (field note optional string)
   (field card required (nullable object))
   (field bank_account required (nullable object)))
  (rules
   (rule #f (== (+ (path fee) (path net)) (path amount_captured)))
   (rule refund_time
    (if (== (path status) "refunded")
        (and (and (not (is-null (path refunded_at)))
                  (not (is-null (path captured_at))))
             (>= (path refunded_at) (path captured_at)))))
   (rule #f (matches (path id) "pay_.*"))
   (rule #f (exactly-one (path card) (path bank_account))))))
```

- Contracts, fields and rules stay in file order. `#f` in place of a name means an unnamed rule. A contract is `closed` or `open`.
- `and`, `or`, `+`, `-`, `*` take two arguments, grouped from the left. `a <= b <= c` becomes `(and (<= a b) (<= b c))`.

| Covenant | Core |
|---|---|
| `box.w` | `(path box w)` |
| `timestamp(assume "-05:00")` | `(timestamp "-05:00")` |
| `object:` / `list:` with fields | `(object (field …) …)` / `(list (object (field …) …))` |
| `list(string)`, plain `list`, plain `object` | `(list string)`, `list`, `object` |
| `12.340`, `true`, `false` | `617/50`, `#t`, `#f` |
| `n IN {1, 2}` | `(in (path n) 1 2)` |
| `o IS PRESENT` | `(not (is-missing (path o)))` |
| `FOR EACH x IN items: c` | `(for-each x (path items) c)` |
| `SUM(x IN items WHERE c: e)` | `(sum x (path items) c e)`; `c` is `#t` without `WHERE` |
| `COUNT(items)` | `(count (path items))` |

Migrations are printed after the contracts (stage 4). `null` is `null`, `[a, b]` is `(list a b)`, `{x: a}` is `(object (x a))`, `MAP(x IN l: v)` is `(map x (path l) v)` and `IF c THEN a ELSE b` is `(choose c a b)`:

```racket
(migrate T 1 2 (set total (path amount)) (remove amount))
```

## Stage 1 errors
Approved 2026-12-23. Every message follows `FILE:LINE:COL: `. In the tables `⏎` is a line break.

- **Position:** a missing word points just after the previous token; anything else points at the start of the smallest wrong expression.
- Expressions are quoted as written, with line breaks and extra spaces collapsed.
- **Which error is first:** syntax errors anywhere in the file come before name and type errors. Within a rule, name errors come before null and type errors. A path is checked from the left, and "may be missing" is reported before "may be null".
- When the left side of an `OR` checks the same field that the right side uses unprotected, the null or missing error has a more specific message (see the `OR` rows below). This applies only when the check is itself one of the alternatives joined by `OR`, not part of a larger one such as `(m IS NOT NULL AND b)`. The position is still the unprotected use.
- A `;` is reported before any other syntax error in the file, except one in a token before it, such as a bad string escape.
- Other Shrubbery errors are passed through in the same format, with Shrubbery's own wording.

**Declarations.**

| Program from line 2 | At | Message |
|---|---|---|
| `contarct T v1:⏎  fields:⏎    n: int` | 2:1 | `` expected `contract`, `migrate` or `connect` `` |
| `migrate T v1 -> v2:⏎  remove {a}` | 2:9 | `` there is no contract `T` v1 `` (since stage 4) |
| `contract T 1:⏎  fields:⏎    n: int` | 2:12 | `` expected a version such as `v1` `` |
| `contract T v1` | 2:14 | `` expected `:` `` |
| `contract T v1:⏎  rules:⏎    1 == 1` | 2:1 | `` contract `T` v1 has no `fields:` block `` |
| `contract T v1:⏎  feilds:⏎    n: int` | 3:3 | `` expected `fields:` or `rules:` `` |
| `contract T v1:⏎  fields:⏎    n: int⏎  fields:⏎    m: int` | 5:3 | `` duplicate `fields:` block (first at 3:3) `` |
| `contract T v1:⏎  fields:⏎    n: int⏎contract T v1:⏎  fields:⏎    n: int` | 5:1 | `` duplicate contract `T` v1 (first at 2:1) `` |

**Fields.** The field starts at 4:5, after `#lang covenant`, `contract T v1:` and `fields:`.

| Field | At | Message |
|---|---|---|
| `items: list:⏎  sku: string` | 4:12 | the layout error below |
| `n: int⏎n: string` | 5:5 | `` duplicate field `n` (first at 4:5) `` |
| `IN: int` | 4:5 | `` `IN` is a keyword and cannot be a name `` |
| `n: str` | 4:8 | `` unknown type `str` `` |
| `d: decimal(2)` | 4:15 | `` unexpected `(2)`; `decimal` is always exact and takes no digits `` |
| `t: timestamp(assume "EST")` | 4:25 | `` `"EST"` is not an offset such as `"-05:00"` `` |
| `e: enum("a", "b")` | 4:8 | `` enum values go in braces: `enum {…}` `` |
| `e: enum {}` | 4:8 | `` enum has no values `` |
| `e: enum {"a", 1}` | 4:19 | `` enum values must be strings, got `1` `` |
| `e: enum {"a", "a"}` | 4:19 | `` duplicate enum value `"a"` `` |
| `items: list {sku: string}` | 4:12 | `` nested fields go on their own lines under `list:` `` |
| `n int` | 4:6 | `` expected `:` `` |
| `t: timestamp("x")` | 4:18 | `` expected `assume` `` |
| `n: int string` | 4:12 | `` unexpected `string` `` |
| `n: int OR string` | 4:12 | `` a field can have only one type `` |

The layout error is the only message with several lines. It uses the real field name, and `object:`, `?` or `optional` where written:

```
FILE:4:12: `list:` must be on its own line, with its fields indented below it:
  items:
    list:
      ...
```

**Rules.** The first two tables use this contract, so the rule starts at 23:5:

```
#lang covenant
contract T v1:
  fields:
    n: int
    m: int?
    optional o: int
    s: string
    b: bool
    t: timestamp
    u: timestamp
    e: enum {"a", "b"}
    raw: object
    bare: list
    tags: list(string)
    box:
      object:
        w: int
    items:
      list:
        price: int
        note: string?
  rules:
    <rule>
```

| Rule | At | Message |
|---|---|---|
| `n == 1⏎  AND b` | 24:7 | `` unexpected `AND`; to continue a rule, end the previous line with `\` `` |
| `n == 1⏎AND b` | 24:5 | `` unexpected `AND`; to continue a rule, end the previous line with `\` `` |
| `IF n > 0` | 23:13 | `` expected `THEN` `` |
| `n ==` | 23:9 | `` expected an expression `` |
| `n > 0 and b` | 23:11 | `` unexpected `and` `` |
| `n > 1;` | 23:10 | `` unexpected `;` `` |
| `n > 1; b` | 23:10 | `` unexpected `;` `` |
| `n = 1` | 23:7 | `` unexpected `=`; use `==` to compare `` |
| `n > -m` | 23:10 | `` expected a number after `-` `` |
| `SUM(x in items: x.price) == 1` | 23:10 | `` expected `IN` `` |
| `EXACTLY ONE OF {n, 1}` | 23:24 | `` expected a field, got `1` `` |
| `r: n > 0⏎r: n > 1` | 24:5 | `` duplicate rule name `r` (first at 23:5) `` |
| `m == null` | 23:10 | `` unexpected `null`; use `m IS NULL` `` |
| `m != null` | 23:10 | `` unexpected `null`; use `m IS NOT NULL` `` |
| `b AND IF n > 0 THEN b` | 23:11 | `` unexpected `IF`; put it in parentheses `` |
| `n + 1 IS NULL` | 23:5 | `` expected a field, got `n + 1` `` |
| `s IN {}` | 23:7 | `` `IN` has no values `` |
| `n IN {m}` | 23:11 | `` `IN` values must be literals, got `m` `` |
| `s MATCHES "["` | 23:15 | `` invalid pattern: `[` is never closed `` |
| `s MATCHES "(?=a)"` | 23:15 | `` invalid pattern: `(?` is not supported `` |
| `s MATCHES "^a"` | 23:15 | `` invalid pattern: remove `^`; patterns already match the whole value `` |
| `s MATCHES "a$"` | 23:15 | `` invalid pattern: remove `$`; patterns already match the whole value `` |
| `s MATCHES "a^b"` | 23:15 | `` invalid pattern: `^` is not supported `` |
| `s MATCHES "a*?"` | 23:15 | `` invalid pattern: `*?` is not supported `` |
| `s MATCHES "(a)\\1"` | 23:15 | `` invalid pattern: `\1` is not supported `` |
| `s MATCHES "a)"` | 23:15 | `` invalid pattern: unmatched `)` `` |
| `s MATCHES "*a"` | 23:15 | `` invalid pattern: nothing for `*` to repeat `` |
| `s MATCHES "a{3,1}"` | 23:15 | `` invalid pattern: `{3,1}` has its limits reversed `` |
| `s MATCHES "\bcat"` | 23:15 | `` invalid pattern: `\b` is a backspace character; word boundaries are not supported `` |
| `s MATCHES "\d+"` | 23:15 | `` unknown escape `\d` in a string; write `\\d` `` |

| Rule | At | Message |
|---|---|---|
| `foo > 1` | 23:5 | `` unknown field `foo` `` |
| `box.foo > 1` | 23:9 | `` unknown field `foo` in `box` `` |
| `raw.x > 1` | 23:9 | `` unknown field `x`: `raw` does not declare its fields `` |
| `n.x > 1` | 23:7 | `` unknown field `x`: `n` is int, not object `` |
| `FOR EACH x IN bare: x > 1` | 23:19 | `` `bare` does not declare the type of its elements `` |
| `FOR EACH n IN items: n.price > 0` | 23:14 | `` `n` is already the name of a field `` |
| `FOR EACH x IN items: FOR EACH x IN tags: x == "a"` | 23:35 | `` `x` is already bound `` |
| `n + 1` | 23:5 | `` `n + 1` is int, but a rule must be bool `` |
| `t == s` | 23:5 | `` `t == s`: cannot compare timestamp with string `` |
| `raw == box` | 23:5 | `` `raw == box`: cannot compare objects `` |
| `tags == bare` | 23:5 | `` `tags == bare`: cannot compare lists `` |
| `s < "b"` | 23:5 | `` `s < "b"`: string has no order `` |
| `e == "c"` | 23:10 | `` `"c"` is not a value of `e` `` |
| `s + 1 == 2` | 23:5 | `` `s + 1`: cannot apply `+` to string and int `` |
| `t + 5 > u` | 23:5 | `` `t + 5`: cannot apply `+` to timestamp and int `` |
| `n AND b` | 23:5 | `` `n` is int, but `AND` needs bool `` |
| `NOT n` | 23:9 | `` `n` is int, but `NOT` needs bool `` |
| `IF n THEN b` | 23:8 | `` `n` is int, but `IF` needs bool `` |
| `IF b THEN n` | 23:15 | `` `n` is int, but `THEN` needs bool `` |
| `n IN {1, "a"}` | 23:14 | `` `"a"` is string, but `n` is int `` |
| `n MATCHES "a"` | 23:5 | `` `n` is int, but `MATCHES` needs string `` |
| `FOR EACH x IN n: x > 1` | 23:19 | `` `n` is int, but `FOR EACH` needs list `` |
| `SUM(x IN n: x) > 1` | 23:14 | `` `n` is int, but `SUM` needs list `` |
| `COUNT(n) > 1` | 23:11 | `` `n` is int, but `COUNT` needs list `` |
| `SUM(x IN items WHERE n: x.price) > 1` | 23:26 | `` `n` is int, but `WHERE` needs bool `` |
| `FOR EACH x IN items: x.price` | 23:26 | `` `x.price` is int, but a rule must be bool `` |
| `SUM(x IN tags: x) > 1` | 23:20 | `` `x` is string, but `SUM` needs a number `` |
| `m > 3` | 23:5 | `` `m` may be null; check `m IS NOT NULL` first `` |
| `m > 3 AND m IS NOT NULL` | 23:5 | `` `m` may be null; check `m IS NOT NULL` first `` |
| `(IF m IS NOT NULL THEN b) AND m > 3` | 23:35 | `` `m` may be null; check `m IS NOT NULL` first `` |
| `IF m IS NOT NULL OR b THEN m > 3` | 23:32 | `` `m` may be null; check `m IS NOT NULL` first `` |
| `NOT (m IS NOT NULL) AND m > 3` | 23:29 | `` `m` may be null; check `m IS NOT NULL` first `` |
| `m IS NOT NULL⏎m > 3` | 24:5 | `` `m` may be null; check `m IS NOT NULL` first `` |
| `m IS NOT NULL OR m > 3` | 23:22 | `` `m` may be null; a check joined with `OR` does not protect it, use `AND` `` |
| `m IS NULL OR m > 3` | 23:18 | `` `m` may be null; write `IF m IS NOT NULL THEN …` instead `` |
| `b OR m IS NULL OR m > 3` | 23:23 | `` `m` may be null; write `IF m IS NOT NULL THEN …` instead `` |
| `(m IS NOT NULL AND b) OR m > 3` | 23:30 | `` `m` may be null; check `m IS NOT NULL` first `` |
| `FOR EACH x IN items: x.note == "a"` | 23:26 | `` `x.note` may be null; check `x.note IS NOT NULL` first `` |
| `o > 3` | 23:5 | `` `o` may be missing; check `o IS PRESENT` first `` |
| `o IS PRESENT OR o > 3` | 23:21 | `` `o` may be missing; a check joined with `OR` does not protect it, use `AND` `` |
| `o IS MISSING OR o > 3` | 23:21 | `` `o` may be missing; write `IF o IS PRESENT THEN …` instead `` |
| `n IS NULL` | 23:5 | `` `n` can never be null `` |
| `n IS MISSING` | 23:5 | `` `n` can never be missing `` |

**Rules on nullable and optional objects and lists.** These use a second contract, so the rule starts at 14:5:

```
#lang covenant
contract T v1:
  fields:
    card:
      object?:
        last4: string
    optional addr:
      object:
        city: string
    tags: list(string)?
    optional codes: list(int)
    blob: object?
  rules:
    <rule>
```

| Rule | At | Message |
|---|---|---|
| `card.last4 == "a"` | 14:5 | `` `card` may be null; check `card IS NOT NULL` first `` |
| `addr.city == "a"` | 14:5 | `` `addr` may be missing; check `addr IS PRESENT` first `` |
| `blob.x == "a"` | 14:10 | `` unknown field `x`: `blob` does not declare its fields `` |
| `FOR EACH x IN tags: x == "a"` | 14:19 | `` `tags` may be null; check `tags IS NOT NULL` first `` |
| `FOR EACH x IN codes: x > 1` | 14:19 | `` `codes` may be missing; check `codes IS PRESENT` first `` |
| `SUM(x IN tags: 1) > 1` | 14:14 | `` `tags` may be null; check `tags IS NOT NULL` first `` |
| `SUM(x IN codes: x) > 1` | 14:14 | `` `codes` may be missing; check `codes IS PRESENT` first `` |
| `COUNT(tags) > 1` | 14:11 | `` `tags` may be null; check `tags IS NOT NULL` first `` |
| `COUNT(codes) > 1` | 14:11 | `` `codes` may be missing; check `codes IS PRESENT` first `` |

## Stage 2 validation
Approved 2026-12-27.

**Test format.** One folder per contract; each file next to it is one payload.

```
programs/stage2/
  payment/
    contract.rhm                 exactly one contract
    ok/refunded.json             must be accepted (no expected file)
    error/bad-fee.json           must be rejected
    error/bad-fee.expected-error every error in order, one per line, compared exactly:
                                 bad-fee.json:LINE:COL: message
```

**Where rule errors point.**
1. Find the part that failed. In `a AND b`, it is the first false side. In `IF`, it is the `THEN` side. In `FOR EACH`, it is the body, once per failing element. Anything else (a comparison, `OR`, `NOT`) counts as a whole.
2. Point at the first field in that part.
3. Inside `FOR EACH`, prefer the first field that belongs to the element.
4. If that field is missing, point at the `{` of the object it should be in. If the failing part has no fields, use the first field the rule read, or else the start of the payload.

**Rule messages.** A named rule is shown by its name, an unnamed one by its text. The failing part is added unless it is the same as that text. The parentheses list each field read before the result was known, once, in order; `SUM` and `COUNT` are shown as one value.

**Values in messages** are shown as written in the payload, on one line; objects and lists show as `{…}` and `[…]`. A payload value longer than 100 characters, counting its quotes, is cut to its first 100 characters followed by `…`. This is for display only: validation uses the full value. Rule text is never shortened. The number of errors is not limited.

**Field errors.**

| Fields | Payload | At | Message |
|---|---|---|---|
| `n: int` | `{}` | 1:1 | `` `n` is missing `` |
| `card:` object with `last4: string` | `{"card": {}}` | 1:10 | `` `card.last4` is missing `` |
| `items:` list with `sku: string` | `{"items": [{"sku": "A"}, {}]}` | 1:26 | `` `items[1].sku` is missing `` |
| `n: int` | `{"n": null}` | 1:7 | `` `n` must not be null `` |
| `optional n: int` | `{"n": null}` | 1:7 | `` `n` must not be null `` |
| `n: int` | `{"n": "5"}` | 1:7 | `` `n` must be int, got `"5"` `` |
| `n: int` | `{"n": 12.5}` | 1:7 | `` `n` must be int, got `12.5` `` |
| `d: decimal` | `{"d": "1.5"}` | 1:7 | `` `d` must be decimal, got `"1.5"` `` |
| `s: string` | `{"s": 5}` | 1:7 | `` `s` must be string, got `5` `` |
| `b: bool` | `{"b": "true"}` | 1:7 | `` `b` must be bool, got `"true"` `` |
| `e: enum {"a", "b"}` | `{"e": "c"}` | 1:7 | `` `e` must be one of `"a"`, `"b"`, got `"c"` `` |
| `t: timestamp` | `{"t": 1700000000}` | 1:7 | `` `t` must be timestamp, got `1700000000` `` |
| `t: timestamp` | `{"t": "2026-02-30T00:00:00Z"}` | 1:7 | `` `t` is not a valid timestamp: `"2026-02-30T00:00:00Z"` `` |
| `t: timestamp` | `{"t": "2026-01-01T00:00:00"}` | 1:7 | `` `t` has no time zone: `"2026-01-01T00:00:00"` `` |
| `o: object` | `{"o": [1]}` | 1:7 | `` `o` must be object, got a list `` |
| `l: list` | `{"l": {}}` | 1:7 | `` `l` must be list, got an object `` |
| `tags: list(string)` | `{"tags": ["a", 1]}` | 1:16 | `` `tags[1]` must be string, got `1` `` |
| `tags: list(string)` | `{"tags": ["a", null]}` | 1:16 | `` `tags[1]` must not be null `` |
| closed, `n: int` | `{"n": 1, "x": 2}` | 1:10 | `` `x` is not allowed: contract `T` v1 is closed `` |
| closed, `card:` object with `last4` | `{"card": {"last4": "1", "x": 2}}` | 1:25 | `` `card.x` is not allowed: contract `T` v1 is closed `` |
| closed, `items:` list with `sku` | `{"items": [{"sku": "A", "x": 2}]}` | 1:25 | `` `items[0].x` is not allowed: contract `T` v1 is closed `` |
| closed, `n: int` | `{"n": 1, "content-type": 2}` | 1:10 | `` `["content-type"]` is not allowed: contract `T` v1 is closed `` |
| any | `[1]` | 1:1 | `` the payload must be an object, got a list `` |
| any | `{"n": 1,}` | 1:8 | `` trailing comma before '}' `` (the JSON reader's own errors, always alone) |
| `n: int`, `m: int`, rule `n > 0` | `{"n": 0, "m": "x"}` | 1:15 | `` `m` must be int, got `"x"` `` (only this: the rules did not run) |

With `n: int`, `s: string` and `b: bool`, the payload `{"s": 1, "n": "x"}` gives:

```
1:1: `b` is missing
1:7: `s` must be string, got `1`
1:15: `n` must be int, got `"x"`
```

**Rule errors.** `m`, `refunded_at` and `card` are nullable; `bank` is nullable in its first row and optional in its second; `note` is optional.

| Rule | Payload | At | Message |
|---|---|---|---|
| `fee + net == total` | `{"fee": 175, "net": 4000, "total": 5000}` | 1:9 | `` rule `fee + net == total` failed (fee = 175, net = 4000, total = 5000) `` |
| `refund_time: IF status == "refunded" THEN refunded_at IS NOT NULL` | `{"status": "refunded", "refunded_at": null}` | 1:39 | `` rule `refund_time` failed: `refunded_at IS NOT NULL` is false (status = "refunded", refunded_at = null) `` |
| `IF m IS NOT NULL THEN m > 3` | `{"m": 1}` | 1:7 | `` rule `IF m IS NOT NULL THEN m > 3` failed: `m > 3` is false (m = 1) `` |
| `a <= b <= c` | `{"a": 1, "b": 5, "c": 3}` | 1:15 | `` rule `a <= b <= c` failed: `b <= c` is false (a = 1, b = 5, c = 3) `` |
| `limits:` with `n > 0` and `m > 0` on two lines | `{"n": 0, "m": 0}` | 1:7 | `` rule `limits` failed: `n > 0` is false (n = 0) `` |
| `n > 0 OR m > 0` | `{"n": 0, "m": 0}` | 1:7 | `` rule `n > 0 OR m > 0` failed (n = 0, m = 0) `` |
| `NOT n == 0` | `{"n": 0}` | 1:7 | `` rule `NOT n == 0` failed (n = 0) `` |
| `id MATCHES "pay_.*"` | `{"id": "ord_1"}` | 1:8 | `` rule `id MATCHES "pay_.*"` failed (id = "ord_1") `` |
| `n IN {1, 2}` | `{"n": 3}` | 1:7 | `` rule `n IN {1, 2}` failed (n = 3) `` |
| `EXACTLY ONE OF {card, bank}` | `{"card": {"x": 1}, "bank": {}}` | 1:10 | `` rule `EXACTLY ONE OF {card, bank}` failed (card = {…}, bank = {…}) `` |
| `EXACTLY ONE OF {card, bank}` | `{"card": null}` | 1:10 | `` rule `EXACTLY ONE OF {card, bank}` failed (card = null, bank = missing) `` |
| `note IS PRESENT` | `{}` | 1:1 | `` rule `note IS PRESENT` failed (note = missing) `` |
| `FOR EACH i IN items: limit >= i.qty` | `{"limit": 5, "items": [{"qty": 9}]}` | 1:32 | `` rule `FOR EACH i IN items: limit >= i.qty` failed at `items[0]`: `limit >= i.qty` is false (limit = 5, i.qty = 9) `` |
| `FOR EACH t IN tags: t MATCHES "[a-z]+"` | `{"tags": ["a", "B"]}` | 1:16 | `` rule `FOR EACH t IN tags: t MATCHES "[a-z]+"` failed at `tags[1]`: `t MATCHES "[a-z]+"` is false (t = "B") `` |
| `positive: FOR EACH o IN orders: FOR EACH i IN o.items: i.qty > 0` | `{"orders": [{"items": [{"qty": 0}]}]}` | 1:32 | `` rule `positive` failed at `orders[0]`, `orders[0].items[0]`: `i.qty > 0` is false (i.qty = 0) `` |
| `total == SUM(i IN items: i.qty)` | `{"total": 5, "items": [{"qty": 1}, {"qty": 2}]}` | 1:11 | `` rule `total == SUM(i IN items: i.qty)` failed (total = 5, SUM(i IN items: i.qty) = 3) `` |
| `COUNT(items) > 0` | `{"items": []}` | 1:11 | `` rule `COUNT(items) > 0` failed (COUNT(items) = 0) `` |
| `1 == 2` | `{"n": 1}` | 1:1 | `` rule `1 == 2` failed `` (from stage 3 on, this contract no longer compiles; the row describes the validator alone) |

`FOR EACH i IN items: i.qty > 0` on `{"items": [{"qty": 0}, {"qty": 1}, {"qty": -2}]}` gives one error at 1:20 and one at 1:44.

**Details.**
- Timestamps are `YYYY-MM-DDThh:mm:ss`, an optional fraction of any length, then `Z` or `±hh:mm`. Seconds and a capital `T` and `Z` are required. Date-only values, `24:00`, second `60` and offsets beyond `±23:59` are invalid.
- Timestamps are compared by instant: `12:00:00Z` equals `07:00:00-05:00`. With `assume`, a value that has its own zone keeps it.
- A value of the wrong type gives one error; nothing inside it is checked.
- Extra fields are reported at the key, without checking their contents. A key is shown plainly if it has only letters, digits and `_` and does not start with a digit, otherwise as written: `["content-type"]`. Keys are never cut.
- In nested `FOR EACH`, an error points at the innermost element's field, or else at one of the next element out.
- For a `FOR EACH` inside an `OR`, a `NOT` or an `IF` condition, the message shows only its list, since one field could have many values.
- `SUM` results are written as exact decimals and cut at 100 characters, like payload values.
- A timestamp that is both invalid and without a zone is reported as invalid.
- Errors at the same position follow the contract's order.
- On an empty list `FOR EACH` holds, and `SUM` and `COUNT` are 0.
- Strings are compared character by character, with no Unicode normalization.
- In patterns, `.` matches any character, including a line break; `\d` and `\w` are ASCII only.
- Stage 2 provides a function that the tests call (`problem_lines` in `validate.rhm`). The `covenant validate` command is stage 6.

## Stage 3 checks
Approved 2026-12-29. When a contract compiles, Z3 checks its rules, in this order:
1. **Conflicts:** can all the rules hold at once? If not, that is an error and checking stops.
2. **Empty lists:** do the `FOR EACH` rules force a list to be empty? Warning.
3. **Redundancy:** is a rule already implied by the others? Warning.

An error or warning is reported only when it is proven.

**Test format.** Messages are compared exactly, warnings in order.

```
programs/stage3/
  ok/NAME.rhm                                no errors or warnings
  warning/NAME.rhm + NAME.expected-warnings
  error/NAME.rhm + NAME.expected-error
```

An optional `NAME.env` can point `COVENANT_Z3` to a fake Z3, so that "could not decide" tests do not depend on timing. The stage 1 `ok` programs also go through `raco make`, where they may print stage 3 warnings.

**Messages.** Each contract declares only the fields shown, starting at line 4, so the first rule is at the line after `rules:`. `n` and `m` are ints and both declared (first rule at 7:5). `items` is a `list:` with `qty: int` (8:5), followed by `limit: int` or `flag: bool` where used (9:5). `orders` is a `list:` whose `items` is such a list (10:5). Warnings start with `warning: `.

| Rules, in order | Output |
|---|---|
| `n > 5 AND n < 3` | `` t.rhm:7:5: rule `n > 5 AND n < 3` can never hold `` |
| `big: n > 5`, `m > 0`, `n < 3` | `` t.rhm:9:5: rule `n < 3` can never hold together with `big` (7:5) `` |
| `n > m`, `m > 0`, `n < 0` | `` t.rhm:9:5: rule `n < 0` can never hold together with `n > m` (7:5) and `m > 0` (8:5) `` |
| `n > 0`, `n > 5` | `` warning: t.rhm:7:5: rule `n > 0` is redundant: `n > 5` (8:5) already implies it `` |
| `n == n` | `` warning: t.rhm:7:5: rule `n == n` is redundant: it always holds `` |
| `FOR EACH i IN items: i.qty > 0 AND i.qty < 0` | `` warning: t.rhm:8:5: rule `FOR EACH i IN items: i.qty > 0 AND i.qty < 0` can never hold for any element, so `items` must be empty `` |
| `pos: FOR EACH i IN items: i.qty > 0`, `neg: FOR EACH i IN items: i.qty < 0` | `` warning: t.rhm:9:5: rule `neg` can never hold for any element together with `pos` (8:5), so `items` must be empty `` |
| `big: FOR EACH i IN items: i.qty > limit`, `limit > 5`, `small: FOR EACH i IN items: i.qty < 3` | `` warning: t.rhm:11:5: rule `small` can never hold for any element together with `big` (9:5) and `limit > 5` (10:5), so `items` must be empty `` |
| `COUNT(items) == 0`, `pos` | only the redundancy warning for `pos` |
| `flag OR (FOR EACH i IN items: i.qty > 0 AND i.qty < 0)` | nothing: `items` can have elements when `flag` is true |
| `bad: FOR EACH o IN orders: FOR EACH i IN o.items: i.qty > 0 AND i.qty < 0` | `` warning: t.rhm:10:5: rule `bad` can never hold for any element, so `orders[].items` must be empty `` |
| `bad`, `some: FOR EACH o IN orders: COUNT(o.items) > 0` | `` warning: t.rhm:11:5: rule `some` can never hold for any element together with `bad` (10:5), so `orders` must be empty `` |
| `FOR EACH o IN orders: COUNT(o.items) == 0` | nothing: `COUNT` empties `items`, not a `FOR EACH` over it |
| conflict check undecided | `` warning: t.rhm:7:5: could not decide whether rule `…` can hold with the rules before it `` |
| empty-list check undecided | `` warning: t.rhm:8:5: could not decide whether `items` must be empty `` |
| redundancy check undecided | `` warning: t.rhm:7:5: could not decide whether rule `…` is redundant `` |

The last three end with ` (checked lists of up to 5 elements)` when the list bound is the reason (`1 element` for a bound of 1). When several rules are needed, a redundancy warning ends `` `n > 5` (7:5) and `m > n` (8:5) already imply it ``; three are listed as `` `a` (…), `b` (…) and `c` (…) ``. The inner list of `rows: list(list(int))` is called `rows[]`. A rule is shown by its name, or by its text if it has none. All warnings are printed in file order.

**Which rules are named.**
- **Conflicts:** add the rules in file order and point at the first one that makes the set impossible. Then drop every earlier rule that is not needed for the conflict, trying them in file order, and name the rest. If it cannot be decided, only the first undecided rule is reported, and the other two checks still run.
- **Redundancy:** go from the last rule to the first, so that of two identical rules the later one is reported. A reported rule is ignored in the remaining redundancy checks.
- **Empty lists:** add the rules in file order until the list cannot have an element, then drop the rules that are not needed. Point at the last remaining `FOR EACH` over this list and name the others.

**The empty-list check** runs for each list that a `FOR EACH` goes over, outer lists first.
1. Is there a payload that satisfies all the rules and where the list has an element? If so, no warning.
2. If it is proven that there is none, ask again with every `FOR EACH` over this list treated as true. If the list still cannot have an element, no warning: a `FOR EACH` is not to blame.
3. Otherwise warn. If it could not be decided, point at the first `FOR EACH` over the list.

An inner list such as `orders[].items` must be empty when no element of `orders` can have an element in `items`. If `orders` itself must be empty, only `orders` is reported.

**Encoding.**

| Covenant | Z3 |
|---|---|
| `int`, `decimal` | `Int`, `Real`; an int becomes `Real` when mixed with decimals |
| `bool`, `string` | `Bool`, `String` |
| `enum` | `String`, limited to its values |
| `timestamp` | `Real`: seconds since 1970, limited to years 0000–9999 |
| `T?`, `optional` | the value plus a "null" or "present" flag |
| `object` with fields | variables for each field |
| plain `object`, plain `list` | flags only; a plain list also has a length |
| `list(T)` | a length, and variables for the first N elements |
| `AND OR NOT IF`, arithmetic, comparisons, `IN` | the same logic |
| `MATCHES` | a Z3 regex built from the pattern tree the validator uses |
| `EXACTLY ONE OF` | exactly one field is present and not null |
| `FOR EACH` | the body, for every position in use |
| `SUM`, `COUNT` | a sum over the positions in use; the length |

The value of a null or missing field is left free; the type checker allows its use only behind a guard. `closed` does not affect these checks.

**What is proven.** Contracts without lists are always fully checked, unless Z3 gives up. A list may be longer than N; its elements after the Nth have unknown values. The same `SUM` or `FOR EACH` written twice has the same unknown part.

| Result | Meaning | Output |
|---|---|---|
| impossible even with the unknown values | proven for every length | the error or warning |
| a payload is found and the validator agrees | proven | nothing |
| neither | only checked up to N | "could not decide" |

- **Redundancy:** no rule can see the order of a list, so if some element breaks a `FOR EACH`, it can be assumed to be the first. With several loops over the same list, each further loop tries every position already used and one new one: in `FOR EACH a IN xs: FOR EACH b IN xs: a == b`, `b` is the first or the second element. If a rule has more loops over one list than N, this does not apply, and the result is usually "could not decide". (Decided 2026-12-30; explained in `encode.rhm`.)
- **Longer payloads:** for rules such as `COUNT(items) == 100`, try payloads of up to 1,000 elements per list, where every element after the Nth is a copy of the Nth. Trusted only if the validator agrees.

**Replay.** Every payload Z3 finds goes through the real JSON reader and validator. In the conflict and empty-list checks, the rules being tested must all pass; in the redundancy check, only the rule being tested may fail, and rules already reported as redundant. Anything else is an internal error.

**Where Z3 and the validator differ.**
- A number JSON cannot write (`3 * d == 1`, `d * d == 2`): ask again with at most 6 digits after the point, else "could not decide".
- Half of a surrogate pair in a string: excluded.
- Z3's characters stop at U+2FFFF: "could not decide" for rules that use it or higher ones. U+2FFFF stands for all the higher ones in other rules.

**Testing "impossible" answers,** which have no payload to replay: random contracts and payloads must not contradict a report; with every variable fixed to a payload's values, Z3 and the validator must agree on each rule; random patterns must agree with the matcher; planted bugs must be caught.

**Details.**
- Each question to Z3 has 10 seconds, including retries. A contract that Z3 finds hard can therefore take minutes.
- `COVENANT_LIST_BOUND` must be a whole number of at least 1; anything else is an error.
- Several contracts are checked in file order. Warnings about earlier ones are printed before an error in a later one.
- If Z3 is missing, compiling fails with the install instructions. Where Z3 may not run (DrRacket's background check), the checks are skipped silently.
- The encoder is in Rhombus; `z3.rkt` stays in Racket.
- Four of the agent's earlier contracts can never hold and are left unchanged, because their tests call the parser or validator directly: `numbers`, `literals` and `presence` in stage 1, `no-fields` in stage 2.

## Stage 4 versions and migrations
Approved 2026-12-30.

**Language.**

```
migrate T v1 -> v2:
  amount = price * 2
  name = IF nick IS NOT NULL THEN nick ELSE "none"
  addr = {city: city, geo: {lat: lat, lon: null}}
  tags = ["new", first]
  lines = MAP(x IN items: {sku: x.sku, qty: x.qty})
  remove {city, lat}
```

- A value is any expression from the rules, `null`, `{name: value}`, `[value, …]`, `MAP(x IN l: value)` or `IF c THEN value ELSE value`. `ELSE` is required; `ELSE IF` works.
- Only top-level fields can be assigned or removed. To change a nested field, rebuild its object.
- An empty migration is one line without a colon: `migrate T v1 -> v2`.
- The value starts on the same line as `=`. Lines break freely inside brackets, but need `\` before `THEN` and `ELSE`.

**Meaning.**
- Right-hand sides read the v1 payload, including removed fields, so the order of the lines does not matter.
- Fields that are not mentioned are copied unchanged. Copying a missing optional field (`new = old`) leaves the new one missing.
- A field that v1 declares and v2 does not must be removed if v2 is closed. If v2 is open, it stays as an extra field unless removed.
- Extra fields of an open v1 are kept, except where v2 is closed or declares that name: then they are dropped. The same goes inside nested objects.
- A rebuilt object (`{…}`) has only the fields it lists, so undeclared fields inside the old object are dropped.
- Copying a zoneless `timestamp(assume …)` value writes its offset into the migrated value.
- Copying a plain `object` to one with fields, or a plain `list` to a `list(T)`, is an error (decided 2026-12-30). This changes the copying rule above, which would silently drop every field that v2 declares.
- `ELSE` does not know that its condition was false: `ELSE m + 1` needs its own guard. A plain `ELSE m` does not, because Z3 decides (decided 2026-12-30).
- `IF … ELSE`, `MAP`, `{…}`, `[…]` and `null` are allowed only as a whole value or inside `{…}`, `[…]`, `MAP` or `IF`, not in arithmetic or comparisons (decided 2026-12-30).
- A value that may be null or missing can be assigned to a field that cannot be: Z3 decides whether v1's rules rule it out. Inside expressions, guards are still required.

**What is checked.** Each version with the next higher one in the file, and every pair with a `migrate`. Migrations only go up.
- **Compatibility** (no migration): v2 must accept every valid v1 payload as it is, including the undeclared fields that an open v1 accepts.
- **Preservation** (with a migration): v2 must accept every valid v1 payload once migrated. If the payloads were already compatible, the migration gives a warning; if it also breaks v2, only the error is reported. If it cannot be decided whether the migration is needed, nothing is said (decided 2026-12-30).
- **Different assumed offsets**, without a migration, are an error without a payload: v2 accepts the data but reads a different time (decided 2026-12-30).
- **Order:** syntax, names and types, then the stage 3 checks of each contract, then the versions. Pairs go in file order; for each, v2's fields first, then its rules. The first proven failure is the error.

**Messages.** v1 starts at 2:1, v2 at 7:1 with its rule at 11:5, and the migration at 12:1; blank lines fill the gaps.

| Case | Message |
|---|---|
| v2 rejects a v1 payload | `` t.rhm:7:1: `T` v2 rejects some valid v1 payloads, so a migration is required: rule `n > 5` (11:5) can fail `` |
| the same, because of a field | `` t.rhm:7:1: `T` v2 rejects some valid v1 payloads, so a migration is required: `m` can be missing `` |
| only because v1 is open; v2 declares the field | `` t.rhm:7:1: `T` v1 is open, so it also accepts an undeclared `note` of any type, but v2 declares `note` as string; add `migrate T v1 -> v2`, which drops the undeclared `note`, or make v1 closed `` |
| only because v1 is open; v2 is closed | `` t.rhm:7:1: `T` v1 is open, so it also accepts undeclared fields, but v2 is closed; add `migrate T v1 -> v2`, which drops them, or make v1 closed `` |
| the migration breaks v2 | `` t.rhm:12:1: the migration of `T` v1 -> v2 can break v2: rule `n > 5` (11:5) can fail `` |
| the migration is not needed | `` warning: t.rhm:12:1: `T` v2 already accepts every valid v1 payload, so this migration is not needed `` |
| undecided | `` warning: t.rhm:12:1: could not decide whether the migration can break rule `n > 5` (11:5) `` |
| `n = s` | `` t.rhm:13:7: `s` is string, but `n` in v2 is int `` |
| an unmentioned field changed type | `` t.rhm:12:1: `n` is copied from v1, where it is int, but in v2 it is string `` |
| `foo = 1` | `` t.rhm:13:3: `T` v2 has no field `foo` `` |
| `n = 1`, `n = 2` | `` t.rhm:14:3: duplicate assignment to `n` (first at 13:3) `` |
| `n = 1`, `remove {n}` | `` t.rhm:14:11: `n` is both assigned and removed `` |
| `migrate T v1 -> v3` | `` t.rhm:12:9: there is no contract `T` v3 `` |
| `n = IF b THEN 1` | `` t.rhm:13:18: expected `ELSE`; in a migration, `IF` needs a value for both cases `` |
| the same, with `ELSE 2` on the next line and no `\` | at the `ELSE`: `` unexpected `ELSE`; to continue a value, end the previous line with `\` `` |
| `card.brand = "visa"` | `` t.rhm:13:3: `card.brand` cannot be assigned on its own; rebuild the whole object: `card = {…}` `` |
| `remove {card.brand}` | `` t.rhm:13:11: `card.brand` cannot be removed on its own; rebuild the whole object without it: `card = {…}` `` |
| `items.price = 1`, `items` a list | `` t.rhm:13:3: `items.price` cannot be assigned on its own; rebuild the whole list: `items = MAP(…)` `` |
| `remove {items.price}`, `items` a list | `` t.rhm:13:11: `items.price` cannot be removed on its own; rebuild the whole list without it: `items = MAP(…)` `` |

- The first five errors are followed by the whole payload on its own line, `  v1 payload: {"n": 1}`, and for a migration also `  migrated: {"n": 1}`. For the two about an open v1, the payload includes an undeclared field: `  v1 payload: {"n": 1, "note": 5}`.
- "Only because v1 is open" means that the check would pass if v1 were closed. Both suggested fixes then work. A nested field is named by its path (`card.note`, `items[].note`). If v2 is closed, the second message is used. If the check would fail anyway, the ordinary message is used.
- For a deeper field such as `card.issuer.name`, the message still suggests rebuilding the top-level field: `card = {…}`.

More messages, approved 2026-12-30:

| Case | Message |
|---|---|
| `migrate T v1 v2` | `` t.rhm:12:13: expected `->` `` |
| `migrate T v2 -> v1` | `` t.rhm:12:17: a migration must go to a higher version `` |
| `migrate T v1 -> v2` twice | at the second: `` duplicate migration `T` v1 -> v2 (first at 12:1) `` |
| `n 5` | `` t.rhm:13:4: expected `=` `` |
| `n: 5` | `` t.rhm:13:4: unexpected `:`; use `=` to assign `` |
| `n == 5` | `` t.rhm:13:5: unexpected `==`; use `=` to assign `` |
| `remove n` | `` t.rhm:13:10: fields to remove go in braces: `remove {…}` `` |
| `remove {}` | `` t.rhm:13:3: `remove` has no fields `` |
| `remove {foo}` | `` t.rhm:13:11: `T` v1 has no field `foo` `` |
| `remove {n, n}` | `` t.rhm:13:14: `n` is removed twice (first at 13:11) `` |
| `a = {x: 1, x: 2}` | `` t.rhm:13:14: duplicate field `x` (first at 13:8) `` |
| `n = 1 + (IF b THEN 1 ELSE 2)` | `` t.rhm:13:12: unexpected `IF`; it must be the whole value `` |
| `card = {foo: 1}` | at the name: `` `card` in v2 has no field `foo` `` |
| `card = {brand: s}` | at the value: `` `s` is string, but `card.brand` in v2 is int `` |
| `grade = "D"` | at the value: `` `"D"` is not a value of `grade` `` |
| v2 is closed, `x` is not removed | `` t.rhm:12:1: `x` must be removed: `T` v2 is closed and does not declare it `` |
| the same inside `card` | `` t.rhm:12:1: `card.x` must be left out: `T` v2 is closed and does not declare it; rebuild the whole object: `card = {…}` `` |
| a plain object is copied | `` t.rhm:12:1: `card` is copied from v1, which does not declare its fields, but v2 does `` |
| a plain list is copied | `` t.rhm:12:1: `tags` is copied from v1, which does not declare the type of its elements, but v2 does `` |

If the value is assigned and not copied by default, the last four point at the value.

What can follow "a migration is required: " or "can break v2: " besides a rule and "can be missing":

- `` `m` can be null `` and `` `e` can have a value that is not in its enum in v2 ``;
- without a migration only: `` `n` is int in v1, but string in v2 ``; `` `n` can be a number that is not whole ``; `` `x` is not declared in v2, which is closed ``; `` `t` can have no time zone ``; `` `t` without a time zone means -05:00 in v1, but +01:00 in v2 ``; `` `card` does not declare its fields in v1, so `card.brand` can have any type ``; `` `tags` does not declare the type of its elements in v1, so they can have any type ``.

Elements of a v1 list are written `items[].note`. Elements written out in the migration have their index: `shipments[0].carrier`.

Other undecided checks, which may end with the note about the list bound:

- `` warning: t.rhm:7:1: could not decide whether a valid v1 payload can break rule `n > 5` (11:5) ``
- `` warning: t.rhm:7:1: could not decide whether v2 accepts `m` from every valid v1 payload ``
- `` warning: t.rhm:12:1: could not decide whether the migration always gives a valid `m` ``

**Test format.**

```
programs/stage4/
  ok/NAME.rhm                                no errors or warnings
  warning/NAME.rhm + NAME.expected-warnings
  error/NAME.rhm + NAME.expected-error       without the payload lines
  migrate/NAME/
    program.rhm                              v1, v2 and the migration
    PAYLOAD.json                             a valid v1 payload
    PAYLOAD.expected.json                    the same payload, migrated
```

- Z3 may find a different payload in another version, so the payload lines are not compared. Instead the runner checks that v1 accepts the payload and that v2 rejects it for the stated reason.
- In `migrate/`, results are compared as JSON values: the order of keys, spacing and how a number is written do not matter; the order of lists does. The runner also checks that v1 accepts the payload and v2 the result.

A complete `migrate/refund/`. `program.rhm`:

```
#lang covenant
contract Refund v1:
  fields:
    id: string
    amount: int
    reason: string?
contract Refund v2:
  fields:
    id: string
    total: int
    reason: string
    optional note: string
migrate Refund v1 -> v2:
  total = amount
  reason = IF reason IS NOT NULL THEN reason ELSE "none"
  remove {amount}
```

`null-reason.json`:

```
{"id": "re_1", "amount": 500, "reason": null, "source": "web", "note": 5}
```

`null-reason.expected.json`:

```
{"id": "re_1", "total": 500, "reason": "none", "source": "web"}
```

**How Z3 checks it.** Each v2 rule is rewritten in terms of v1 fields, by replacing every v2 field with the value the migration gives it. A loop over `MAP(…)` becomes a loop over the original list, and a loop over `[x]` becomes the rule for `x`. The question is then one that stage 3 answers: is there a payload where all v1 rules hold and this rule fails? Whether a v2 field can be missing, null or outside its enum is asked the same way. What is proven for lists of any length is as in stage 3. One limit: a sum that is split into `WHERE` parts, such as `SUM(… WHERE c: e) + SUM(… WHERE NOT c: e)`, is not recognized as the whole sum, so for longer lists the result is "could not decide".

**Replay.** v1 must accept the payload Z3 finds, the real migration runs on it, and v2's validator must reject the result for the stated reason. Anything else is an internal error. "Impossible" answers have no payload to replay, so they are tested by migrating random valid v1 payloads, which v2 must accept.

**Main example.** `Order` v1 is `tests/programs/stage3/ok/order.rhm`. v2 and the migration:

```
contract Order v2:
  fields:
    order_id: string
    status: enum {"pending", "shipped", "delivered", "cancelled"}
    ordered_at: timestamp
    delivered_at: timestamp?
    shipping_method: enum {"ground", "express", "pickup"}
    shipping_address: object?
    items:
      list:
        sku: string
        price: int
        quantity: int
    shipments:
      list:
        carrier: string?
        tracking_number: string?
        shipped_at: timestamp
        items:
          list:
            sku: string
            quantity: int
    shipping: int
    tax: int
    discount: int
    total: int
  rules:
    order_id MATCHES "ord_.*"
    // a shipped order has shipments, each with a carrier and tracking number
    tracked: IF status == "shipped" THEN COUNT(shipments) > 0 AND \
             (FOR EACH s IN shipments: s.carrier IS NOT NULL AND s.tracking_number IS NOT NULL)
    // timestamps happen in order
    FOR EACH s IN shipments: s.shipped_at >= ordered_at
    IF delivered_at IS NOT NULL THEN COUNT(shipments) > 0 AND \
       (FOR EACH s IN shipments: delivered_at >= s.shipped_at)
    // pickup orders have no shipping address
    IF shipping_method == "pickup" THEN shipping_address IS NULL
    FOR EACH item IN items: item.quantity > 0 AND item.price >= 0
    FOR EACH s IN shipments: FOR EACH i IN s.items: i.quantity > 0
    // no more of a product is shipped than was ordered
    not_too_many: FOR EACH s IN shipments: FOR EACH i IN s.items: SUM(t IN shipments: SUM(k IN t.items WHERE k.sku == i.sku: k.quantity)) \
                   <= SUM(j IN items WHERE j.sku == i.sku: j.quantity)
    total == SUM(item IN items: item.price * item.quantity) + shipping + tax - discount

migrate Order v1 -> v2:
  shipments = IF shipped_at IS NOT NULL \
              THEN [{carrier: carrier,
                     tracking_number: tracking_number,
                     shipped_at: shipped_at,
                     items: MAP(item IN items: {sku: item.sku, quantity: item.quantity})}] \
              ELSE []
  remove {carrier, tracking_number, shipped_at}
```

Leaving `tracking_number` out of the migration must give "`shipments[0].tracking_number` can be missing"; writing `tracking_number: null` must give "rule `tracked` can fail".

## Stage 5 connections and imports
Approved 2026-12-31. Connections were verified on 2027-01-02; so were imports. Two halves, each verified by the user and committed on its own:
1. **Connections**, within one file.
2. **Imports**, only after the user has verified connections. **If they are not finished by the evening of Jan 2, 2027, they are dropped.**

**Language.**

```
#lang covenant
import "vendor.rhm" as Vendor
import "billing.rhm" as Billing

connect Vendor.Order v3 -> Billing.Order v1
```

- `connect` goes on one line, or continues on an indented line. Within one file: `connect Order v1 -> Invoice v1`.
- `import "path" as Name` always needs a name, and imported contracts are always written `Name.Contract`. The path is relative to the importing file.

**Core notation**, after the migrations. A contract without a prefix is `(Order 3)`.

```racket
(import Vendor "vendor.rhm")
(connect (Vendor Order 3) (Billing Order 1))
```

**Connections.**
- The question is stage 4's compatibility: does the consumer accept every valid producer payload as it is? Fields are matched by name.
- Connections are checked after the versions, in file order. For each, the consumer's fields first, then its rules. The first proven failure is the error.
- An open producer accepts undeclared fields of any type, as strictly as in stage 4. So it fails against a closed consumer, and against one that declares an optional field the producer does not. This is reported last, so that making the producer closed fixes the connection.
- The messages do not suggest making the consumer open, because the connection could still fail on an optional field.
- Migrations are not applied: `connect Order v1 -> Order v2` asks whether v2 accepts v1 payloads unchanged.
- Connecting a contract to itself is allowed, and passes without asking Z3.

**Imports.**
- An imported file gets all its own checks first, and its errors point into that file.
- Imported contracts can be used only in `connect`. Both versions of a migration must be in one file, and versions are compared only within a file.
- Imports are not passed on: what `vendor.rhm` imports cannot be reached through `Vendor`.
- Cycles are errors.
- The importing file must be checked again after an imported file changes. Racket does not do that with a plain `require` (tested 2026-12-31: the imported file's compiled form stays the same); registering the imported file with `register-external-file` does, and `register-external-module` covers what that file imports itself (`imports.rkt`; tested in `import-recheck-test.rkt`).

**Messages.** `Order` v1 is at 2:1, `Invoice` v1 at 7:1 with its rule at 11:5, and `connect` at 12:1.

| Case | Message |
|---|---|
| a rule | `` t.rhm:12:1: `Invoice` v1 rejects some valid `Order` v1 payloads: rule `n > 5` (11:5) can fail `` |
| a type | the same start, then `` `n` is int in `Order` v1, but string in `Invoice` v1 `` |
| a missing field | the same start, then `` `m` can be missing `` |
| open producer, field declared by the consumer | `` t.rhm:12:1: `Order` v1 is open, so it also accepts an undeclared `note` of any type, but `Invoice` v1 declares `note` as string; declare `note` in `Order` v1 or make it closed `` |
| open producer, closed consumer | `` t.rhm:12:1: `Order` v1 is open, so it also accepts undeclared fields, but `Invoice` v1 is closed; make `Order` v1 closed `` |
| `connect Order v1 -> Invoice v2` | `` t.rhm:12:21: there is no contract `Invoice` v2 `` |
| `connect Order v1 Invoice v1` | `` t.rhm:12:17: expected `->` `` |
| `connect Order v1 -> Invoice` (approved 2027-01-02) | `` t.rhm:12:28: expected a version such as `v1` `` |
| `connect Order v1 -> Invoice v1 now` (approved 2027-01-02) | `` t.rhm:12:32: unexpected `now` `` |
| the same connection twice | `` t.rhm:13:1: duplicate connection `Order` v1 -> `Invoice` v1 (first at 12:1) `` |
| rule undecided | `` warning: t.rhm:12:1: could not decide whether a valid `Order` v1 payload can break rule `n > 5` (11:5) `` |
| field undecided | `` warning: t.rhm:12:1: could not decide whether `Invoice` v1 accepts `m` from every valid `Order` v1 payload `` |

- The first five are followed by the whole payload on its own line, `  producer payload: {"n": 1}`, except for different assumed offsets, as in stage 4.
- The other reasons of stage 4 are worded the same way, with the contracts' names instead of "v1" and "v2".
- The undecided warnings may end with the note about the list bound.

**Import messages.** The first import is on line 2.

| Case | Message |
|---|---|
| `import "vendor.rhm"` | `` main.rhm:2:20: expected `as` `` |
| `import vendor as Vendor` | `` main.rhm:2:8: expected a file in quotes, such as `"vendor.rhm"` `` |
| the file does not exist | `` main.rhm:2:8: there is no file `vendor.rhm` `` |
| an absolute path | `` main.rhm:2:8: the path must be relative to this file `` |
| then `import "billing.rhm" as Vendor` | `` main.rhm:3:25: `Vendor` is already imported (first at 2:24) `` |
| `connect Vendr.Order v3 -> …` on line 4 | `` main.rhm:4:9: nothing is imported as `Vendr` `` |
| no such contract in that file | `` main.rhm:4:9: there is no contract `Vendor.Order` v4 `` |
| a cycle | `` main.rhm:2:8: this import makes a cycle: main.rhm -> vendor.rhm -> main.rhm `` |

A rule in another file is located by the path in the import: ``rule `total > 0` (billing.rhm:9:5)``.

**Test format.**

```
programs/stage5/
  ok/NAME.rhm
  warning/NAME.rhm + NAME.expected-warnings
  error/NAME.rhm + NAME.expected-error       without the payload line
  import/NAME/                               second half
    main.rhm, and the files it imports
    main.expected-error or main.expected-warnings   (neither: no output)
```

As in stage 4, the runner checks that the producer accepts the payload and that the consumer rejects it for the stated reason. In `import/`, file names in messages are relative to the folder.

**Main example.** With the program above, `vendor.rhm` and `billing.rhm` are:

```
#lang covenant
closed contract Order v3:
  fields:
    id: string
    currency: enum {"USD", "EUR"}
    total: int
  rules:
    total >= 0
```

```
#lang covenant
contract Order v1:
  fields:
    id: string
    currency: enum {"USD", "EUR", "GBP"}
    total: decimal
    optional note: string
  rules:
    total > 0
```

Expected (Z3 may find another payload):

```
main.rhm:5:1: `Billing.Order` v1 rejects some valid `Vendor.Order` v3 payloads: rule `total > 0` (billing.rhm:9:5) can fail
  producer payload: {"id": "", "currency": "USD", "total": 0}
```

With `total > 0` in the vendor's contract it passes. If that contract is then made open, it fails because of `note`.

**What can still fail at run time** after a check passes:

| Cause | What Covenant does |
|---|---|
| a list longer than the bound | never reported as passed: "could not decide" |
| a contract changed after the check | the next compile checks it again; services already deployed are not covered |
| a producer that does not validate its output | nothing; a limitation in the README |
| Z3 and the validator disagree | replay and random tests; not proven |

**Tests of the agent:** every message above, nested fields and lists, undecided checks with a fake Z3, and random connections: when one passes, the consumer must accept every random valid producer payload. For imports: subfolders, an error inside an imported file, and checking again after an edit.

**Planted bugs.** Connections: (1) producer and consumer swapped, (2) an open producer treated as closed, (3) a closed consumer treated as open, (4) only the first connection checked, (5) "unknown" treated as passed, (6) replay skipped, (7) the version ignored when finding a contract. Imports: (8) the prefix ignored when two files have a contract of the same name, (9) an imported file not checked itself, (10) no new check after an imported file changes.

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
| 5 | Connections; then, once verified, imports across files (dropped if not finished by the evening of Jan 2) | 1 | Producer/consumer pairs, including closed consumer + open producer |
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

**The user writes the theorem statements.** Before stage 7, show him the definitions they depend on and wait for approval; write proofs only for his statements.

Rules for proofs:
- Complete: no `sorry`, `admit`, added axioms, `native_decide` or `unsafe`.
- `#print axioms` for each theorem may show only `propext`, `Classical.choice` and `Quot.sound`.
- For each theorem, prove an example showing that its assumptions can be met.

The model covers the core only (after desugaring). The Lean model does not prove the Z3 encoding faithful; say so in the README and `DEVIATIONS.md`.

## README
The README is part of what gets graded (the professor inspects the repo). It should contain:
- what Covenant is (2–3 sentences) and a short example contract;
- install and build (`make`, requirements: Racket 9.3 with Rhombus, Z3, optionally Lean);
- how to run things: `make test`, `make lean`, and the CLI once it exists;
- what works now, stage by stage, with pointers to example programs;
- how correctness is checked: the tests, counterexample replay, random testing, the Lean theorems, and the limits (the list bound N, and that Lean does not prove the Z3 encoding faithful);
- known limitations (including that validation messages contain payload values, which may be private) and pointers to `DEVIATIONS.md`;
- attribution: infrastructure adapted from Tally, which adapted it from the CSCI 1730 Pricing Rules starter kit.

The README is user-facing prose, and the professor is allergic to AI-written prose. Keep it short and factual, and flag it for the user to review and rewrite in his own words before the final submission.

## Open questions (decide with the user before the stage that needs them)
- **Durations:** a `duration` type, literals like `7 days` and `timestamp ± duration` were left out; add them if the collected constraints need them.
- **Decimal precision:** `decimal(n)` (at most n digits after the point) was removed 2026-12-29; add it if the collected constraints need it.
- **JSON keys that aren't identifiers**, like `"content-type"`: how are they named? (Before the user collects real API constraints.)

## Known deviations to log in DEVIATIONS.md
- `==` for equality (the proposal uses `=`).
- Versions written `v1` (the proposal uses `VERSION 1`); contract bodies are `fields:` / `rules:` blocks rather than `MUST CONTAIN {…}`.
- `p IS NOT NULL` replaces `MUST NOT NULL p`; added `IS MISSING` / `IS PRESENT`, `optional`, `closed`.
- Nested fields are an indented block under `list:` / `object:` (the proposal uses `list { … }`); a rule split over lines needs `\`.
- Added `list(T)`, `timestamp(assume …)`, `SUM … WHERE`, `COUNT`.
- Patterns use full-string regex via `MATCHES "…"` (the proposal's examples used `LIKE`).
- Added a static error for a closed consumer connected to an open producer.
- An open producer also fails against a consumer that declares an optional field the producer does not.
- Z3 `unknown` and timeouts are reported as "could not be decided" (the proposal doesn't cover them).
- A migration that leaves out `tracking_number` is reported as a missing field, not as a broken rule.
- Counterexample payloads are shown whole (the proposal shortens them).
