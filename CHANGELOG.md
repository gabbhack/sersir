# Changelog

## 1.0.0-rc.3

This candidate keeps Protocol 4 and Nimony 0.6.5. The core API is unchanged.

- The three adapters report `outOfRange` when their output buffers cannot
  grow under a recoverable heap limit. A failed write leaves a reusable
  destination empty.
- JSON applies string limits to escaped keys while reading them.
  MessagePack checks manual cursor operations. Postcard applies the
  configured depth limit to consecutive present options.

## 1.0.0-rc.2

This candidate keeps Protocol 4 and Nimony 0.6.5.

- Use [`UntrustedDecodeLimits`](docs/limits.md#bound-a-decode) to bound
  all six decoding budgets. The default limits are unchanged.
- Resolve hooks and defaults for generic models in the module that
  declares them. Report unsupported integer selectors with an `else` branch.
- Improve field lookup for keys that share prefixes or suffixes and
  preserve the original exception when adding an error path.
- Test adapter budgets with `checkLimits` and more integer boundaries
  with `checkNumbers` in [the conformance suite](src/sersir/conformance.nim).
- Avoid redundant compiler plugin builds and compare matching repetitions
  in [runtime benchmarks](bench/compile/README.md#compare-revisions).

## 1.0.0-rc.1

First release candidate for Nimony 0.6.5.

- [Declare a model](docs/start.md) once and use it with JSON, MessagePack
  or Sersir Postcard.
- [Control field names and defaults](docs/annotations.md), validate values
  and [convert types](docs/conversions.md).
- [Handle errors](docs/limits.md) with a path to the failing field and
  set limits on input size, nesting and collection lengths.
- [Write a codec](docs/codecs.md) for a type or
  [add a format](docs/adapters.md) using [Protocol 4](docs/design.md).
