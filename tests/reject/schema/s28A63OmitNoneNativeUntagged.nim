# id: s28A63OmitNoneNativeUntagged
# mode: check
# category: schema
# expect: sersir: untagged branch needs a stable visible key
import sersir, named, std/opt
type Item {.serde(untagged).} = object
  case
  of Present: age {.omitNone.}: Opt[int]
  of Empty: discard
var r = script(@[], @[])
discard decode(r, Item)
