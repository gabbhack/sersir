# id: a72DefaultWithCallArgs
# mode: check
# category: schema
# expect: a72DefaultWithCallArgs.nim(8, 23) Error: sersir: unsupported defaultWith expression on Row.n; pass a named zero-argument factory (extract a function if needed)
import sersir, named
func make(x: int): int = x
type Row {.serde.} = object
  n {.defaultWith(make(1)).}: int
var r = script(@[], @[])
discard decode(r, Row)
