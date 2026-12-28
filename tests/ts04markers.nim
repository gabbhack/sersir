## S04 comprehensive core tests (A11, A12, A48, A49, A55, A58, A71, A111).
import checkcalls
import std/[assertions, opt]
import sersir, named, packed
import s04bridge
from s04other import otherMakeCalls

# A12: client competing factory returning 99 (must NEVER override owner 19 or other 5).
proc make*(): int = 99

# A55: client declares a type named `skipPrivate` (must NEVER break owner's `{.serde(skipPrivate).}`).
type skipPrivate = object
  dummy: int

# ---------------------------------------------------------------------------
# A11: external type via field codec, nominal wrapper, and manual overloads
# ---------------------------------------------------------------------------
type
  OpaqueCodec = object
  WrapOpaque {.serde.} = object
    inner {.with(OpaqueCodec).}: OpaquePrivate
  NominalOpaque {.serde.} = object
    number: int
    secret: int

proc serialize*[S: Serializer](s: var S; v: OpaquePrivate; c: typedesc[OpaqueCodec]) {.raises: SerdeFailure.} =
  serialize(s, v.number)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[OpaquePrivate]; c: typedesc[
    OpaqueCodec]): OpaquePrivate {.raises: SerdeFailure.} =
  makeOpaque(deserialize(d, int), 0)

proc testA11() =
  when OpaquePrivate is Serializable[PackedWriter]:
    {.error: "unmarked external type must not be automatically serializable".}
  when OpaquePrivate is Deserializable[PackedReader]:
    {.error: "unmarked external type must not be automatically deserializable".}
  var w = default(PackedWriter)
  let bytes = must(encode(w, WrapOpaque(inner: makeOpaque(14, 9))))
  assert bytes == @[14'u8]
  var r = reader(bytes)
  let back = must(decode(r, WrapOpaque))
  assert back.inner.number == 14 and opaqueSecret(back.inner) == 0

  var nw = default(PackedWriter)
  assert must(encode(nw, NominalOpaque(number: 3, secret: 4))) == @[3'u8, 4]
  var nr = reader(@[3'u8, 4])
  let nom = must(decode(nr, NominalOpaque))
  assert nom.number == 3 and nom.secret == 4

# ---------------------------------------------------------------------------
# A12: owner-bound factories (19 and 5, never client 99) inside Box[T]
# ---------------------------------------------------------------------------
proc testA12() =
  ownerMakeCalls = 0
  otherMakeCalls = 0
  var emptyPair = script(@[], @[])
  let pair = must(decode(emptyPair, OwnedPair))
  assert pair.localVal == 19 and pair.otherVal == 5
  assert ownerMakeCalls == 1 and otherMakeCalls == 1

  # Nested inside Box[OwnedPair]: base-first field order is (otherVal=5, localVal=19, tag=19).
  var emptyTagIn = script(@["item"], @[1])
  let emptyTag = must(decode(emptyTagIn, Box[int]))
  assert emptyTag.item == 1 and emptyTag.tag == 19 and ownerMakeCalls == 2
  var fullPacked = reader(@[5'u8, 19, 19])
  let boxFull = must(decode(fullPacked, Box[OwnedPair]))
  assert boxFull.item.localVal == 19 and boxFull.item.otherVal == 5 and boxFull.tag == 19
  var wPacked = default(PackedWriter)
  assert must(encode(wPacked, boxFull)) == @[5'u8, 19, 19]

# ---------------------------------------------------------------------------
# A48 / A49 / A58: 3-module stand (owner -> bridge -> client) on grouped markers
# ---------------------------------------------------------------------------
proc testA48A58() =
  # included private field: written & independently decoded through bridge, accessed via owner API.
  var kwInc = default(KeyWriter)
  assert must(encode(kwInc, makeModelIncluded(7, 5))) == @["number", "secret"]
  var wInc = default(PackedWriter)
  assert must(encode(wInc, makeModelIncluded(7, 5))) == @[7'u8, 5]
  var rInc = reader(@[7'u8, 5])
  let incVal = must(decode(rInc, ModelIncluded))
  assert incVal.number == 7 and secretValue(incVal) == 5

  # skipped with defaultValue: 19 -> no outgoing key, incoming "secret": 5 does NOT change 19.
  var kwSkip = default(KeyWriter)
  assert must(encode(kwSkip, makeModelSkipped(7, 5))) == @["number"]
  var inWithSecret = script(@["number", "secret"], @[7, 5])
  let sk1 = must(decode(inWithSecret, ModelSkipped))
  assert sk1.number == 7 and secretValue(sk1) == 19
  var inNoSecret = script(@["number"], @[7])
  let sk2 = must(decode(inNoSecret, ModelSkipped))
  assert sk2.number == 7 and secretValue(sk2) == 19

  # skipPrivate on owner type -> no outgoing key, default 19 restored even when "secret": 5 arrives.
  var kwPriv = default(KeyWriter)
  assert must(encode(kwPriv, makeModelSkipPrivate(7, 5))) == @["number"]
  var inPrivWithSecret = script(@["number", "secret"], @[7, 5])
  let sp1 = must(decode(inPrivWithSecret, ModelSkipPrivate))
  assert sp1.number == 7 and secretValue(sp1) == 19
  var inPrivAbsent = script(@["number"], @[7])
  let sp2 = must(decode(inPrivAbsent, ModelSkipPrivate))
  assert sp2.number == 7 and secretValue(sp2) == 19

  # A49 / A08 control: client alias pragmas on an already-marked foreign type NEVER alter
  # the owner's schema (neither silently dropping `included` fields nor changing naming).
  type
    ClientAliasSkip {.serde(skipPrivate).} = ModelIncluded
    ClientAliasRename {.renameAll(SnakeCase).} = OwnedPair
  var kwAliasSkip = default(KeyWriter)
  let mAlias: ClientAliasSkip = makeModelIncluded(7, 5)
  assert must(encode(kwAliasSkip, mAlias)) == @["number", "secret"]
  var kwAliasRename = default(KeyWriter)
  let pAlias: ClientAliasRename = OwnedPair(otherVal: 5, localVal: 19)
  assert must(encode(kwAliasRename, pAlias)) == @["otherVal", "localVal"]

  # Positive control: exported field without `included` allows direct read & constructor in client.
  let ctrl = ModelExportedControl(number: 7, secret: 5)
  assert ctrl.number == 7 and ctrl.secret == 5
  var wCtrl = default(PackedWriter)
  assert must(encode(wCtrl, ctrl)) == @[7'u8, 5]
  var rCtrl = reader(@[7'u8, 5])
  let ctrlBack = must(decode(rCtrl, ModelExportedControl))
  assert ctrlBack.number == 7 and ctrlBack.secret == 5

# ---------------------------------------------------------------------------
# A55: client type named `skipPrivate` does not affect owner or local `{.serde(skipPrivate).}`
# ---------------------------------------------------------------------------
type LocalSkipModel {.serde(skipPrivate).} = object
  pubId*: int
  privVal {.defaultValue: 23.}: int

proc testA55() =
  let clientDummy = skipPrivate(dummy: 999)
  assert clientDummy.dummy == 999

  var kw1 = default(KeyWriter)
  assert must(encode(kw1, makeSkipPrivateModel(4, 88))) == @["id"]
  var r1 = script(@["id", "hidden"], @[4, 55])
  let got1 = must(decode(r1, SkipPrivateModel))
  assert got1.id == 4 and hiddenValue(got1) == 11

  var kw2 = default(KeyWriter)
  assert must(encode(kw2, LocalSkipModel(pubId: 6, privVal: 99))) == @["pubId"]
  var r2 = script(@["pubId", "privVal"], @[6, 44])
  let got2 = must(decode(r2, LocalSkipModel))
  assert got2.pubId == 6 and got2.privVal == 23

# ---------------------------------------------------------------------------
# A71: multi-option grouped markers, one-way adapters, dropped marker check, PAIR repeat
# ---------------------------------------------------------------------------
type
  OnlyWriter = object
    keys: seq[string]
    ints: seq[int64]
  OnlyReader = object
    keys: seq[string]
    ints: seq[int64]
    pos, intPos: int

func recordMode*(w: OnlyWriter): NamedLayout = NamedLayout()
proc writeBool*(w: var OnlyWriter; v: bool) = w.ints.add ord(v)
proc writeInt*(w: var OnlyWriter; v: int64) = w.ints.add v
proc writeString*(w: var OnlyWriter; v: string) = discard
proc writePresence*(w: var OnlyWriter; present: bool) = w.ints.add ord(present)
proc beginSeq*(w: var OnlyWriter; count: int) = discard
proc writeElement*(w: var OnlyWriter; index: ElementPosition) = discard
proc endSeq*(w: var OnlyWriter) = discard
proc beginRecord*(w: var OnlyWriter; count: int) = discard
proc writeField*(w: var OnlyWriter; index: RecordPosition; name: string) = w.keys.add name
proc endRecord*(w: var OnlyWriter) = discard
proc finishWrite*(w: var OnlyWriter): seq[string] = result = w.keys

func recordMode*(r: OnlyReader): NamedLayout = NamedLayout()
proc readBool*(r: var OnlyReader): bool {.raises: SerdeFailure.} =
  if r.intPos >= r.ints.len: reject(wrongType, "expected bool")
  result = r.ints[r.intPos] != 0
  inc r.intPos
proc readInt*(r: var OnlyReader): int64 {.raises: SerdeFailure.} =
  if r.intPos >= r.ints.len: reject(wrongType, "expected int")
  result = r.ints[r.intPos]
  inc r.intPos
proc readString*(r: var OnlyReader): string {.raises: SerdeFailure.} = ""
proc readPresence*(r: var OnlyReader): bool {.raises: SerdeFailure.} = r.readBool()
proc openSeq*(r: var OnlyReader): ContainerSize = ExactCount(length: 0)
proc nextElement*(r: var OnlyReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(r: var OnlyReader) = discard
proc openRecord*(r: var OnlyReader) = discard
proc nextField*(r: var OnlyReader; index: RecordPosition; count: int): NamedField =
  if r.pos >= r.keys.len: return NameEnd()
  result = ByName(name: r.keys[r.pos])
  inc r.pos
proc closeRecord*(r: var OnlyReader) = discard
proc skipValue*(r: var OnlyReader) =
  if r.intPos < r.ints.len: inc r.intPos
proc finishRead*(r: var OnlyReader) = discard

when OnlyWriter is Deserializer: {.error: "OnlyWriter must not satisfy Deserializer".}
when OnlyReader is Serializer: {.error: "OnlyReader must not satisfy Serializer".}

func isZero(x: int): bool = x == 0

type
  MultiSerde {.serde(renameAll(SnakeCase), skipPrivate, denyUnknownFields).} = object
    userId*: int
    secret {.defaultValue: 7.}: int

  MultiOut {.serialize(renameAll(SnakeCase), skipPrivate).} = object
    userId*: int
    count* {.skipSerializeIf(isZero).}: int
    secret: int

  MultiIn {.deserialize(renameAll(SnakeCase), denyUnknownFields, defaultValue(13)).} = object
    userId*: int
    ignored* {.skipDeserializing.}: int

  # Nimony 0.6.5 drops a second custom pragma on a type: verify dropped marker is NOT processed.
  DropSecondSer {.serialize, deserialize.} = object
    id*: int
  DropSecondDes {.deserialize, serialize.} = object
    id*: int

proc testA71() =
  when MultiOut is Deserializable[OnlyReader]:
    {.error: "write-only model must not generate reader".}
  when MultiIn is Serializable[OnlyWriter]:
    {.error: "read-only model must not generate writer".}
  when DropSecondSer is Deserializable[OnlyReader]:
    {.error: "dropped deserialize marker must not be treated as processed".}
  when DropSecondDes is Serializable[OnlyWriter]:
    {.error: "dropped serialize marker must not be treated as processed".}

  var ow1 = OnlyWriter()
  assert must(encode(ow1, MultiSerde(userId: 5, secret: 99))) == @["user_id"] and ow1.ints == @[5'i64]
  var or1 = OnlyReader(keys: @["user_id"], ints: @[5'i64])
  let ms = must(decode(or1, MultiSerde))
  assert ms.userId == 5 and ms.secret == 7
  var orBad = OnlyReader(keys: @["extra"], ints: @[1'i64])
  assert rejected(decode(orBad, MultiSerde)).kind == unknownField

  var ow2 = OnlyWriter()
  assert must(encode(ow2, MultiOut(userId: 8, count: 0, secret: 4))) == @["user_id"]
  var ow3 = OnlyWriter()
  assert must(encode(ow3, MultiOut(userId: 8, count: 2, secret: 4))) == @["user_id", "count"]

  var or2 = OnlyReader(keys: @["ignored"], ints: @[99'i64])
  let mi = must(decode(or2, MultiIn))
  assert mi.userId == 13 and mi.ignored == 13

# ---------------------------------------------------------------------------
# A111: generic ref object, inherited base, nested when, finite non-nil, nil rejection
# ---------------------------------------------------------------------------
type
  RefTree[T] {.serde.} = ref object
    value: T
    next: Opt[RefTree[T]]

  RefHolder {.serde.} = object
    child: RefDerived[int]
    empty: EmptyRef
    maybe: Opt[RefDerived[int]]

proc testA111() =
  # Finite non-nil inherited generic ref object with nested `when` (int arm & string arm).
  let dInt = RefDerived[int](baseId: 10, payload: 20, intTag: 30, label: "ok")
  var kwInt = default(KeyWriter)
  assert must(encode(kwInt, dInt)) == @["base_id", "payload", "int_tag", "label"]
  var pwInt = default(PackedWriter)
  let intBytes = must(encode(pwInt, dInt))
  assert intBytes == @[10'u8, 20, 30, 2, 111, 107]
  var prInt = reader(intBytes)
  let dIntBack = must(decode(prInt, RefDerived[int]))
  assert cast[pointer](dIntBack) != nil and dIntBack.baseId == 10 and dIntBack.payload == 20 and
      dIntBack.intTag == 30 and dIntBack.label == "ok"

  let dStr = RefDerived[string](baseId: 1, payload: "hi", textTag: "t", label: "z")
  var kwStr = default(KeyWriter)
  assert must(encode(kwStr, dStr)) == @["base_id", "payload", "text_tag", "label"]
  var pwStr = default(PackedWriter)
  let strBytes = must(encode(pwStr, dStr))
  var prStr = reader(strBytes)
  let dStrBack = must(decode(prStr, RefDerived[string]))
  assert cast[pointer](dStrBack) != nil and dStrBack.baseId == 1 and dStrBack.payload == "hi" and
      dStrBack.textTag == "t" and dStrBack.label == "z"

  # Finite recursive ref tree with Opt[RefTree[T]].
  let leaf = RefTree[int](value: 2, next: none[RefTree[int]]())
  let root = RefTree[int](value: 1, next: some(leaf))
  var pwTree = default(PackedWriter)
  let treeBytes = must(encode(pwTree, root))
  assert treeBytes == @[1'u8, 1, 2, 0]
  var prTree = reader(treeBytes)
  let treeBack = must(decode(prTree, RefTree[int]))
  assert treeBack.value == 1 and treeBack.next.isSome
  let leafBack = treeBack.next.get(RefTree[int](value: 0, next: none[RefTree[int]]()))
  assert leafBack.value == 2 and leafBack.next.isNone

  # nil ref object without explicit optionality -> controlled SerdeFailure (invalidValue), NOT empty object / crash.
  let nilDerived = cast[RefDerived[int]](nil)
  var wNil1 = default(PackedWriter)
  let err1 = rejected(encode(wNil1, nilDerived))
  assert err1.kind == invalidValue and err1.path == ""

  let nilEmpty = cast[EmptyRef](nil)
  var wNil2 = default(KeyWriter)
  let err2 = rejected(encode(wNil2, nilEmpty))
  assert err2.kind == invalidValue and err2.path == ""

  # Nested nil field reports exact field path.
  let holderBadChild = RefHolder(child: nilDerived, empty: EmptyRef(), maybe: none[RefDerived[int]]())
  var wNil3 = default(PackedWriter)
  let err3 = rejected(encode(wNil3, holderBadChild))
  assert err3.kind == invalidValue and err3.path == "/child"

  let holderBadEmpty = RefHolder(child: dInt, empty: nilEmpty, maybe: none[RefDerived[int]]())
  var wNil4 = default(PackedWriter)
  let err4 = rejected(encode(wNil4, holderBadEmpty))
  assert err4.kind == invalidValue and err4.path == "/empty"

  # Opt[ref] with none succeeds; Opt[ref] with some(nil) fails cleanly at /maybe.
  let holderOk = RefHolder(child: dInt, empty: EmptyRef(), maybe: none[RefDerived[int]]())
  var wOk = default(PackedWriter)
  let okBytes = must(encode(wOk, holderOk))
  var rOk = reader(okBytes)
  let okBack = must(decode(rOk, RefHolder))
  assert okBack.child.baseId == 10 and cast[pointer](okBack.empty) != nil and okBack.maybe.isNone

  let holderSomeNil = RefHolder(child: dInt, empty: EmptyRef(), maybe: some(nilDerived))
  var wSomeNil = default(PackedWriter)
  let err5 = rejected(encode(wSomeNil, holderSomeNil))
  assert err5.kind == invalidValue and err5.path == "/maybe"

testA11()
testA12()
testA48A58()
testA55()
testA71()
testA111()
