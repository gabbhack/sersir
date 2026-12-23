## Complete-message boundary. Value codecs never call finishRead/finishWrite.
import sersir/[protocol, codecs]
export protocol
export codecs except ssForwarder

proc encode*[O; S: Encoder[O]; T: Serializable[S]](s: var S; value: T): O {.untyped, raises: SerdeFailure.} =
  ## Write one complete message. Discard the adapter after an error.
  serialize(s, value)
  result = s.finishWrite()

proc decode*[D: Decoder; T: Deserializable[D]](d: var D; t: typedesc[T]): T {.untyped, raises: SerdeFailure.} =
  ## Read one complete message. Never publish a partial value or ignore a tail.
  let value = deserialize(d, T)
  d.finishRead()
  result = value
