# id: a72DefaultWithLambda
# mode: check
# category: schema
# expect: a72DefaultWithLambda.nim(7, 23) Error: sersir: unsupported defaultWith expression on Row.n; pass a named zero-argument factory (extract a function if needed)
import sersir, named
type Row {.serde.} = object
  n {.defaultWith(proc(): int = 1).}: int
var r = script(@[], @[])
discard decode(r, Row)
