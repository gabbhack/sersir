# id: a72DefaultWithCtorCall
# mode: check
# category: schema
# expect: a72DefaultWithCtorCall.nim(9, 24) Error: sersir: unsupported defaultWith expression on Row.p; pass a named zero-argument factory (extract a function if needed)
import sersir, named
type Point {.serde.} = object
  x: int
type Row {.serde.} = object
  p {.defaultWith(Point(x: 1)).}: Point
var r = script(@[], @[])
discard decode(r, Row)
