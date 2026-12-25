# id: foreignWitness
# mode: check
# category: schema
# expect: sersir: unsupported deserWith expression on Parametric.n
import sersir, packed
from handlers import Parametric
type Offset = object
proc serialize[S: Serializer](c: typedesc[Offset]; v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v + 99)
var w: PackedWriter
discard encode(w, Parametric[Offset](n: 5))
