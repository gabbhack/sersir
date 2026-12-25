# id: s20OmitNoneUntaggedSoleKey
# mode: check
# category: schema
# expect: sersir: untagged branch needs a stable visible key on Item.kind
import sersir, named, std/opt
type Item {.serde.} = object
  case kind {.untagged.}: bool
  of true: age {.omitNone.}: Opt[int]
  of false: discard
var r = script(@[], @[])
discard decode(r, Item)
