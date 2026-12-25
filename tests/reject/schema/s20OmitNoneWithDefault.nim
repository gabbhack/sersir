# id: s20OmitNoneWithDefault
# mode: check
# category: schema
# expect: sersir: defaultValue conflicts with omitNone on Row.age
import sersir, named, std/opt
type Row {.serde.} = object
  age {.omitNone, defaultValue.}: Opt[int]
var r = script(@[], @[])
discard decode(r, Row)
