# No Sersir. Both flags are runtime values. Count total constructors in .s.nif.
import std/assertions

func default(t: typedesc[int8]): int8 = 42

type Pair = object
  case a: bool
  of true: x: int8
  else: discard
  case b: bool
  of true: y: int8
  else: discard

proc make(a, b: bool): Pair = Pair(a: a, b: b)

let p = make(true, true)
assert p.x == 42 and p.y == 42
