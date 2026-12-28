# Compiler constraints

The generator consumes semantic NIF. Check these assumptions when
changing the [compiler pin](../docs/compiler.md) or the [model generator](generator.md).

## Model declarations

- The plugin sees only the custom pragmas Nimony preserves. Check
  [grouped options](../docs/annotations.md#paired-and-directional-declarations)
  before changing how the plugin reads type annotations.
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

## Before updating Nimony

Run `nimony check` separately. Run the [core and integration suites](../CONTRIBUTING.md#verification)
on each [supported backend](../docs/compiler.md#backend-support) and memory
manager. Include the cross-package checks for read-only inputs, mutable
cursors and escaping views.
