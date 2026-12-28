# Contributing to Sersir

Keep changes within the [compatibility contract](docs/release.md) and
[Protocol 4 boundary](docs/design.md#compatibility-boundary). Cover regressions
in `tests/t*.nim` or the diagnostic checks in [tests/check.sh](tests/check.sh).

## Guard invariants with the compiler

- Use checked generics. Prefer a private default overload for a missing
  operation, and a concept when the capability selects an algorithm.
  Keep `untyped` for syntax only, not for deferring a whole routine.
- Make owning cursors and staging slots non-copyable. Take ownership with
  `sink`, use `ensureMove` where a silent duplicate would change the cost,
  and use `var` or a read-only view for borrowing. Do not forbid copies of
  simple value descriptors. `ensureMove` proves a last use at the call site,
  not absence of copies inside the callee. For an indexed slot that must be
  emptied, swap it with an empty slot.
- Construct a mutable cursor directly over a read-only input view. Nimony
  can transfer an input's read-only status to an entire view-returning call.
  Preserve the borrow: reject escaping or mutating the source, and check that
  construction evaluates each argument once, in order.
- Use distinct IDs for different coordinate systems and sums for alternative
  states. Keep conversions next to an external boundary or typed storage.
  An ID's domain is not proof that it is in range for a given table.
- Prefer `func` for operations on explicit state. Keep effects visible on
  callbacks, I/O and compiler operations. Never suppress the effect checker.
- Enable `staticContracts` on implementation modules. State provable bounds
  with `requires` / `ensures`; validate untrusted input at runtime first.
  A contract is not permission to skip wire checks in release builds.

[Cross-package guards](tests/guards/check.sh) compile deliberately invalid
programs and check specific diagnostics. They also measure `=copy` and `=dup`
on payloads. Map insertion must move both keys and values. The only
exception is pinned `std/opt.some`, whose present value may be duplicated
once. Tighten that upper bound if the library changes.
Run `tests/guards/check.sh ../sersir_json ../sersir_msgpack ../sersir_postcard`
from this checkout with `NIMONY` set to the compiler under test. Run both
code generators; `check` alone doesn't run all ownership passes.

## Document the API

Keep API reference text beside public declarations in `##` Markdown comments.
Make the first line a complete summary for the generated index. Use `docs/`
for worked examples, cross-cutting guides and design decisions.
On the pinned Nimony version place type docs immediately after `=` (before
`object`, `concept` or `enum`). For a bodyless template put an indented
comment after its signature. See [the protocol](src/sersir/protocol.nim).

For the facade alone, run `nimony doc --path:src --outdir:nimcache/api src/sersir.nim`.
`tools/ci.sh docs` runs the same generator (Dagon) with optional modules
without adding dependencies to `import sersir`. Open
`nimcache/docs/sersir.html` or `nimcache/docs/theindex.html`. Generated
files stay out of Git. The index includes dependencies and internal helpers.
Only [documented entry points](docs/release.md) are public contracts.

For all four libraries, pass the sibling adapters to `tools/ci.sh docs`.
To preview the complete [documentation site](site/README.md), use
`tools/ci.sh site` with the same arguments. Maintain guides and `llms.txt` in
the package they describe. Put standalone client programs under `examples/`
and link them from `examples/README.md`. They run without the test fixtures.

Each fenced `nim` or `nimony` example in Markdown or a `src/` doc comment
runs as an independent program on C and native. Place a single-line expected
result after the fence as `` Output: `text` ``. Examples with
`import sersir, sersir_json` run in the integration suite.

## Verification

Run from the core root on Linux x86-64 in Bash. Use Nimony `e5cbbd77`
(`NIMONY` names the executable) and Nim 2.4.4 `nimpretty`, or install both
with `source tools/nimony.sh pinned`. Test **C and native only**;
[LLVM is suspended](docs/compiler.md#backend-support).

```bash
tools/ci.sh docs              # HTML API reference in nimcache/docs/
tools/format.sh --check       # --write to apply formatting
tests/check.sh --check-only   # semantic checks and negative cases
tools/ci.sh test              # format, check, debug + release, faults, examples
tools/ci.sh bench             # manual release benchmarks, no adapters required
```

With sibling adapters at the [CI revisions](.github/workflows/ci.yml), run
`tools/ci.sh integration ../sersir_json ../sersir_msgpack ../sersir_postcard`.
This adds the JSON examples, cross-format fixtures, each adapter suite and
MessagePack interoperability. Omit the last argument to test just the two
named formats. For one adapter use `tools/ci.sh test ../sersir_json`. See [CI and pin updates](docs/conformance.md#verification).

For a release, repeat the same commands under each memory manager.
A temporary launcher keeps the flags local and passes the same selection
to the core, adapters and executable examples.

```bash
(
  set -eu
  export SERSIR_REAL_NIMONY="${NIMONY:-nimony}"
  launcher=$(mktemp)
  trap 'rm -f "$launcher"' EXIT
  printf '%s\n' '#!/bin/sh' 'exec "$SERSIR_REAL_NIMONY" --mm:"$SERSIR_MM" "$@"' > "$launcher"
  chmod +x "$launcher"
  export NIMONY="$launcher" SERSIR_MM
  for SERSIR_MM in atomicArc arc orc yrc; do
    tools/ci.sh test
    tools/ci.sh integration ../sersir_json ../sersir_msgpack ../sersir_postcard
  done
)
```

Use an absolute path for `NIMONY` if it is outside `PATH`. Run benchmarks
manually on an idle host; GitHub Actions workers do not provide consistent
CPU performance. Counted builds select their own allocator instrumentation.

## Research artifacts

- **Benchmarks:** commit runners, deterministic fixtures and checks. Write
  [new runs](bench/compile/README.md#compare-revisions) under ignored
  `bench/compile/out/`. Keep CSVs, machine metadata, profiles, logs and
  generated code out of Git. Report the conclusion, commands, full revisions,
  flags, sample counts, medians and spread in the PR. For review or replay,
  archive the raw run and tool versions externally; link it with a checksum.
- **Experiments:** use a separate branch or worktree. Keep patch files,
  scratch programs and discarded implementations outside the checkout.
  Keep the decision and its trade-offs in [docs/design.md](docs/design.md).
- **Compiler investigations:** reduce the case outside the checkout. Record
  the compiler revision, command, expected and actual behavior upstream.
  Link the issue and test the Sersir behavior here. Keep a standalone probe
  only when it explains a current workaround that a library test cannot
  show. Document how to run it and what to recheck on a compiler update.
