## S21 structural export via flattenable (A26, A27, A50, A69, A82).
{.feature: "assumeSync".}
import checkcalls
import std/assertions
import sersir
import flattenowner
from named import Named, KeyWriter, script
from packed import PackedWriter, reader

# ---------------------------------------------------------------------------
# A69: Custom writer overload on Address for a specific adapter.
# Ordinary nested field uses the custom writer; flatten exports leaves directly
# and NEVER invokes the whole-child writer overload!
# ---------------------------------------------------------------------------
var manualAddressWrites = 0
var manualAddressReads = 0

type
  OverrideWriter = object
    keys: seq[string]
    texts: seq[string]
  OverrideReader = object
    keys: seq[string]
    texts: seq[string]
    kpos, tpos: int

func recordMode*(w: OverrideWriter): NamedLayout = NamedLayout()
proc writeBool*(w: var OverrideWriter; v: bool) = discard
proc writeInt*(w: var OverrideWriter; v: int64) = discard
proc writeString*(w: var OverrideWriter; v: string) = w.texts.add v
proc writePresence*(w: var OverrideWriter; present: bool) = discard
proc beginSeq*(w: var OverrideWriter; count: int) = discard
proc writeElement*(w: var OverrideWriter; index: ElementPosition) = discard
proc endSeq*(w: var OverrideWriter) = discard
proc beginRecord*(w: var OverrideWriter; count: int) = discard
proc writeField*(w: var OverrideWriter; index: RecordPosition; name: string) = w.keys.add name
proc endRecord*(w: var OverrideWriter) = discard
proc finishWrite*(w: var OverrideWriter): seq[string] = w.keys

func recordMode*(r: OverrideReader): NamedLayout = NamedLayout()
proc readBool*(r: var OverrideReader): bool {.raises: SerdeFailure.} = reject(wrongType, "bool")
proc readInt*(r: var OverrideReader): int64 {.raises: SerdeFailure.} = reject(wrongType, "int")
proc readString*(r: var OverrideReader): string {.raises: SerdeFailure.} =
  if r.tpos >= r.texts.len: reject(invalidSyntax, "eof")
  result = r.texts[r.tpos]
  inc r.tpos
proc readPresence*(r: var OverrideReader): bool = true
proc openSeq*(r: var OverrideReader): ContainerSize = ExactCount(length: 0)
proc nextElement*(r: var OverrideReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(r: var OverrideReader) = discard
proc openRecord*(r: var OverrideReader) = discard
proc nextField*(r: var OverrideReader; index: RecordPosition; count: int): NamedField =
  if r.kpos >= r.keys.len: return NameEnd()
  result = ByName(name: r.keys[r.kpos])
  inc r.kpos
proc closeRecord*(r: var OverrideReader) = discard
proc skipValue*(r: var OverrideReader) =
  if r.tpos < r.texts.len: inc r.tpos
proc finishRead*(r: var OverrideReader) = discard

proc serialize*(w: var OverrideWriter; a: Address) {.raises: SerdeFailure.} =
  inc manualAddressWrites
  w.writeString("MANUAL:" & a.postalCode & ":" & a.city)

proc deserialize*(r: var OverrideReader; t: typedesc[Address]): Address {.raises: SerdeFailure.} =
  inc manualAddressReads
  let s = r.readString()
  result = Address(postalCode: s, city: "manual")

type
  # A26 positive control: ordinary nested ClosedChild works without flattenable
  NormalClosed {.serde.} = object
    title: string
    closed: ClosedChild

  # A27 & A69: flattened Address vs ordinary nested Address
  UserFlat* {.serde(denyUnknownFields).} = object
    name*: string
    address* {.flatten.}: Address

  UserNested* {.serde(denyUnknownFields).} = object
    name*: string
    address*: Address

  # A50: cross-module flattening preserves owner's skipPrivate + defaultValue
  OwnerSkippedHost* {.serde.} = object
    id*: int
    part* {.flatten.}: WithPrivateSkip

  # A82: empty record, generic in shared part of native sum, inherited hierarchy
  RichSum* {.serde(renameAll(CamelCase)).} = object
    empty* {.flatten.}: EmptyPart
    meta* {.flatten.}: GenericMeta[int]
    info* {.flatten.}: DerivedInfo
    case
    of EventA: extra*: int
    of EventB: discard

proc testA26Control() =
  var kw = default(KeyWriter)
  assert must(encode(kw, NormalClosed(title: "ok", closed: ClosedChild(secretCode: "x")))) ==
      @["title", "closed", "secret_code"]

proc testA27AndA69() =
  # A27: flattened keys are postal_code & city (no /address segment); alias /zip works; missing -> /postal_code
  var dZip = OverrideReader(keys: @["name", "zip", "city"], texts: @["Ada", "10001", "NYC"])
  manualAddressReads = 0
  let u1 = must(decode(dZip, UserFlat))
  assert u1.name == "Ada" and u1.address.postalCode == "10001" and u1.address.city == "NYC"
  assert manualAddressReads == 0

  # Missing canonical key -> /postal_code (no /address)
  var dMiss = OverrideReader(keys: @["name", "city"], texts: @["Ada", "NYC"])
  let eMiss = rejected(decode(dMiss, UserFlat))
  assert eMiss.kind == missingField and eMiss.path == "/postal_code"

  # Leaf validator runs on alias spelling -> /zip
  var dBadVal = OverrideReader(keys: @["name", "zip", "city"], texts: @["Ada", "", "NYC"])
  let eBadVal = rejected(decode(dBadVal, UserFlat))
  assert eBadVal.kind == invalidValue and eBadVal.path == "/zip"

  # Parent denyUnknownFields rejects unknown key directly at root
  var dUnk = OverrideReader(keys: @["name", "postal_code", "city", "extra"], texts: @["Ada", "1", "B", "C"])
  let eUnk = rejected(decode(dUnk, UserFlat))
  assert eUnk.kind == unknownField and eUnk.path == "/extra"

  # A69: flatten NEVER calls manual whole-child writer; ordinary nested DOES call it (both directions)
  manualAddressWrites = 0
  var wf = OverrideWriter()
  assert must(encode(wf, u1)) == @["name", "postal_code", "city"]
  assert wf.texts == @["Ada", "10001", "NYC"] and manualAddressWrites == 0

  manualAddressWrites = 0
  var wn = OverrideWriter()
  assert must(encode(wn, UserNested(name: "Ada", address: u1.address))) == @["name", "address"]
  assert wn.texts == @["Ada", "MANUAL:10001:NYC"] and manualAddressWrites == 1

  manualAddressReads = 0
  var dn = OverrideReader(keys: @["name", "address"], texts: @["Ada", "99999"])
  let un = must(decode(dn, UserNested))
  assert un.name == "Ada" and un.address.postalCode == "99999" and un.address.city == "manual"
  assert manualAddressReads == 1

proc testA50() =
  # Owner's skipPrivate + defaultValue(19) preserved across module boundary
  let host = OwnerSkippedHost(id: 1, part: makeWithPrivateSkip("hi", 77))
  var kw = default(KeyWriter)
  assert must(encode(kw, host)) == @["id", "label"]
  var d = script(@["id", "label"], @[1], @["hi"])
  let dec = must(decode(d, OwnerSkippedHost))
  assert dec.id == 1 and dec.part.label == "hi" and cacheOf(dec.part) == 19

proc testA82() =
  # Empty record + generic in shared part of native sum + inherited base before derived
  let v = RichSum.EventA(
    empty: EmptyPart(),
    meta: GenericMeta[int](metaKey: 7),
    info: DerivedInfo(baseId: 11, derivedName: "ok"),
    extra: 22
  )
  var kw = default(KeyWriter)
  assert must(encode(kw, v)) == @["eventA", "meta_key", "base_id", "derived_name", "extra"]

  # Positional order proves base_id precedes derived_name and EmptyPart emits 0 slots
  var pw = default(PackedWriter)
  let raw = must(encode(pw, v))
  assert raw == @[0'u8, 7, 11, 2, byte('o'), byte('k'), 22]
  var pr = reader(raw)
  let dec = must(decode(pr, RichSum))
  case dec
  of EventA(ex):
    assert dec.meta.metaKey == 7 and dec.info.baseId == 11 and dec.info.derivedName == "ok" and ex == 22
  of EventB(): assert false

  # Alias and field validator preserved on inherited flattened record
  var dAlias = script(@["eventB", "mk", "base_id", "dn"], @[5, 9], @[""])
  let eVal = rejected(decode(dAlias, RichSum))
  assert eVal.kind == invalidValue and eVal.path == "/eventB/dn"

testA26Control()
testA27AndA69()
testA50()
testA82()
