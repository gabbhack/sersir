# id: enumDupHoley
# mode: check
# category: schema
# expect: sersir: duplicate enum string representation "item" on BadHoley (a, b); define an explicit enum codec
import sersir, packed
type BadHoley = enum
  a = (1, "item")
  b = (5, "item")
var w: PackedWriter
discard encode(w, a)
