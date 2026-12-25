# id: s28A81UntaggedWithTag
# mode: check
# category: schema
# expect: sersir: untagged conflicts with tag
import sersir, named
type Bad {.serde(untagged, tag("type")).} = object
  case
  of A: x: int
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
