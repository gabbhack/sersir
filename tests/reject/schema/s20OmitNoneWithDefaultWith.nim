# id: s20OmitNoneWithDefaultWith
# mode: check
# category: schema
# expect: sersir: defaultWith conflicts with omitNone on Row.age
import sersir, named, std/opt
func makeAge(): Opt[int] = some(1)
type Row {.serde.} = object
  age {.omitNone, defaultWith(makeAge).}: Opt[int]
var r = script(@[], @[])
discard decode(r, Row)
