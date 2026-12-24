## Same small positional fixture, with optional heterogeneous map framing.
import checkcalls
import sersir/maps
import std/[tables, assertions]
include packed

proc beginMap*(s: var PackedWriter; n: int) {.raises: SerdeFailure.} = s.beginSeq(n)
proc writeKey*(s: var PackedWriter; i: PairPosition) = s.data.add 0xfa'u8
proc writeValue*(s: var PackedWriter; i: PairPosition) = s.data.add 0xfb'u8
proc endMap*(s: var PackedWriter) = s.data.add 0xfc'u8
proc openMap*(d: var PackedReader): ContainerSize {.raises: SerdeFailure.} = d.openSeq()
proc nextKey*(d: var PackedReader; i: PairPosition; n: ContainerSize): bool {.raises: SerdeFailure.} =
  if int(i) >= n.exactSize(): return false
  if d.readInt() != 0xfa: reject(invalidSyntax, "expected key")
  result = true
proc nextValue*(d: var PackedReader; i: PairPosition) {.raises: SerdeFailure.} =
  if d.readInt() != 0xfb: reject(invalidSyntax, "expected value")
proc closeMap*(d: var PackedReader) {.raises: SerdeFailure.} =
  if d.readInt() != 0xfc: reject(invalidSyntax, "expected end")

type Counts = Table[int, seq[int]]
proc writeMap*(w: var PackedWriter; xs: Counts) = panic "writeMap"
proc readMap*(d: var PackedReader; t: typedesc[Counts]): Counts = panic "readMap"
proc readKey*(d: var PackedReader; xs: Counts): int = panic "readKey"
var counts = initTable[int, seq[int]]()
counts[5] = @[1, 2]
var w = default(PackedWriter)
let buf = must(encode(w, counts))
assert buf == @[1'u8, 250, 5, 251, 2, 1, 2, 252]
var d = reader(buf)
assert must(decode(d, Counts)).getOrDefault(5, @[]) == @[1, 2]
let bad = [1'u8, 250, 5, 0, 0, 252]
var marker = reader(bad)
assert rejected(decode(marker, Counts)).path == "/0/value"
let twice = [2'u8, 250, 5, 251, 0, 250, 5, 251, 0, 252]
var duplicate = reader(twice)
let e = rejected(decode(duplicate, Counts))
assert e.kind == duplicateField and e.path == "/1/key"
var negative = default(PackedWriter)
var badKey = initTable[int, seq[int]]()
badKey[-1] = @[]
assert rejected(encode(negative, badKey)).path == "/0/key"

import sersir/conformance
proc pack[T: Serializable[PackedWriter]](x: T): seq[byte] {.untyped, raises: SerdeFailure.} =
  var s = default(PackedWriter)
  result = encode(s, x)
proc unpack[T: Deserializable[PackedReader]](input: openArray[byte]; t: typedesc[T]): T {.untyped,
    raises: SerdeFailure.} =
  var d = reader(input)
  result = decode(d, T)
let one = @[1'u8, 250, 5, 251, 2, 1, 2, 252]
checkMapWriter(pack, one)
checkMapReader(unpack, one, twice)

# A manual codec knows only the base contract. Map framing must still work.
type WrappedCounts = distinct Counts
proc serialize*[S: Serializer](s: var S; x: WrappedCounts) {.raises: SerdeFailure.} = serialize(s, Counts(x))
proc deserialize*[D: Deserializer](r: var D; t: typedesc[WrappedCounts]): WrappedCounts {.raises: SerdeFailure.} = WrappedCounts(
    deserialize(r, Counts))
var wrappedWriter = default(PackedWriter)
assert must(encode(wrappedWriter, WrappedCounts(counts))) == buf
var wrappedReader = reader(buf)
assert Counts(must(decode(wrappedReader, WrappedCounts))).getOrDefault(5, @[]) == @[1, 2]
