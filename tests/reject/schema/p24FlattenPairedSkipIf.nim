# id: p24FlattenPairedSkipIf
# mode: check
# category: schema
# expect: sersir: skipSerializeIf is not allowed in paired schema
import sersir, named
func isZero(x: int): bool = x == 0
type
  Child {.serde(flattenable).} = object
    n {.skipSerializeIf(isZero).}: int
  Parent {.serialize.} = object
    child {.flatten.}: Child
var w: KeyWriter
discard encode(w, Parent(child: Child(n: 1)))
