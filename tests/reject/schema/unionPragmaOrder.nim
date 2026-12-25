# id: unionPragmaOrder
# mode: check
# category: schema
# expect: deserialize cannot structurally traverse union Overlay; write a manual whole-value projection
import sersir, named
type
  Overlay {.serde, union.} = object
    a, b: int
var d = script(@[], @[])
discard decode(d, Overlay)
