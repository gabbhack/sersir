# id: s23RemovedModelInto
# mode: check
# category: schema
# expect: sersir: unknown option into on Row
import sersir, packed
func f(x: int): int = x
type Row {.serialize(into(f)).} = object
  n: int
var w: PackedWriter
discard encode(w, Row(n: 1))
