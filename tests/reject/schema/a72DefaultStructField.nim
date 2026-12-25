# id: a72DefaultStructField
# mode: check
# category: schema
# expect: sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
type Preset = object
  n: int
const settings = Preset(n: 7)
type Row {.serde.} = object
  n {.defaultValue: settings.n.}: int
var r = script(@[], @[])
discard decode(r, Row)
