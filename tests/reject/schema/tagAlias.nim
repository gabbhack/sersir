# id: tagAlias
# mode: check
# category: schema
# expect: sersir: internal tag conflicts with field
import sersir, named
type
  Header {.flattenable.} = object
    value {.aliases("type").}: string
  Item {.serde(tag("type")).} = object
    case
    of A: header {.flatten.}: Header
var input = script(@[], @[])
discard decode(input, Item)
