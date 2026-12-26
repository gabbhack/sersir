# id: enumDupCustomDollar
# mode: check
# category: schema
# expect: sersir: duplicate enum string representation "item" on BadDollar (a, b); define an explicit enum codec
import sersir, packed
type BadDollar = enum
  a = "item"
  b = "item"
func `$`(x: BadDollar): string =
  case x
  of a: "one"
  of b: "two"
var w: PackedWriter
discard encode(w, a)
