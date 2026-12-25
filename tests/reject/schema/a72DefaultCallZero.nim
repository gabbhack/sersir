# id: a72DefaultCallZero
# mode: check
# category: schema
# expect: a72DefaultCallZero.nim(8, 22) Error: sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
func f(): int = 1
type Row {.serde.} = object
  n {.defaultValue: f().}: int
var r = script(@[], @[])
discard decode(r, Row)
