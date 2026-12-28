# id: a72DefaultInfix
# mode: check
# category: schema
# expect: a72DefaultInfix.nim(9, 23) Error: sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
const a = 1
const b = 2
type Row {.serde.} = object
  n {.defaultValue: a + b.}: int
var r = script(@[], @[])
discard decode(r, Row)
