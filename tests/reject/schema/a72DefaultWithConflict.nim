# id: a72DefaultWithConflict
# mode: check
# category: schema
# expect: sersir: defaultWith conflicts with defaultValue on Row.n
import sersir, named
func make(): int = 1
type Row {.serde.} = object
  n {.defaultValue: 1, defaultWith(make).}: int
var r = script(@[], @[])
discard decode(r, Row)
