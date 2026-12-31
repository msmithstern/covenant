# Deviations from the approved proposal

The baseline is `docs/approved-proposal.md`. Each entry says what changed and why. Entries are added as decisions are made; implementation stages add their own.

## Decided during planning (2026-12-21, before implementation)

### Syntax

**Equality is `==`, not `=`.**
The proposal's examples use `=`. Rhombus uses `==` for equality and `=` for binding/assignment; following the host language avoids confusion, and `=` stays free for migration assignments (`shipments = …`).

**Versions are written `v1`, not `VERSION 1`.**
A contract's version reads as one token (`contract Order v1:`, `migrate Order v1 -> v2`, `connect Vendor.Order v3 -> Billing.Order v1`), the convention programmers know from API versioning. The parser reads the number from the identifier.

**Contract bodies are `fields:` and `rules:` blocks, not `MUST CONTAIN {…}` followed by rules.**
Covenant is parsed as Shrubbery, where `:` plus indentation is the natural way to write a body, and comma-separated lists must be inside brackets. A parse test (2026-12-21) confirmed the block form. Structure keywords are lowercase; rule keywords stay uppercase, keeping the SQL flavor the proposal describes.

**Nested fields are an indented block, not `list { … }`.**
The proposal writes `items: list { sku: string, price: int }`. Covenant puts `list:` or `object:` on its own line with the fields indented under it, so nested fields look the same as top-level ones and braces are only used for sets of values. `list(T)` was added for lists of simple values, such as `list(string)`.

**A rule split over several lines needs `\`.**
The proposal's examples continue a rule on the next line with no marker. Shrubbery rejects that, and `\` at the end of a line is its way to continue.

**`p IS NOT NULL` replaces `MUST NOT NULL p`.**
`IS NOT NULL` is a plain boolean expression usable anywhere (inside `IF`, after `AND`), and it is sugar for `NOT (p IS NULL)`, so the core language has one nullness check.

**Patterns use `MATCHES "regex"` with full-string matching.**
The proposal's examples used SQL's `LIKE "pay_%"`. The regex exclusion was removed during review (Z3 can decide regular expressions), so patterns are regexes, written as strings because `/…/` literals do not tokenize in Shrubbery.

**`remove {…}` in migrations uses braces.**
Shrubbery only allows commas inside brackets.

### Data model and types

**Null and missing are distinct, with `optional` and `IS MISSING` / `IS PRESENT`.**
The proposal only had nullability. A field can now be present or absent independently of being null: `x: T`, `x: T?`, `optional x: T`, `optional x: T?`. `IS PRESENT` is sugar for `NOT (p IS MISSING)`.

**Contracts are open by default; `closed contract` rejects unlisted fields.**
The proposal didn't say. Real consumers usually ignore extra fields, so open is the default; `closed` is available when strictness matters.

**Strict typing of null/missing fields.**
Using a field that may be null or missing is a type error unless a guard (`IS NOT NULL`, `IS PRESENT`) narrows it: inside `IF … THEN`, to the right of `AND`, in a `FOR EACH` body, or in a `SUM` whose `WHERE` has the guard. This is flow-sensitive (occurrence) typing.

**Added type: `timestamp(assume "<offset>")`.**
It handles timestamps that arrive without a zone, using a fixed offset only.

**Decimals are exact; the proposal's "floats" are dropped.**
Racket's JSON reader returns floats for numbers like `12.34` (checked), so Covenant reads payloads with its own JSON reader that keeps numbers exact.

**Added aggregates: `SUM(x IN l WHERE c: e)` and `COUNT(l)`.**
The proposal listed only `SUM(x IN l: e)`. `WHERE` is needed for per-item rules such as shipped quantity per SKU; `COUNT` for rules about list length.

### Checks

**Added a static error: a closed consumer connected to an open producer.**
An open producer may send fields its contract doesn't list, so a closed consumer can never be guaranteed to accept its payloads.

**An open producer can also fail against an open consumer (decided 2026-12-31).**
If the consumer declares an optional field that an open producer does not, the producer may send a field of that name with another type. The connection is then an error, for the same reason as between versions (below). The error suggests declaring the field in the producer or making the producer closed.

**Added a static warning: a list that must be empty.**
If the `FOR EACH` rules contradict each other for every element, the rules can still all hold when the list is empty. The proposal has no error or warning for this, and it is almost certainly a mistake in the contract.

**Z3 `unknown` and timeouts are reported as "could not be decided".**
The proposal doesn't cover them. They are never reported as passing. The same goes for rules about lists that could only be checked up to a certain length, and for rules with characters or numbers that Z3 or JSON cannot represent.

**Conflicts, empty lists and redundancy are proven for lists of every length.**
The proposal doesn't say how lists are handled. Z3 sees only the first few elements of a list one by one, and the rest as unknown. A result is reported only if it holds whatever the rest is.

**Forgetting `tracking_number` in the migration is reported as a missing field (decided 2026-12-30).**
In the proposal, a migration of `Order` that forgets to copy `tracking_number` breaks the rule that every shipment of a shipped order has one. Covenant tells null and missing apart, so leaving the field out makes it missing, and v2 declares it as `string?`: it may be null but not missing. The error is therefore "`shipments[0].tracking_number` can be missing". It is still a static error with a counterexample. A migration that writes `tracking_number: null` breaks the rule, as in the proposal.

**Counterexample payloads are shown whole (decided 2026-12-30).**
The proposal shortens them with `...`. A whole payload can be saved and tried.

**An open v1 can make versions incompatible (decided 2026-12-30).**
The proposal doesn't say whether undeclared fields count when versions are compared. They do: if v1 is open and v2 adds an optional field, a v1 payload may already have a field of that name with another type. So even an optional field needs a one-line migration, or a closed v1.

**Copying an undescribed object or list into a described one is an error (decided 2026-12-30).**
This changes the copying rule that was first approved for stage 4, where fields a migration doesn't mention are always copied. If v1 has a plain `object` and v2 lists its fields, copying would silently drop every field that v2 lists, because v1 does not declare them. The same goes for a plain `list` and `list(T)`. The migration has to say what the value is.

### Structure

**Contracts may live in several files and be imported.**
The proposal didn't say. Single-file programs come first. Imports are the second half of stage 5, written `import "vendor.rhm" as Vendor`, and are dropped if they are not finished by the evening of Jan 2, 2027. Imported contracts can be used only in `connect` (decided 2026-12-31).
