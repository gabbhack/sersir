# id: a56OwnerPublicRefBox
# mode: check
# category: schema
# expect: sersir: private field PublicRefBox.secret on public boundary requires an explicit owner policy
import sersir, packed
type PublicRefBox*[T] {.serde.} = ref object
  item*: T
  secret: int
var w: PackedWriter
discard encode(w, PublicRefBox[int](item: 1, secret: 2))
