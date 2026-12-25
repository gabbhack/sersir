# id: transparentRefAlias
# mode: check
# category: nimony
# expect: Type mismatch
import sersir, packed
type
  Payload {.serde.} = object
    x: int
  Link {.serde(transparent).} = ref Payload
var w: PackedWriter
discard encode(w, Link(x: 1))
