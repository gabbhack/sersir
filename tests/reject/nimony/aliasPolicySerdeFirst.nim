# id: aliasPolicySerdeFirst
# mode: check
# category: nimony
# expect: Data does not match constraint T
import sersir, packed
template foreignTag() {.pragma.}
type
  Data* = object
    id*: int
  Alias* {.serde, foreignTag.} = Data
var w: PackedWriter
discard encode(w, Alias(id: 1))
