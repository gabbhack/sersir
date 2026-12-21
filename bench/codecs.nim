import sersir/derive
import measure
from packed import reader, PackedWriter

type Plain = object
  id: int
  label: string
  enabled: bool
  count: int
deriveSerde(Plain)
serde:
  type Generated = object
    id: int
    label: string
    enabled: bool
    count: int

const payload = [7'u8, 3, 65, 100, 97, 1, 21]
proc read[T](t: typedesc[T]): int {.untyped.} =
  var d = reader(payload)
  case decode(d, T)
  of Ok(row): result = row.count + row.id + row.label.len + ord(row.enabled)
  of Err(e): panic e.message
proc plainRead(): int = read(Plain)
proc generatedRead(): int = read(Generated)
proc generatedWrite(): int =
  var s = default(PackedWriter)
  case encode(s, Generated(id: 7, label: "Ada", enabled: true, count: 21))
  of Ok(buf): result = int(buf[0]) + buf.len
  of Err(e): panic e.message
if plainRead() != 32 or generatedRead() != 32 or generatedWrite() != 14: panic "bad fixture"
measure("flat/read", 30000, plainRead)
measure("plugin/read", 30000, generatedRead)
measure("plugin/write", 30000, generatedWrite)
