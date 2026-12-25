# id: s04SecondTypeAfterSkipPrivate
# mode: check
# category: schema
# expect: sersir: unknown option Other on Model
import sersir, packed
type
  Other = object
    x: int
  Model {.serde(skipPrivate, Other).} = object
    id: int
var w: PackedWriter
discard encode(w, Model(id: 1))
