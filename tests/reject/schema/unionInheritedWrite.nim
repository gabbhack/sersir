# id: unionInheritedWrite
# mode: check
# category: schema
# expect: serialize cannot structurally traverse union BaseUnion via Child; write a manual whole-value projection
import sersir, named
type
  BaseUnion {.union.} = object of RootObj
    a, b: int
  Child {.serde.} = object of BaseUnion
    c: int
var w: KeyWriter
discard encode(w, Child(c: 1))
