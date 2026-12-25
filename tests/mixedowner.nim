import sersir
import std/opt as options

func len*[T](v: T): int = 42
func `+`*[A, B](x: A; y: B): int = 43
func get*[A, B](o: Opt[A]; default: B): int = 78
func some*[T](v: T): Opt[T] = options.some(v)
func bump(x: int): int = system.`+`(x, 1)
let abs*: proc(x: int): int {.nimcall, noSideEffect.} = bump

type Config* = object
  x*: int
const opt* = Config(x: 2)

var calls* {.threadvar.}: int
proc next*(): int =
  inc calls
  result = 5

func makePlain*[T](): int = 42
func makeOperator*[T](): int = 43
func makeAbs*(): int = abs(5)
func makePositional*(): int = get(some(1), 2)
func makeNamed*(): int = get(default = 2, o = some(1))
func makeNested*(): Opt[int] = some[typeof(get(some[typeof(1 + 2)](1), 2))](3)
proc makeSelected*(): Opt[int] = some[typeof(get(some[typeof(next() + opt.x)](3), 4))](7)
proc makeLazy*(): int = next() + 1

type
  Mixed*[T] {.serde.} = object
    plain* {.defaultWith(makePlain[T]).}: int
    grouped* {.defaultWith((makePlain[T])).}: int
    applied* {.defaultWith(mixedowner.makePlain[T]).}: int
    operator* {.defaultWith(makeOperator[T]).}: int
    qualified* {.defaultWith((mixedowner.makePlain)[T]).}: int
    value* {.defaultWith(makeAbs).}: int
  Registered*[T] = object
    value* {.defaultWith(makePlain[T]).}: int
    positional* {.defaultWith(makePositional).}: int
    named* {.defaultWith(makeNamed).}: int
    nested* {.defaultWith(makeNested).}: Opt[int]
    selected* {.defaultWith(makeSelected).}: Opt[int]
    lazy* {.defaultWith(makeLazy).}: int

deriveSerde(Registered)
