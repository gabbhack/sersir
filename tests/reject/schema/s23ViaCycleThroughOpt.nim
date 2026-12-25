# id: s23ViaCycleThroughOpt
# mode: check
# category: schema
# expect: sersir: cyclic via conversion on A
import sersir, packed, std/opt
type
  A {.deserialize(via(Opt[B])).} = object
    n: int
  B {.deserialize(via(A)).} = object
    n: int
func fromWire(x: Opt[B]; t: typedesc[A]): A = A(n: 1)
func fromWire(x: A; t: typedesc[B]): B = B(n: x.n)
var r = reader([1'u8])
discard decode(r, A)
