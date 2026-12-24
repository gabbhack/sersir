## Protocol 3 is the contract between model codecs and format adapters.
## Import `sersir/protocol` for the concepts, limits and diagnostics without
## the model generator. Check the version when importing an adapter:
##
## ```nim
## import sersir/protocol
## when SersirProtocolVersion != 3:
##   {.error: "This adapter requires Sersir Protocol 3".}
## ```
##
## Use `serialize` and `deserialize` for one child. Only a complete message
## calls `finishWrite` or `finishRead`. Required framing hooks never consume
## children. An optional planned reader can explicitly report a skipped value.
## Adapters own syntax, storage, cursor state and resource accounting.
##
## ## Optional capabilities
##
## The compiler selects these operations at specialization time.
##
## | Operation | If absent |
## |---|---|
## | `namedFields` | Use positional records and ordinal constructor tags. |
## | `writeStaticField` | Emit a schema literal with `writeField`. |
## | `nextPlannedField` | Try `nextKnownField`; see [key matching](keys.html). |
## | `nextKnownField` | Match named keys returned by `nextField`. |
## | `skipValue` | Reject a required skip with `unsupportedValue`. |
## | `readUInt`, `writeUInt` | Use checked nonnegative `int64`. |
## | `readFloat`, `writeFloat` | Reject floats with `unsupportedValue`. |
## | `applyChars`, `writeChars` | Use an owned string. |
## | `readBytes`, `writeBytes` | Use a sequence of unsigned bytes. |
## | `applyBytes` | Decode a `seq[byte]` for the callback. |
## | `readTextSpan`, `readByteSpan` | Reject an unavailable borrow with `unsupportedValue`. |
##
## See [error kinds](errors.html) and [complete messages](core.html).
{.feature: "staticContracts".}
import sersir/errors
export errors

template framedPresence*() {.pragma.}
  ## Declare that every successful `readPresence` advances the cursor.
  ## This must hold even for a present child. A peek cannot support recursive
  ## transparent options: the same token would be read again.

const
  SersirProtocolVersion* = 3
    ## Source contract for model and adapter authors. Not a wire marker.

type
  SpellingId* = distinct int ## Index into sorted names, not a record slot.
  SpellingHint* = object
    case found*: bool
    of true: id*: SpellingId
    else: discard
  PlanMatch* = object
    case
    of PlanEnd: discard
    of PlanSkipped: discard
    of PlanUnknown: name*: string
    of PlanHit: spelling*: SpellingId

  KnownKey* = object
    ## Unlike a planned lookup this operation never consumes a value.
    case
    of KnownEnd: discard
    of KnownUnknown: name*: string
    of KnownHit: spelling*: SpellingId

  RecordPosition* = distinct int ## Event ordinal within one record, not a sorted spelling ID.
  ElementPosition* = distinct int ## Zero-based sequence event.
  PairPosition* = distinct int ## One map key and its value have the same position.
  ContainerSize* = object
    ## Read framing only. An unknown size is not a negative item count.
    case
    of UnknownCount: discard
    of ExactCount: length*: int

  FieldKey* = object
    ## `nextField` returns an owned key, a positional slot, or the end.
    ## Sorted spelling IDs belong to `KnownKey` / `PlanMatch`, never here.
    case
    of NoField: discard
    of ByName: name*: string
    of ByIndex: index*: RecordPosition

  Serializer* = ## Write one scalar, presence flag or balanced container.
    ## Write one child for a present option, none for absence. Counts are exact.
    ## Call `writeElement` or `writeField` before each child, starting at index
    ## zero.
    concept
      proc writeBool(s: var Self; x: bool) {.raises: SerdeFailure.}
      proc writeInt(s: var Self; x: int64) {.raises: SerdeFailure.}
      proc writeString(s: var Self; x: string) {.raises: SerdeFailure.}
      proc writePresence(s: var Self; present: bool) {.raises: SerdeFailure.}
      proc beginSeq(s: var Self; count: int) {.raises: SerdeFailure.}
      proc writeElement(s: var Self; index: ElementPosition) {.raises: SerdeFailure.}
      proc endSeq(s: var Self) {.raises: SerdeFailure.}
      proc beginRecord(s: var Self; count: int) {.raises: SerdeFailure.}
      proc writeField(s: var Self; index: RecordPosition; name: string) {.raises: SerdeFailure.}
      proc endRecord(s: var Self) {.raises: SerdeFailure.}

  Encoder*[Output] = ## Finish one complete message.
    ## The adapter chooses `Output`, such as `string`, `seq[byte]` or the number
    ## of bytes written to a stream.
    concept of Serializer
      proc finishWrite(s: var Self): Output {.raises: SerdeFailure.}

  Deserializer* = ## Read one scalar, presence flag or balanced container.
    ## A present option has exactly one child. `openSeq` returns the exact count
    ## or `UnknownCount()`. Never trust a count as an allocation size. Named readers
    ## ignore the supplied record width; positional readers use the active width.
    ## Probe `nextElement` or `nextField` once past the last child, then close the
    ## container to validate its terminator. This applies to empty containers too.
    concept
      proc readBool(d: var Self): bool {.raises: SerdeFailure.}
      proc readInt(d: var Self): int64 {.raises: SerdeFailure.}
      proc readString(d: var Self): string {.raises: SerdeFailure.}
      proc readPresence(d: var Self): bool {.raises: SerdeFailure.}
      proc openSeq(d: var Self): ContainerSize {.raises: SerdeFailure.}
      proc nextElement(d: var Self; index: ElementPosition; count: ContainerSize): bool {.raises: SerdeFailure.}
      proc closeSeq(d: var Self) {.raises: SerdeFailure.}
      proc openRecord(d: var Self) {.raises: SerdeFailure.}
      proc nextField(d: var Self; index: RecordPosition; count: int): FieldKey {.raises: SerdeFailure.}
      proc closeRecord(d: var Self) {.raises: SerdeFailure.}

  Decoder* = ## Validate the tail after one value.
    ## Report `trailingData` rather than silently accepting another message.
    concept of Deserializer
      proc finishRead(d: var Self) {.raises: SerdeFailure.}

  Serializable*[S] = ## A value with a single-value `serialize` overload for writer `S`.
    concept
      proc serialize(s: var S; x: Self) {.raises: SerdeFailure.}

  Deserializable*[D] = ## A type with a single-value `deserialize` overload for reader `D`.
    concept
      proc deserialize(d: var D; t: typedesc[Self]): Self {.raises: SerdeFailure.}

  MapSerializer* = ## Write a native map with an exact pair count.
    ## For each index call `writeKey`, serialize the key, call `writeValue`,
    ## serialize the value. Keys are ordinary values, not necessarily strings.
    concept of Serializer
      proc beginMap(s: var Self; count: int) {.raises: SerdeFailure.}
      proc writeKey(s: var Self; index: PairPosition) {.raises: SerdeFailure.}
      proc writeValue(s: var Self; index: PairPosition) {.raises: SerdeFailure.}
      proc endMap(s: var Self) {.raises: SerdeFailure.}

  MapDeserializer* = ## Read a native map with a pair count or `UnknownCount()`.
    ## Each successful `nextKey` precedes one key, then `nextValue` and one value.
    ## Call `closeMap` after `nextKey` returns false.
    concept of Deserializer
      proc openMap(d: var Self): ContainerSize {.raises: SerdeFailure.}
      proc nextKey(d: var Self; index: PairPosition; count: ContainerSize): bool {.raises: SerdeFailure.}
      proc nextValue(d: var Self; index: PairPosition) {.raises: SerdeFailure.}
      proc closeMap(d: var Self) {.raises: SerdeFailure.}

func exactSize*(size: ContainerSize): int {.inline, raises: SerdeFailure, ensures: result >= 0.} =
  ## For adapters that require a length prefix. Do not allocate from this count.
  case size
  of UnknownCount(): reject(invalidValue, "expected a length prefix")
  of ExactCount(n):
    if n < 0: reject(invalidValue, "negative item count")
    result = n

type DecodeLimits* = ## Inclusive read budgets for one message, including skipped values.
  ##
  ## | Setting | Count |
  ## |---|---|
  ## | `maxDepth` | Open records, maps and sequences. The root container counts as one. |
  ## | `maxItems` | Fields, map pairs or elements in one container. |
  ## | `maxTotalItems` | Sum of item counts over all containers. |
  ## | `maxStringBytes` | Decoded UTF-8 bytes per string, including a key. |
  ## | `maxBinaryBytes` | Bytes per native binary or extension payload. |
  ## | `maxInputBytes` | Entire input, including whitespace and framing. |
  ##
  ## Exceeding a budget raises `outOfRange` at the current path. Limit the
  ## transport before buffering: wire counts do not bound heap usage or
  ## work in custom codecs. Writers have separate format constraints.
  object
    maxDepth*: int = 128
    maxItems*: int = high(int)
    maxTotalItems*: int = high(int)
    maxStringBytes*: int = high(int)
    maxBinaryBytes*: int = high(int)
    maxInputBytes*: int = high(int)

const DefaultDecodeLimits* = DecodeLimits()
  ## Depth 128; other bounds are `high(int)`.
  ## Use finite byte and item budgets for untrusted input. Adapters can have
  ## stricter defaults: start from `DefaultPostcardLimits` to retain its total
  ## item ceiling.

func checkLimits*(limits: DecodeLimits) {.raises: SerdeFailure.} =
  ## Reject negative limits with `invalidValue`, even on empty input. Zero allows only zero.
  if limits.maxDepth < 0 or limits.maxItems < 0 or limits.maxTotalItems < 0 or
      limits.maxStringBytes < 0 or limits.maxBinaryBytes < 0 or limits.maxInputBytes < 0:
    reject(invalidValue, "negative decode limit")
