# id: pairConversionWireMismatchField
# mode: check
# category: schema
# expect: sersir: toWire must return declared wire type on Row.n
import sersir, packed
func toWire(x: int; w: typedesc[int]): string = "x"
type Row {.serde.} = object
  n {.via(int).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
