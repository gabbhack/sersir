# id: s28A81TwoEmptyNative
# mode: check
# category: schema
# expect: sersir: untagged has multiple empty branches
import sersir, named
type Bad {.serde(untagged).} = object
  case
  of A: discard
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
