# id: foreignGenericReader
# mode: check
# category: schema
# expect: sersir: unsupported deserWith expression on Parametric.n
import sersir, packed
from handlers import GenericOffset
type Parametric[C] {.serde.} = object
  n {.deserWith(C).}: int
proc deserialize[C; D: Deserializer](c: typedesc[C]; d: var D): int {.raises: SerdeFailure.} = deserialize(d, int) - 77
var r = reader([82'u8])
discard decode(r, Parametric[GenericOffset[int]])
