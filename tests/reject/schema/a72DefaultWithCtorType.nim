# id: a72DefaultWithCtorType
# mode: check
# category: schema
# expect: a72DefaultWithCtorType.nim(9, 19) Error: sersir: unsupported defaultWith expression (defaultWith(Point) on Row.p); pass a named zero-argument factory, not a type constructor (extract a function if needed)
import sersir, named
type Point {.serde.} = object
  x: int
type Row {.serde.} = object
  p {.defaultWith(Point).}: Point
var r = script(@[], @[])
discard decode(r, Row)
