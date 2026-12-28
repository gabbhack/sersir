# id: a72DefaultLambda
# mode: check
# category: schema
# expect: a72DefaultLambda.nim(7, 21) Error: sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
type Row {.serde.} = object
  n {.defaultValue: (proc(): int = 1).}: int
var r = script(@[], @[])
discard decode(r, Row)
