# id: enumDupFieldRead
# mode: check
# category: schema
# expect: sersir: duplicate enum string representation "item" on BadEnum (first, second); define an explicit enum codec
import sersir, packed
type
  BadEnum = enum
    first = "item"
    second = "item"
  Row {.serde.} = object
    tag: BadEnum
var r = reader([])
discard decode(r, Row)
