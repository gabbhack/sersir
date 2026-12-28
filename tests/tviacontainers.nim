## Positive controls for R2 (via D2+ privacy & opaque with(C) & local-only via)
## and R3 (symbol-based stdlib Table/Opt vs user-defined Table/Opt models).
import std/[assertions, opt, tables]
import sersir, sersir/maps, checkcalls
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

type
  HiddenLocal {.serde.} = object
    id*: int
    cache: int

  # Local-only private models may still use via(HiddenLocal) without owner policy.
  LocalFieldEnv {.serde.} = object
    data* {.via(HiddenLocal).}: int
  LocalWholeEnv {.serde(via(HiddenLocal)).} = object
    data*: int

  # Manual with(C) remains opaque on public boundaries even for types with private fields.
  OpaqueCodec = object
  PublicWithField* {.serde.} = object
    data* {.with(OpaqueCodec).}: HiddenLocal
  PublicWithWhole* {.serde(with(OpaqueCodec)).} = object
    data*: HiddenLocal

  # Public via(W) succeeds when W declares an explicit owner policy.
  WireSkipPrivate {.serde(skipPrivate).} = object
    id*: int
    cache: int
  WireSkipped {.serde.} = object
    id*: int
    cache {.skipped, defaultValue: 7.}: int
  WireIncluded {.serde.} = object
    id*: int
    cache {.included.}: int

  PublicViaSkipPrivate* {.serde.} = object
    data* {.via(WireSkipPrivate).}: int
  PublicViaSkipped* {.serde(via(WireSkipped)).} = object
    data*: int
  PublicViaIncluded* {.serde.} = object
    data* {.via(WireIncluded).}: int
  PublicViaSeq* {.serde.} = object
    items* {.via(seq[WireSkipPrivate]).}: int

func toWire(x: int; w: typedesc[HiddenLocal]): HiddenLocal = HiddenLocal(id: x, cache: 9)
func fromWire(x: HiddenLocal; t: typedesc[int]): int = x.id
func toWire(x: LocalWholeEnv; w: typedesc[HiddenLocal]): HiddenLocal = HiddenLocal(id: x.data, cache: 9)
func fromWire(x: HiddenLocal; t: typedesc[LocalWholeEnv]): LocalWholeEnv = LocalWholeEnv(data: x.id)

proc serialize[S: Serializer](s: var S; x: HiddenLocal; c: typedesc[OpaqueCodec]) {.raises: SerdeFailure.} =
  serialize(s, x.id)
proc deserialize[D: Deserializer](d: var D; t: typedesc[HiddenLocal]; c: typedesc[OpaqueCodec]): HiddenLocal
    {.raises: SerdeFailure.} =
  HiddenLocal(id: deserialize(d, int), cache: 0)
proc serialize[S: Serializer](s: var S; x: PublicWithWhole; c: typedesc[OpaqueCodec]) {.raises: SerdeFailure.} =
  serialize(s, x.data.id)
proc deserialize[D: Deserializer](d: var D; t: typedesc[PublicWithWhole]; c: typedesc[OpaqueCodec]): PublicWithWhole
    {.raises: SerdeFailure.} =
  PublicWithWhole(data: HiddenLocal(id: deserialize(d, int), cache: 0))

func toWire(x: int; w: typedesc[WireSkipPrivate]): WireSkipPrivate = WireSkipPrivate(id: x, cache: 9)
func fromWire(x: WireSkipPrivate; t: typedesc[int]): int = x.id
func toWire(x: PublicViaSkipped; w: typedesc[WireSkipped]): WireSkipped = WireSkipped(id: x.data, cache: 9)
func fromWire(x: WireSkipped; t: typedesc[PublicViaSkipped]): PublicViaSkipped = PublicViaSkipped(data: x.id + x.cache)
func toWire(x: int; w: typedesc[WireIncluded]): WireIncluded = WireIncluded(id: x, cache: x * 2)
func fromWire(x: WireIncluded; t: typedesc[int]): int = x.id + x.cache
func toWire(x: int; w: typedesc[seq[WireSkipPrivate]]): seq[WireSkipPrivate] =
  @[WireSkipPrivate(id: x, cache: 5)]
func fromWire(x: seq[WireSkipPrivate]; t: typedesc[int]): int =
  if x.len > 0: x[0].id else: 0

block r2LocalViaAllowed:
  var w1 = PackedWriter()
  let b1 = must(encode(w1, LocalFieldEnv(data: 4)))
  assert b1 == @[4'u8, 9]
  var r1 = reader(b1)
  assert must(decode(r1, LocalFieldEnv)).data == 4

  var w2 = PackedWriter()
  let b2 = must(encode(w2, LocalWholeEnv(data: 6)))
  assert b2 == @[6'u8, 9]
  var r2 = reader(b2)
  assert must(decode(r2, LocalWholeEnv)).data == 6

block r2OpaqueWithAllowed:
  var w1 = PackedWriter()
  let b1 = must(encode(w1, PublicWithField(data: HiddenLocal(id: 11, cache: 99))))
  assert b1 == @[11'u8]
  var r1 = reader(b1)
  assert must(decode(r1, PublicWithField)).data.id == 11

  var w2 = PackedWriter()
  let b2 = must(encode(w2, PublicWithWhole(data: HiddenLocal(id: 12, cache: 99))))
  assert b2 == @[12'u8]
  var r2 = reader(b2)
  assert must(decode(r2, PublicWithWhole)).data.id == 12

block r2PublicViaWithPolicyAllowed:
  var w1 = PackedWriter()
  let b1 = must(encode(w1, PublicViaSkipPrivate(data: 3)))
  assert b1 == @[3'u8]
  var r1 = reader(b1)
  assert must(decode(r1, PublicViaSkipPrivate)).data == 3

  var w2 = PackedWriter()
  let b2 = must(encode(w2, PublicViaSkipped(data: 5)))
  assert b2 == @[5'u8]
  var r2 = reader(b2)
  assert must(decode(r2, PublicViaSkipped)).data == 12

  var w3 = PackedWriter()
  let b3 = must(encode(w3, PublicViaIncluded(data: 4)))
  assert b3 == @[4'u8, 8]
  var r3 = reader(b3)
  assert must(decode(r3, PublicViaIncluded)).data == 12

  var w4 = PackedWriter()
  let b4 = must(encode(w4, PublicViaSeq(items: 7)))
  assert b4 == @[1'u8, 7]
  var r4 = reader(b4)
  assert must(decode(r4, PublicViaSeq)).items == 7

# R3 positive controls: real std/tables.Table[string, GoodModel], std/opt.Opt[GoodModel],
# and a user-defined paired Table[T] model.
type
  GoodModel* {.serde.} = object
    v*: int
  Table*[T] {.serde.} = object
    value*: T
  StdContainerHost* {.serde.} = object
    entries*: tables.Table[string, GoodModel]
    maybe*: Opt[GoodModel]
    userTable*: Table[int]

block r3StdContainersPositive:
  var entries = initTable[string, GoodModel]()
  entries["a"] = GoodModel(v: 13)
  let host = StdContainerHost(entries: entries, maybe: some(GoodModel(v: 21)), userTable: Table[int](value: 34))
  var w = PackedWriter()
  let bytes = must(encode(w, host))
  var r = reader(bytes)
  let decoded = must(decode(r, StdContainerHost))
  assert decoded.entries.len == 1
  assert decoded.entries.getOrDefault("a").v == 13
  assert decoded.userTable.value == 34
  case decoded.maybe
  of Some(m): assert m.v == 21
  of None(): assert false
