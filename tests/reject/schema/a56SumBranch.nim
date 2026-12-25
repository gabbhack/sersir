# id: a56SumBranch
# mode: check
# category: schema
# expect: sersir: private field PublicSum.secret on public boundary requires an explicit owner policy
import sersir, packed
type PublicSum* {.serde.} = object
  case
  of A: secret: int
  of B: ok*: int
var w: PackedWriter
discard encode(w, PublicSum.B(ok: 1))
