## Scripted event reader: the model sees names, not an actual text format.
## Field and scalar events are supplied in consumption order. No fast path.
import sersir/protocol

type
  Named* = object
    keys, texts: seq[string]
    numbers: seq[int]
    keyPos, textPos, valuePos: int
    skipped*: int

func script*(keys: sink seq[string]; numbers: sink seq[int]; texts: sink seq[string] = @[]): Named =
  Named(keys: keys, numbers: numbers, texts: texts)
func recordMode*(d: Named): NamedLayout = NamedLayout()
proc openRecord*(d: var Named) = discard
proc nextField*(d: var Named; index: RecordPosition; count: int): NamedField =
  if d.keyPos == d.keys.len: return NameEnd()
  result = ByName(name: d.keys[d.keyPos])
  inc d.keyPos
proc closeRecord*(d: var Named) = discard
proc readInt*(d: var Named): int64 {.raises: SerdeFailure.} =
  if d.valuePos == d.numbers.len: reject(invalidSyntax, "expected number")
  result = int64(d.numbers[d.valuePos])
  inc d.valuePos
proc skipValue*(d: var Named) {.raises: SerdeFailure.} =
  inc d.skipped
  discard d.readInt()
proc readString*(d: var Named): string {.raises: SerdeFailure.} =
  if d.textPos == d.texts.len: reject(wrongType, "not text")
  result = d.texts[d.textPos]
  inc d.textPos
proc readBool*(d: var Named): bool {.raises: SerdeFailure.} = reject(wrongType, "not bool")
proc readPresence*(d: var Named): bool = true
proc openSeq*(d: var Named): ContainerSize {.raises: SerdeFailure.} = reject(wrongType, "not a sequence")
proc nextElement*(d: var Named; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(d: var Named) = discard
proc finishRead*(d: var Named) {.raises: SerdeFailure.} =
  if d.valuePos != d.numbers.len or d.textPos != d.texts.len: reject(trailingData, "unused event")

# Capture names only. Check both the announced record size and every ordinal.
type KeyWriter* = object
  frames: seq[tuple[width, index: int]]
  keys: seq[string]
func recordMode*(s: KeyWriter): NamedLayout = NamedLayout()
proc writeBool*(s: var KeyWriter; x: bool) = discard
proc writeInt*(s: var KeyWriter; x: int64) = discard
proc writeString*(s: var KeyWriter; x: string) = discard
proc writePresence*(s: var KeyWriter; x: bool) = discard
proc beginSeq*(s: var KeyWriter; n: int) = discard
proc writeElement*(s: var KeyWriter; i: ElementPosition) = discard
proc endSeq*(s: var KeyWriter) = discard
proc beginRecord*(s: var KeyWriter; n: int) = s.frames.add (width: n, index: 0)
proc writeField*(s: var KeyWriter; i: RecordPosition; name: string) {.raises: SerdeFailure.} =
  if int(i) != s.frames[^1].index: reject(invalidValue, "wrong field index")
  inc s.frames[^1].index
  s.keys.add name
proc endRecord*(s: var KeyWriter) {.raises: SerdeFailure.} =
  let frame = s.frames.pop()
  if frame.index != frame.width: reject(invalidValue, "wrong field count")
proc finishWrite*(s: var KeyWriter): seq[string] = move(s.keys)
