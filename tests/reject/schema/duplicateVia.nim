# id: duplicateVia
# mode: check
# category: schema
# expect: sersir: duplicate pragma via on X
import sersir, packed
type X {.deserialize(via(int), via(string)).} = object
  n: int
var d = reader([])
discard decode(d, X)
