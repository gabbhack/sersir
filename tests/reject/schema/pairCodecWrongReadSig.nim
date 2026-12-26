# id: pairCodecWrongReadSig
# mode: check
# category: schema
# expect: sersir: with codec deserialize must return declared target type on Row.n
import sersir, packed
type
  BadCodec = object
  Row {.serde.} = object
    n {.with(BadCodec).}: int
proc serialize*[S: Serializer](s: var S; v: int; c: typedesc[BadCodec]) {.raises: SerdeFailure.} = serialize(s, v)
proc deserialize*(d: var PackedReader; t: typedesc[int]; c: typedesc[BadCodec]): string = "x"
var r = reader([1'u8])
discard decode(r, Row)
