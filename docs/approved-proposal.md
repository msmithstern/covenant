# DSL Proposal: Covenant

*CSCI 1730 capstone. Approved by Shriram Krishnamurthi, December 2026. Converted from the Google Doc; see "Changes from the Google Doc" at the end.*

## Domain

Data contracts between services. The language will specify what payloads must look like, including rules that relate fields to each other, how contracts change between versions, and how old data migrates to new versions. Covenant adds strictness to a domain in software development that is mostly left up to the whims of documentation.

## Data

The language will consume payloads in formats that parse into the same tree of objects, lists, and scalar values. JSON will be the first supported format; other formats need only a new parser. There will be contracts which will be sets of rules around field values. There will also be built-in support for timestamps and enums in addition to standard integers, decimals, and strings. There will also be data around migrations, where a migration transforms records.

## Operations

You will be able to declare fields and the types that they have. You will then be able to define a set of rules/constraints about these fields and their values. For example, one could declare a field's nullability or required presence. One could also write constraints like ordering, conditional presence, specifying there's exactly one, and patterns. The full set of rules/constraints is as follows (`p` is a field path, `x` is a name, `l` is a list, `e` an expression, `c` a constraint):

**Supported types:**
`int`, `decimal`, `string`, `bool`, `timestamp`, `enum`, `object`, `list`, `T?` (nullable)

**Expressions:**
- Field paths (`field`, `obj.field`)
- Arithmetic (`+`, `-`, `*`)
- Comparisons (`=`, `!=`, `<`, `<=`, `>`, `>=`)
- Booleans (`AND`, `OR`, `NOT`)
- Aggregates over a list: `SUM(x IN l: e)` adds `e` for each element `x` of `l`

**Constraint forms:**
- Relations (boolean expressions)
- Conditionals: `IF c THEN c`
- Nullness: `p IS NULL`, `MUST NOT NULL p`
- Membership: `p IN {"a", "b"}`
- Patterns: `p MATCHES <regex>`
- Cardinality: `EXACTLY ONE OF {a, b, c}`
- List quantifiers: `FOR EACH x IN l: c` (every element of `l` satisfies `c`)

There will be the runtime operation of being able to validate a payload against a contract. There will also be the static ability to check the validity of a rule set for contradictions. You will also be able to declare a connection between a producer's contract and a consumer's contract. You will also be able to define a migration between versions, written in Covenant itself, and be able to check that migrated records are valid under the new version.

## Semantic Properties

The core concepts for the semantics of this language are contracts, versions, constraints, and migrations. Each piece of data is required to fulfill a predefined contract. That contract has individual constraints that must be satisfied. Each contract will have a user-defined version that will be able to be migrated. Each migration is statically verified so that every valid version 1 record is still valid under version 2 once it has been migrated.

There will be properties of the language that are true of all programs, proved using Lean. For example, validation must always terminate with either an accept, or a rejection with a reason. Migrations also have to be total and deterministic. In that vein, composing two sound migrations has to give you a sound migration. Typing also has to be sound, in that you can't do something like compare a timestamp to a string.

There will also be properties that are checked per program using the solver (Z3). This includes satisfiability: can any record pass the rule set? It can also warn about redundant rules. It will check compatibility, so that version 2 accepts every version 1 record as-is. It will also check that every valid version 1 record, once migrated, is valid under version 2. These checks will be from a fixed set, but the constraints they are checking are custom and written by users.

## Errors

There will be three notions of time. These are when a user writes a contract, connects services, or changes versions. Under each notion of time, there will be a time at which static checks run (and static errors are produced), and there will be a time at which the program runs (and dynamic errors are produced).

The first notion of time is when a user writes a contract. The program is the contract itself. Static errors will occur when the contract contains type errors in declarations or rules (comparing incompatible types, arithmetic on non-numbers, unknown fields, etc.) or a set of rules that are unsatisfiable together. Type errors specify the expression and which types did not match, and an unsatisfiable contract reports the rules that conflict. A redundant rule will receive a static warning. Dynamic errors will occur when incoming payloads violate a contract. Violating a contract may occur because of malformed input or because a rule is violated. The error specifies what violated the contract (what part of the input is malformed or what rule was violated).

The second notion of time is when a user connects services. The program is the connection declaration, which names the producer's contract and consumer's contract. A static check will occur to determine if every payload allowed by the producer's contract will also satisfy the consumer's contract. Static errors will occur when there are errors in the connection declaration (name does not exist or type mismatches) or when there's a compatibility failure (the producer allows a payload that would fail the consumer's contract). A declaration error names the missing contract or mismatched field. A compatibility failure reports a counterexample payload. Dynamic errors would occur when incoming payloads violate a contract. This should never happen because the static checks have guaranteed compatibility.

The third notion of time is when a user changes versions. The program is a pair of contract versions (v1 and v2) and, if defined, the migration between them. A static check will occur to determine compatibility between two versions. A static error will occur if the versions are not compatible and require a migration. In this case, an error specifies that a migration is required and produces a counterexample v1 record that v2 rejects. If a migration is defined, a static check will occur to determine if every valid v1 record will satisfy v2 once migrated. A static error will occur when the migration would break v2, with a counterexample v1 record. Type errors in the migration are also static errors. Defining a migration between versions that are already compatible produces a static warning. A user can run this migration on stored data that is on v1. This should not produce any dynamic errors since the static checks guarantee every migrated record is valid.

## Exclusions

There will not be any constraints across records (like verifying an instance of a payload is unique). Constraints that relate list elements will only be checked up to a bound that will be configurable (Z3 cannot verify these in general for lists of arbitrary length). Covenant checks the migrations a user writes (it will not generate a migration for a user). Perhaps most importantly, JSON will be the only file format supported to start. File formats like XML or binary formats will require future work.

## Human Factors

The language is designed for backend developers.

## Notations

Borrows from SQL's CHECK constraints and syntax.

## Tooling

A CLI would be really interesting that would be able to run in a CI pipeline/environment. Also readable counterexamples and VS Code extension/IDE editor support would be great to get an actual user base.

## Example Programs

### An example contract

```
CONTRACT Payment VERSION 1 {
  // fields and their types; ? means the field may be null
  MUST CONTAIN {
    id: string,
    status: enum {"authorized", "captured", "refunded", "failed"},
    currency: string,
    amount_authorized: int,
    amount_captured: int,
    amount_refunded: int,
    fee: int,
    net: int,
    captured_at: timestamp?,
    refunded_at: timestamp?,
    card: object?,
    bank_account: object?
  }

  // id must have a prefix of "pay_"
  id MATCHES "pay_.*"

  // you cannot be refunded more than was captured, or capture more than was authorized
  amount_refunded <= amount_captured <= amount_authorized

  // fee and net must add up to what was captured
  fee + net = amount_captured

  // a refunded payment needs a refund time, and it must come after capture
  IF status = "refunded" THEN MUST NOT NULL refunded_at AND MUST NOT NULL captured_at
                              AND refunded_at >= captured_at

  // paid by exactly one method
  EXACTLY ONE OF {card, bank_account}
}
```

A payload that satisfies it:

```json
{
  "id": "pay_8213",
  "status": "refunded",
  "currency": "USD",
  "amount_authorized": 5000,
  "amount_captured": 5000,
  "amount_refunded": 2000,
  "fee": 175,
  "net": 4825,
  "captured_at": "2026-11-10T14:02:00Z",
  "refunded_at": "2026-11-12T09:30:00Z",
  "card": { "brand": "visa", "last4": "4242" },
  "bank_account": null
}
```

### Another example contract

```
CONTRACT Order VERSION 1 {
  MUST CONTAIN {
    order_id: string,
    status: enum {"pending", "shipped", "delivered", "cancelled"},
    ordered_at: timestamp,
    shipped_at: timestamp?,
    delivered_at: timestamp?,
    shipping_method: enum {"ground", "express", "pickup"},
    carrier: string?,
    tracking_number: string?,
    shipping_address: object?,
    items: list { sku: string, price: int, quantity: int },
    shipping: int,
    tax: int,
    discount: int,
    total: int
  }

  order_id MATCHES "ord_.*"

  // a shipped order needs a carrier and tracking number
  IF status = "shipped" THEN MUST NOT NULL carrier AND MUST NOT NULL tracking_number
                             AND MUST NOT NULL shipped_at

  // timestamps happen in order
  IF shipped_at NOT NULL THEN shipped_at >= ordered_at
  IF delivered_at NOT NULL THEN MUST NOT NULL shipped_at AND delivered_at >= shipped_at

  // pickup orders have no shipping address
  IF shipping_method = "pickup" THEN shipping_address IS NULL

  // every item has a positive quantity and non-negative price
  FOR EACH item IN items: item.quantity > 0 AND item.price >= 0

  // total must match the line items plus fees
  total = SUM(item IN items: item.price * item.quantity) + shipping + tax - discount
}
```

A payload that satisfies it:

```json
{
  "order_id": "ord_5541",
  "status": "shipped",
  "ordered_at": "2026-11-08T18:00:00Z",
  "shipped_at": "2026-11-09T12:00:00Z",
  "delivered_at": null,
  "shipping_method": "ground",
  "carrier": "UPS",
  "tracking_number": "1Z999AA10123456784",
  "shipping_address": { "city": "Providence", "state": "RI", "zip": "02912" },
  "items": [
    { "sku": "MUG-01", "price": 1200, "quantity": 2 },
    { "sku": "TEE-M",  "price": 2500, "quantity": 1 }
  ],
  "shipping": 599,
  "tax": 343,
  "discount": 0,
  "total": 5842
}
```

### A migration

Version 2 of `Order` supports partial shipments: `carrier`, `tracking_number`, and `shipped_at` move into a `shipments` list, for example:

```json
"shipments": [
  { "carrier": "UPS", "tracking_number": "1Z999...", "shipped_at": "2026-11-09T12:00:00Z",
    "items": [ { "sku": "MUG-01", "quantity": 2 } ] },
  { "carrier": "USPS", "tracking_number": "9400...", "shipped_at": "2026-11-11T08:00:00Z",
    "items": [ { "sku": "TEE-M", "quantity": 1 } ] }
]
```

Existing version 1 records no longer satisfy version 2, and current consumers on the backend would break. Therefore we need a migration:

```
MIGRATE Order VERSION 1 -> VERSION 2 {
  shipments = IF shipped_at NOT NULL THEN
                [ { carrier: carrier,
                    tracking_number: tracking_number,
                    shipped_at: shipped_at,
                    items: MAP(item IN items: { sku: item.sku, quantity: item.quantity }) } ]
              ELSE []
  REMOVE carrier, tracking_number, shipped_at
}
```

Covenant uses Z3 to check that every valid version 1 record, once migrated, satisfies `Order` version 2.

<!-- if you must only read one example, start here -->
If the migration forgot to copy `tracking_number`, the check fails with a counterexample:

```
$ covenant check Order 1 -> 2
X Migration breaks Order v2 rule:
    IF status = "shipped" THEN every shipment has tracking_number NOT NULL
  Counterexample (v1 record): { "status": "shipped", "carrier": "UPS",
                                "tracking_number": "1Z999...", ... }
```

---

## Changes from the Google Doc

Struck-through text was removed. Other changes, all consistent with the approved design:

- **Data:** finished the "same tree" sentence and named JSON as the first format (from Exclusions); "floats" → "decimals" (exact decimals).
- **Operations:** `Int` → `int`; added `p` for field paths so `x` only means a bound name; membership example `x IN {x, y}` → `p IN {"a", "b"}`; added the connection declaration (from Errors) and that migrations are written in Covenant (answer to the "In what language?" comment).
- **Semantic Properties:** clarified the two version checks ("every version 1 record as-is"; "every valid version 1 record, once migrated").
- **Exclusions:** clarified why lists are bounded; "JSONs"/"XMLs" → "JSON"/"XML".
- **Examples:** `LIKE "pay_%"` → `MATCHES "pay_.*"` (full regex is supported now that the regex exclusion was removed); contract names `Payment` / `Order` with `VERSION 1`; reworded the v2 framing and "we verify Z3 that this migration is possible and valid" to match the Errors section.

Not included here, but decided since approval (tracked in CLAUDE.md): `decimal(n)`, `duration` and `timestamp ± duration`, `SUM … WHERE` and `COUNT`, structured `object {…}` types, and the full `Order VERSION 2` contract.
