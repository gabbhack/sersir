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

type
  Mixed*[T] {.serde.} = object
    plain* {.defaultValue: len(default(T)).}: int
    grouped* {.defaultValue: ((len))(default(T)).}: int
    applied* {.defaultValue: len[T](default(T)).}: int
    operator* {.defaultValue: default(T) + 1.}: int
    qualified* {.defaultValue: mixedowner.len(default(T)).}: int
    value* {.defaultValue: abs(5).}: int
  Registered*[T] = object
    value* {.defaultValue: len(default(T)).}: int
    positional* {.defaultValue: get(some(1), 2).}: int
    named* {.defaultValue: get(default = 2, o = some(1)).}: int
    nested* {.defaultValue: some[typeof(get(some[typeof(1 + 2)](1), 2))](3).}: Opt[int]
    selected* {.defaultValue: some[typeof(get(some[typeof(next() + opt.x)](3), 4))](7).}: Opt[int]
    lazy* {.defaultValue: next() + 1.}: int

deriveSerde(Registered)
