# id: enumDupFieldWrite
# mode: check
# category: schema
# expect: sersir: duplicate enum string representation "item" on BadEnum (first, second); define an explicit enum codec
import sersir, packed
type
  BadEnum = enum
    first = "item"
    second = "item"
  Row {.serialize.} = object
    tag: BadEnum
var w: PackedWriter
discard encode(w, Row(tag: first))
