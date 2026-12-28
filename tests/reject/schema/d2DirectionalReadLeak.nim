# id: d2DirectionalReadLeak
# mode: check
# category: schema
# expect: sersir: private field Model.secret on public boundary requires an explicit owner policy
import sersir, named
type Model* {.deserialize.} = object
  number*: int
  secret: int
var r = script(@["number", "secret"], @[7, 5])
discard decode(r, Model)
