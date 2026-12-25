# id: pairConversionWireMismatchModel
# mode: check
# category: schema
# expect: sersir: paired write conversion must return declared wire type on Code
import sersir, packed
type Code {.serde(fromWire(int, f), into(toStr)).} = object
  id: int
func f(x: int): Code = Code(id: x)
func toStr(x: Code): string = "x"
var w: PackedWriter
discard encode(w, Code(id: 1))
