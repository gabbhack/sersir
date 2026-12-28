# id: a72DefaultCtor
# mode: check
# category: schema
# expect: a72DefaultCtor.nim(9, 26) Error: sersir: unsupported defaultValue expression on Row.p; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
type Point {.serde.} = object
  x: int
type Row {.serde.} = object
  p {.defaultValue: Point(x: 1).}: Point
var r = script(@[], @[])
discard decode(r, Row)
