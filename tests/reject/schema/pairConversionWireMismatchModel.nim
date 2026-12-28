# id: pairConversionWireMismatchModel
# mode: check
# category: schema
# expect: sersir: toWire must return declared wire type on Code
import sersir, packed
type Code {.serde(via(int)).} = object
  id: int
func toWire(x: Code; w: typedesc[int]): string = "x"
var w: PackedWriter
discard encode(w, Code(id: 1))
