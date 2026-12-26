# id: flattenWrite
# mode: check
# category: schema
# expect: duplicate write name: item_id (first field: Row.l.itemId; conflicting field: Row.r.id)
import sersir, packed
type
  Head {.serde(renameAll(SnakeCase)).} = object of RootObj
    itemId: int
  Left {.flattenable.} = object of Head
  Right {.flattenable.} = object
    id {.renameSerialize("item_id").}: int
  Row {.serialize.} = object
    l {.flatten.}: Left
    r {.flatten.}: Right
var w: PackedWriter
discard encode(w, Row())
