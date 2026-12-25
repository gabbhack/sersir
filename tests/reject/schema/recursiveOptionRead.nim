# id: recursiveOptionRead
# mode: check
# category: schema
# expect: sersir: model conversion cannot use itself
import sersir, packed, std/opt
type Id {.deserialize(transparent).} = object
  n {.fromWire(Opt[Opt[Id]], unwrap).}: int
template selfConversion(wire: typedesc[Opt[Id]]; model: typedesc[Id]; recurse: untyped): bool = false
func unwrap(x: Opt[Opt[Id]]): int = 1
var d = reader([1'u8])
discard decode(d, Id)
