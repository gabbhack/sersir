# id: s23RemovedInto
# mode: check
# category: nimony
# expect: expected pragma
import sersir, packed
func f(x: int): int = x
type Row {.serialize.} = object
  n {.into(f).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
