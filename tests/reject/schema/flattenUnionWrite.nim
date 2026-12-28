# id: flattenUnionWrite
# mode: check
# category: schema
# expect: flatten cannot structurally traverse union Overlay via Row.part; write a manual whole-value projection
import sersir, packed
type
  Overlay {.union.} = object
    a, b: int
  Row {.serde.} = object
    part {.flatten.}: Overlay
var w: PackedWriter
discard encode(w, Row())
