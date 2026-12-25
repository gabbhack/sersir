# id: s04DupSerialize
# mode: check
# category: schema
# expect: sersir: duplicate owner marker serialize on Model
import sersir, packed
type Model {.serialize(serialize).} = object
  id: int
var w: PackedWriter
discard encode(w, Model(id: 1))
