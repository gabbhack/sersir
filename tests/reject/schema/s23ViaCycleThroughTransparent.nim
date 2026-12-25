# id: s23ViaCycleThroughTransparent
# mode: check
# category: schema
# expect: sersir: cyclic via conversion on A
import sersir, packed
type
  A {.serialize(via(B)).} = object
    n: int
  B {.serialize(transparent).} = object
    inner: A
func toWire(x: A; w: typedesc[B]): B = B(inner: x)
var w: PackedWriter
discard encode(w, A(n: 1))
