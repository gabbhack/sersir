# id: s20OmitNoneWithSkipped
# mode: check
# category: schema
# expect: sersir: omitNone conflicts with skip annotations on Row.age
import sersir, named, std/opt
type Row {.serde.} = object
  age {.omitNone, skipped.}: Opt[int]
var r = script(@[], @[])
discard decode(r, Row)
