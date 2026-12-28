## Explicit Unix-seconds codec for foreign DateTime (A73).
import sersir, s23time

var unixWrites* {.threadvar.}: int
var unixReads* {.threadvar.}: int

type UnixSeconds* = object

proc serialize*[S: Serializer](s: var S; x: DateTime; c: typedesc[UnixSeconds]) {.raises: SerdeFailure.} =
  inc unixWrites
  serialize(s, x.unix)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[DateTime]; c: typedesc[UnixSeconds]): DateTime {.
    raises: SerdeFailure.} =
  inc unixReads
  let sec = deserialize(d, int64)
  result = DateTime(unix: sec, iso: "u:" & $sec)
