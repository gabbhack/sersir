# id: s28A81UntaggedWithContent
# mode: check
# category: schema
# expect: sersir: content requires tag
import sersir, named
type Bad {.serde(untagged, content("data")).} = object
  case
  of A: x: int
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
