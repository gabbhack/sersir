# id: s04IncludedWithSkipPrivateDeser
# mode: check
# category: schema
# expect: sersir: included cannot be combined with skipPrivate or skip annotations on Model.secret
import sersir, named
type Model* {.deserialize(skipPrivateDeserializing).} = object
  number*: int
  secret {.included.}: int
var r = script(@["number"], @[1])
discard decode(r, Model)
