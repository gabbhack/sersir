# id: foreignReader
# mode: check
# category: schema
# expect: sersir: unsupported deserWith expression on Parametric.n
import sersir, packed
from handlers import Parametric
type Offset = object
proc deserialize[D: Deserializer](c: typedesc[Offset]; d: var D): int {.raises: SerdeFailure.} = deserialize(d, int) - 99
var r = reader([6'u8])
discard decode(r, Parametric[Offset])
