# id: s23ModelWithAndVia
# mode: check
# category: schema
# expect: sersir: conflicting node strategies: with cannot be combined with via on Row
import sersir, packed
type C = object
type Row {.serde(with(C), via(int)).} = object
  n: int
var w: PackedWriter
discard encode(w, Row(n: 1))
