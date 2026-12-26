# id: unionGenericWrite
# mode: check
# category: schema
# expect: serialize cannot structurally traverse union GenUnion; write a manual whole-value projection
import sersir, named
type
  GenUnion[T] {.union, serde.} = object
    a, b: T
var w: KeyWriter
discard encode(w, GenUnion[int](a: 2))
