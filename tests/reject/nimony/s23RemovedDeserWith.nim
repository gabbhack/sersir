# id: s23RemovedDeserWith
# mode: check
# category: nimony
# expect: expected pragma
import sersir, packed
type C = object
type Row {.serde.} = object
  n {.deserWith(C).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
