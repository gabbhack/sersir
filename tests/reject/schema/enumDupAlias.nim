# id: enumDupAlias
# mode: check
# category: schema
# expect: sersir: duplicate enum string representation "item" on BadEnum (a, b); define an explicit enum codec
import sersir, packed
type
  BadEnum = enum
    a = "item"
    b = "item"
  BadAlias = BadEnum
var r = reader([])
discard decode(r, BadAlias)
