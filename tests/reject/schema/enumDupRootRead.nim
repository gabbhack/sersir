# id: enumDupRootRead
# mode: check
# category: schema
# expect: sersir: duplicate enum string representation "item" on BadEnum (dupA, dupB); define an explicit enum codec
import sersir, packed
type BadEnum = enum
  ok = "ok"
  dupA = "item"
  dupB = "item"
var r = reader([])
discard decode(r, BadEnum)
