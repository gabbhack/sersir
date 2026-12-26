# id: a72DefaultCallArgs
# mode: check
# category: schema
# expect: a72DefaultCallArgs.nim(8, 22) Error: sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
func f(x: int): int = x
type Row {.serde.} = object
  n {.defaultValue: f(1).}: int
var r = script(@[], @[])
discard decode(r, Row)
