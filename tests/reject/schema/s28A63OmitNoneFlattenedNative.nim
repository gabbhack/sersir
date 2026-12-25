# id: s28A63OmitNoneFlattenedNative
# mode: check
# category: schema
# expect: sersir: untagged branch needs a stable visible key
import sersir, named, std/opt
type
  OnlyOmit {.serde(flattenable).} = object
    age {.omitNone.}: Opt[int]
  Item {.serde(untagged).} = object
    case
    of Present: data {.flatten.}: OnlyOmit
    of Empty: discard
var r = script(@[], @[])
discard decode(r, Item)
