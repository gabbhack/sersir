# id: unionRefObjectWrite
# mode: check
# category: schema
# expect: serialize cannot structurally traverse union RefOverlay; write a manual whole-value projection
import sersir, named
type
  RefOverlay {.union, serde.} = ref object
    a, b: int
var w: KeyWriter
discard encode(w, RefOverlay(a: 2))
