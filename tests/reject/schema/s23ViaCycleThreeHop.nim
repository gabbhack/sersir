# id: s23ViaCycleThreeHop
# mode: check
# category: schema
# expect: sersir: cyclic via conversion on A
import sersir, packed
type
  A {.serialize(via(B)).} = object
    n: int
  B {.serialize(via(C)).} = object
    n: int
  C {.serialize(via(A)).} = object
    n: int
func toWire(x: A; w: typedesc[B]): B = B(n: x.n)
func toWire(x: B; w: typedesc[C]): C = C(n: x.n)
func toWire(x: C; w: typedesc[A]): A = A(n: x.n)
var w: PackedWriter
discard encode(w, A(n: 1))
