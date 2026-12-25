# id: s04IncludedWithSkipSerializing
# mode: check
# category: schema
# expect: sersir: included cannot be combined with skipPrivate or skip annotations on Model.secret
import sersir, named
type Model* {.serialize.} = object
  number*: int
  secret {.included, skipSerializing.}: int
var w: KeyWriter
discard encode(w, Model(number: 1, secret: 2))
