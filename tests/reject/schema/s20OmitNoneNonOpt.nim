# id: s20OmitNoneNonOpt
# mode: check
# category: schema
# expect: sersir: omitNone requires an Opt[T] field on Row.n
import sersir, named
type Row {.serde.} = object
  n {.omitNone.}: int
var r = script(@[], @[])
discard decode(r, Row)
