# id: a72DefaultLet
# mode: check
# category: nimony
# expect: argument for a `static` parameter must be a constant expression
import sersir, named
let runtimeVal = 7
type Row {.serde.} = object
  n {.defaultValue: runtimeVal.}: int
var r = script(@[], @[])
discard decode(r, Row)
