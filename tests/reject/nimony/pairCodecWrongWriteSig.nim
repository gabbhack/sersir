# id: pairCodecWrongWriteSig
# mode: check
# category: nimony
# expect: serialize(ssWriter, ssObj.n, BadCodec)
import sersir, packed
type
  BadCodec = object
  Row {.serde.} = object
    n {.with(BadCodec).}: int
proc serialize*(s: var PackedWriter; v: string; c: typedesc[BadCodec]) = discard
proc deserialize*[D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[BadCodec]): int {.raises: SerdeFailure.} =
  deserialize(d, int)
var w: PackedWriter
discard encode(w, Row(n: 1))
