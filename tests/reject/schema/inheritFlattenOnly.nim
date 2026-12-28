# id: inheritFlattenOnly
# mode: check
# category: schema
# expect: sersir: private field FlatHeader.cache; declare serialization on the owner type
import sersir, packed
from schemaowners import FlatHeader
type Envelope {.deserialize.} = object of FlatHeader
  count: int
var r = reader([1'u8, 2])
discard decode(r, Envelope)
