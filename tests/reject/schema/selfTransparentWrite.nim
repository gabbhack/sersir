# id: selfTransparentWrite
# mode: check
# category: schema
# expect: sersir: conflicting node strategies on Id.n: transparent participant cannot also use with or via
import sersir, packed
type Id {.serialize(transparent).} = object
  n {.via(Id).}: int
var w = PackedWriter()
discard encode(w, Id(n: 1))
