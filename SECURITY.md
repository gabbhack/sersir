# Security

## Report a problem privately

Use [Report a vulnerability](https://github.com/gabbhack/sersir/security/advisories/new)
if GitHub offers it for this repository. Otherwise, [open an issue](https://github.com/gabbhack/sersir/issues/new)
asking the maintainer for a private contact. Keep technical details, inputs
and logs out of the public issue.

In private, include the core and adapter revisions, Nimony revision, backend,
build flags, expected behavior and a minimal example with synthetic data.
Remove credentials and personal information.

## Decode untrusted messages

- Cap the message size at the transport before buffering it. Apply a separate
  limit to decompressed data.
- Pass [UntrustedDecodeLimits](docs/limits.md#bound-a-decode) to the reader
  and tighten it for your schema. Budget memory and work in custom codecs
  and callbacks separately.
- Decode a complete message and validate application constraints before
  committing side effects. Discard failed readers. Stream callbacks can
  run before a later error.
- Bound the number and length of keys. `sersir/maps` uses `std/tables.Table`
  without hash-flooding protection. Prefer fixed record fields when the
  set of keys is known.
- Keep borrowed input alive and unchanged. Resolve each `Span` only on its
  original document. Use `span` to validate external offsets and lengths.
  An out-of-bounds `borrow.slice` or `doc[part]` calls `panic` and cannot be
  caught as `SerdeFailure`. Matching bounds cannot prove document identity.
