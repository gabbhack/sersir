# Compiler constraints

Use [Nimony 0.6.5 at `e5cbbd77`](../docs/compiler.md) on Linux x86-64.
The generator consumes semantic NIF. Keep these constraints in mind when
changing the compiler pin or the [model generator](generator.md).

## Model declarations

- Group type options under one unqualified Sersir pragma. Nimony can
  discard later custom pragmas before the plugin sees them.
- Recover field pragmas from the generic declaration. A specialization
  can lose annotations even when its field types resolve correctly.
- Inspect the original declaration for export visibility. A specialization
  or a `ref object` body can appear private even if its owner is exported.
  Generated codecs resolve private fields in the owner module. Clients
  must still respect field visibility.
- Resolve aliases before selecting codecs. Check both local and
  cross-module instantiations with exported aliases and private types.
- Put a native case before an explicit selector in a mixed
  [sum layout](../docs/models.md#choose-a-named-sum-layout). Otherwise
  Nimony can fail to resolve a qualified constructor.

## Backend support

Run `nimony check` separately. Exercise `nimony c` and `nimony n` in
debug and release builds. LLVM is unsupported. Before changing the pin,
run the [core and integration suites](../CONTRIBUTING.md#verification)
with all supported memory managers. Include the cross-package checks for
read-only inputs, mutable cursors and escaping views.
