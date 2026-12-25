# id: d2IncludedWithSkipPrivate
# mode: check
# category: schema
# expect: sersir: included cannot be combined with skipPrivate or skip annotations on Model.secret
import sersir, packed
type Model* {.serde(skipPrivate).} = object
  number*: int
  secret {.included.}: int
var w: PackedWriter
discard encode(w, Model(number: 1, secret: 2))
