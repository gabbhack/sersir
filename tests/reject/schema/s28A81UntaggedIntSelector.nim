# id: s28A81UntaggedIntSelector
# mode: check
# category: schema
# expect: sersir: untagged selector must be bool or ordinal enum
import sersir, named
type Bad {.serde.} = object
  case kind {.untagged.}: int
  of 0: a: int
  else: b: int
var r = script(@[], @[])
discard decode(r, Bad)
