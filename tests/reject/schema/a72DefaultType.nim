# id: a72DefaultType
# mode: check
# category: schema
# expect: sersir: unsupported defaultValue expression on Row.p; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
# allow: expected: Point but got: typedesc[Point]
import sersir, named
type Point {.serde.} = object
  x: int
type Row {.serde.} = object
  p {.defaultValue: Point.}: Point
var r = script(@[], @[])
discard decode(r, Row)
