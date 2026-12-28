# id: a56OwnerPublicBox
# mode: check
# category: schema
# expect: sersir: private field PublicBox.secret on public boundary requires an explicit owner policy
import sersir, packed
type PublicBox*[T] {.serde.} = object
  item*: T
  secret: int
var w: PackedWriter
discard encode(w, PublicBox[int](item: 1, secret: 2))
