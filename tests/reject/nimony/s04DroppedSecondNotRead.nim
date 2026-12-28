# id: s04DroppedSecondNotRead
# mode: check
# category: nimony
# expect: Model does not match constraint T
import sersir, packed
type Model {.serialize, deserialize.} = object
  id*: int
var r = reader(@[1'u8])
discard decode(r, Model)
