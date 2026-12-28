# id: procIndex
# mode: check
# category: schema
# expect: sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
type F = proc (v: int): int {.nimcall.}
proc first(v: int): int = 0
let fun: F = first
proc `[]`(f: F; v: int): int = 99
type Row {.serde.} = object
  n {.defaultValue: fun[0].}: int
var d = script(@[], @[])
discard decode(d, Row)
