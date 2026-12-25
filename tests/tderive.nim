import checkcalls
import std/[assertions, opt]
import sersir
from packed import PackedWriter, reader

var unknownKeys {.threadvar.}: seq[string]
var calls {.threadvar.}: int
proc report(model, key: string) = unknownKeys.add model & "." & key
proc isZero(i: int): bool =
  inc calls
  result = i == 0
func defaultFor[T: HasDefault](): T =
  when T is int: result = 42
  else: result = default(T)

proc writeShift[S: Serializer](v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v + 1)
proc readShift[D: Deserializer](d: var D): int {.raises: SerdeFailure.} = deserialize(d, int) - 1

type Offset = object
proc serialize*[S: Serializer](codec: typedesc[Offset]; v: int; s: var S) {.raises: SerdeFailure.} = writeShift(v, s)
proc deserialize*[D: Deserializer](codec: typedesc[Offset]; d: var D): int {.raises: SerdeFailure.} = readShift(d)

type
  Profile* {.serialize(renameAll(SnakeCase), skipPrivate).} = object
    firstName* {.aliases("name", SnakeCase).}: string
    id* {.renamed("user-id").}: int
    quota* {.defaultValue: 3, skipSerializeIf(isZero).}: int
    memo* {.skipped.}: string
    secret: string
  FlagsIn {.deserialize(defaultValue(defaultFor[int]())).} = object
    writeOnly {.skipDeserializing.}: int
    readOnly: int
    oldName {.renameDeserialize("old").}: int
    note {.defaultValue.}: int
  FlagsOut {.serialize.} = object
    writeOnly: int
    readOnly {.skipSerializing.}: int
    oldName {.renameSerialize("new").}: int
    note: int
  Event {.serde.} = object
    stamp {.deserWith(Offset).}: int
    delta {.serializeWith(writeShift), deserializeWith(readShift).}: int
    `type`: string
  Answer {.serde.} = object
    case success {.untagged.}: bool
    of true: value: int
    of false: error: string
let u = Profile(firstName: "Ada", id: 2, memo: "hidden", secret: "private")
let e = Event(stamp: 1, delta: 3, `type`: "ok")
var w = default(PackedWriter)
let encoded = must(encode(w, e))
assert encoded == @[2'u8, 4, 2, 111, 107]
var d = reader(encoded)
assert must(decode(d, Event)) == e
var unsupported = default(PackedWriter)
assert rejected(encode(unsupported, u)).kind == unsupportedValue
from nested import One
var emptyWriter = default(PackedWriter)
assert must(encode(emptyWriter, default(One))).len == 0
let empty: seq[byte] = @[]
var emptyReader = reader(empty)
discard must(decode(emptyReader, One))
proc writeNote[S: Serializer](v: Opt[string]; s: var S) {.raises: SerdeFailure.} = serialize(s, v)
proc readNote[D: Deserializer](d: var D): Opt[string] {.raises: SerdeFailure.} = deserialize(d, Opt[string])

type
  Redacted {.serialize(skipPrivateSerializing).} = object
    title*: string
    private: int
  PublicInput {.deserialize(skipPrivateDeserializing).} = object
    title*: string
    private: int
  Notes {.serde.} = object
    note {.serializeWith(writeNote), deserializeWith(readNote).}: Opt[string]
    more: seq[Opt[string]]
  Flag {.serde.} = object
    case hasValue {.untagged.}: bool
    of true: payload: int
    else: discard
  Names {.serde.} = object
    testCamel {.renamed(CamelCase).}: int
    firstName {.renamed(CobolCase).}: int
    testKebab {.renamed(KebabCase).}: int
    testPascal {.renamed(PascalCase).}: int
    testPath {.renamed(PathCase).}: int
    testPlain {.renamed(PlainCase).}: int
    testSnake {.renamed(SnakeCase).}: int
    testTrain {.renamed(TrainCase).}: int
    testUpper {.renamed(UpperSnakeCase).}: int
    literal {.renamed("a\"b/c").}: int
from named import KeyWriter, script
var keyWriter = default(KeyWriter)
assert must(encode(keyWriter, u)) == @["first_name", "user-id"]
assert calls == 1
var styleWriter = default(KeyWriter)
let styles = @["testCamel", "FIRST-NAME", "test-kebab", "TestPascal", "test/path",
               "test plain", "test_snake", "Test-Train", "TEST_UPPER", "a\"b/c"]
assert must(encode(styleWriter, default(Names))) == styles
var styleReader = script(styles, newSeq[int](styles.len))
discard must(decode(styleReader, Names))
var flags = script(@["old", "unknown", "readOnly", "writeOnly"], @[4, 6, 7, 8])
let f = must(decode(flags, FlagsIn))
assert f.oldName == 4 and f.note == 0 and f.readOnly == 7 and f.writeOnly == 42
var namesWriter = default(KeyWriter)
assert must(encode(namesWriter, FlagsOut(writeOnly: f.writeOnly, readOnly: f.readOnly,
                                         oldName: f.oldName, note: f.note))) == @["writeOnly", "new", "note"]
var answer = script(@["value"], @[9])
let found = must(decode(answer, Answer))
assert found.success and found.value == 9
var noKeys = script(@[], @[])
assert not must(decode(noKeys, Flag)).hasValue
var priv = default(KeyWriter)
assert must(encode(priv, default(Redacted))) == @["title"]
var pub = script(@["title", "private"], @[9], @["ok"])
let pubVal = must(decode(pub, PublicInput))
assert pubVal.title == "ok" and pubVal.private == 0
let notes = Notes(note: some("memo"), more: @[some("text"), none[string]()])
var notesWriter = default(PackedWriter)
let data = must(encode(notesWriter, notes))
var input = reader(data)
let after = must(decode(input, Notes))
assert after.note.get("") == "memo" and after.more.len == 2 and after.more[1].isNone

# A successful field decode already owns a sequence. Staging and extracting a
# required field must transfer that buffer, not duplicate it via std/opt.
var payloadAddress {.threadvar.}: uint
proc readPayload[D: Deserializer](d: var D): seq[byte] {.raises: SerdeFailure.} =
  result = deserialize(d, seq[byte])
  if result.len > 0: payloadAddress = cast[uint](addr result[0])

type WithPayload {.deserialize.} = object
  payload {.deserializeWith(readPayload).}: seq[byte]
  count: int
let frame = [3'u8, 1, 2, 3, 10]
var full = reader(frame)
try:
  let item = decode(full, WithPayload)
  assert item.count == 10 and item.payload == @[1'u8, 2, 3]
  assert cast[uint](addr item.payload[0]) == payloadAddress
except SerdeFailure as failure: panic diagnostic(failure).message
var truncated = reader(frame.toOpenArray(0, 3))
assert rejected(decode(truncated, WithPayload)).path == "/count"
