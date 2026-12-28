# id: s06CaseBranchCollision
# mode: check
# category: schema
# expect: sersir: duplicate read name: shared (first field: Item.a; conflicting field: Item.b) [s06CaseBranchCollision.nim(8, 12) vs s06CaseBranchCollision.nim(9, 13)]
import sersir, named
type Item {.serde.} = object
  case flag: bool
  of true: a {.aliases("shared").}: int
  of false: b {.renamed("shared").}: int
var r = script(@[], @[])
discard decode(r, Item)
