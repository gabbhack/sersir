# id: readOnlyWritePragma
# mode: check
# category: schema
# expect: sersir: skipSerializeIf is write-only and not allowed in read-only schema Row.n
import sersir, named
func isZero(x: int): bool = x == 0
type Row {.deserialize.} = object
  n {.skipSerializeIf(isZero).}: int
var r = script(@["n"], @[1])
discard decode(r, Row)
