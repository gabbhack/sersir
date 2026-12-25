# id: pairConversionWireMismatchField
# mode: check
# category: schema
# expect: sersir: paired write conversion must return declared wire type on Row.n
import sersir, packed
func f(x: int): int = x
func toStr(x: int): string = "x"
type Row {.serde.} = object
  n {.fromWire(int, f), into(toStr).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
