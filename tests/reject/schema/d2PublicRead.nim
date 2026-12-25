# id: d2PublicRead
# mode: check
# category: schema
# expect: sersir: private field Model.secret on public boundary requires an explicit owner policy
import sersir, packed
type Model* {.serde.} = object
  number*: int
  secret: int
var r = reader(@[7'u8, 5])
discard decode(r, Model)
