# Covenant

Covenant is a language for data contracts between services. A contract says what a payload must look like, including rules that relate fields to each other. It also covers how contracts change between versions and how old data migrates to new ones.

It is under construction. So far, contracts are parsed and type-checked, their rules are checked with Z3 for conflicts and redundancy, and JSON payloads are validated against them. Versions of a contract are compared, and migrations between them are checked. There is no command for validating or migrating payloads yet, only functions that the tests call. Connections between services are checked too, also when their contracts are in different files.

```
#lang covenant

contract Refund v1:
  fields:
    status: enum {"pending", "refunded"}
    amount: decimal
    refunded_at: timestamp?
  rules:
    amount > 0
    IF status == "refunded" THEN refunded_at IS NOT NULL
```

## Install

You need Racket 9.3 with Rhombus, and Z3 (on `PATH`, or set `COVENANT_Z3`). The Lean model also needs Lean 4.37.1.

```
make          # install the covenant package and compile it
make check    # check that Racket and Z3 are set up
make test     # run every test
make lean     # build the Lean model (only a placeholder so far)
```

## What works now

**Stage 0: reading JSON payloads** (`covenant/json.rkt`). Numbers are exact, so `12.34` is 617/50 and not a float. Every value knows its line and column, and malformed input is reported like this:

```
missing-comma.json:2:18: expected ',' or '}'
```

Two things are stricter than JSON requires: duplicate keys are an error, and so are exponents beyond ±1000.

**Stage 1: contracts** (`covenant/read.rkt`, `parse.rhm`, `core.rhm`, `regex.rhm`, `types.rhm`). `raco make FILE.rhm` checks a contract. It stops at the first error. If the last rule above were `refunded_at == refunded_at`, it would report:

```
refund.rhm:10:5: `refunded_at` may be null; check `refunded_at IS NOT NULL` first
```

The type checker makes sure that fields that may be null or missing are checked before they are used. The parser turns the shorthand forms into a small core language, which is all that the later stages will see. Example programs: `tests/programs/stage1/ok/payment.rhm`, and one program for each error in `tests/programs/stage1/error/`.

**Stage 2: validating payloads** (`covenant/validate.rhm`, `timestamp.rhm`, and the matcher in `regex.rhm`). First the fields are checked, and every one that is missing, null, of the wrong type or not allowed is reported. If they are all fine, the rules run, and every rule that fails is reported with the values it read. A payload for the contract above with `"amount": "12.34"` and one with `"refunded_at": null` give:

```
bad-amount.json:3:13: `amount` must be decimal, got `"12.34"`
no-date.json:4:18: rule `IF status == "refunded" THEN refunded_at IS NOT NULL` failed: `refunded_at IS NOT NULL` is false (status = "refunded", refunded_at = null)
```

Example contracts and payloads: `tests/spec/programs/stage2/` and `tests/programs/stage2/`.

**Stage 3: checking the rules with Z3** (`covenant/encode.rhm`, `check.rhm`). When a contract compiles, Z3 looks for three mistakes. Rules that cannot all hold at once are an error. A list that `FOR EACH` rules force to be empty, and a rule that the others already imply, give a warning:

```
t.rhm:9:5: rule `n < 3` can never hold together with `big` (7:5)
warning: t.rhm:9:5: rule `neg` can never hold for any element together with `pos` (8:5), so `items` must be empty
warning: t.rhm:7:5: rule `n > 0` is redundant: `n > 5` (8:5) already implies it
```

An error or warning is printed only if it is proven for lists of every length. If Z3 cannot settle a question, the warning says "could not decide". Example programs: `tests/spec/programs/stage3/` and `tests/programs/stage3/`.

**Stage 4: versions and migrations** (`covenant/migrate.rhm`, `rewrite.rhm`, `versions.rhm`). Every version of a contract is compared with the next one in the file. If the new version rejects some valid old payload, a migration is required:

```
migrate Refund v1 -> v2:
  total = amount
  reason = IF reason IS NOT NULL THEN reason ELSE "none"
  remove {amount}
```

Covenant then checks that every valid old payload satisfies the new version once it is migrated. If not, it prints a payload that shows the problem, and what the migration makes of it:

```
t.rhm:12:1: the migration of `T` v1 -> v2 can break v2: rule `n > 5` (11:5) can fail
  v1 payload: {"n": 1}
  migrated: {"n": 2}
```

A migration that isn't needed gives a warning. The main example is `tests/spec/programs/stage4/ok/order.rhm`. Payloads before and after migrating are in `tests/programs/stage4/migrate/`.

**Stage 5: connections** (`covenant/connect.rhm`). `connect Order v1 -> Invoice v1` checks that the consumer, `Invoice`, accepts every payload that the producer, `Order`, allows. If not, it prints one that shows the problem:

```
t.rhm:12:1: `Invoice` v1 rejects some valid `Order` v1 payloads: rule `n > 5` (11:5) can fail
  producer payload: {"n": 1}
```

An open producer may send fields that it doesn't declare. So it cannot be connected to a closed consumer, or to one that declares an optional field the producer doesn't. Migrations are not applied.

The two contracts can be imported from other files (`covenant/imports.rhm`, `imports.rkt`):

```
import "vendor.rhm" as Vendor
import "billing.rhm" as Billing

connect Vendor.Order v3 -> Billing.Order v1
```

Imported files get all their own checks first. If one changes, compiling the importing file checks the connection again. Imported contracts can be used only in `connect`. Example programs: `tests/spec/programs/stage5/` and `tests/programs/stage5/`.

## Tests

- `tests/spec/`: written by hand before each stage; see its README for the format.
- `tests/json/`: further JSON tests in the same format.
- `tests/programs/stage1/`: programs that must be accepted, with their core, and programs that must be rejected, with the exact message.
- `tests/programs/stage2/`: contracts, each with payloads that must be accepted and payloads that must be rejected with the exact messages.
- `tests/programs/stage3/`: contracts that must compile silently, with exact warnings, or with an exact error.
- `tests/programs/stage4/`: the same for versions, plus migrations with payloads before and after.
- `tests/programs/stage5/`: the same for connections, and a folder for each program with imports.
- `tests/unit/`: unit tests, including 500 random JSON trees written out and read back, random patterns compared with Racket's regexps, and valid programs and payloads damaged at random, which must never crash the checker or the validator.

How the Z3 checks are tested:

- Every payload that Z3 finds is run through the JSON reader and the validator before it is believed. If they disagree, Covenant reports an internal error.
- When Z3 says that no payload exists, there is nothing to run. So random rules are compared on random payloads: Z3 and the validator must give the same result, and no payload may contradict what was proven about a random contract. Random patterns are compared as well.
- Random migrations are tested in the same two ways. Z3's view of a migrated payload must match what the validator says after the real migration, and when a migration or a new version is proven safe, it must accept every valid random payload. Random connections are tested the same way.

## Known limitations

- Z3 looks at the first 5 elements of a list one by one (`COVENANT_LIST_BOUND` changes the number). Some questions about longer lists end in "could not decide", for example whether a `SUM` over more than 5 positive numbers is positive.
- Each question to Z3 may take 10 seconds. Most contracts take well under a second, but many rules with hard arithmetic, such as products of fields, can take minutes.
- The translation of rules to Z3 is tested, not proven correct.
- Z3 does not recognize that a sum split into `WHERE` parts adds up to the whole sum. For example, whether `SUM(x IN xs: x)` equals `SUM(x IN xs WHERE x > 2: x) + SUM(x IN xs WHERE NOT x > 2: x)` ends in "could not decide".
- Migrations drop some data. If v1 is open, a payload may have fields that v1 does not declare. Migrating drops such a field if v2 declares a field with the same name, or if v2 is closed. A migration that rebuilds an object also drops any undeclared fields inside it.
- Checks cover the contracts, not the running services. Covenant cannot tell whether a service validates the data it sends. A service that is already deployed keeps the contract it was built with, so if a contract changes, it must be checked again and the service redeployed. This also applies to both sides of a connection.
- Validation messages contain values from the payload. Those values may be private, so treat the messages like the payloads themselves.

## More

- `docs/approved-proposal.md`: the original proposal. `DEVIATIONS.md`: where Covenant differs from it.
- The Z3 interface, error handling, build and test runner are adapted from Tally, which adapted them from the CSCI 1730 Pricing Rules starter kit.
