# id: a72DefaultWithBareConflict
# mode: check
# category: schema
# expect: sersir: defaultValue conflicts with defaultWith on Row.n
import sersir, named
func make(): int = 1
type Row {.serde.} = object
  n {.defaultWith(make), defaultValue.}: int
var r = script(@[], @[])
discard decode(r, Row)
