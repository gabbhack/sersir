# id: aliasPolicyForeignFirst
# mode: check
# category: nimony
# expect: Data does not match constraint T
import sersir, packed
template foreignTag() {.pragma.}
type
  Data* = object
    id*: int
  Alias* {.foreignTag, serde.} = Data
var w: PackedWriter
discard encode(w, Alias(id: 1))
