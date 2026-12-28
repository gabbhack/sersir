# id: s23ViaCycleTwoHopRead
# mode: check
# category: schema
# expect: sersir: cyclic via conversion on A
import sersir, packed
type
  A {.serde(via(B)).} = object
    n: int
  B {.serde(via(A)).} = object
    n: int
func fromWire(x: B; t: typedesc[A]): A = A(n: x.n)
func fromWire(x: A; t: typedesc[B]): B = B(n: x.n)
var r = reader([1'u8])
discard decode(r, A)
