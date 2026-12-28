# id: flattenUnionAlias
# mode: check
# category: schema
# expect: flatten cannot structurally traverse union Overlay via Row.part; write a manual whole-value projection
import sersir, packed
type
  Overlay {.union.} = object
    a, b: int
  Alias = Overlay
  Row {.serde.} = object
    part {.flatten.}: Alias
var d = reader([])
discard decode(d, Row)
