# id: selfTransparentWrite
# mode: check
# category: schema
# expect: sersir: model conversion cannot use itself
import sersir, packed
type Id {.serialize(transparent).} = object
  n {.tryInto(wrap).}: int
func wrap(n: int): Id = Id(n: n)
var w = PackedWriter()
discard encode(w, Id(n: 1))
