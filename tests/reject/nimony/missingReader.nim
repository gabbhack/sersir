# id: missingReader
# mode: check
# category: nimony
# expect: deserialize(ssReader, Token)
import sersir, packed
type
  Token = object
  User {.serde.} = object
    token: Token
var r = reader(@[])
discard decode(r, User)
