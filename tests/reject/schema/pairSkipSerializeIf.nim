# id: pairSkipSerializeIf
# mode: check
# category: schema
# expect: sersir: skipSerializeIf is not allowed in paired schema Row.n; use {.serialize.} for a write-only model
import sersir, named
func isZero(x: int): bool = x == 0
type Row {.serde.} = object
  n {.skipSerializeIf(isZero).}: int
var w: KeyWriter
discard encode(w, Row(n: 0))
