# id: s23ModelTransparentAndWith
# mode: check
# category: schema
# expect: sersir: conflicting node strategies: transparent cannot be combined with with or via on Row
import sersir, packed
type C = object
type Row {.serde(transparent, with(C)).} = object
  n: int
var w: PackedWriter
discard encode(w, Row(n: 1))
