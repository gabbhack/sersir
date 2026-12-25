# id: recursiveOptionWrite
# mode: check
# category: schema
# expect: sersir: cyclic via conversion on Id
import sersir, packed, std/opt
type Id {.serialize(via(Opt[Id])).} = object
  n: int
func toWire(x: Id; w: typedesc[Opt[Id]]): Opt[Id] = some(x)
var w: PackedWriter
discard encode(w, Id(n: 1))
