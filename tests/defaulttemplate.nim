import sersir, named, std/[assertions, opt]

template default*(t: typedesc[bool]): bool = true
template enabled*(): bool = default(bool)
template builtinBool*(): bool = system.default(bool)
template supply*[T](): T = T(6)

# Local declarations shadow system routines. Qualify system arithmetic explicitly.
func `+`*(a, b: int8): int = 78
template `*`*(a, b: int8): int = 72
func `-`*[T](a, b: T): int = 77
template `div`*(a, b: int): int = 12
func some*[T](v: int8): Opt[T] = opt.some(T(99))

template makeAdd*(): int = system.`+`(1, 2)
template makeMultiply*(): int = system.`*`(1, 2)
template makeSubtract*(): int = 1 - 2
template makeDivide*(): int = 1 div 2
template makePicked*(): Opt[int] = opt.some[int](v = 1)
template makePositional*(): Opt[int] = opt.some[int](1)

type
  Options* {.serde.} = object
    implicit* {.defaultValue.}: bool
    explicit* {.defaultWith(enabled).}: bool
    builtin* {.defaultWith(builtinBool).}: bool
    factory* {.defaultWith(defaulttemplate.enabled).}: bool
    bare* {.defaultWith(supply[int]).}: int
    add* {.defaultWith(makeAdd).}: int
    multiply* {.defaultWith(makeMultiply).}: int
    subtract* {.defaultWith(makeSubtract).}: int
    divide* {.defaultWith(makeDivide).}: int
    picked* {.defaultWith(makePicked).}: Opt[int]
    positional* {.defaultWith(makePositional).}: Opt[int]

proc localTemplate*() =
  var empty = script(@[], @[])
  try:
    let m = decode(empty, Options)
    assert not m.implicit and m.explicit and not m.builtin and m.factory and m.bare == 6
    assert m.add == 3 and m.multiply == 2 and m.subtract == 77 and m.divide == 12
    assert m.picked.get(0) == 1 and m.positional.get(0) == 1
  except SerdeFailure as failure: panic diagnostic(failure).message
