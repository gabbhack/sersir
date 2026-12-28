# id: r2FlattenCrossChildAliasPaired
# mode: check
# category: schema
# expect: sersir: duplicate read name: legacy
import sersir, named
type
  Left {.serde(flattenable).} = object
    a {.aliases("legacy").}: int
  Right {.serde(flattenable).} = object
    b {.aliases("legacy").}: int
  Envelope {.serde.} = object
    left {.flatten.}: Left
    right {.flatten.}: Right
var w: KeyWriter
discard encode(w, Envelope(left: Left(a: 1), right: Right(b: 2)))
