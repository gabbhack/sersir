# id: a56CaseBranch
# mode: check
# category: schema
# expect: sersir: private field PublicCase.branchSecret on public boundary requires an explicit owner policy
import sersir, packed
type PublicCase* {.serde.} = object
  case flag*: bool
  of true: branchSecret: int
  else: discard
var w: PackedWriter
discard encode(w, PublicCase(flag: false))
