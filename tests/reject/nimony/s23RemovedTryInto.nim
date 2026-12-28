# id: s23RemovedTryInto
# mode: check
# category: nimony
# expect: expected pragma
import sersir, packed
proc f(x: int): int {.raises: SerdeFailure.} = x
type Row {.serialize.} = object
  n {.tryInto(f).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
