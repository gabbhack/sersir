# id: pairCodecWrongWriteSig
# mode: check
# category: nimony
# expect: serialize(BadCodec
import sersir, packed
type
  BadCodec = object
  Row {.serde.} = object
    n {.deserWith(BadCodec).}: int
proc serialize*(c: typedesc[BadCodec]; v: string; s: var PackedWriter) = discard
proc deserialize*[D: Deserializer](c: typedesc[BadCodec]; d: var D): int {.raises: SerdeFailure.} = deserialize(d, int)
var w: PackedWriter
discard encode(w, Row(n: 1))
