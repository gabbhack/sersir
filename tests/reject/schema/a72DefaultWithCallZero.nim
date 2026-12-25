# id: a72DefaultWithCallZero
# mode: check
# category: schema
# expect: a72DefaultWithCallZero.nim(8, 23) Error: sersir: unsupported defaultWith expression on Row.n; pass a named zero-argument factory (extract a function if needed)
import sersir, named
func make(): int = 1
type Row {.serde.} = object
  n {.defaultWith(make()).}: int
var r = script(@[], @[])
discard decode(r, Row)
