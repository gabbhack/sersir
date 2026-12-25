# id: writeCollision
# mode: check
# category: schema
# expect: sersir: duplicate write name
import sersir, packed
type User {.serialize.} = object
  name {.renameSerialize("nick").}: string
  nick: string
var w: PackedWriter
discard encode(w, User())
