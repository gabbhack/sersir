# Compiler compatibility

Keep Nimony `e5cbbd7794d574cfa4be22057ba1f9c851d80b74` for the release.
The 2026-12-23 audit compared unpatched Linux x86-64 builds with
[`c8d88343`](https://github.com/nim-lang/nimony/commit/c8d883431c3f68658d6dc07e8103551a7d679112).
Run each probe with a fresh `--nimcache`. All three commands, `nimony check`,
`nimony c` and `nimony n`, gave the same decisions.

| Probe | Release pin | Audited upstream |
|---|---|---|
| Two distinct custom pragmas on a type | First survives | Both survive |
| Two field pragmas on a specialized generic object | First survives | Both survive |
| Advance the cursor returned by a helper over a read-only slice | Accepted | Rejected |
| Advance the same cursor built directly | Accepted | Accepted |

[Upstream #3606](https://github.com/nim-lang/nimony/pull/3606) fixes both
pragma losses. A typed plugin can check this by requesting the declaration
of `Box[T]` and `Box[int]` with `needTypes` and comparing the field pragma
symbols in each reply. Keep the grouped type options and source-field
lookup on the release pin. Removing the latter loses annotations on
specialized generic fields.

[Upstream #3590](https://github.com/nim-lang/nimony/issues/3590) still
rejects mutation of a reader's own cursor. The MessagePack public client
also fails on the audited revision. To revisit the pin, run the issue's
helper and direct-constructor control, then check the real client from its
checkout with `nimony check --path:src --path:../sersir/src tests/tpublic.nim`.
Only after those pass, try removing source-field recovery and repeat the
[package and integration suites](../CONTRIBUTING.md#verification), including
generic `when` branches, inherited defaults and ownership failures.

A separate limitation affects mixed case sections. On both revisions, a
qualified native constructor can fail to resolve when an explicit case
comes first. Put the native case first. The generator diagnoses this order
for the new [named layouts](models.md#choose-a-named-sum-layout).

## Backend support

Run `nimony check` separately. Test the core and all three adapters on
**C (`nimony c`) and native (`nimony n`) only**, in debug and release.
See [verification](../CONTRIBUTING.md#verification) for the memory managers.

LLVM remains suspended for tests, CI, benchmarks and release criteria
until the pinned Nimony revision includes upstream fixes for
[#3595](https://github.com/nim-lang/nimony/issues/3595),
[#3596](https://github.com/nim-lang/nimony/issues/3596),
[#3597](https://github.com/nim-lang/nimony/issues/3597) and
[llms#231](https://github.com/planetis-m/nimony-bugs-llms/issues/231).
Before restoring LLVM, verify the reproducers and all four packages on an
unpatched compiler. Check correctness before timing.
