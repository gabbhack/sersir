# id: s28A81EmptyTagName
# mode: check
# category: schema
# expect: sersir: tag requires a nonempty string literal
import sersir, named
type Bad {.serde(tag("")).} = object
  case
  of A: x: int
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
