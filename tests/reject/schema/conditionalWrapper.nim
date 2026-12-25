# id: conditionalWrapper
# mode: check
# category: schema
# expect: transparent has no field keys
import sersir, packed
type Wrap {.serialize(transparent).} = object
  x {.skipSerializeIf(ignore).}: int
var w: PackedWriter
discard encode(w, Wrap())
