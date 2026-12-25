# id: unionRefObjectRead
# mode: check
# category: schema
# expect: deserialize cannot structurally traverse union RefOverlay; write a manual whole-value projection
import sersir, named
type
  RefOverlay {.union, serde.} = ref object
    a, b: int
var d = script(@[], @[])
discard decode(d, RefOverlay)
