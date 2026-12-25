# id: s04IncludedWithSkipDeserializing
# mode: check
# category: schema
# expect: sersir: included cannot be combined with skipPrivate or skip annotations on Model.secret
import sersir, named
type Model* {.deserialize.} = object
  number*: int
  secret {.included, skipDeserializing.}: int
var r = script(@["number"], @[1])
discard decode(r, Model)
