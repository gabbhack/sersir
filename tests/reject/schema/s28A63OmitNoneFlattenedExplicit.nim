# id: s28A63OmitNoneFlattenedExplicit
# mode: check
# category: schema
# expect: sersir: untagged branch needs a stable visible key
import sersir, named, std/opt
type
  OnlyOmit {.serde(flattenable).} = object
    age {.omitNone.}: Opt[int]
  Item {.serde.} = object
    case kind {.untagged.}: bool
    of true: data {.flatten.}: OnlyOmit
    of false: discard
var r = script(@[], @[])
discard decode(r, Item)
