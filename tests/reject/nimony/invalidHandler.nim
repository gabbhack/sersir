# id: invalidHandler
# mode: check
# category: nimony
# expect: expected: string but got: PackedWriter
import sersir, packed
type BadCodec = object
proc serialize(s: string) = discard
type User {.serialize.} = object
  id {.with(BadCodec).}: int
var w: PackedWriter
discard encode(w, User(id: 1))
