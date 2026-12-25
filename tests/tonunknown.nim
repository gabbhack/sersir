## S07 (A36): onUnknownKeys(report) calls report(key: string) once before skipping,
## never passes model or compiler .Obj names, belongs solely to the enclosing frame
## (including ref object, generics, flattened records, and empty schemas), and never
## consumes the value when the callback rejects.
import checkcalls
import std/assertions
import sersir, named

var trace {.threadvar.}: seq[string]
var seenKeys {.threadvar.}: seq[string]
var childCalls {.threadvar.}: int

# Tracing reader: records exact interleaving of key callback vs skipValue/readInt.
type TraceReader = object
  keys: seq[string]
  vals: seq[int]
  kpos, vpos, skipped: int

func recordMode(d: TraceReader): NamedLayout = NamedLayout()
proc openRecord(d: var TraceReader) = discard
proc nextField(d: var TraceReader; index: RecordPosition; count: int): NamedField =
  if d.kpos >= d.keys.len: return NameEnd()
  result = ByName(name: d.keys[d.kpos])
  inc d.kpos
proc closeRecord(d: var TraceReader) = discard
proc readInt(d: var TraceReader): int64 {.raises: SerdeFailure.} =
  if d.vpos >= d.vals.len: reject(invalidSyntax, "expected int")
  result = int64(d.vals[d.vpos])
  trace.add "read:" & $d.vals[d.vpos]
  inc d.vpos
proc skipValue(d: var TraceReader) {.raises: SerdeFailure.} =
  if d.vpos >= d.vals.len: reject(invalidSyntax, "expected skip value")
  trace.add "skip:" & $d.vals[d.vpos]
  inc d.vpos
  inc d.skipped
proc readBool(d: var TraceReader): bool {.raises: SerdeFailure.} = reject(wrongType, "not bool")
proc readString(d: var TraceReader): string {.raises: SerdeFailure.} = reject(wrongType, "not string")
proc readPresence(d: var TraceReader): bool = true
proc openSeq(d: var TraceReader): ContainerSize {.raises: SerdeFailure.} = reject(wrongType, "not seq")
proc nextElement(d: var TraceReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var TraceReader) = discard
proc finishRead(d: var TraceReader) {.raises: SerdeFailure.} =
  if d.vpos != d.vals.len: reject(trailingData, "unused values")

proc logKey(key: string) =
  seenKeys.add key
  trace.add "cb:" & key

proc logChild(key: string) =
  inc childCalls

proc rejectKey(key: string) {.raises: SerdeFailure.} =
  seenKeys.add key
  trace.add "reject:" & key
  reject(unknownField, "blocked:" & key)

proc rejectSelective(key: string) {.raises: SerdeFailure.} =
  seenKeys.add key
  trace.add "cb:" & key
  if key == "stop/me~now":
    reject(invalidValue, "stopped")

type
  RefNode {.serde(onUnknownKeys(logKey)).} = ref object
    id: int
    secret {.skipped, defaultValue: 9.}: int

  RefReject {.deserialize(onUnknownKeys(rejectKey)).} = ref object
    id: int

  GenBox[T] {.serde(onUnknownKeys(logKey)).} = object
    value: T

  GenRef[T] {.serde(onUnknownKeys(rejectSelective)).} = ref object
    value: T

  FlatChild {.serde(renameAll(SnakeCase)).} = object
    userId {.aliases("uid").}: int

  ChildWithOwnCb {.serde(onUnknownKeys(logChild)).} = object
    code: int

  FlatParent {.serde(onUnknownKeys(logKey)).} = object
    child {.flatten.}: FlatChild
    other {.flatten.}: ChildWithOwnCb
    label: int

  FlatRejectParent {.deserialize(onUnknownKeys(rejectKey)).} = object
    child {.flatten.}: FlatChild

  EmptyObserved {.serde(onUnknownKeys(logKey)).} = object
  EmptyReject {.deserialize(onUnknownKeys(rejectKey)).} = object

# 1. ref object: receives ONLY the key, called once before each skip; skipped field does NOT trigger callback.
block refObjectObserved:
  seenKeys = @[]
  trace = @[]
  var d = TraceReader(keys: @["extra1", "secret", "id", "a/b~c"], vals: @[10, 20, 42, 30])
  let node = must(decode(d, RefNode))
  assert node.id == 42 and node.secret == 9
  assert seenKeys == @["extra1", "a/b~c"]
  assert trace == @["cb:extra1", "skip:10", "skip:20", "read:42", "cb:a/b~c", "skip:30"]
  assert d.skipped == 3

# 2. ref object callback rejection: fails at exact escaped path and does NOT consume the unknown value.
block refObjectReject:
  seenKeys = @[]
  trace = @[]
  var d = TraceReader(keys: @["id", "a/b~c", "after"], vals: @[7, 99, 100])
  let e = rejected(decode(d, RefReject))
  assert e.kind == unknownField and e.path == "/a~1b~0c" and e.message == "blocked:a/b~c"
  assert seenKeys == @["a/b~c"]
  assert trace == @["read:7", "reject:a/b~c"]
  assert d.skipped == 0 and d.vpos == 1

# 3. Generic value object and generic ref object: callback receives ONLY key; selective rejection stops without consuming.
block generics:
  seenKeys = @[]
  trace = @[]
  var d = TraceReader(keys: @["k1", "value", "k2"], vals: @[1, 11, 2])
  let box = must(decode(d, GenBox[int]))
  assert box.value == 11
  assert seenKeys == @["k1", "k2"]
  assert trace == @["cb:k1", "skip:1", "read:11", "cb:k2", "skip:2"]

  seenKeys = @[]
  trace = @[]
  var d2 = TraceReader(keys: @["ok_extra", "stop/me~now", "value"], vals: @[1, 2, 3])
  let e = rejected(decode(d2, GenRef[int]))
  assert e.kind == invalidValue and e.path == "/stop~1me~0now" and e.message == "stopped"
  assert seenKeys == @["ok_extra", "stop/me~now"]
  assert trace == @["cb:ok_extra", "skip:1", "cb:stop/me~now"]
  assert d2.skipped == 1 and d2.vpos == 1

# 4. Flattened record: only the parent frame owns unknown-key policy; child's own callback is never invoked.
block flattened:
  seenKeys = @[]
  trace = @[]
  childCalls = 0
  var d = TraceReader(keys: @["uid", "ghost", "code", "label", "extra2"], vals: @[5, 99, 6, 7, 100])
  let p = must(decode(d, FlatParent))
  assert p.child.userId == 5 and p.other.code == 6 and p.label == 7
  assert seenKeys == @["ghost", "extra2"] and childCalls == 0
  assert trace == @["read:5", "cb:ghost", "skip:99", "read:6", "read:7", "cb:extra2", "skip:100"]

  seenKeys = @[]
  trace = @[]
  var d2 = TraceReader(keys: @["user_id", "bad/extra"], vals: @[5, 88])
  let e = rejected(decode(d2, FlatRejectParent))
  assert e.kind == unknownField and e.path == "/bad~1extra"
  assert seenKeys == @["bad/extra"]
  assert trace == @["read:5", "reject:bad/extra"]
  assert d2.skipped == 0 and d2.vpos == 1

# 5. Empty schema: reports every unknown key once before skipping, and stops without skipping on rejection.
block emptySchema:
  seenKeys = @[]
  trace = @[]
  var d = TraceReader(keys: @["u1", "u2"], vals: @[1, 2])
  discard must(decode(d, EmptyObserved))
  assert seenKeys == @["u1", "u2"]
  assert trace == @["cb:u1", "skip:1", "cb:u2", "skip:2"]

  seenKeys = @[]
  trace = @[]
  var d2 = TraceReader(keys: @["boom"], vals: @[1])
  let e = rejected(decode(d2, EmptyReject))
  assert e.kind == unknownField and e.path == "/boom"
  assert seenKeys == @["boom"] and trace == @["reject:boom"]
  assert d2.skipped == 0 and d2.vpos == 0

# Also verify with standard Named reader.
block namedReaderSmoke:
  seenKeys = @[]
  var d = script(@["x", "id"], @[5, 12])
  assert must(decode(d, RefNode)).id == 12
  assert seenKeys == @["x"] and d.skipped == 1
