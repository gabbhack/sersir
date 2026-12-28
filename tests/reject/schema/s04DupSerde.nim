# id: s04DupSerde
# mode: check
# category: schema
# expect: sersir: duplicate owner marker serde on Model
import sersir, packed
type Model {.serde(serde).} = object
  id: int
var w: PackedWriter
discard encode(w, Model(id: 1))
