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
proc contains*[K, V](t: Counts; k: int): bool = false
proc contains*(t: Counts; k: int): bool = false
proc hasKeyOrPut*(t: var Counts; k: int; v: seq[int]): bool = true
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

# Decoding into either kind of table transfers ownership to std/tables.
import named

type Ticket = object
  id: int
proc `=copy`(dest: var Ticket; src: Ticket) {.error.}
proc `=dup`(src: Ticket): Ticket {.error.}
proc deserialize*[D: Deserializer](d: var D; t: typedesc[Ticket]): Ticket {.raises: SerdeFailure.} =
  Ticket(id: int(d.readInt()))

var namedInput = script(@["a", "b"], @[12, 13])
let byName = must(decode(namedInput, Table[string, Ticket]))
var mapInput = reader([1'u8, 250, 5, 251, 42, 252])
let byKey = must(decode(mapInput, Table[int, Ticket]))
try:
  assert byName.len == 2 and byName["a"].id == 12 and byName["b"].id == 13
  assert byKey.len == 1 and byKey[5].id == 42
except ErrorCode: panic "missing decoded key"

# Import only the type: the model module also defines an optSome overload.
from mapmodel import Amount
import std/opt

# The decoder can also provide overloads with the plugin entry point names.
proc tableLookup*(inst: typedesc[(PackedReader, )]; t: Table[Amount, int]; key: Amount): bool = false
proc tableStore*(inst: typedesc[(Named, )]; t: var Table[string, Amount]; key: string; v: Amount) = discard

# Even matching tuple signatures must not shadow the plugin at instantiation.
proc tableLookup*(inst: typedesc[(PackedReader, )]; args: (Table[Amount, int], Amount)): bool = false
proc tableStore*(inst: typedesc[(Named, )]; args: (Table[string, Amount], string, Amount)) = discard
proc optSome*(inst: typedesc[(PackedReader, )]; args: (Amount, )): Opt[Amount] = none[Amount]()

var optional = reader([1'u8, 41])
let present = must(decode(optional, Opt[Amount]))
assert present.isSome and int(present.get(Amount(0))) == 41
# Truncate after the second key to check duplicate error precedence.
var dupeKey = reader([2'u8, 250, 5, 251, 21, 250, 5])
let collision = rejected(decode(dupeKey, Table[Amount, int]))
assert collision.kind == duplicateField and collision.path == "/1/key"
var amounts = script(@["a", "b"], @[21, 22])
let decoded = must(decode(amounts, Table[string, Amount]))
assert decoded.len == 2 and int(decoded.getOrDefault("a")) == 21 and int(decoded.getOrDefault("b")) == 22
