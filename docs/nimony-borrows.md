# Nimony compiler findings

**Suspected compiler defects, not upstream confirmations.** Nimony 0.6.5,
[revision e5cbbd77](https://github.com/nim-lang/nimony/tree/e5cbbd7794d574cfa4be22057ba1f9c851d80b74),
Linux amd64, default language mode. No Sersir import, plugin, casts or raw
pointers. `nimony check`, `nimony c` and `nimony n` agree on every pair.
These are compile-only probes; never run code that might use a dangling view.

```sh
nimony check tests/compiler/escape_field.nim
nimony check -d:control tests/compiler/escape_field.nim
```

Substitute any file below. Each pair changes one use of the same view. The
probes live outside `tests/check.sh`: fixing a compiler bug must not break CI.

| Probe | Default | `-d:control` | Expected |
|---|---|---|---|
| [Local view escapes via field](../tests/compiler/escape_field.nim) | Accepts `result = box.data` | Rejects `result = local.toOpenArray()` | Reject both |
| [Field extraction drops read-only](../tests/compiler/readonly_field.nim) | Accepts `var alias = box.data; alias[0] = 'X'` | Rejects `var alias = box; alias.data[0] = 'X'` | Reject both |
| [Template drops read-only](../tests/compiler/readonly_template.nim) | Accepts a write after `wrap(s)` | Rejects it after `s.toOpenArray()` | Reject both |
| [First read conflicts with itself](../tests/compiler/first_borrow.nim) | Rejects `let chunk = next(r); result = chunk.len` | Accepts `result = next(r).len` | Likely accept both |
| [Owned `Err` mistaken for a borrow](../tests/compiler/owned_error.nim) | Rejects `err(message())` | Accepts `err("empty")` | Likely accept both |

## Upstream reports

- [#3575](https://github.com/nim-lang/nimony/issues/3575): lifetime through a field.
- [#3576](https://github.com/nim-lang/nimony/issues/3576): both read-only cases.
- [#3577](https://github.com/nim-lang/nimony/issues/3577): first call conflicts with itself.
- [#3578](https://github.com/nim-lang/nimony/issues/3578): first-argument rule for `Result` (design question).

## Findings

1. **Lifetime.** Both returns point into the same local `string`. Its inline
   bytes die with the stack frame. The [return rule](https://github.com/nim-lang/nimony/blob/e5cbbd7794d574cfa4be22057ba1f9c851d80b74/doc/language.md#borrow-checking)
   permits a view to borrow only from the first parameter. There is none.
2. **Field mutability.** The function returning `Box` is `readonlyView`.
   Rebinding its `openArray` field does not give the caller unique storage.
   A permitted write could bypass string copy-on-write.
3. **Template mutability.** The entire template body is `s.toOpenArray()`.
   The [read-only rule](https://github.com/nim-lang/nimony/blob/e5cbbd7794d574cfa4be22057ba1f9c851d80b74/doc/language.md#readonlyview-pragma)
   explicitly covers rebinding. No mutable converter is involved.
4. **Possible false positive.** `next` increments a counter, then returns a
   view of a different field. The first call reports `'r' is borrowed and
   cannot be mutated` **at that call**. There is neither an earlier borrow of
   `r` nor a second read. This differs from a legitimate conflict when a caller
   advances a cursor while an earlier slice is live.
5. **Conservative rule or false positive.** `Result[openArray[char], string]` can borrow
   in `Ok`, but `Err` owns a `string`. Even `func message(): string = "empty"`
   triggers `borrow of a temporary escapes the proc`. The literal works. The
   same distinction applies to a `SerdeError` call versus a constructor, so
   `decodeBorrowed` constructs its error explicitly.

## Limits, not bugs

The [view type rules](https://github.com/nim-lang/nimony/blob/e5cbbd7794d574cfa4be22057ba1f9c851d80b74/doc/language.md#view-types)
track aggregates by value, **not** views behind `seq`, `ref` or `ptr`. A
`seq[openArray[char]]` is not a checked lifetime boundary. A result containing
a view also follows the first-argument rule, even when some variants own all
their data. A compiler accepting a particular expression is not a proof.

**Sersir policy:** use direct `readonlyView` procedures for slices. Keep the
source private and model fields pointer-free. Process temporary values inside
one call. Store `seq[TextSpan]`, not `seq[Borrowed[...]]`. Do not wrap a view
accessor in a template, stash slices in heap objects or extract a raw slice
from a field. These constraints also apply to custom codecs. See
[ownership](ownership.md) and [negative tests](../tests/check.sh).

## Additional compiler probes (unreported)

These are observed limits, not confirmed defects. Both examples are independent
of Sersir. `check`, `c` and `n` reject the default case and accept `-d:control`
on the revision above. The checks are not part of the library pass criteria.

- [lent_field.nim](../tests/compiler/lent_field.nim): adding an unrelated
  `openArray[char]` field makes a `lent string` return of `box.value` fail with
  `cannot borrow from box.value`. Keep direct model access on `Borrowed`.
- [template_signature.nim](../tests/compiler/template_signature.nim): a type
  introduced by an identity template works in a subsequent value expression,
  but a top-level routine signature reports `undeclared identifier: Local`.
  This is not specific to the NIF plugin; signature collection may precede
  template expansion. Define the model in an imported module when needed.
