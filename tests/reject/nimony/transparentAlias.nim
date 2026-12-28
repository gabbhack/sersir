# id: transparentAlias
# mode: check
# category: nimony
# expect: Payload does not match constraint T
import sersir, packed
type
  Payload = object
    x: int
  Link {.serde(transparent).} = Payload
var w: PackedWriter
discard encode(w, Link(x: 1))
