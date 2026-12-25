# id: s20OmitNoneOnType
# mode: check
# category: schema
# expect: sersir: misplaced pragma omitNone on Row
import sersir, named, std/opt
type Row {.serde(omitNone).} = object
  age: Opt[int]
var r = script(@[], @[])
discard decode(r, Row)
