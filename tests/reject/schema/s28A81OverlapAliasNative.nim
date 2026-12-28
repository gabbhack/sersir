# id: s28A81OverlapAliasNative
# mode: check
# category: schema
# expect: sersir: duplicate read name: shared
import sersir, named
type Bad {.serde(untagged).} = object
  case
  of A: a {.aliases("shared").}: int
  of B: b {.aliases("shared").}: int
var r = script(@[], @[])
discard decode(r, Bad)
