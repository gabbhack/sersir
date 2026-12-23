# Bound a decode

For input from another process, choose limits for your transport and schema.
The same `DecodeLimits` value works for JSON slices, retained views, borrowed
documents, streams, MessagePack and Sersir Postcard. The policy is copied for each message.
Use the final `limits` argument, by name if the reader has other options.

```nim
import sersir, sersir_json
import std/assertions

type Batch {.serde.} = object
  names: seq[string]

let policy = DecodeLimits(maxDepth: 4, maxItems: 64, maxTotalItems: 100,
  maxStringBytes: 32, maxBinaryBytes: 256, maxInputBytes: 4096)
try:
  let data = fromJson("""{"names":["Ada","Lin"]}""", Batch, limits = policy)
  assert data.names.len == 2
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

| Inclusive bound | Count |
|---|---|
| `maxInputBytes` | All bytes in the message, including whitespace and framing |
| `maxDepth` | Simultaneously open containers, starting at one for a root record, map or sequence |
| `maxItems` | Fields, pairs or elements in one container |
| `maxTotalItems` | Sum of those counts across all containers, including skipped values |
| `maxStringBytes` | UTF-8 bytes in one decoded string, including a key |
| `maxBinaryBytes` | One native binary or extension payload, including a timestamp |

For `{"x":["ab","c"],"y":[]}`, the depth is 2, the widest container has
2 items, and the total is 4. A map pair counts once. JSON represents byte
sequences as integer arrays, so item limits apply. Typed and skipped
values use the same budgets. A stream may probe one extra byte at the
input limit to distinguish EOF. Already delivered callbacks stay visible.

- Zero permits only zero. Negative settings fail with `invalidValue`. An
  exceeded bound raises `outOfRange` at the current path. A length-prefixed
  adapter can reject a container earlier than a streaming reader.
- `DecodeLimits()` and `DefaultDecodeLimits` cap depth at 128 and leave
  the other settings at `high(int)`. Sersir Postcard defaults to
  `DefaultPostcardLimits` with `maxTotalItems = 1_000_000`. Copy that value
  when tightening one limit. Passing `DecodeLimits()` explicitly removes
  the item ceiling. The adapters enforce a hard maximum
  of 128 containers. Choose finite size and count limits for untrusted data.
- Cap the transport **before** buffering. A decoder cannot reclaim an
  already allocated request body or cap the work in user callbacks.
  Wire limits do not measure heap usage. Allow for the size of your decoded
  types, custom defaults, allocator overhead and any retained input.
- The policy applies to reads. Writers have separate format constraints.
  Discard an adapter after a failure.
