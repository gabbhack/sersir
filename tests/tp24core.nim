## Regression tests for PR #24 audit items #2, #5, and #6:
## - #2: nil ref object with via(W) / with(C) fails with invalidValue before any
##       validator, converter, or codec runs.
## - #5: an explicit untagged discriminator key is rejected with invalidValue
##       under both default and denyUnknownFields, ordinary and flattened, direct and shared.
## - #6: internal tag collision checks only the active direction on one-sided models.
{.feature: "assumeSync".}
import checkcalls
import std/[assertions, opt]
import sersir
import sersir/plugin/markers
import named
from packed import PackedWriter, reader

# ---------------------------------------------------------------------------
# #2: nil ref object with via(W) and with(C)
# ---------------------------------------------------------------------------
var valCalls = 0
var toWireCalls = 0
var codecCalls = 0

proc checkViaRef(x: ViaRef) {.raises: SerdeFailure.}
proc checkWithRef(x: WithRef) {.raises: SerdeFailure.}

type
  RefTag = object
  ViaRef {.serde(via(int), validate(checkViaRef)).} = ref object
    n: int
  WithRef {.serde(with(RefTag), validate(checkWithRef)).} = ref object
    n: int
  RefHolder {.serde.} = object
    user: ViaRef
    child: WithRef

proc checkViaRef(x: ViaRef) {.raises: SerdeFailure.} =
  inc valCalls
  if cast[pointer](x) == nil or x.n < 0: reject(invalidValue, "bad ViaRef")

proc checkWithRef(x: WithRef) {.raises: SerdeFailure.} =
  inc valCalls
  if cast[pointer](x) == nil or x.n < 0: reject(invalidValue, "bad WithRef")

proc toWire*(x: ViaRef; t: typedesc[int]): int =
  inc toWireCalls
  result = x.n

proc fromWire*(w: int; t: typedesc[ViaRef]): ViaRef =
  if w == 255: return cast[ViaRef](nil)
  ViaRef(n: w)

proc serialize*[S: Serializer](s: var S; x: WithRef; c: typedesc[RefTag]) {.raises: SerdeFailure.} =
  inc codecCalls
  serialize(s, x.n)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[WithRef]; c: typedesc[
    RefTag]): WithRef {.raises: SerdeFailure.} =
  let w = deserialize(d, int)
  if w == 255: return cast[WithRef](nil)
  WithRef(n: w)

proc testNilRefViaWith() =
  let nilVia = cast[ViaRef](nil)
  let nilWith = cast[WithRef](nil)

  # A broken hook cannot pass a nil result to the model validator.
  valCalls = 0
  var d1 = reader([255'u8])
  let badRoot = rejected(decode(d1, ViaRef))
  assert badRoot.kind == invalidValue and badRoot.path == "" and valCalls == 0
  var d2 = reader([1'u8, 255])
  let badChild = rejected(decode(d2, RefHolder))
  assert badChild.kind == invalidValue and badChild.path == "/child" and valCalls == 1
  var d3 = reader([1'u8, 255])
  let badOpt = rejected(decode(d3, Opt[ViaRef]))
  assert badOpt.kind == invalidValue and valCalls == 1

  # Root nil via(int) -> invalidValue at "", 0 validator / 0 toWire calls.
  valCalls = 0
  toWireCalls = 0
  var w1 = default(KeyWriter)
  let e1 = rejected(encode(w1, nilVia))
  assert e1.kind == invalidValue and e1.path == ""
  assert valCalls == 0 and toWireCalls == 0

  # Root nil with(RefTag) -> invalidValue at "", 0 validator / 0 codec calls.
  valCalls = 0
  codecCalls = 0
  var w2 = default(KeyWriter)
  let e2 = rejected(encode(w2, nilWith))
  assert e2.kind == invalidValue and e2.path == ""
  assert valCalls == 0 and codecCalls == 0

  # Field nil via(int) -> invalidValue at /user, 0 validator / 0 toWire calls (named & positional).
  valCalls = 0
  toWireCalls = 0
  codecCalls = 0
  var w3 = default(KeyWriter)
  let e3 = rejected(encode(w3, RefHolder(user: nilVia, child: WithRef(n: 2))))
  assert e3.kind == invalidValue and e3.path == "/user"
  assert valCalls == 0 and toWireCalls == 0 and codecCalls == 0

  var wp1 = default(PackedWriter)
  let ep1 = rejected(encode(wp1, RefHolder(user: nilVia, child: WithRef(n: 2))))
  assert ep1.kind == invalidValue and ep1.path == "/user"
  assert valCalls == 0 and toWireCalls == 0 and codecCalls == 0

  # Field nil with(RefTag) -> invalidValue at /child, 0 codec calls.
  valCalls = 0
  toWireCalls = 0
  codecCalls = 0
  var w4 = default(KeyWriter)
  let e4 = rejected(encode(w4, RefHolder(user: ViaRef(n: 5), child: nilWith)))
  assert e4.kind == invalidValue and e4.path == "/child"
  assert valCalls == 1 and toWireCalls == 1 and codecCalls == 0

  var wp2 = default(PackedWriter)
  valCalls = 0
  toWireCalls = 0
  codecCalls = 0
  let ep2 = rejected(encode(wp2, RefHolder(user: ViaRef(n: 5), child: nilWith)))
  assert ep2.kind == invalidValue and ep2.path == "/child"
  assert valCalls == 1 and toWireCalls == 1 and codecCalls == 0

  # Positive control: both non-nil serialize cleanly.
  valCalls = 0
  toWireCalls = 0
  codecCalls = 0
  var wp3 = default(PackedWriter)
  let bytes = must(encode(wp3, RefHolder(user: ViaRef(n: 5), child: WithRef(n: 9))))
  assert bytes == @[5'u8, 9] and valCalls == 2 and toWireCalls == 1 and codecCalls == 1

testNilRefViaWith()

# ---------------------------------------------------------------------------
# #5: An untagged discriminator key must fail with invalidValue
#     (default & denyUnknownFields, ordinary & flattened, direct & shared).
# ---------------------------------------------------------------------------
type
  ScriptReader = typeof(script(@[], @[]))
  Switch = enum
    swOff, swOn

  OrdDefault {.serde.} = object
    case outer: Switch
    of swOn:
      case kind {.untagged.}: bool
      of true: a: int
      of false: b: int
    of swOff:
      other: int

  OrdStrict {.serde(denyUnknownFields).} = object
    case outer: Switch
    of swOn:
      case kind {.untagged.}: bool
      of true: a: int
      of false: b: int
    of swOff:
      other: int

  MultiChoiceStrict {.serde(denyUnknownFields).} = object
    case f0: Switch
    of swOn: v0: int
    else: discard
    case f1: Switch
    of swOn: v1: int
    else: discard
    case outer: Switch
    of swOn:
      case kind {.untagged.}: bool
      of true: a: int
      of false: b: int
    of swOff:
      other: int

  UntaggedPart {.serde(flattenable).} = object
    case kind {.untagged.}: bool
    of true: a: int
    of false: b: int

  FlatDefault {.serde.} = object
    case outer: Switch
    of swOn: part {.flatten.}: UntaggedPart
    of swOff: other: int

  FlatStrict {.serde(denyUnknownFields).} = object
    case outer: Switch
    of swOn: part {.flatten.}: UntaggedPart
    of swOff: other: int

template decodeWith(d, T, hints: untyped): untyped {.untyped.} =
  block:
    proc run(r: var ScriptReader): T {.raises: SerdeFailure.} =
      ssReadBodyWith((T, ), "", hints, CodecSite[T], (r, result), (ScriptReader, ))
      r.finishRead()
    run(d)

proc testUntaggedDiscriminator() =
  var d = script(@["kind", "a"], @[0, 7])
  let bad = rejected(decode(d, UntaggedPart))
  assert bad.kind == invalidValue and bad.path == "/kind" and d.skipped == 0
  # Ordinary nested case (default & denyUnknownFields): inactive kind -> invalidValue /kind.
  block:
    var d1 = script(@["outer", "other", "kind"], @[7, 1], @["swOff"])
    let e1 = rejected(decode(d1, OrdDefault))
    assert e1.kind == invalidValue and e1.path == "/kind"

    var d2 = script(@["outer", "other", "kind"], @[7, 1], @["swOff"])
    let e2 = rejected(decode(d2, OrdStrict))
    assert e2.kind == invalidValue and e2.path == "/kind"

    # Active and clean inactive controls.
    var ok1 = script(@["outer", "a"], @[11], @["swOn"])
    let r1 = must(decode(ok1, OrdStrict))
    assert r1.outer == swOn and r1.kind and r1.a == 11

    var ok2 = script(@["outer", "other"], @[7], @["swOff"])
    let r2 = must(decode(ok2, OrdStrict))
    assert r2.outer == swOff and r2.other == 7

  # Forced strategies (direct vs shared) on multi-choice strict record.
  template checkMulti(hints: untyped) {.untyped.} =
    block:
      var d = script(@["f0", "f1", "outer", "other", "kind"], @[9, 1], @["swOff", "swOff", "swOff"])
      let e = rejected(decodeWith(d, MultiChoiceStrict, hints))
      assert e.kind == invalidValue and e.path == "/kind"

      var explicit = script(@["f0", "f1", "outer", "b", "kind"], @[4, 1], @["swOff", "swOff", "swOn"])
      let err = rejected(decodeWith(explicit, MultiChoiceStrict, hints))
      assert err.kind == invalidValue and err.path == "/kind"

      var ok = script(@["f0", "f1", "outer", "b"], @[4], @["swOff", "swOff", "swOn"])
      let v = must(decodeWith(ok, MultiChoiceStrict, hints))
      assert v.outer == swOn and not v.kind and v.b == 4

  checkMulti("linear,direct")
  checkMulti("switch,direct")
  checkMulti("linear,shared")
  checkMulti("switch,shared")
  checkMulti("default")

  # Flattened child with untagged discriminator (default & denyUnknownFields).
  block:
    var d1 = script(@["outer", "other", "kind"], @[5, 1], @["swOff"])
    let e1 = rejected(decode(d1, FlatDefault))
    assert e1.kind == invalidValue and e1.path == "/kind"

    var d2 = script(@["outer", "other", "kind"], @[5, 1], @["swOff"])
    let e2 = rejected(decode(d2, FlatStrict))
    assert e2.kind == invalidValue and e2.path == "/kind"

    var ok = script(@["outer", "a"], @[21], @["swOn"])
    let r = must(decode(ok, FlatStrict))
    assert r.outer == swOn and r.part.kind and r.part.a == 21

testUntaggedDiscriminator()

# ---------------------------------------------------------------------------
# #6: Internal tag conflict checks only active direction on one-sided models.
# ---------------------------------------------------------------------------
type
  WriteOnlyRenamedTag {.serialize(tag("kind")).} = object
    case
    of Alpha:
      kind {.renameSerialize("other").}: int
    of Beta:
      v: int

  WriteOnlySkippedTag {.serialize(tag("kind")).} = object
    case
    of Alpha:
      kind {.skipSerializing.}: int
      v: int
    of Beta:
      b: int

  ReadOnlyRenamedTag {.deserialize(tag("kind")).} = object
    case
    of Alpha:
      kind {.renameDeserialize("other").}: int
    of Beta:
      v: int

proc testDirectionalInternalTag() =
  var w1 = default(KeyWriter)
  assert must(encode(w1, WriteOnlyRenamedTag.Alpha(kind: 7))) == @["kind", "other"]

  var w2 = default(KeyWriter)
  assert must(encode(w2, WriteOnlySkippedTag.Alpha(kind: 7, v: 3))) == @["kind", "v"]

  var d = script(@["kind", "other"], @[42], @["Alpha"])
  let r = must(decode(d, ReadOnlyRenamedTag))
  case r
  of Alpha(kind): assert kind == 42
  else: assert false

testDirectionalInternalTag()


# ---------------------------------------------------------------------------
# R2 #1: field-level via(W), with(C), and transparent ref field nil checks
# ---------------------------------------------------------------------------
var fValCalls = 0
var fToWireCalls = 0
var fCodecCalls = 0

type
  FieldTag = object
  FieldUser {.serde.} = ref object
    id: int
  FieldUserAlias = FieldUser

proc checkFieldUser(x: FieldUser) {.raises: SerdeFailure.} =
  inc fValCalls
  if cast[pointer](x) == nil or x.id < 0: reject(invalidValue, "bad FieldUser")

proc toWire*(x: FieldUser; t: typedesc[int]): int =
  inc fToWireCalls
  result = x.id

proc fromWire*(w: int; t: typedesc[FieldUser]): FieldUser =
  if w == 255: return cast[FieldUser](nil)
  FieldUser(id: w)

proc serialize*[S: Serializer](s: var S; x: FieldUser; c: typedesc[FieldTag]) {.raises: SerdeFailure.} =
  inc fCodecCalls
  serialize(s, x.id)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[FieldUser]; c: typedesc[FieldTag]): FieldUser {.
    raises: SerdeFailure.} =
  fromWire(deserialize(d, int), FieldUser)

proc nilDefault(): FieldUser = cast[FieldUser](nil)

type
  FieldParent {.serde.} = object
    user {.via(int), validate(checkFieldUser).}: FieldUser
    aliased {.with(FieldTag), validate(checkFieldUser).}: FieldUserAlias
    maybe: Opt[FieldUser]

  FieldWrap {.serde(transparent).} = object
    inner {.validate(checkFieldUser).}: FieldUser

  FieldWrapHolder {.serde.} = object
    wrap: FieldWrap

  ReadField {.deserialize.} = object
    user {.aliases("old"), via(int), validate(checkFieldUser).}: FieldUser
  ManualRef = ref object
    value: int
  ReadWrap {.deserialize(transparent).} = object
    user: ManualRef
  ReadDefault {.deserialize.} = object
    user {.skipped, defaultWith(nilDefault).}: FieldUser

proc deserialize*[D: Deserializer](d: var D; t: typedesc[ManualRef]): ManualRef {.raises: SerdeFailure.} =
  discard deserialize(d, int)
  cast[ManualRef](nil)

proc testFieldRefNilChecks() =
  let nilUser = cast[FieldUser](nil)
  let nilAlias = cast[FieldUserAlias](nil)
  let good1 = FieldUser(id: 10)
  let good2 = FieldUser(id: 20)

  fValCalls = 0
  var d1 = script(@["old"], @[255])
  let badField = rejected(decode(d1, ReadField))
  assert badField.kind == invalidValue and badField.path == "/old" and fValCalls == 0
  var d2 = reader([255'u8])
  let badWrap = rejected(decode(d2, ReadWrap))
  assert badWrap.kind == invalidValue and badWrap.path == "" and fValCalls == 0
  var d3 = script(@[], @[])
  let badDefault = rejected(decode(d3, ReadDefault))
  assert badDefault.kind == invalidValue and badDefault.path == "/user"
  var d4 = reader([1'u8, 255, 0])
  let badWith = rejected(decode(d4, FieldParent))
  assert badWith.kind == invalidValue and badWith.path == "/aliased" and fValCalls == 1

  # Field-level via(int) + validate on nil ref -> invalidValue /user, 0 validator / 0 toWire calls.
  fValCalls = 0
  fToWireCalls = 0
  fCodecCalls = 0
  var w1 = default(KeyWriter)
  let e1 = rejected(encode(w1, FieldParent(user: nilUser, aliased: good2, maybe: none[FieldUser]())))
  assert e1.kind == invalidValue and e1.path == "/user"
  assert fValCalls == 0 and fToWireCalls == 0 and fCodecCalls == 0

  # Field-level with(FieldTag) + validate on nil aliased ref -> invalidValue /aliased, 0 codec calls.
  fValCalls = 0
  fToWireCalls = 0
  fCodecCalls = 0
  var w2 = default(KeyWriter)
  let e2 = rejected(encode(w2, FieldParent(user: good1, aliased: nilAlias, maybe: none[FieldUser]())))
  assert e2.kind == invalidValue and e2.path == "/aliased"
  assert fValCalls == 1 and fToWireCalls == 1 and fCodecCalls == 0

  # Opt[FieldUser] = some(nil) -> invalidValue /maybe.
  fValCalls = 0
  fToWireCalls = 0
  fCodecCalls = 0
  var w3 = default(KeyWriter)
  let e3 = rejected(encode(w3, FieldParent(user: good1, aliased: good2, maybe: some(nilUser))))
  assert e3.kind == invalidValue and e3.path == "/maybe"
  assert fValCalls == 2 and fToWireCalls == 1 and fCodecCalls == 1

  # Transparent ref field -> invalidValue at "" (root) and /wrap (nested), 0 validator calls.
  fValCalls = 0
  var w4 = default(KeyWriter)
  let e4 = rejected(encode(w4, FieldWrap(inner: nilUser)))
  assert e4.kind == invalidValue and e4.path == ""
  assert fValCalls == 0

  var w5 = default(KeyWriter)
  let e5 = rejected(encode(w5, FieldWrapHolder(wrap: FieldWrap(inner: nilUser))))
  assert e5.kind == invalidValue and e5.path == "/wrap"
  assert fValCalls == 0

  # Positive controls: Opt none succeeds, non-nil transparent succeeds.
  fValCalls = 0
  fToWireCalls = 0
  fCodecCalls = 0
  var wp = default(PackedWriter)
  let raw = must(encode(wp, FieldParent(user: good1, aliased: good2, maybe: none[FieldUser]())))
  assert raw == @[10'u8, 20, 0] and fValCalls == 2 and fToWireCalls == 1 and fCodecCalls == 1

  fValCalls = 0
  var wp2 = default(PackedWriter)
  assert must(encode(wp2, FieldWrap(inner: good1))) == @[10'u8] and fValCalls == 1

testFieldRefNilChecks()

# ---------------------------------------------------------------------------
# R2 #2: two separate paired flattenable children with colliding unused read
#        aliases are valid inside a write-only {.serialize.} parent.
# ---------------------------------------------------------------------------
type
  AliasLeft {.serde(flattenable).} = object
    a {.aliases("legacy").}: int
  AliasRight {.serde(flattenable).} = object
    b {.aliases("legacy").}: int
  WriteOnlyAliasEnvelope {.serialize.} = object
    left {.flatten.}: AliasLeft
    right {.flatten.}: AliasRight

proc testCrossChildUnusedAliasWriteOnly() =
  var w = default(KeyWriter)
  let keys = must(encode(w, WriteOnlyAliasEnvelope(left: AliasLeft(a: 1), right: AliasRight(b: 2))))
  assert keys == @["a", "b"]

testCrossChildUnusedAliasWriteOnly()


# R2 #1 follow-up: nil ref object field with skipSerializeIf must fail with invalidValue
# before invoking the predicate (no SIGSEGV, no silent omission of bare nil ref).
var skipPredCalls = 0
proc isZeroFieldUser(x: FieldUser): bool =
  inc skipPredCalls
  result = x.id == 0

type
  SkipRefHolder {.serialize.} = object
    u {.skipSerializeIf(isZeroFieldUser).}: FieldUser
    tag: int
  TwoRefs {.serialize.} = object
    first: FieldUser
    second {.skipSerializeIf(isZeroFieldUser).}: FieldUser

proc testSkipSerializeIfNilRef() =
  let nilU = cast[FieldUser](nil)
  skipPredCalls = 0
  var w1 = default(KeyWriter)
  let e1 = rejected(encode(w1, SkipRefHolder(u: nilU, tag: 1)))
  assert e1.kind == invalidValue and e1.path == "/u" and skipPredCalls == 0

  for later in [FieldUser(id: 5), nilU]:
    var w = default(KeyWriter)
    let e = rejected(encode(w, TwoRefs(first: nilU, second: later)))
    assert e.kind == invalidValue and e.path == "/first" and skipPredCalls == 0

  # Positive controls: non-nil id=0 omitted (1 pred call); non-nil id=5 emitted (1 pred call).
  skipPredCalls = 0
  var w2 = default(KeyWriter)
  assert must(encode(w2, SkipRefHolder(u: FieldUser(id: 0), tag: 1))) == @["tag"]
  assert skipPredCalls == 1

  skipPredCalls = 0
  var w3 = default(KeyWriter)
  assert must(encode(w3, SkipRefHolder(u: FieldUser(id: 5), tag: 1))) == @["u", "id", "tag"]
  assert skipPredCalls == 1

testSkipSerializeIfNilRef()

# Nullable storage can hold an ordinary non-nil reference. A bare nil is
# still rejected on write before calling a field codec or a converter.
type
  MaybeUser = nil FieldUser
  HookTag = object
  HookUser = ref object
    id: int
  NullableRow {.serialize.} = object
    raw: MaybeUser
    viaUser {.via(int).}: nil HookUser
    withUser {.with(HookTag).}: nil HookUser

func toWire(user: nil HookUser; t: typedesc[int]): int =
  if user == nil: return 0
  user.id

proc serialize[S: Serializer](s: var S; user: nil HookUser; t: typedesc[HookTag]) {.raises: SerdeFailure.} =
  serialize(s, toWire(user, int))

var nullable = NullableRow(raw: FieldUser(id: 1), viaUser: HookUser(id: 2), withUser: HookUser(id: 3))
var outRow: PackedWriter
assert must(encode(outRow, nullable)) == @[1'u8, 2, 3]
nullable.viaUser = nil
var badRow: PackedWriter
assert rejected(encode(badRow, nullable)).path == "/viaUser"
nullable.raw = nil
var badRaw: PackedWriter
assert rejected(encode(badRaw, nullable)).path == "/raw"

var zeroInput = reader([0'u8])
assert must(decode(zeroInput, array[0, FieldUser])).len == 0
var extraInput = reader([1'u8, 8])
assert rejected(decode(extraInput, array[0, FieldUser])).path == "/0"
var arrayInput = reader([1'u8, 8])
let arrayItem = must(decode(arrayInput, array[1, MaybeUser]))[0]
assert arrayItem != nil and arrayItem.id == 8
var tupleInput = reader([2'u8, 9, 10])
let pair = must(decode(tupleInput, (MaybeUser, int)))
let tupleItem = pair[0]
assert tupleItem != nil and tupleItem.id == 9 and pair[1] == 10

type DefaultUser {.serde.} = ref object
  id: int

func default(t: typedesc[DefaultUser]): DefaultUser = DefaultUser(id: 0)

var defaultArray = reader([1'u8, 11])
assert must(decode(defaultArray, array[1, DefaultUser]))[0].id == 11
var defaultPair = reader([2'u8, 12, 13])
assert must(decode(defaultPair, (DefaultUser, int)))[0].id == 12
