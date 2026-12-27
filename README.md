# Covenant

Covenant is a language for data contracts between services. A contract says what a payload must look like, including rules that relate fields to each other. Covenant will also cover how contracts change between versions and how old data migrates to new ones.

It is under construction. So far, contracts are parsed and type-checked, and JSON payloads can be read. Validating payloads against a contract, the Z3 checks, versions and connections do not exist yet.

```
#lang covenant

contract Refund v1:
  fields:
    status: enum {"pending", "refunded"}
    amount: decimal(2)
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

The type checker makes sure that fields that may be null or missing are checked before they are used. The parser turns the shorthand forms into a small core language, which is all that the later stages will see. `migrate` and `connect` are not supported yet. Example programs: `tests/programs/stage1/ok/payment.rhm`, and one program for each error in `tests/programs/stage1/error/`.

## Tests

- `tests/spec/`: written by hand before each stage; see its README for the format.
- `tests/json/`: further JSON tests in the same format.
- `tests/programs/stage1/`: programs that must be accepted, with their core, and programs that must be rejected, with the exact message.
- `tests/unit/`: unit tests, including 500 random JSON trees written out and read back, and valid programs damaged at random, which must never crash the checker.

## Known limitations

- Validation, which is not built yet, will show payload values in its error messages. Those values may be private, so treat the messages like the payloads themselves.

## More

- `docs/approved-proposal.md`: the original proposal. `DEVIATIONS.md`: where Covenant differs from it.
- The Z3 interface, error handling, build and test runner are adapted from Tally, which adapted them from the CSCI 1730 Pricing Rules starter kit.
