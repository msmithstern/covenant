# Covenant

Covenant is a language for data contracts between services. A contract says what a payload must look like, including rules that relate fields to each other. Covenant will also cover how contracts change between versions and how old data migrates to new ones.

It is under construction. So far only the JSON reader works; `#lang covenant` files compile, but their contents are ignored.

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

## Tests

- `tests/spec/`: written by hand before each stage; see its README for the format.
- `tests/json/`: further JSON tests in the same format.
- `tests/unit/`: unit tests, including 500 random JSON trees written out and read back.

## More

- `docs/approved-proposal.md`: the original proposal. `DEVIATIONS.md`: where Covenant differs from it.
- The Z3 interface, error handling, build and test runner are adapted from Tally, which adapted them from the CSCI 1730 Pricing Rules starter kit.
