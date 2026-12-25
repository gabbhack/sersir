# id: conflictingValidator
# mode: check
# category: schema
# expect: sersir: model conversions exclude field annotations
import sersir, packed
type X {.deserialize(tryFrom(int, make)).} = object
  n {.validate(positive).}: int
var d = reader([])
discard decode(d, X)
