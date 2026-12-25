# id: s28A81OverlapAliasExplicit
# mode: check
# category: schema
# expect: sersir: duplicate read name: shared
import sersir, named
type Bad {.serde.} = object
  case kind {.untagged.}: bool
  of true: a {.aliases("shared").}: int
  of false: b {.aliases("shared").}: int
var r = script(@[], @[])
discard decode(r, Bad)
