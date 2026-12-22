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

type
  Ranked* {.serde.} = object
    zero* {.defaultValue: none[int]().}: Opt[int]
    one* {.defaultValue: len(x = [2, 3]).}: int
    option* {.defaultValue: some(v = 1).}: Opt[int]
    independent* {.defaultValue: 1 + 2.}: int
    expanded* {.defaultValue: 1 * 2.}: int
    constrained* {.defaultValue: 6 div 3.}: int
    optional* {.defaultValue: max(1, 2).}: int
    three* {.defaultValue: clamp(b = 3, x = 2, a = 1).}: int
    four* {.defaultValue: max(1, 2, 3, 4).}: int
    # Dropping labels lets the unrelated min(a, b) win the probe.
    named* {.defaultValue: min(x = 1, y = 2).}: int
    specialized* {.defaultValue: min[int](1, 2).}: int
  Competing* {.serde.} = object
    # Both overloads convert the untyped literal. A client sees 3 instead
    # of 84 if it lets its own scope break the tie.
    ambiguous* {.defaultValue: 5'u8 - 2.}: uint8
  Shared* {.serde.} = object
    positional* {.defaultValue: get(opt.some(1), 2).}: int
    named* {.defaultValue: get(default = 2, o = opt.some(1)).}: int
  Wrapped* {.serde.} = object
    value* {.defaultValue: int(5'u8 - 2).}: int
  Unsupported* {.serde.} = object
    value* {.defaultValue: int(len(s = "abc")).}: int
