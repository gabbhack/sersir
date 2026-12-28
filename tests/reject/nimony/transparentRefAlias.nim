# id: transparentRefAlias
# mode: check
# category: nimony
# expect: ref Payload not nil does not match constraint T
import sersir, packed
type
  Payload {.serde.} = object
    x: int
  Link {.serde(transparent).} = ref Payload
var w: PackedWriter
discard encode(w, Link(x: 1))
