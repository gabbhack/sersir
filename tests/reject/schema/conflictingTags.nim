# id: conflictingTags
# mode: check
# category: schema
# expect: sersir: untagged conflicts with tag
import sersir, named
type Item {.serde(untagged, tag("type")).} = object
  case
  of A: discard
var input = script(@[], @[])
discard decode(input, Item)
