## Import `sersir/core` for manual codecs without model generation. A codec
## handles **one value**. Declare overloads beside the nominal type and pass
## the adapter as `var`. Use `serialize` and `deserialize` inside nested
## codecs, not `encode`, `decode` or the adapter's finalizers.
##
## ```nim
## import sersir/core
##
## type Id* = distinct int
##
## proc serialize*[S: Serializer](s: var S; id: Id) {.raises: SerdeFailure.} =
##   if int(id) <= 0: reject(invalidValue, "expected positive id")
##   serialize(s, int(id))
##
## proc deserialize*[D: Deserializer](d: var D; t: typedesc[Id]): Id {.raises: SerdeFailure.} =
##   let n = deserialize(d, int)
##   if n <= 0: reject(invalidValue, "expected positive id")
##   result = Id(n)
## ```
##
## For complete messages propagate `SerdeFailure` or catch it and inspect
## `diagnostic(failure)`. See [diagnostics](errors.html).
{.feature: "staticContracts".}
import sersir/[protocol, codecs]
from sersir/fields import checkWriteMode, checkReadMode
export protocol
# Excluding a re-exported ssForwarder also drops overloads on the pinned compiler.
export serialize, deserialize, readChars, readByteSlice

proc encode*[O; S: Encoder[O]; T: Serializable[S]](s: var S; value: T): O {.raises: SerdeFailure.} =
  ## Write one value and return the adapter's `finishWrite` result.
  ## Discard the writer on failure. Bytes already sent to a stream cannot be
  ## recalled.
  checkWriteMode(S)
  serialize(s, value)
  result = s.finishWrite()

proc decode*[D: Decoder; T: Deserializable[D]](d: var D; t: typedesc[T]): T {.raises: SerdeFailure.} =
  ## Read one value and validate the tail with `finishRead` before returning.
  ## On failure no partial value escapes. Discard the reader; any earlier
  ## callback effects remain visible.
  checkReadMode(D)
  let value = deserialize(d, T)
  d.finishRead()
  result = ensureMove(value)
