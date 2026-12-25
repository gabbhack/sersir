# id: wrongReturn
# mode: check
# category: schema
# expect: sersir: with codec deserialize must return declared target type on User.id
import sersir, packed
type BadCodec = object
proc deserialize(d: var PackedReader; t: typedesc[int]; c: typedesc[BadCodec]): string = "x"
type User {.deserialize.} = object
  id {.with(BadCodec).}: int
var r = reader(@[])
discard decode(r, User)
