# id: flattenReserved
# mode: check
# category: schema
# expect: duplicate read name: old
import sersir, packed
type
  Child {.flattenable.} = object
    id {.renameDeserialize("old").}: int
  Row {.deserialize.} = object
    old {.skipped.}: int
    child {.flatten.}: Child
var d = reader([])
discard decode(d, Row)
