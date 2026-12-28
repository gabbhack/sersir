# id: unionRead
# mode: check
# category: schema
# expect: (7, 13) Error: sersir: deserialize cannot structurally traverse union Overlay; write a manual whole-value projection
import sersir, named
type
  Overlay {.union, serde.} = object
    a, b: int
var d = script(@[], @[])
discard decode(d, Overlay)
