# id: pairTransparentZeroFields
# mode: check
# category: schema
# expect: sersir: transparent in paired schema Wrap requires one shared participating field for both directions
import sersir, packed
type Wrap {.serde(transparent).} = object
  a {.skipped.}: int
var w: PackedWriter
discard encode(w, Wrap(a: 1))
