# Covenant

Covenant is a language for data contracts between services. A contract says what a payload must look like, including rules that relate fields to each other. Covenant will also cover how contracts change between versions and how old data migrates to new ones.

It is under construction. So far, contracts are parsed and type-checked, and JSON payloads are validated against them. There is no command for validation yet, only a function that the tests call. The Z3 checks, versions and connections do not exist yet.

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

The type checker makes sure that fields that may be null or missing are checked before they are used. The parser turns the shorthand forms into a small core language, which is all that the later stages will see. `migrate` and `connect` are not supported yet. Example programs: `tests/programs/stage1/ok/payment.rhm`, and one program for each error in `tests/programs/stage1/error/`.

**Stage 2: validating payloads** (`covenant/validate.rhm`, `timestamp.rhm`, and the matcher in `regex.rhm`). First the fields are checked, and every one that is missing, null, of the wrong type or not allowed is reported. If they are all fine, the rules run, and every rule that fails is reported with the values it read. A payload for the contract above with `"amount": "12.34"` and one with `"refunded_at": null` give:

```
bad-amount.json:3:13: `amount` must be decimal, got `"12.34"`
no-date.json:4:18: rule `IF status == "refunded" THEN refunded_at IS NOT NULL` failed: `refunded_at IS NOT NULL` is false (status = "refunded", refunded_at = null)
```

Example contracts and payloads: `tests/spec/programs/stage2/` and `tests/programs/stage2/`.

## Tests

- `tests/spec/`: written by hand before each stage; see its README for the format.
- `tests/json/`: further JSON tests in the same format.
- `tests/programs/stage1/`: programs that must be accepted, with their core, and programs that must be rejected, with the exact message.
- `tests/programs/stage2/`: contracts, each with payloads that must be accepted and payloads that must be rejected with the exact messages.
- `tests/unit/`: unit tests, including 500 random JSON trees written out and read back, random patterns compared with Racket's regexps, and valid programs and payloads damaged at random, which must never crash the checker or the validator.

## Known limitations

- Validation messages contain values from the payload. Those values may be private, so treat the messages like the payloads themselves.

## More

- `docs/approved-proposal.md`: the original proposal. `DEVIATIONS.md`: where Covenant differs from it.
- The Z3 interface, error handling, build and test runner are adapted from Tally, which adapted them from the CSCI 1730 Pricing Rules starter kit.
