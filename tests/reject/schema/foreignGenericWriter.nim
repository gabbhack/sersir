# id: foreignGenericWriter
# mode: check
# category: schema
# expect: sersir: unsupported deserWith expression on Parametric.n
import sersir, packed
from handlers import GenericOffset
type Parametric[C] {.serde.} = object
  n {.deserWith(C).}: int
proc serialize[C; S: Serializer](c: typedesc[C]; v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v + 77)
var w: PackedWriter
discard encode(w, Parametric[GenericOffset[int]](n: 5))
