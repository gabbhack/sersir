# id: pairNestedReadOnlyWithManualSerialize
# mode: check
# category: schema
# expect: sersir: paired schema Parent cannot structurally include read-only model Child at Parent.child
import sersir, packed
type
  Child {.deserialize.} = object
    id: int
  Parent {.serde.} = object
    child: Child
proc serialize*[S: Serializer](s: var S; c: Child) {.raises: SerdeFailure.} = serialize(s, c.id)
var w: PackedWriter
discard encode(w, Parent(child: Child(id: 1)))
