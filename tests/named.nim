## Scripted event reader: the model sees names, not an actual text format.
## Field and scalar events are supplied in consumption order. No fast path.
import sersir/protocol

type
  Named* = object
    keys: seq[string]
    numbers: seq[int]
    keyPos, valuePos: int
    skipped*: int

func script*(keys: sink seq[string]; numbers: sink seq[int]): Named =
  Named(keys: keys, numbers: numbers)
proc namedFields*(d: Named) = discard
proc openRecord*(d: var Named) = discard
proc nextField*(d: var Named; index, count: int): FieldKey =
  if d.keyPos == d.keys.len: return NoField()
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
proc readString*(d: var Named): string {.raises: SerdeFailure.} = reject(wrongType, "not text")
proc readBool*(d: var Named): bool {.raises: SerdeFailure.} = reject(wrongType, "not bool")
proc readPresence*(d: var Named): bool = true
proc openSeq*(d: var Named): int {.raises: SerdeFailure.} = reject(wrongType, "not a sequence")
proc nextElement*(d: var Named; index, count: int): bool = false
proc closeSeq*(d: var Named) = discard
proc finishRead*(d: var Named) {.raises: SerdeFailure.} =
  if d.valuePos != d.numbers.len: reject(trailingData, "unused event")

# Capture names only. Check both the announced record size and every ordinal.
type KeyWriter* = object
  width: int
  keys: seq[string]
proc namedFields*(s: KeyWriter) = discard
proc writeBool*(s: var KeyWriter; x: bool) = discard
proc writeInt*(s: var KeyWriter; x: int64) = discard
proc writeString*(s: var KeyWriter; x: string) = discard
proc writePresence*(s: var KeyWriter; x: bool) = discard
proc beginSeq*(s: var KeyWriter; n: int) = discard
proc writeElement*(s: var KeyWriter; i: int) = discard
proc endSeq*(s: var KeyWriter) = discard
proc beginRecord*(s: var KeyWriter; n: int) = s.width = n
proc writeField*(s: var KeyWriter; i: int; name: string) {.raises: SerdeFailure.} =
  if i != s.keys.len: reject(invalidValue, "wrong field index")
  s.keys.add name
proc endRecord*(s: var KeyWriter) {.raises: SerdeFailure.} =
  if s.keys.len != s.width: reject(invalidValue, "wrong field count")
proc finishWrite*(s: var KeyWriter): seq[string] = move(s.keys)
