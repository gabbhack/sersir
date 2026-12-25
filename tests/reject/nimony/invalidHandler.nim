# id: invalidHandler
# mode: check
# category: nimony
# expect: writeId(ssObj.id, ssWriter)
import sersir, packed
proc writeId(s: string) = discard
type User {.serialize.} = object
  id {.serializeWith(writeId).}: int
var w: PackedWriter
discard encode(w, User(id: 1))
