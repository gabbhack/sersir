# id: pairNestedReadOnlyDirect
# mode: check
# category: schema
# expect: sersir: paired schema Parent cannot structurally include read-only model Child at Parent.child
import sersir, packed
type
  Child {.deserialize.} = object
    id: int
  Parent {.serde.} = object
    child: Child
var r = reader([1'u8])
discard decode(r, Parent)
