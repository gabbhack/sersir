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

Each fenced `nim` or `nimony` example in Markdown, a `site/*.md.in` template
or a `src/` doc comment
runs as an independent program on C and native. Place a single-line expected
result after the fence as `` Output: `text` ``. Examples with
`import sersir, sersir_json` run in the integration suite.

## Verification

Run from the core root on Linux x86-64 in Bash. Use Nimony `e5cbbd77`
(`NIMONY` names the executable) and Nim 2.4.4 `nimpretty`, or install both
with `source tools/nimony.sh pinned`. Test **C and native only**;
[LLVM is suspended](internals/compiler.md#backend-support).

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
named formats. For one adapter use `tools/ci.sh test ../sersir_json`. See [release verification](#release-verification).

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

## Release verification

Run `tools/ci.sh test`, `tools/ci.sh docs`, `tools/ci.sh integration`,
`tools/ci.sh candidate`, and `tools/ci.sh pnak` on the exact candidate SHAs
before tagging. Check [tpublic](tests/tpublic.nim), [tcontract](tests/tcontract.nim),
[tprotocol4](tests/tprotocol4.nim), and the [three-format tests](tests/integration/positional/reading.nim).
Review [compiler exceptions](internals/compiler.md) before changing the Nimony pin.

Keep the tested commits reachable when merging coordinated changes. A squash
or rebase can leave both the CI checkouts and Pnak installs pointing at
unreachable commits. If the revisions change, repeat the two pinning steps.

1. Freeze the core commit. In each adapter update both the `requires` line
   in its `.nimble` file and the core `ref` in `.github/workflows/ci.yml`.
2. Commit only the three adapter `ref` updates in the core workflow. This
   last commit keeps the core used by consumers identical to the one tested.

Run the following from the core with the three adjacent checkouts clean.
Use the adapter commits from [the integration job](.github/workflows/ci.yml),
even after merging. The job checks pins and Pnak on manual dispatch and
when a PR tip or a push to `main` updates the adapter refs. For a merge
commit the candidate tool also checks the release branch's parent to find
the pinned core. Every integration job exercises the candidate self-tests.

```bash
repos=(. ../sersir_json ../sersir_msgpack ../sersir_postcard)
manifest=$(mktemp)
tools/ci.sh candidate record "$manifest" "${repos[@]}"
tools/ci.sh candidate check "$manifest" "${repos[@]}" --check-manifests --check-core-ci
tools/ci.sh pnak "${repos[@]}"
```

Repeat integration on the final SHAs. Publish the compatible revisions
together and include the [changelog](CHANGELOG.md) in the release notes.

CI checks pinned revisions on pull requests and pushes to `main`. Daily and
manual workflows test the development compiler. Run [benchmarks](bench/compile/README.md)
locally, not on GitHub workers. Only the exact compiler build is cached. The
[integration job](.github/workflows/ci.yml) checks out public adapters
with read-only permissions. It needs no repository secret and does not
persist credentials. Never use `pull_request_target` for these tests.

## Research artifacts

- **Benchmarks:** commit runners, deterministic fixtures and checks. Write
  [new runs](bench/compile/README.md#compare-revisions) under ignored
  `bench/compile/out/`. Keep CSVs, machine metadata, profiles, logs and
  generated code out of Git. Report the conclusion, commands, full revisions,
  flags, sample counts, medians and spread in the PR. For review or replay,
  archive the raw run and tool versions externally; link it with a checksum.
- **Experiments:** use a separate branch or worktree. Keep patch files,
  scratch programs and discarded implementations outside the checkout.
  Keep compiler and [generator notes](internals/generator.md) in `internals/`.
  Document the public contract in [docs/design.md](docs/design.md).
- **Compiler investigations:** reduce the case outside the checkout. Record
  the compiler revision, command, expected and actual behavior upstream.
  Link the issue and test the Sersir behavior here. Keep a standalone probe
  only when it explains a current workaround that a library test cannot
  show. Document how to run it and what to recheck on a compiler update.
