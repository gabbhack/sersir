# id: s06SkippedCollision
# mode: check
# category: schema
# expect: sersir: duplicate read name: legacy (first field: Row.hidden; conflicting field: Row.active) [s06SkippedCollision.nim(7, 3) vs s06SkippedCollision.nim(8, 3)]
import sersir, named
type Row {.serde.} = object
  hidden {.skipped, aliases("legacy").}: int
  active {.renamed("legacy").}: int
var r = script(@[], @[])
discard decode(r, Row)
