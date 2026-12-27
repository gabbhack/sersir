# id: r2FlattenIntraChildAliasWriteOnly
# mode: check
# category: schema
# expect: sersir: duplicate read name: legacy
import sersir, named
type
  BadChild {.serde(flattenable).} = object
    a {.aliases("legacy").}: int
    b {.aliases("legacy").}: int
  Envelope {.serialize.} = object
    child {.flatten.}: BadChild
var w: KeyWriter
discard encode(w, Envelope(child: BadChild(a: 1, b: 2)))
