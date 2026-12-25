# id: a72DefaultWithInfix
# mode: check
# category: schema
# expect: a72DefaultWithInfix.nim(9, 21) Error: sersir: unsupported defaultWith expression on Row.n; pass a named zero-argument factory (extract a function if needed)
import sersir, named
const a = 1
const b = 2
type Row {.serde.} = object
  n {.defaultWith(a + b).}: int
var r = script(@[], @[])
discard decode(r, Row)
