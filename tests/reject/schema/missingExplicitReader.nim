# id: missingExplicitReader
# mode: check
# category: schema
# expect: cannot resolve deserWith deserialize on Unimplemented.n
import sersir, packed
from settings import Unimplemented
proc deserialize[C; D: Deserializer](c: typedesc[C]; d: var D): int {.raises: SerdeFailure.} = deserialize(d, int)
var r = reader(@[])
discard decode(r, Unimplemented)
