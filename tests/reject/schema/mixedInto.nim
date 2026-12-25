# id: mixedInto
# mode: check
# category: schema
# expect: sersir: write conversion conflicts
import sersir, packed
type X {.serialize.} = object
  n {.tryInto(first), serializeWith(second).}: int
var w: PackedWriter
discard encode(w, X(n: 1))
