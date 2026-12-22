import std/syncio

func increment(x: int): int = x + 1
func other(x: string): int = 0
let fn: proc(x: int): int {.nimcall, noSideEffect.} = increment
template apply(f, g: typed): untyped {.plugin: "closed".}

when defined(useChoice):
  let value = apply(fn, other)
else:
  let value = fn(5)
echo value
