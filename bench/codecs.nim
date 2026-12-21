import sersir
import measure
from packed import reader, PackedWriter

type Registered = object
  id: int
  label: string
  enabled: bool
  count: int

deriveSerde(Registered)

type Marked {.serde.} = object
  id: int
  label: string
  enabled: bool
  count: int

type Generic[T] {.serde.} = object
  id: T
  label: string
  enabled: bool
  count: int

const payload = [7'u8, 3, 65, 100, 97, 1, 21]

proc read[T](t: typedesc[T]): int {.untyped.} =
  var d = reader(payload)
  case decode(d, T)
  of Ok(row): result = row.count + row.id + row.label.len + ord(row.enabled)
  of Err(e): panic e.message

proc registeredRead(): int = read(Registered)
proc genericRead(): int = read(Generic[int])
proc markedRead(): int = read(Marked)
proc markedWrite(): int =
  var s = default(PackedWriter)
  case encode(s, Marked(id: 7, label: "Ada", enabled: true, count: 21))
  of Ok(buf): result = int(buf[0]) + buf.len
  of Err(e): panic e.message

if registeredRead() != 32 or markedRead() != 32 or genericRead() != 32 or markedWrite() != 14: panic "bad fixture"
measure("registered/read", 30000, registeredRead, noAlloc = true)
measure("marked/read", 30000, markedRead, noAlloc = true)
measure("generic/read", 30000, genericRead, noAlloc = true)
measure("marked/write", 30000, markedWrite)
