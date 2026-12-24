import sersir, named, std/[assertions, opt]

template default*(t: typedesc[bool]): bool = true
template enabled*(): bool = default(bool)
template supply*[T](): T = T(6)

# Local declarations shadow system routines. Qualify system arithmetic explicitly.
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
    bare* {.defaultValue: supply[int]().}: int
    add* {.defaultValue: system.`+`(1, 2).}: int
    multiply* {.defaultValue: system.`*`(1, 2).}: int
    subtract* {.defaultValue: 1 - 2.}: int
    divide* {.defaultValue: 1 div 2.}: int
    picked* {.defaultValue: opt.some[int](v = 1).}: Opt[int]
    positional* {.defaultValue: opt.some[int](1).}: Opt[int]

proc localTemplate*() =
  var empty = script(@[], @[])
  try:
    let m = decode(empty, Options)
    assert not m.implicit and m.explicit and not m.builtin and m.factory and m.bare == 6
    assert m.add == 3 and m.multiply == 2 and m.subtract == 77 and m.divide == 12
    assert m.picked.get(0) == 1 and m.positional.get(0) == 1
  except SerdeFailure as failure: panic diagnostic(failure).message
