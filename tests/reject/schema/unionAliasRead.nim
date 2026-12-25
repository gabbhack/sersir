# id: unionAliasRead
# mode: check
# category: schema
# expect: deserialize cannot structurally traverse union Overlay; write a manual whole-value projection
import sersir, named
type
  Overlay {.union, serde.} = object
    a, b: int
  Alias = Overlay
var d = script(@[], @[])
discard decode(d, Alias)
