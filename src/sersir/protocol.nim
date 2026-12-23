## Minimal, format-independent contracts. Optional capabilities use static dispatch.
import sersir/errors
export errors

## An adapter may mark readPresence only if every successful call consumes
## framing, even when the child is present. Never mark a peek.
template framedPresence*() {.pragma.}

const
  SersirProtocolVersion* = 2
    ## Source contract for model and adapter authors. Not a wire marker.
  UnknownCount* = -1
    ## An open sequence or map with no length prefix. Never a write count.

type
  FieldKey* = object
    ## One record slot, or the end of this record (also the default).
    case
    of NoField: discard
    of ByName: name*: string
    of ByIndex: index*: int

  Serializer* = concept
    ## Write one scalar, a presence marker (+ one value if present), or a
    ## balanced container. Counts are exact and indices start at zero.
    proc writeBool(s: var Self; x: bool) {.raises: SerdeFailure.}
    proc writeInt(s: var Self; x: int64) {.raises: SerdeFailure.}
    proc writeString(s: var Self; x: string) {.raises: SerdeFailure.}
    proc writePresence(s: var Self; present: bool) {.raises: SerdeFailure.}
    proc beginSeq(s: var Self; count: int) {.raises: SerdeFailure.}
    proc writeElement(s: var Self; index: int) {.raises: SerdeFailure.}
    proc endSeq(s: var Self) {.raises: SerdeFailure.}
    proc beginRecord(s: var Self; count: int) {.raises: SerdeFailure.}
    proc writeField(s: var Self; index: int; name: string) {.raises: SerdeFailure.}
    proc endRecord(s: var Self) {.raises: SerdeFailure.}

  Encoder*[Output] = concept of Serializer
    ## A complete message has a format-specific result, e.g. string or seq[byte].
    proc finishWrite(s: var Self): Output {.raises: SerdeFailure.}

  Deserializer* = concept
    ## `openSeq` returns its exact count or `UnknownCount`. `nextElement`/`nextField`
    ## process framing only. The caller reads exactly one child per success.
    proc readBool(d: var Self): bool {.raises: SerdeFailure.}
    proc readInt(d: var Self): int64 {.raises: SerdeFailure.}
    proc readString(d: var Self): string {.raises: SerdeFailure.}
    proc readPresence(d: var Self): bool {.raises: SerdeFailure.}
    proc openSeq(d: var Self): int {.raises: SerdeFailure.}
    proc nextElement(d: var Self; index, count: int): bool {.raises: SerdeFailure.}
    proc closeSeq(d: var Self) {.raises: SerdeFailure.}
    proc openRecord(d: var Self) {.raises: SerdeFailure.}
    proc nextField(d: var Self; index, count: int): FieldKey {.raises: SerdeFailure.}
    proc closeRecord(d: var Self) {.raises: SerdeFailure.}

  Decoder* = concept of Deserializer
    ## Framing belongs to a complete message, not every nested reader.
    proc finishRead(d: var Self) {.raises: SerdeFailure.}

  Serializable*[S] = concept
    proc serialize(s: var S; x: Self) {.raises: SerdeFailure.}

  Deserializable*[D] = concept
    proc deserialize(d: var D; t: typedesc[Self]): Self {.raises: SerdeFailure.}

  MapSerializer* = concept of Serializer
    ## Optional native maps. A key and its value each use a full value codec.
    proc beginMap(s: var Self; count: int) {.raises: SerdeFailure.}
    proc writeKey(s: var Self; index: int) {.raises: SerdeFailure.}
    proc writeValue(s: var Self; index: int) {.raises: SerdeFailure.}
    proc endMap(s: var Self) {.raises: SerdeFailure.}

  MapDeserializer* = concept of Deserializer
    ## Return an exact pair count or `UnknownCount`. Never consume a child in a framing hook.
    proc openMap(d: var Self): int {.raises: SerdeFailure.}
    proc nextKey(d: var Self; index, count: int): bool {.raises: SerdeFailure.}
    proc nextValue(d: var Self; index: int) {.raises: SerdeFailure.}
    proc closeMap(d: var Self) {.raises: SerdeFailure.}

type DecodeLimits* = object
  ## Depth counts open containers. An item is one field, map pair or element.
  ## Sizes count bytes, including decoded UTF-8 bytes for string keys.
  maxDepth*: int = 128
  maxItems*: int = high(int)
  maxTotalItems*: int = high(int)
  maxStringBytes*: int = high(int)
  maxBinaryBytes*: int = high(int)
  maxInputBytes*: int = high(int)

const DefaultDecodeLimits* = DecodeLimits()

proc checkLimits*(limits: DecodeLimits) {.raises: SerdeFailure.} =
  ## Zero is a real limit. Reject invalid policy even for an empty message.
  if limits.maxDepth < 0 or limits.maxItems < 0 or limits.maxTotalItems < 0 or
      limits.maxStringBytes < 0 or limits.maxBinaryBytes < 0 or limits.maxInputBytes < 0:
    reject(invalidValue, "negative decode limit")
