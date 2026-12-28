# Negative Compile-Reject Tests (`tests/reject/`)

Compile-time rejection cases are stored as standalone `.nim` files grouped by diagnostic source:

- `tests/reject/schema/` — Sersir schema/plugin diagnostics (`Error: sersir:`).
- `tests/reject/nimony/` — Nimony compiler, typecheck, concept, visibility, and static-evaluation errors.

## File Header Format

Every `.nim` file starts with 4 metadata comment lines:

```text
# id: <caseId>
# mode: check | c | n
# category: schema | nimony
# expect: <exact stable diagnostic substring>
```

`id` must match the filename stem (`<caseId>.nim`) and be globally unique.
`category` must match the parent directory (`schema` or `nimony`).
Use a nonempty `expect` specific to the failure, including a type or symbol when possible.
Only the error text and its details count. Include the literal `Error:` to match a primary source location.

An error from the other category fails the case even when the expected error is present.
For an unavoidable secondary diagnostic, add a line such as
`# allow: undeclared identifier: 'nextField'` immediately after the header.
Each secondary error must match one of these substrings. An allowed diagnostic
is optional and cannot satisfy `expect`.

## Running

```sh
# Full suite (runs A40 runner self-tests first, then all schema/ and nimony/ cases):
nimony c -r tests/reject/runner.nim

# Only the A40 negative meta-checks (proves wrong expected diagnostics fail the runner):
nimony c -o:/tmp/reject_runner tests/reject/runner.nim && /tmp/reject_runner --self-test

# Single case:
nimony c -o:/tmp/reject_runner tests/reject/runner.nim && /tmp/reject_runner --no-self-test tests/reject/schema/pairSkipSerializeIf.nim
```
