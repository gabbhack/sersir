# id: flattenRefBase
# mode: check
# category: schema
# expect: duplicate read name: old
import sersir, packed
type
  Base = ref object of RootObj
    x {.aliases("old").}: int
  Data {.flattenable.} = object of Base
    y: int
  Row {.serde.} = object
    old: int
    data {.flatten.}: Data
var d = reader([])
discard decode(d, Row)
