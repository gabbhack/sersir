# id: pairOneSidedHook
# mode: check
# category: schema
# expect: sersir: one-sided field hook is not allowed in paired schema Row.n
import sersir, packed
proc put[S: Serializer](v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v)
type Row {.serde.} = object
  n {.serializeWith(put).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
