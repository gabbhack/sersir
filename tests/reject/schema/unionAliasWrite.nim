# id: unionAliasWrite
# mode: check
# category: schema
# expect: serialize cannot structurally traverse union Overlay; write a manual whole-value projection
import sersir, named
type
  Overlay {.union, serde.} = object
    a, b: int
  Alias = Overlay
var w: KeyWriter
var x: Alias = Overlay(a: 2)
discard encode(w, x)
