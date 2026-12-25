# id: pairCodecWrongReadSig
# mode: check
# category: nimony
# expect: deserialize(BadCodec
import sersir, packed
type
  BadCodec = object
  Row {.serde.} = object
    n {.deserWith(BadCodec).}: int
proc serialize*[S: Serializer](c: typedesc[BadCodec]; v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v)
proc deserialize*(c: typedesc[BadCodec]; d: var PackedReader): string = "x"
var r = reader([1'u8])
discard decode(r, Row)
