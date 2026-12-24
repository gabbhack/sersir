## Import `sersir/series` to process a single sequence incrementally without
## building a `seq`. The caller owns the state, cursor and message finalization.
## Callbacks run synchronously. Failure stops traversal and adds the item index;
## effects of earlier callbacks are not rolled back.
{.feature: "staticContracts".}
import sersir/[protocol, codecs]

proc readSeries*[D: Deserializer; T: Deserializable[D]; C](d: var D; t: typedesc[T]; state: var C;
    consume: proc (state: var C; item: sink T) {.raises: SerdeFailure.}): int {.raises: SerdeFailure.} =
  ## Transfer each item to `consume(state, item)` and return the final count.
  ## The input need not declare its length.
  result = 0
  let count = d.openSeq()
  while d.nextElement(ElementPosition(result), count):
    atPath($result): (block: consume)(state, deserialize(d, T))
    inc result
  d.closeSeq()

proc writeSeries*[S: Serializer; T: Serializable[S]; C](s: var S; count: int; state: var C;
    produce: proc (state: var C): T {.raises: SerdeFailure.}) {.raises: SerdeFailure.} =
  ## Call `produce(state)` exactly `count` times on success.
  ## A negative count fails with `invalidValue` before writing any framing.
  if count < 0: reject(invalidValue, "negative item count")
  s.beginSeq(count)
  var i = 0
  while i < count:
    atPath($i):
      s.writeElement(ElementPosition(i))
      serialize(s, (block: produce)(state))
    inc i
  s.endSeq()
