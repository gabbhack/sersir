# Sersir 1.0 compatibility guide

This is the release candidate for Sersir 1.0. Use the
[coordinated adapter revisions](../.github/workflows/ci.yml) and
[Nimony 0.6.5 at `e5cbbd77`](compiler.md). The supported target is Linux
x86-64 on C and native, in debug and release, with `atomicArc`, `arc`,
`orc` or `yrc`. The [LLVM suspension](roadmap.md#backend-matrix) remains
in effect.

## Choose a boundary

| Client | Import | Contract |
|---|---|---|
| Application model | `sersir` | [Registration](../README.md#register-a-model), [annotations](annotations.md), [layouts](models.md) and [conversions](conversions.md) |
| Manual codec | `sersir/core` | `serialize` and `deserialize` handle one value. `encode` and `decode` finish one message. |
| Format adapter | `sersir/protocol` | [Protocol 2](../DESIGN.md#compatibility-boundary), diagnostics and [decode limits](limits.md) |
| Optional capability | `sersir/maps`, `sersir/series`, `sersir/keys` | Native maps, incremental sequences and static key matching |
| Adapter tests | `sersir/conformance` | [Independent reader and writer checks](conformance.md) |

Use the adapter's public import alongside `sersir`. The model module needs
no format imports. Keep `sersir_json/io` for streams and
`sersir_msgpack/value` for applications that explicitly want an owned tree.

| Format | Owned read | Write | Replace a buffer |
|---|---|---|---|
| [JSON](https://github.com/gabbhack/sersir_json) | `fromJson(input, T)` | `toJson(value)` | `toJsonInto(output, value)` |
| [MessagePack](https://github.com/gabbhack/sersir_msgpack) | `fromMsgPack(input, T)` | `toMsgPack(value)` | `toMsgPackInto(output, value)` |
| [Sersir Postcard](https://github.com/gabbhack/sersir_postcard) | `fromPostcard(input, T)` | `toPostcard(value)` | Use the returned bytes |

### What stays compatible

- Within 1.x keep the documented owned API source-compatible on the
  supported compiler. Patch releases correct defects. Minor releases can
  add opt-in capabilities and annotations. Breaking public changes require
  a major version and migration instructions. Recompile clients together.
  There is no binary ABI guarantee.
- Protocol 2 has its own version. Existing adapter concepts, events, call
  order and fallback behavior remain valid. A new required event or changed
  meaning requires a protocol bump. The protocol number never appears on
  the wire.
- Catch `SerdeFailure` and branch on `diagnostic(failure).kind`. The
  diagnostic owns its text and RFC 6901 path. The root is `""`. Wording
  and which error is found first in a multiply invalid message can change.
  Never parse the message for control flow.
- For an unchanged supported schema and adapter, keep previously valid
  messages readable under the same budgets. Corrections can reject
  malformed input that an older decoder accepted. Map iteration order and
  equivalent numeric spellings can vary. Keep byte fixtures for protocols
  that require an exact encoding.

The typed NIF plugin, generated symbols, internal modules such as
`sersir/layout` and the representation of adapter cursors can change.
[Document borrowing](ownership.md#borrow-a-document) remains experimental
on this compiler. Use owned data across asynchronous boundaries. A scoped
callback must consume its slice before returning.

## Upgrade a service

1. Move from `Result` to [native error propagation](migration.md) if still
   on Protocol 1. Upgrade the core and the chosen adapters together.
2. Start with the existing schema. Native sums keep external tags for
   named formats. Treat a new layout, a conversion or a changed default
   as a schema migration. Validate old and new messages in both directions.
3. For named records, accept an old key as an alias before switching
   writers. For positional records, version the schema outside the message.
   Changing field order or types can silently reinterpret bytes. Sersir
   Postcard has its own dialect and requires matching peers.
4. Choose finite [read budgets](limits.md) before processing untrusted
   messages. Depth now covers typed and skipped containers. Sersir Postcard
   also defaults to one million total items. Bound the transport before
   buffering. Account separately for custom codecs and model sizes.
5. On failure discard the cursor. A replacement writer leaves its output
   empty. A stream may already contain bytes. Earlier callbacks can have
   observable effects. Commit external changes only after success.

## Release verification

Run the [package and integration checks](../CONTRIBUTING.md#verification)
on the exact sources to be tagged. Check the [public import](../tests/tpublic.nim)
and [minimal adapter](../tests/tcontract.nim) separately. The
[three-format test](../tests/integration/positional/reading.nim) verifies
that one model can move between named and positional formats without a
format-specific dependency in the core. Review [compiler exceptions](compiler.md)
before changing the pin.

Keep the tested commits reachable when merging coordinated changes.
If merging rewrites a commit, refresh the corresponding workflow pins and
repeat integration. Publish the compatible revisions together and include
the [changelog](../CHANGELOG.md) and migration guidance in the release notes.
