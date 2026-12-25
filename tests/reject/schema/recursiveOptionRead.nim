# id: recursiveOptionRead
# mode: check
# category: schema
# expect: sersir: cyclic via conversion on Id
import sersir, packed, std/opt
type Id {.deserialize(via(Opt[Opt[Id]])).} = object
  n: int
func fromWire(x: Opt[Opt[Id]]; t: typedesc[Id]): Id = Id(n: 1)
var d = reader([1'u8])
discard decode(d, Id)
