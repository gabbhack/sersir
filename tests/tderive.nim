import std/[assertions, result, opt]
import sersir/derive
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

serde:
  type
    Profile* {.renameAll(SnakeCase), skipPrivate, onUnknownKeys(report).} = object
      firstName* {.aliases("name", SnakeCase).}: string
      id* {.renamed("user-id").}: int
      quota* {.defaultValue: 3, skipSerializeIf(isZero).}: int
      memo* {.skipped.}: string
      secret: string
    Flags {.defaultValue(defaultFor).} = object
      writeOnly {.skipDeserializing.}: int
      readOnly {.skipSerializing.}: int
      oldName {.renameSerialize("new"), renameDeserialize("old").}: int
      note {.defaultValue.}: int
    Event = object
      stamp {.deserWith(Offset).}: int
      delta {.serializeWith(writeShift), deserializeWith(readShift).}: int
      `type`: string
    Answer = object
      case success {.untagged.}: bool
      of true: value: int
      of false: error: string

let u = Profile(firstName: "Ada", id: 2, memo: "hidden", secret: "private")
let e = Event(stamp: 1, delta: 3, `type`: "ok")
var w = default(PackedWriter)
let encoded = encode(w, e)
assert encoded.get(@[]) == @[2'u8, 4, 2, 111, 107]
var d = reader(encoded.get(@[]))
assert decode(d, Event).get(default(Event)) == e
var unsupported = default(PackedWriter)
assert encode(unsupported, u).error(default(SerdeError)).kind == unsupportedValue
from nested import One
var emptyWriter = default(PackedWriter)
assert encode(emptyWriter, default(One)).get(@[1'u8]).len == 0
let empty: seq[byte] = @[]
var emptyReader = reader(empty)
assert decode(emptyReader, One).isOk
proc writeNote[S: Serializer](v: Opt[string]; s: var S) {.raises: SerdeFailure.} = serialize(s, v)
proc readNote[D: Deserializer](d: var D): Opt[string] {.raises: SerdeFailure.} = deserialize(d, Opt[string])

serde:
  type
    Redacted {.skipPrivateSerializing.} = object
      title*: string
      private: int
    PublicInput {.skipPrivateDeserializing.} = object
      title*: string
      private: int
    Notes = object
      note {.serializeWith(writeNote), deserializeWith(readNote).}: Opt[string]
      more: seq[Opt[string]]
    Flag = object
      case hasValue {.untagged.}: bool
      of true: payload: int
      else: discard
    Names = object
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
assert encode(keyWriter, u).get(@[]) == @["first_name", "user-id"]
assert calls == 1
var styleWriter = default(KeyWriter)
let styles = @["testCamel", "FIRST-NAME", "test-kebab", "TestPascal", "test/path",
               "test plain", "test_snake", "Test-Train", "TEST_UPPER", "a\"b/c"]
assert encode(styleWriter, default(Names)).get(@[]) == styles
var styleReader = script(styles, newSeq[int](styles.len))
assert decode(styleReader, Names).isOk
var flags = script(@["old", "unknown", "readOnly", "writeOnly"], @[4, 6, 7, 8])
let f = decode(flags, Flags).get(default(Flags))
assert f.oldName == 4 and f.note == 0 and f.readOnly == 7 and f.writeOnly == 42
var namesWriter = default(KeyWriter)
assert encode(namesWriter, f).get(@[]) == @["writeOnly", "new", "note"]
var answer = script(@["value"], @[9])
let found = decode(answer, Answer).get(default(Answer))
assert found.success and found.value == 9
var noKeys = script(@[], @[])
assert not decode(noKeys, Flag).get(default(Flag)).hasValue
var priv = default(KeyWriter)
assert encode(priv, default(Redacted)).get(@[]) == @["title"]
var pub = default(KeyWriter)
assert encode(pub, default(PublicInput)).get(@[]) == @["title", "private"]
let notes = Notes(note: some("memo"), more: @[some("text"), none[string]()])
var notesWriter = default(PackedWriter)
let data = encode(notesWriter, notes).get(@[])
var input = reader(data)
let after = decode(input, Notes).get(default(Notes))
assert after.note.get("") == "memo" and after.more.len == 2 and after.more[1].isNone

# A successful field decode already owns a sequence. Staging and extracting a
# required field must transfer that buffer, not duplicate it via std/opt.
var payloadAddress {.threadvar.}: uint
proc readPayload[D: Deserializer](d: var D): seq[byte] {.raises: SerdeFailure.} =
  result = deserialize(d, seq[byte])
  if result.len > 0: payloadAddress = cast[uint](addr result[0])

serde:
  type WithPayload = object
    payload {.deserializeWith(readPayload).}: seq[byte]
    count: int
let frame = [3'u8, 1, 2, 3, 10]
var full = reader(frame)
case decode(full, WithPayload)
of Ok(item):
  assert item.count == 10 and item.payload == @[1'u8, 2, 3]
  assert cast[uint](addr item.payload[0]) == payloadAddress
of Err(problem): assert false, problem.message
var truncated = reader(frame.toOpenArray(0, 3))
assert decode(truncated, WithPayload).error(default(SerdeError)).path == "/count"
