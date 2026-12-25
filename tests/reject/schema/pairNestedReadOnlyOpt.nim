# id: pairNestedReadOnlyOpt
# mode: check
# category: schema
# expect: sersir: paired schema Parent cannot structurally include read-only model Child at Parent.maybe
import sersir, packed, std/opt
type
  Child {.deserialize.} = object
    id: int
  Parent {.serde.} = object
    maybe: Opt[Child]
var r = reader([0'u8])
discard decode(r, Parent)
