# id: s04IncludedWithSkipPrivateSer
# mode: check
# category: schema
# expect: sersir: included cannot be combined with skipPrivate or skip annotations on Model.secret
import sersir, named
type Model* {.serialize(skipPrivateSerializing).} = object
  number*: int
  secret {.included.}: int
var w: KeyWriter
discard encode(w, Model(number: 1, secret: 2))
