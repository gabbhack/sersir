# id: missingWriter
# mode: check
# category: nimony
# expect: serialize(ssWriter, ssObj.token)
import sersir, packed
type
  Token = object
  User {.serde.} = object
    token: Token
var w: PackedWriter
discard encode(w, User(token: Token()))
