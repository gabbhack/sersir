# id: s23ModelTransparentAndVia
# mode: check
# category: schema
# expect: sersir: conflicting node strategies: transparent cannot be combined with with or via on Row
import sersir, packed
type Row {.serde(transparent, via(int)).} = object
  n: int
var w: PackedWriter
discard encode(w, Row(n: 1))
