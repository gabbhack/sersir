# id: inheritReadWriteOnly
# mode: check
# category: schema
# expect: sersir: deserialize cannot inherit from write-only base OutputBase
import sersir, packed
from schemaowners import OutputBase
type Input {.deserialize.} = object of OutputBase
  count: int
var r = reader([1'u8, 2])
discard decode(r, Input)
