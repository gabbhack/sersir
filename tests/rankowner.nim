import sersir, std/opt

func `+`*[T, U](x: T; y: U): int = 78
template `*`*[T, U](x: T; y: U): int = 79
func clamp*[A, B, C](x: A; a: B; b: C): int = 80
func max*[A, B, C, D](x: A; y: B; c: C; d: D): int = 81
func min*(x, y: int8): int = 82
func min*(a, b: int): int = 83
func min*[T](x, y: int8): int = 87
func max*[A, B](x: A; y: B; extra = 0): int = 88
func `div`*[A: SomeInteger; B: SomeInteger](x: A; y: B): int = 89
func none*[T](): Opt[T] = opt.some(T(33))
func some*[T](v: T): Opt[int] = opt.some(99)
func get*[A](o: Opt[A]; default: A): int = 76
func len*(s: string): int = 75
func len*[T](x: T): int = 62
func `-`*[T](x: T; y: int8): uint8 = 84'u8

# Compare against ordinary calls here, not in the decoder's module.
func direct*(): int = 1 + 2
func directNamed*(): int = min(x = 1, y = 2)

func makeOne*(): int = len(x = [2, 3])
func makeOption*(): Opt[int] = some(v = 1)
func makeExpanded*(): int = 1 * 2
func makeConstrained*(): int = 6 div 3
func makeOptional*(): int = max(1, 2)
func makeThree*(): int = clamp(b = 3, x = 2, a = 1)
func makeFour*(): int = max(1, 2, 3, 4)
func makeNamed*(): int = system.min(x = 1, y = 2)
func makeSpecialized*(): int = system.min[int](1, 2)
func makeAmbiguous*(): uint8 = 5'u8 - 2
func makePositional*(): int = get(opt.some(1), 2)
func makeSharedNamed*(): int = get(default = 2, o = opt.some(1))
func makeWrapped*(): int = int(5'u8 - 2)
func makeUnsupported*(): int = int(len(s = "abc"))

type
  Ranked* {.serde.} = object
    zero* {.defaultWith(none[int]).}: Opt[int]
    one* {.defaultWith(makeOne).}: int
    option* {.defaultWith(makeOption).}: Opt[int]
    independent* {.defaultWith(direct).}: int
    expanded* {.defaultWith(makeExpanded).}: int
    constrained* {.defaultWith(makeConstrained).}: int
    optional* {.defaultWith(makeOptional).}: int
    three* {.defaultWith(makeThree).}: int
    four* {.defaultWith(makeFour).}: int
    named* {.defaultWith(makeNamed).}: int
    specialized* {.defaultWith(makeSpecialized).}: int
  Competing* {.serde.} = object
    ambiguous* {.defaultWith(makeAmbiguous).}: uint8
  Shared* {.serde.} = object
    positional* {.defaultWith(makePositional).}: int
    named* {.defaultWith(makeSharedNamed).}: int
  Wrapped* {.serde.} = object
    value* {.defaultWith(makeWrapped).}: int
  Unsupported* {.serde.} = object
    value* {.defaultWith(makeUnsupported).}: int
