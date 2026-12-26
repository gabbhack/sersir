# id: d2DirectionalWriteLeak
# mode: check
# category: schema
# expect: sersir: private field Model.secret on public boundary requires an explicit owner policy
import sersir, named
type Model* {.serialize.} = object
  number*: int
  secret: int
var w: KeyWriter
discard encode(w, Model(number: 7, secret: 5))
