# id: s23RemovedDeserializeWith
# mode: check
# category: nimony
# expect: expected pragma
import sersir, packed
proc get[D: Deserializer](d: var D): int = 0
type Row {.deserialize.} = object
  n {.deserializeWith(get).}: int
var r = reader([])
discard decode(r, Row)
