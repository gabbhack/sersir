## Standalone reproducer: inspect the two type and field pragmas before and
## after specialization. No library imports. Run with nimony check, c or n.
template first() {.pragma.}
template second(arg: typed) {.pragma.}
proc handler(x: int): int = x
template show(t: typedesc) {.plugin: "nifcheck".}
type
  Box[T] {.first, second(handler).} = object
    value {.first, second(handler).}: T
show(Box)
show(Box[int])
