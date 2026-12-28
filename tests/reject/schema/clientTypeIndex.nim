# id: clientTypeIndex
# mode: check
# category: schema
# expect: sersir: unsupported defaultValue expression on Row.n; use a literal, named constant, or enum member, or extract a zero-argument function and use defaultWith(...)
import sersir, named
type Preset = object
func `[]`(t: typedesc[Preset]; idx: int): int = 99
type Row {.serde.} = object
  n {.defaultValue: Preset[0].}: int
var d = script(@[], @[])
discard decode(d, Row)
