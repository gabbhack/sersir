import sersir, named, std/[assertions, opt]

template default*(t: typedesc[bool]): bool = true
template enabled*(): bool = default(bool)
template supply*[T](): T = T(6)

# An exact imported match still beats a local conversion. Conversely the
# owner wins a tie even when its overload is generic.
func `+`*(a, b: int8): int = 78
template `*`*(a, b: int8): int = 72
func `-`*[T](a, b: T): int = 77
template `div`*(a, b: int): int = 12
func some*[T](v: int8): Opt[T] = opt.some(T(99))

type
  Options* {.serde.} = object
    implicit* {.defaultValue.}: bool
    explicit* {.defaultValue: default(bool).}: bool
    builtin* {.defaultValue: system.default(bool).}: bool
    factory* {.defaultValue: enabled().}: bool
    bare* {.defaultValue: supply.}: int
    add* {.defaultValue: 1 + 2.}: int
    multiply* {.defaultValue: 1 * 2.}: int
    subtract* {.defaultValue: 1 - 2.}: int
    divide* {.defaultValue: 1 div 2.}: int
    picked* {.defaultValue: some[int](v = 1).}: Opt[int]
    positional* {.defaultValue: some[int](1).}: Opt[int]

proc localTemplate*() =
  var empty = script(@[], @[])
  try:
    let m = decode(empty, Options)
    assert m.implicit and m.explicit and not m.builtin and m.factory and m.bare == 6
    assert m.add == 3 and m.multiply == 2 and m.subtract == 77 and m.divide == 12
    assert m.picked.get(0) == 1 and m.positional.get(0) == 1
  except SerdeFailure as failure: panic diagnostic(failure).message
