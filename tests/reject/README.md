# Negative Compile-Reject Tests (`tests/reject/`)

Compile-time rejection cases are stored as standalone `.nim` files grouped by diagnostic source:

- `tests/reject/schema/` — Sersir schema/plugin diagnostics (`Error: sersir:`). A parser error, missing import, or non-schema Nimony error fails the runner even when compilation exits non-zero.
- `tests/reject/nimony/` — Nimony compiler, typecheck, concept, visibility, and static-evaluation errors (must fail with a non-`sersir:` compiler diagnostic).

## File Header Format

Every `.nim` file starts with 4 metadata comment lines:

```text
# id: <caseId>
# mode: check | c | n
# category: schema | nimony
# expect: <exact stable diagnostic substring>
```

`id` must match the filename stem (`<caseId>.nim`) and be globally unique; `category` must match the parent directory (`schema` or `nimony`).

## Running

```sh
# Full suite (runs A40 runner self-tests first, then all schema/ and nimony/ cases):
tests/reject/run.sh

# Only the A40 negative meta-checks (proves wrong expected diagnostics fail the runner):
tests/reject/run.sh --self-test

# Single case:
tests/reject/run.sh --no-self-test tests/reject/schema/pairSkipSerializeIf.nim
```
