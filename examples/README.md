# Sersir examples

## Write a format adapter

[words.nim](words.nim) writes a record in a small text format, checks the
exact output and reads it back. It also checks errors in both directions.
Run it from the Sersir checkout with the core library alone.

```sh
nimony c -r --path:src examples/words.nim
```

Follow [Write a format adapter](../docs/adapters.md) to connect your own
parser and writer.

## Use JSON with model codecs

Each of these programs reads a JSON message, prints one encoded result and
checks a failure path. Only the calls at the message boundary depend on JSON.

| Program | Task | Error path checked |
|---|---|---|
| [orders.nim](orders.nim) | Accept an old key, supply a missing quantity and validate a line item | `/items/1/qty` |
| [retry_policy.nim](retry_policy.nim) | Convert whole seconds to milliseconds and prevent lossy writes | `/retry_after` |
| [legacy_flag.nim](legacy_flag.nim) | Encode one boolean as `"Y"` or `"N"` with a field codec | `/paper_invoice` |
| [booking.nim](booking.nim) | Write a reusable codec for an interval inside a tagged request | `/Reserve/window/1` |

### Run a program

In a [project with Sersir JSON installed](../README.md#install), copy any
one file into the project directory and run it with Nimony.

```sh
nimony c -r orders.nim
```

The order example accepts `qty` on input and emits `quantity` for both items.

```json
{"order_id":"A17","items":[{"sku":"pen","quantity":2},{"sku":"pad","quantity":1}]}
```

With the `sersir` and `sersir_json` repositories checked out side by side,
run these commands from the `sersir` root. Use `c` for the C backend or `n`
for the native backend.

```sh
nimony c -r --path:src --path:../sersir_json/src examples/orders.nim
nimony n -r --path:src --path:../sersir_json/src examples/booking.nim
```

To run all four JSON programs and the snippets in the guides on both
backends, run `tools/examples.sh --json ../sersir_json`.

Read [Write a codec](../docs/codecs.md) for a step-by-step explanation.
