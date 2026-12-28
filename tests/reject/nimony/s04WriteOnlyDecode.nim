# id: s04WriteOnlyDecode
# mode: check
# category: nimony
# expect: Model does not match constraint T
import sersir, packed
type Model {.serialize(renameAll(SnakeCase), skipPrivate).} = object
  userId*: int
  secret: int
var r = reader(@[1'u8])
discard decode(r, Model)
