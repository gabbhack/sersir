## Complete-message boundary. Value codecs never call finishRead/finishWrite.
import std/result
import sersir/[protocol, codecs]
export protocol, codecs
include dispatch

proc encode*[O; S: Encoder[O]; T: Serializable[S]](s: var S; value: T): Result[O, SerdeError] {.untyped.} =
  ## Write one complete message. Discard the adapter after an error.
  try:
    serialize(s, value)
    result = closed(ok[O, SerdeError])(s.finishWrite())
  except SerdeFailure as e:
    result = err[O, SerdeError](diagnostic(e))

proc decode*[D: Decoder; T: Deserializable[D]](d: var D; t: typedesc[T]): Result[T, SerdeError] {.untyped.} =
  ## Read one complete message. Never publish a partial value or ignore a tail.
  try:
    let value = deserialize(d, T)
    d.finishRead()
    result = closed(ok[T, SerdeError])(value)
  except SerdeFailure as e:
    result = err[T, SerdeError](diagnostic(e))
