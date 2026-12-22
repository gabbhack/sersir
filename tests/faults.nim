## Deliberately non-conforming clients. tests/check.sh requires each specific
## runtime diagnostic (a compiler error or an arbitrary crash does not count).
import sersir/conformance
include packed

proc faulty[T: Deserializable[PackedReader]](input: openArray[byte]; t: typedesc[T]): T {.untyped,
    raises: SerdeFailure.} =
  var d = reader(input)
  when defined(ignoreTail):
    # Treat one value as a complete message, omitting finishRead.
    result = deserialize(d, T)
  elif defined(dropPath):
    try: result = decode(d, T)
    except SerdeFailure as e:
      let info = diagnostic(e)
      reject(info.kind, info.message)
  else: result = decode(d, T)

let sample = @[1'u8, 2, 65, 10, 3, 1, 7, 0, 1, 11, 0]
checkReader(faulty, sample, [1'u8], [1'u8, 0], [1'u8, 2, 1, 128])
