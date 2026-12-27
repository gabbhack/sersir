# id: r2FlattenCrossChildAliasReadOnly
# mode: check
# category: schema
# expect: sersir: duplicate read name: legacy
import sersir, named
type
  Left {.serde(flattenable).} = object
    a {.aliases("legacy").}: int
  Right {.serde(flattenable).} = object
    b {.aliases("legacy").}: int
  Envelope {.deserialize.} = object
    left {.flatten.}: Left
    right {.flatten.}: Right
var r = script(@["a", "b"], @[1, 2])
discard decode(r, Envelope)
