## Only the input is read-only. A fresh reader/writer must still advance, and
## constructing it must neither lose the borrow nor evaluate its arguments twice.
import sersir/protocol
when defined(jsonCursor):
  import sersir_json/writer
  type Cursor = JsonWriter[string]
  type Unit = char
  const first = 'x'
else:
  when defined(msgCursor):
    import sersir_msgpack/reader
    type Cursor = MsgReader
  else:
    import sersir_postcard/reader
    type Cursor = PostcardReader
  type Unit = byte
  const first = 1'u8

var steps {.threadvar.}: int
proc source(x: openArray[Unit]): openArray[Unit] {.readonlyView, establishesBorrow.} =
  if steps != 0: panic "input evaluated twice or out of order"
  inc steps
  result = x

when defined(jsonCursor):
  proc buffer(): string =
    if steps != 1: panic "buffer evaluated twice or out of order"
    inc steps
    result = ""
  template start(x: openArray[Unit]): Cursor = writer(source(x), buffer())
  proc advance(d: var Cursor) {.raises: SerdeFailure.} =
    d.writeBool(true)
    if d.finishWrite() != "true": panic "bad output"
else:
  proc budget(): DecodeLimits =
    if steps != 1: panic "limits evaluated twice or out of order"
    inc steps
    result = DecodeLimits(maxInputBytes: 1)
  template start(x: openArray[Unit]): Cursor = reader(input = source(x), limits = budget())
  proc advance(d: var Cursor) {.raises: SerdeFailure.} =
    if d.readUInt() != 1 or d.position != 1: panic "bad input"
    d.finishRead()

when defined(leak):
  proc escape(): Cursor {.raises: SerdeFailure.} =
    let tmp = @[first]
    result = start(tmp)
  try: discard escape()
  except SerdeFailure: panic "unexpected rejection"
else:
  proc run(input: openArray[Unit]) {.raises: SerdeFailure.} =
    var d = start(input)
    advance(d)
  try:
    var data = @[first]
    when defined(mutate):
      var d = start(data)
      data[0] = first
      advance(d)
    else:
      run(data)
      if steps != 2: panic "missing argument"
  except SerdeFailure: panic "unexpected rejection"
