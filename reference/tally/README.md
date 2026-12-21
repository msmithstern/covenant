# Reference files from Tally (read only)

Copied unchanged from my CSCI 1730 final project, Tally
(github.com/msmithstern/tally). They are here to read, not to import or
copy wholesale: Covenant's semantics come from CLAUDE.md, not from Tally.

- `overlap.rhm`: Tally's Z3 check. Patterns worth reusing:
  - rewriting conditions without `!` around groups and splitting at `||`,
    then querying each pair of cases (Z3's string solver timed out on `||`);
  - retrying an `unknown` answer under other random seeds;
  - replaying every Z3 model through the real interpreter before reporting
    it as a counterexample (guards against an unfaithful encoding);
  - skipping the check silently when DrRacket's background expansion
    forbids running Z3.
- `pred.rhm`: parsing `&&` / `||` / `!` precedence out of Shrubbery groups.
- `values.rkt`: exact money parsing and turning Shrubbery number literals
  (read as floats) into exact values. Covenant's `decimal` has the same issue.
