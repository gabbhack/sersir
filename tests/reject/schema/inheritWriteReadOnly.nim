# id: inheritWriteReadOnly
# mode: check
# category: schema
# expect: sersir: serialize cannot inherit from read-only base InputBase
import sersir, packed
from schemaowners import InputBase
type Output {.serialize.} = object of InputBase[int]
  count: int
var w: PackedWriter
discard encode(w, Output(id: 1, count: 2))
