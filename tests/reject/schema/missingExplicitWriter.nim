# id: missingExplicitWriter
# mode: check
# category: schema
# expect: cannot resolve deserWith serialize on Unimplemented.n
import sersir, packed
from settings import Unimplemented
proc serialize[C; S: Serializer](c: typedesc[C]; v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v)
var w: PackedWriter
discard encode(w, Unimplemented(n: 2))
