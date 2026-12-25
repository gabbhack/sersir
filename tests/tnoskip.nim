## A67: Minimal named reader without `skipValue`, with and without `nextMatchedField`.
## Known fields succeed; strict unknown fails with `unknownField` before value;
## ignore unknown and known `skipped` fail with `unsupportedValue` at the key
## before reading the value; `onUnknownKeys` runs once before the skip attempt;
## the accelerator never expands skip capabilities.
import checkcalls
import std/assertions
import sersir, sersir/keys

type
  NoSkipReader = object
    keys: seq[string]
    values: seq[int]
    kpos, vpos: int
  NoSkipAccel = object
    keys: seq[string]
    values: seq[int]
    kpos, vpos: int
    sawCanSkip: bool

template makeNoSkip(T, ks, vs: untyped): untyped {.untyped.} =
  T(keys: ks, values: vs)

func recordMode*(d: NoSkipReader): NamedLayout = NamedLayout()
proc openRecord*(d: var NoSkipReader) = discard
proc nextField*(d: var NoSkipReader; index: RecordPosition; count: int): NamedField =
  if d.kpos >= d.keys.len: return NameEnd()
  result = ByName(name: d.keys[d.kpos])
  inc d.kpos
proc closeRecord*(d: var NoSkipReader) = discard
proc readInt*(d: var NoSkipReader): int64 {.raises: SerdeFailure.} =
  if d.vpos >= d.values.len: reject(invalidSyntax, "expected value")
  result = int64(d.values[d.vpos])
  inc d.vpos
proc readBool*(d: var NoSkipReader): bool {.raises: SerdeFailure.} = reject(wrongType, "not bool")
proc readString*(d: var NoSkipReader): string {.raises: SerdeFailure.} = reject(wrongType, "not string")
proc readPresence*(d: var NoSkipReader): bool = true
proc openSeq*(d: var NoSkipReader): ContainerSize {.raises: SerdeFailure.} = reject(wrongType, "not seq")
proc nextElement*(d: var NoSkipReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(d: var NoSkipReader) = discard
proc finishRead*(d: var NoSkipReader) {.raises: SerdeFailure.} =
  if d.vpos != d.values.len: reject(trailingData, "unused values")

func recordMode*(d: NoSkipAccel): NamedLayout = NamedLayout()
proc openRecord*(d: var NoSkipAccel) = discard
proc nextField*(d: var NoSkipAccel; index: RecordPosition; count: int): NamedField =
  if d.kpos >= d.keys.len: return NameEnd()
  result = ByName(name: d.keys[d.kpos])
  inc d.kpos
proc nextMatchedField*(d: var NoSkipAccel; index: RecordPosition; names: openArray[string]; expected: SpellingHint;
    plan: openArray[KeyPlanEntry]; canSkip: bool): MatchedField =
  if canSkip: d.sawCanSkip = true
  case d.nextField(index, names.len)
  of NameEnd(): MatchEnd()
  of ByName(name): matchField(name, names, plan)
proc closeRecord*(d: var NoSkipAccel) = discard
proc readInt*(d: var NoSkipAccel): int64 {.raises: SerdeFailure.} =
  if d.vpos >= d.values.len: reject(invalidSyntax, "expected value")
  result = int64(d.values[d.vpos])
  inc d.vpos
proc readBool*(d: var NoSkipAccel): bool {.raises: SerdeFailure.} = reject(wrongType, "not bool")
proc readString*(d: var NoSkipAccel): string {.raises: SerdeFailure.} = reject(wrongType, "not string")
proc readPresence*(d: var NoSkipAccel): bool = true
proc openSeq*(d: var NoSkipAccel): ContainerSize {.raises: SerdeFailure.} = reject(wrongType, "not seq")
proc nextElement*(d: var NoSkipAccel; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(d: var NoSkipAccel) = discard
proc finishRead*(d: var NoSkipAccel) {.raises: SerdeFailure.} =
  if d.vpos != d.values.len: reject(trailingData, "unused values")

var cbCalls {.threadvar.}: int
var cbLast {.threadvar.}: string
proc reportUnknown(model, key: string) =
  inc cbCalls
  cbLast = key

type
  Marked {.serde.} = object
    id: int
  Registered = object
    id: int
  Strict {.serde(denyUnknownFields).} = object
    id: int
  WithSkipped {.serde.} = object
    id: int
    secret {.skipped, defaultValue: 9.}: int
  WithCallback {.serde(onUnknownKeys(reportUnknown)).} = object
    id: int
deriveSerde(Registered)

template verifyReader(R: untyped) {.untyped.} =
  # Known record succeeds cleanly without skipValue.
  block:
    var d = makeNoSkip(R, @["id"], @[7])
    assert must(decode(d, Marked)).id == 7 and d.vpos == 1
  # Unknown key in ignore mode -> unsupportedValue at /extra before reading value.
  block:
    var d = makeNoSkip(R, @["id", "extra"], @[7, 99])
    let e = rejected(decode(d, Marked))
    assert e.kind == unsupportedValue and e.path == "/extra" and d.vpos == 1
    when R is NoSkipAccel: assert not d.sawCanSkip
  block:
    var d = makeNoSkip(R, @["id", "extra"], @[7, 99])
    let e = rejected(decode(d, Registered))
    assert e.kind == unsupportedValue and e.path == "/extra" and d.vpos == 1
    when R is NoSkipAccel: assert not d.sawCanSkip
  # Unknown key in strict mode -> unknownField at /extra before reading value.
  block:
    var d = makeNoSkip(R, @["id", "extra"], @[7, 99])
    let e = rejected(decode(d, Strict))
    assert e.kind == unknownField and e.path == "/extra" and d.vpos == 1
    when R is NoSkipAccel: assert not d.sawCanSkip
  # Known skipped field -> unsupportedValue at /secret before reading value.
  block:
    var d = makeNoSkip(R, @["id", "secret"], @[7, 99])
    let e = rejected(decode(d, WithSkipped))
    assert e.kind == unsupportedValue and e.path == "/secret" and d.vpos == 1
    when R is NoSkipAccel: assert not d.sawCanSkip
  # Callback runs once before skipValue attempt fails with unsupportedValue.
  block:
    cbCalls = 0
    cbLast = ""
    var d = makeNoSkip(R, @["id", "extra"], @[7, 99])
    let e = rejected(decode(d, WithCallback))
    assert e.kind == unsupportedValue and e.path == "/extra" and d.vpos == 1
    assert cbCalls == 1 and cbLast == "extra"
    when R is NoSkipAccel: assert not d.sawCanSkip

verifyReader(NoSkipReader)
verifyReader(NoSkipAccel)
