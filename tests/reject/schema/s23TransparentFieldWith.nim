# id: s23TransparentFieldWith
# mode: check
# category: schema
# expect: sersir: conflicting node strategies on Wrap.n: transparent participant cannot also use with or via
import sersir, packed
type
  C = object
  Wrap {.serde(transparent).} = object
    n {.with(C).}: int
var w: PackedWriter
discard encode(w, Wrap(n: 1))
