# Nimony 0.6.5 · compiler observations

Linux amd64, `e5cbbd77`. These controls use **no Sersir**. For qualified
calls, typed arguments and generic labels, see [annotation binding](binding/README.md).
Run the performance controls below from `bench/compile/nimony`:

```bash
t=$(mktemp -d)
compiler=${NIMONY:-nimony}
build() { "$compiler" --silentMake --parallelBuild:4 --report --stdcache:"$t/std" "$@"; }
```

## Finite generic nesting can hit the recursion guard

[depth.nim](depth.nim) counts down to zero. A starting value of 24 passes;
25 needs 26 instantiations and fails with `generic instantiation too nested
(limit is 25): descend`. This is a guard against unbounded polymorphic
recursion, not a threshold on the number of fields or models.

```bash
sed 's/descend\[25\]/descend[24]/' depth.nim > "$t/pass.nim"
build --nimcache:"$t/depth" check "$t/pass.nim"
build --nimcache:"$t/depth" check depth.nim  # expected failure
```

In the [chain generator](../cases.py), JSON calls for depth 23 passed
`check`; depth 24 failed on `serialize`. Entry and helper calls also consume
levels. Other model shapes need not fail at 24. Reproduce in a scratch
directory with `core` and `json` set to the absolute checkout roots:

```bash
for n in 23 24; do
  PYTHONPATH=.. python3 -c "from cases import scale; print(scale('depth$n')[1])" > "$t/chain.nim"
  build --nimcache:"$t/chain" --path:"$core/src" --path:"$json/src" check "$t/chain.nim"
done
```

Source: `src/nimony/semdata.nim:MaxInstantiationDepth`, `sem.nim`.

## An unused plugin is built; one inspection takes two rounds

[client.nim](client.nim) declares one plugin template. [ask.nim](ask.nim)
requests just the named type, then emits empty statements.

```bash
build --nimcache:"$t/unused" check client.nim
build --nimcache:"$t/used" -d:useIt check client.nim
for cache in unused used; do
  find "$t/$cache" -maxdepth 1 -name '*.out.nif' | wc -l
done
```

Both report `pluginbuild=1`; the first writes **0** answers, the second **2**.
`deps.nim:processPlugin` schedules by declaration. `templates.nim:expandPlugin`
starts with empty definitions and retries on `needtypes`. `semos.nim:runPlugin`
keys answers by the serialized call and additional input. A second round is
not a duplicate miss. Eager scheduling and round trips are upstream performance
opportunities, not evidence that Sersir generates two codecs.

## A public layout edit can rerun every backend translation

```bash
(
  cd "$t"
  printf 'type Row* = object\n  id*: int\n' > defs.nim
  printf 'import std/syncio, defs\nvar row: Row\necho row.id\n' > app.nim
  build --nimcache:cache n app.nim
  echo 'echo 1' >> app.nim
  build --nimcache:cache n app.nim
  echo '  retry*: int' >> defs.nim
  build --nimcache:cache n app.nim
)
```

Observed `nimsem / arkham`: **2 / 6 → 1 / 1 → 2 / 6**. Both `arkham` and
`lengc` depend on every module's Leng interface index to resolve foreign
symbols and inline bodies (`deps.nim:addInlineSourceInputs`). This conservative
edge protects freshness. Translation count is not C compilation count.

## Runtime selectors still produce a constructor product

[selectors.nim](selectors.nim) passes two runtime booleans to a single
constructor. Both backends produce the asserted payloads (`42`), not zeros:
initialization calls the visible `default(int8)` for each selected field.

```bash
for b in c n; do
  build --nimcache:"$t/select" "$b" -o:"$t/pair" -r selectors.nim
done
grep -c '(oconstr Pair\.' "$t"/select/sel*.s.nif  # 4
```

`src/nimony/sem.nim:lowerToObjInit` builds a hidden `objinit` with a total
constructor for each combination. This protects definite initialization.
Passing tags and assigning payloads later would move the product into
Nimony, add observable defaults and require defaultable payloads. Naming
branch fields alongside an unproven runtime selector is rejected instead.
The decoder keeps constant selectors and supplies all active fields.
