# id: d2PublicWrite
# mode: check
# category: schema
# expect: sersir: private field Model.secret on public boundary requires an explicit owner policy
import sersir, packed
type Model* {.serde.} = object
  number*: int
  secret: int
var w: PackedWriter
discard encode(w, Model(number: 7, secret: 5))
