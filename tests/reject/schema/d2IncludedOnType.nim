# id: d2IncludedOnType
# mode: check
# category: schema
# expect: sersir: misplaced pragma included on Model
import sersir, packed
type Model* {.serde(included).} = object
  number*: int
var w: PackedWriter
discard encode(w, Model(number: 1))
