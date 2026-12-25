# id: d2IncludedOnExported
# mode: check
# category: schema
# expect: sersir: included applies only to private fields on Model.number
import sersir, packed
type Model* {.serde.} = object
  number* {.included.}: int
var w: PackedWriter
discard encode(w, Model(number: 1))
