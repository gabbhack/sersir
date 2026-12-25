# id: d2IncludedWithSkipped
# mode: check
# category: schema
# expect: sersir: included cannot be combined with skipPrivate or skip annotations on Model.secret
import sersir, packed
type Model* {.serde.} = object
  number*: int
  secret {.included, skipped.}: int
var w: PackedWriter
discard encode(w, Model(number: 1, secret: 2))
