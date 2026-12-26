# id: enumDupRootWrite
# mode: check
# category: schema
# expect: sersir: duplicate enum string representation "item" on BadEnum (dupA, dupB); define an explicit enum codec
import sersir, packed
type BadEnum = enum
  ok = "ok"
  dupA = "item"
  dupB = "item"
var w: PackedWriter
discard encode(w, ok)
