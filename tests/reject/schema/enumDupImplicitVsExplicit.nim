# id: enumDupImplicitVsExplicit
# mode: check
# category: schema
# expect: sersir: duplicate enum string representation "beta" on Sneaky (alpha, beta); define an explicit enum codec
import sersir, packed
type Sneaky = enum
  alpha = "beta"
  beta
var w: PackedWriter
discard encode(w, alpha)
