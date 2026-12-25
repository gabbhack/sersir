# id: s28A81UntaggedCharSelector
# mode: check
# category: schema
# expect: sersir: untagged selector must be bool or ordinal enum
import sersir, named
type Bad {.serde.} = object
  case kind {.untagged.}: char
  of 'a': a: int
  else: b: int
var r = script(@[], @[])
discard decode(r, Bad)
