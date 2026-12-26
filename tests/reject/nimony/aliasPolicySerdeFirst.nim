# id: aliasPolicySerdeFirst
# mode: check
# category: nimony
# expect: Type mismatch
import sersir, packed
template foreignTag() {.pragma.}
type
  Data* = object
    id*: int
  Alias* {.serde, foreignTag.} = Data
var w: PackedWriter
discard encode(w, Alias(id: 1))
