# id: pairNestedReadOnlySeq
# mode: check
# category: schema
# expect: sersir: paired schema Parent cannot structurally include read-only model Child at Parent.items
import sersir, packed
type
  Child {.deserialize.} = object
    id: int
  Parent {.serde.} = object
    items: seq[Child]
var r = reader([0'u8])
discard decode(r, Parent)
