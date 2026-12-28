# id: a56OwnerPublicRef
# mode: check
# category: schema
# expect: sersir: private field PublicRef.secret on public boundary requires an explicit owner policy
import sersir, packed
type PublicRef* {.serde.} = ref object
  id*: int
  secret: int
var w: PackedWriter
discard encode(w, PublicRef(id: 1, secret: 2))
