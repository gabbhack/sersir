# id: unionInheritedRead
# mode: check
# category: schema
# expect: deserialize cannot structurally traverse union BaseUnion via Child; write a manual whole-value projection
import sersir, named
type
  BaseUnion {.union.} = object of RootObj
    a, b: int
  Child {.serde.} = object of BaseUnion
    c: int
var d = script(@[], @[])
discard decode(d, Child)
