# Annotation binding · Nimony 0.6.5

Linux amd64, `e5cbbd77`. No Sersir imports. Run from this directory with a
fresh cache; the compiler reuses plugin answers on subsequent runs.

```bash
t=$(mktemp -d)
run() { "${NIMONY:-nimony}" --silentMake --nimcache:"$t" "$@"; }
```

## Qualified specialization can call the wrong module

```bash
run c -r calls.nim
run n -r calls.nim
```

[The owner](owner.nim) always returns `true`. [The client](calls.nim)
introduces `Id` and a more specific `pick` returning `false`. Both calls
qualify `owner`; only the second spells out `[Id]`. Expected `true:true`;
observed **`true:false`** on both backends. Removing the client overload
restores `true:true`.

`semcall.nim` suppresses argument-dependent lookup for the qualified dot
but not for the outer subscript. A plugin's closed choice (`cchoice`) alone
does not prevent this search either: Nimony takes its lookup name from the
first symbol. Sersir isolates calls through explicit annotations, not ordinary
adapter or codec calls.

## A checked template can lose a qualifier

```bash
for b in c n; do
  run "$b" -r checked.nim
  run "$b" -d:release -r checked.nim
done
```

[Direct, regular, deferred](checked.nim) prints **`true:false:true`**.
No explicit type arguments or plugins. The template return type `untyped`
does not defer body checking. In `che*.s.nif`, `regular` contains a call
to the owner's symbol, without a `dot`. At expansion `semcall.nim` can
recover its basename and `considerTypeboundOps` adds the client's `pick`.
The `{.untyped.}` body retains `dot owner pick`. The qualified call does not
set a lookup name.

Extending lookup by argument type is intentional. Whether a qualifier
should lose its effect here is unclear. Compare [checked templates with
untyped parameters](https://github.com/planetis-m/nimony-bugs-llms/issues/59)
and [explicit bind](https://github.com/nim-lang/nimony/issues/2877). This
example has no parameters and silently selects a different function.

## A proc value in a closed choice can crash derefs

```bash
for b in c n; do
  run "$b" -r procvalue.nim
  run "$b" -d:useChoice procvalue.nim  # expected compiler failure
done
```

[A direct call](procvalue.nim) prints `6`. The [plugin](closed.nim) puts
the variable and a function accepting `string` in a `cchoice`, then calls
it with `5`. Both debug and release stop at **`[Bug] derefs trCall: callee
type not params`**. `derefs.nim` expects a parameter list for the selected
callee. This is a plugin-generated input, not a claim that arbitrary
values are legal overload candidates. Sersir keeps proc variables out of
routine choices. [Object field defaults](https://github.com/planetis-m/nimony-bugs-llms/issues/35)
share the diagnostic, not this trigger. [Sink proc parameters](https://github.com/planetis-m/nimony-bugs-llms/issues/271)
fail in a different pass.

## A typed argument is not a symbol lookup

```bash
run check arguments.nim
```

[This plugin](inspect.nim) prints the NIF of its [arguments](arguments.nim).
A bare `owner.enabled` gives `err … template 'enabled' must be called`.
`owner.enabled(true)` gives the expanded `true`, not the original callee.
The uninstantiated template retains `call enabled.0.… arg.0`: a resolved
symbol without expansion. Sersir batches lookups in this form. This is a
plugin interface constraint, not a failure of a valid template invocation.

## Generic pragma labels can become parameter symbols

```bash
run check labels.nim
grep -E '\((dot|vv|kv)@' "$t"/lab*.s.nif
```

[The pragma](labels.nim) accepts arbitrary syntax. Ignore locations and
compare the resulting nodes: `dot origin N.0.`, `vv N.0. N.0.`,
`kv N.0. N.0.`. The selector and both labels refer to the static parameter,
just like the values. Substituting `7` everywhere would produce `origin.7`,
`f(7 = 7)` and `Point(7: 7)`. Sersir keeps the spelling in label positions
and specializes only expressions.

## An exact match can lose to a generic fallback

```bash
run c -r ranking.nim
run n -r ranking.nim
```

[Both functions](ranking.nim) accept two independent types. Neither converts
`1` or `2`. Yet `pick` selects the fallback with one type variable and a
`varargs[typed]` tail. `pair` ties with a fallback of the same shape. Both
backends print **`true:false`**. This follows `sigmatch.nim:cmpMatches`:
specificity and the number of inferred types also affect rank. A winning
variadic probe alone is not evidence of a conversion.

## Nested defaults

```bash
for b in c n; do
  run "$b" -r construction.nim
  run "$b" -r -d:inOwner construction.nim
done
```

Move `default(bool) = true` between [client](construction.nim) and
[owner](record.nim). Import only `Inner` and `factory`.

| Overload in | `factory()` | `default(Inner)` | `system.default(Inner)` | `Inner()` |
|---|---|---|---|---|
| Client | false | true | true | true |
| Owner | true | false | false | false |

Both backends agree. `sem.nim:buildObjConstrField` calls `callDefault` for
an omitted field without an initializer. That call starts a new `FindAll`
lookup in the current scope. Qualifying the outer call cannot bind this
inner one. A non-generic function in the owner fixes the construction site;
a template expands in its caller. This is a scope boundary, not a confirmed
compiler bug.

## What these controls do not establish

[Issue #3](https://github.com/gabbhack/sersir/issues/3) was a Sersir bug.
Importing a competing `default` and calling `default(bool)` unqualified in
the client is not equivalent to calling it inside the model module. Nimony's
`sigmatch.nim` uses the current module to break ties. Plugins can request
type declarations, but cannot ask `sem` to re-enter an arbitrary declaration
scope. See [derivation](../../../../DESIGN.md#derivation-and-errors).
