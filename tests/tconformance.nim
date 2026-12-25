import sersir
import sersir/conformance
from packed import PackedWriter, PackedReader, reader

proc pack[T: Serializable[PackedWriter]](x: T): seq[byte] {.raises: SerdeFailure.} =
  var s = default(PackedWriter)
  serialize(s, x)
  result = s.finishWrite()
proc unpack[T: Deserializable[PackedReader]](input: openArray[byte]; t: typedesc[T]): T {.raises: SerdeFailure.} =
  var d = reader(input)
  let value = deserialize(d, T)
  d.finishRead()
  result = ensureMove(value)

let sample = @[1'u8, 2, 65, 10, 3, 1, 7, 0, 1, 11, 0]
checkWriter(pack, sample)
checkReader(unpack, sample, [1'u8], [1'u8, 0], [1'u8, 2, 1, 128])
checkRoundTrips(pack, unpack)
let rawBytes = @[3'u8, 0, 128, 255]
checkBytesWriter(pack, rawBytes)
checkBytesReader(unpack, rawBytes)

include named
from sersir/keys import matchField, matchKey

proc nextMatchedField*(d: var Named; index: RecordPosition; names: openArray[string]; expected: SpellingHint;
    plan: openArray[KeyPlanEntry]; canSkip: bool): MatchedField {.raises: SerdeFailure.} =
  case d.nextField(index, names.len)
  of NameEnd(): return MatchEnd()
  of ByName(name):
    let hit = matchKey(name, names, plan)
    if hit.found: return MatchHit(spelling: hit.id)
    if canSkip:
      atPath(name): d.skipValue()
      return MatchSkipped()
    result = MatchUnknown(name: name)

proc readScript[T: Deserializable[Named]](input: sink Named; t: typedesc[T]): T {.raises: SerdeFailure.} =
  let value = deserialize(input, T)
  input.finishRead()
  result = ensureMove(value)

checkNamedReader(readScript, script(@["b", "a"], @[2, 1]),
  script(@["a", "a"], @[1, 2]), script(@["a"], @[1]), script(@["a/~"], @[1]))
checkSkip(readScript, script(@["extra", "a"], @[42, 1]))
checkFieldLookup(readScript, script(@["b", "a/~"], @[2, 1]))
checkFieldSkip(readScript, script(@["extra", "a"], @[42, 1]))
