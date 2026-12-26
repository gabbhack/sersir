# id: s23ViaCycleTwoHopWrite
# mode: check
# category: schema
# expect: sersir: cyclic via conversion on A
import sersir, packed
type
  A {.serde(via(B)).} = object
    n: int
  B {.serde(via(A)).} = object
    n: int
func toWire(x: A; w: typedesc[B]): B = B(n: x.n)
func toWire(x: B; w: typedesc[A]): A = A(n: x.n)
var w: PackedWriter
discard encode(w, A(n: 1))
