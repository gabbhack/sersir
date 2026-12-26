# id: s23RemovedSerializeWith
# mode: check
# category: nimony
# expect: expected pragma
import sersir, packed
proc put[S: Serializer](v: int; s: var S) = discard
type Row {.serialize.} = object
  n {.serializeWith(put).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
