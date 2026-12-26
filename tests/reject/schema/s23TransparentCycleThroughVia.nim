# id: s23TransparentCycleThroughVia
# mode: check
# category: schema
# expect: sersir: cyclic via conversion on Wrap
import sersir, packed
type
  Wrap {.serialize(transparent).} = object
    inner: A
  A {.serialize(via(Wrap)).} = object
    n: int
func toWire(x: A; w: typedesc[Wrap]): Wrap = Wrap(inner: x)
var w: PackedWriter
discard encode(w, Wrap(inner: A(n: 1)))
