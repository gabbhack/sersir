# id: s21A82CyclicFlatten
# mode: check
# category: nimony
# expect: illegal recursion in type
# allow: sersir: flatten requires a value record on A.b
import sersir, named
type
  A {.serde(flattenable).} = object
    b {.flatten.}: B
  B {.serde(flattenable).} = object
    a {.flatten.}: A
var r = script(@[], @[])
discard decode(r, A)
