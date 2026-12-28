# id: s06FlattenCollision
# mode: check
# category: schema
# expect: sersir: duplicate read name: zip (first field: Row.code; conflicting field: Row.addrPart.postalCode) [s06FlattenCollision.nim(10, 5) vs s06FlattenCollision.nim(8, 5)]
import sersir, named
type
  Part {.flattenable.} = object
    postalCode {.aliases("zip").}: int
  Row {.serde.} = object
    code {.renamed("zip").}: int
    addrPart {.flatten.}: Part
var r = script(@[], @[])
discard decode(r, Row)
