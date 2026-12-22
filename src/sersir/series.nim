## Incremental, synchronous sequence codecs. State is explicit. No I/O here.
import sersir/[protocol, codecs]
include dispatch

proc readSeries*[D: Deserializer; T: Deserializable[D]; C](d: var D; t: typedesc[T]; state: var C;
    consume: proc (state: var C; item: sink T) {.raises: SerdeFailure.}): int {.raises: SerdeFailure.} =
  ## Read one sequence. Side effects of earlier items survive a later error.
  result = 0
  let count = d.openSeq()
  while d.nextElement(result, count):
    atPath($result): closed(consume)(state, deserialize(d, T))
    inc result
  d.closeSeq()

proc writeSeries*[S: Serializer; T: Serializable[S]; C](s: var S; count: int; state: var C;
    produce: proc (state: var C): T {.raises: SerdeFailure.}) {.raises: SerdeFailure.} =
  ## Emit exactly count items; even formats with a prefix can stream this.
  if count < 0: reject(invalidValue, "negative item count")
  s.beginSeq(count)
  var i = 0
  while i < count:
    atPath($i):
      s.writeElement(i)
      serialize(s, closed(produce)(state))
    inc i
  s.endSeq()
