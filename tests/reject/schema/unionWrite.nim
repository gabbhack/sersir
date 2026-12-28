# id: unionWrite
# mode: check
# category: schema
# expect: (7, 13) Error: sersir: serialize cannot structurally traverse union Overlay; write a manual whole-value projection
import sersir, named
type
  Overlay {.union, serde.} = object
    a, b: int
var w: KeyWriter
discard encode(w, Overlay(a: 2))
