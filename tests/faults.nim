## Deliberately non-conforming clients. tests/check.sh requires each specific
## runtime diagnostic (a compiler error or an arbitrary crash does not count).
import std/result
import sersir/conformance
include packed

proc faulty[T: Deserializable[PackedReader]](input: openArray[byte]; t: typedesc[T]):
    Result[T, SerdeError] {.untyped.} =
  var d = reader(input)
  when defined(ignoreTail):
    try:
      # Treat one value as a complete message, omitting finishRead.
      result = ok[T, SerdeError](deserialize(d, T))
    except SerdeFailure as e: result = err[T, SerdeError](diagnostic(e))
  elif defined(dropPath):
    result = decode(d, T)
    if result.isErr:
      var e = result.error(default(SerdeError))
      e.path = ""
      result = err[T, SerdeError](e)
  else: result = decode(d, T)

let sample = @[1'u8, 2, 65, 10, 3, 1, 7, 0, 1, 11, 0]
checkReader(faulty, sample, [1'u8], [1'u8, 0], [1'u8, 2, 1, 128])
