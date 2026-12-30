# Sersir

Read [CONTRIBUTING.md](CONTRIBUTING.md) and the [Protocol 4 contract](docs/design.md#compatibility-boundary) before changing a codec.

- Keep format rules in the adapters. Keep the protocol usable without the model generator or standard codecs.
- Preserve checked generics, ownership and borrow lifetimes. Validate wire data in release builds. Preserve error kinds and paths.
- Add a failing case in `tests/t*.nim` or a diagnostic fixture in `tests/reject/`. Test named and positional layouts when changing shared behavior.
- Document public declarations with `##`. Keep examples standalone and runnable. Write in English.

## Verify

Run from the core root on Linux x86-64. Use the pinned toolchain from `source tools/nimony.sh pinned`, or set `NIMONY` to the matching executable and put the required `nimpretty` on PATH.

```bash
tests/check.sh --check-only
tools/ci.sh test
tools/ci.sh docs
```

For changes crossing package boundaries, use the adapter revisions in [CI](.github/workflows/ci.yml) and run `tools/ci.sh integration ../sersir_json ../sersir_msgpack ../sersir_postcard`. Report the checks run and any gaps. Follow [release verification](CONTRIBUTING.md#release-verification) for coordinated pin changes.
