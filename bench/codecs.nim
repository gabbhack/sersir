import sersir
import measure
from packed import reader, PackedWriter

type Plain {.serde.} = object
  id: int
  label: string
  enabled: bool
  count: int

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
  try:
    let row = decode(d, T)
    result = row.count + row.id + row.label.len + ord(row.enabled)
  except SerdeFailure as failure: panic diagnostic(failure).message

proc plainRead(): int = read(Plain)
proc genericRead(): int = read(Generic[int])
proc markedRead(): int = read(Marked)
proc markedWrite(): int =
  var s = default(PackedWriter)
  try:
    let buf = encode(s, Marked(id: 7, label: "Ada", enabled: true, count: 21))
    result = int(buf[0]) + buf.len
  except SerdeFailure as failure: panic diagnostic(failure).message

if plainRead() != 32 or markedRead() != 32 or genericRead() != 32 or markedWrite() != 14: panic "bad fixture"
measure("plain/read", 30000, plainRead, noAlloc = true)
measure("marked/read", 30000, markedRead, noAlloc = true)
measure("generic/read", 30000, genericRead, noAlloc = true)
measure("marked/write", 30000, markedWrite)
