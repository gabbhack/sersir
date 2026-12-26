# id: mixedViaWith
# mode: check
# category: schema
# expect: sersir: conflicting node strategies: with cannot be combined with via on X.n
import sersir, packed
type C = object
type X {.serialize.} = object
  n {.via(int), with(C).}: int
var w: PackedWriter
discard encode(w, X(n: 1))
