## Explicit ISO-text codec for foreign DateTime (A73).
import sersir, s23time

var isoWrites* {.threadvar.}: int
var isoReads* {.threadvar.}: int

type IsoText* = object

proc serialize*[S: Serializer](s: var S; x: DateTime; c: typedesc[IsoText]) {.raises: SerdeFailure.} =
  inc isoWrites
  serialize(s, x.iso)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[DateTime]; c: typedesc[IsoText]): DateTime {.
    raises: SerdeFailure.} =
  inc isoReads
  let text = deserialize(d, string)
  result = DateTime(unix: int64(text.len), iso: text)
