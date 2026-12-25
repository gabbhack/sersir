# id: twoReaders
# mode: check
# category: schema
# expect: sersir: conflicting read names
import sersir, packed
type User {.deserialize.} = object
  name {.renameDeserialize("old"), renamed("new").}: string
var input = reader(@[])
discard decode(input, User)
