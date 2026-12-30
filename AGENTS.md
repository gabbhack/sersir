# Sersir

Sersir maps Nimony types to a format-independent serialization protocol.
Start in `src/sersir/`. Use `protocol.nim` for the adapter contract,
`core.nim` and `codecs.nim` for manual and built-in codecs, and
`derive.nim` and `plugin/` for generated model code. JSON, MessagePack
and Postcard each live in a separate repository.

Read [CONTRIBUTING.md](CONTRIBUTING.md) and the [Protocol 4 contract](docs/design.md#compatibility-boundary) before changing a codec.

- Keep format rules in the adapters. Keep the protocol usable without the model generator or standard codecs.
- Preserve checked generics, ownership and borrow lifetimes. Validate wire data in release builds. Preserve error kinds and paths.
- Add a failing case in `tests/t*.nim` or a diagnostic fixture in `tests/reject/`. Test named and positional layouts when changing shared behavior.
- Document public declarations with `##`. Keep examples standalone and runnable. Write in English.

## Verify

Run from the core root on Linux x86-64. Use the pinned toolchain from `source tools/nimony.sh pinned`, or set `NIMONY` to the matching executable and put the required `nimpretty` on PATH.

```bash
tests/check.sh --check-only  # Quick check
tools/ci.sh test             # Full suite
tools/ci.sh docs
```

For changes crossing package boundaries, use the adapter revisions in [CI](.github/workflows/ci.yml) and run `tools/ci.sh integration ../sersir_json ../sersir_msgpack ../sersir_postcard`. Report the checks run and any gaps.

## Release

1. Bump `version` in `sersir.nimble`. Update `CHANGELOG.md`, `README.md`, `site/main.html` and any release wording in `llms.txt` before freezing the core. The protocol number changes independently.
2. Follow [release verification](CONTRIBUTING.md#release-verification). Make the frozen core SHA available on GitHub and pin it in each adapter. Then change only the three adapter refs in core CI. Verify the final candidate and Pnak installs. Use `SERSIR_SHA` for core and the three adapter SHAs from that manifest. Keep those commits reachable on `main`.
3. Create a new `v<version>` tag on the verified commit, push it and publish a GitHub Release from that tag. Release all four packages together with their changelogs. Mark release candidates as prereleases.
