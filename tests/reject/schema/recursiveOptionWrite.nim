# id: recursiveOptionWrite
# mode: check
# category: schema
# expect: sersir: model conversion cannot use itself
import sersir, packed, std/opt
type Id {.serialize(into(project)).} = object
  n: int
func project(x: Id): Opt[Id] = some(x)
var w: PackedWriter
discard encode(w, Id(n: 1))
