# id: unionGenericRead
# mode: check
# category: schema
# expect: deserialize cannot structurally traverse union GenUnion; write a manual whole-value projection
import sersir, named
type
  GenUnion[T] {.union, serde.} = object
    a, b: T
var d = script(@[], @[])
discard decode(d, GenUnion[int])
