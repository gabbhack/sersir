## S24 KindReader and peekKind core tests:
## - minimal self-describing KindReader adapter passing conformance checks
## - manual D: KindReader Recipient codec (ChatNumber / Channel, wrongType, EOF)
## - minimal adapters without peekKind continue working for normal codecs
import checkcalls
import std/assertions
import sersir
import sersir/conformance
from packed import PackedWriter, PackedReader, reader

type
  Token = object
    case kind: ValueKind
    of vkNull: discard
    of vkBool: flag: bool
    of vkNumber: num: int64
    of vkString: text: string
    of vkBytes: raw: seq[byte]
    of vkArray: arrLen: int
    of vkObject: objLen: int
    of vkExtension: extCode: int8

  SelfDescReader = object
    tokens: seq[Token]
    pos: int
    records: seq[int]

func recordMode*(d: SelfDescReader): NamedLayout = NamedLayout()

proc peekKind*(d: var SelfDescReader): ValueKind {.raises: SerdeFailure.} =
  if d.pos >= d.tokens.len: reject(invalidSyntax, "unexpected end of input")
  result = d.tokens[d.pos].kind

proc readBool*(d: var SelfDescReader): bool {.raises: SerdeFailure.} =
  if d.pos >= d.tokens.len: reject(invalidSyntax, "eof")
  let tok = d.tokens[d.pos]
  if tok.kind != vkBool: reject(wrongType, "expected bool")
  inc d.pos
  result = tok.flag

proc readInt*(d: var SelfDescReader): int64 {.raises: SerdeFailure.} =
  if d.pos >= d.tokens.len: reject(invalidSyntax, "eof")
  let tok = d.tokens[d.pos]
  if tok.kind != vkNumber: reject(wrongType, "expected number")
  inc d.pos
  result = tok.num

proc readString*(d: var SelfDescReader): string {.raises: SerdeFailure.} =
  if d.pos >= d.tokens.len: reject(invalidSyntax, "eof")
  let tok = d.tokens[d.pos]
  if tok.kind != vkString: reject(wrongType, "expected string")
  inc d.pos
  result = tok.text

proc readBytes*(d: var SelfDescReader): seq[byte] {.raises: SerdeFailure.} =
  if d.pos >= d.tokens.len: reject(invalidSyntax, "eof")
  let tok = d.tokens[d.pos]
  if tok.kind != vkBytes: reject(wrongType, "expected bytes")
  inc d.pos
  result = tok.raw

proc readPresence*(d: var SelfDescReader): bool {.raises: SerdeFailure.} =
  if d.pos >= d.tokens.len: reject(invalidSyntax, "eof")
  if d.tokens[d.pos].kind == vkNull:
    inc d.pos
    return false
  result = true

proc openSeq*(d: var SelfDescReader): ContainerSize {.raises: SerdeFailure.} =
  if d.pos >= d.tokens.len: reject(invalidSyntax, "eof")
  let tok = d.tokens[d.pos]
  if tok.kind != vkArray: reject(wrongType, "expected array")
  inc d.pos
  result = ExactCount(length: tok.arrLen)

proc nextElement*(d: var SelfDescReader; index: ElementPosition;
    count: ContainerSize): bool {.raises: SerdeFailure.} =
  int(index) < count.exactSize()

proc closeSeq*(d: var SelfDescReader) = discard

proc openRecord*(d: var SelfDescReader) {.raises: SerdeFailure.} =
  if d.pos >= d.tokens.len: reject(invalidSyntax, "eof")
  let tok = d.tokens[d.pos]
  if tok.kind != vkObject: reject(wrongType, "expected object")
  inc d.pos
  d.records.add tok.objLen

proc nextField*(d: var SelfDescReader; index: RecordPosition; count: int): NamedField {.raises: SerdeFailure.} =
  if d.records.len == 0: reject(invalidValue, "outside record")
  if int(index) == d.records[^1]: return NameEnd()
  result = ByName(name: d.readString())

proc closeRecord*(d: var SelfDescReader) {.raises: SerdeFailure.} =
  if d.records.len == 0: reject(invalidValue, "outside record")
  d.records.setLen(d.records.len - 1)

proc skipValue*(d: var SelfDescReader) {.raises: SerdeFailure.} =
  case d.peekKind()
  of vkNull, vkBool, vkNumber, vkString, vkBytes, vkExtension:
    inc d.pos
  of vkArray:
    let n = d.openSeq().exactSize()
    for i in 0 ..< n: d.skipValue()
    d.closeSeq()
  of vkObject:
    d.openRecord()
    var i = 0
    while true:
      case d.nextField(RecordPosition(i), 0)
      of NameEnd(): break
      of ByName(name):
        discard name
        d.skipValue()
        inc i
    d.closeRecord()

proc finishRead*(d: var SelfDescReader) {.raises: SerdeFailure.} =
  if d.pos != d.tokens.len: reject(trailingData, "trailing token")

proc readTokens[T: Deserializable[SelfDescReader]](tokens: seq[Token]; t: typedesc[T]): T {.raises: SerdeFailure.} =
  var d = SelfDescReader(tokens: tokens)
  let value = deserialize(d, T)
  d.finishRead()
  result = ensureMove(value)

let emptyTokens: seq[Token] = @[]
checkKindReader(
  readTokens,
  @[Token(kind: vkNull)],
  @[Token(kind: vkBool, flag: true)],
  @[Token(kind: vkNumber, num: 42)],
  @[Token(kind: vkString, text: "hi")],
  @[Token(kind: vkArray, arrLen: 1), Token(kind: vkNumber, num: 1)],
  @[Token(kind: vkObject, objLen: 1), Token(kind: vkString, text: "a"), Token(kind: vkString, text: "x")],
  emptyTokens
)
checkKindSkip(readTokens, @[Token(kind: vkArray, arrLen: 1), Token(kind: vkNumber, num: 1)])
checkKindBytes(readTokens, @[Token(kind: vkBytes, raw: @[0'u8, 128, 255])])
checkKindExtension(readTokens, @[Token(kind: vkExtension, extCode: 7)])

# Manual D: KindReader Recipient codec (§20)
type
  Recipient = object
    case
    of ChatNumber: number: int64
    of Channel: username: string

  SendTarget {.serde.} = object
    chat_id: Recipient

proc deserialize*[D: KindReader](d: var D; t: typedesc[Recipient]): Recipient {.raises: SerdeFailure.} =
  let first = d.peekKind()
  let second = d.peekKind()
  assert first == second
  case first
  of vkNumber:
    result = Recipient.ChatNumber(number: deserialize(d, int64))
  of vkString:
    result = Recipient.Channel(username: deserialize(d, string))
  else:
    reject(wrongType, "expected chat ID or username")

block recipientChecks:
  let num = must(readTokens(@[Token(kind: vkNumber, num: -1009876543210'i64)], Recipient))
  case num
  of ChatNumber(n): assert n == -1009876543210'i64
  else: assert false

  let ch = must(readTokens(@[Token(kind: vkString, text: "@news")], Recipient))
  case ch
  of Channel(name): assert name == "@news"
  else: assert false

  let nested = must(readTokens(@[
    Token(kind: vkObject, objLen: 1),
    Token(kind: vkString, text: "chat_id"),
    Token(kind: vkString, text: "@news")
  ], SendTarget))
  case nested.chat_id
  of Channel(name): assert name == "@news"
  else: assert false

  let errBool = rejected(readTokens(@[
    Token(kind: vkObject, objLen: 1),
    Token(kind: vkString, text: "chat_id"),
    Token(kind: vkBool, flag: true)
  ], SendTarget))
  assert errBool.kind == wrongType and errBool.path == "/chat_id"

  let errObj = rejected(readTokens(@[
    Token(kind: vkObject, objLen: 1),
    Token(kind: vkString, text: "chat_id"),
    Token(kind: vkObject, objLen: 0)
  ], SendTarget))
  assert errObj.kind == wrongType and errObj.path == "/chat_id"

  let errEof = rejected(readTokens(@[
    Token(kind: vkObject, objLen: 1),
    Token(kind: vkString, text: "chat_id")
  ], SendTarget))
  assert errEof.kind == invalidSyntax and errEof.path == "/chat_id"

  # Sequential values: double peekKind never advances pos or swallows next token.
  var cur = SelfDescReader(tokens: @[
    Token(kind: vkNumber, num: 7),
    Token(kind: vkString, text: "@ok")
  ])
  assert must(cur.peekKind()) == vkNumber and must(cur.peekKind()) == vkNumber and cur.pos == 0
  let firstVal = must(deserialize(cur, Recipient))
  case firstVal
  of ChatNumber(n): assert n == 7
  else: assert false
  assert cur.pos == 1
  assert must(cur.peekKind()) == vkString and must(cur.peekKind()) == vkString and cur.pos == 1
  let secondVal = must(deserialize(cur, Recipient))
  case secondVal
  of Channel(name): assert name == "@ok"
  else: assert false
  must(cur.finishRead())

# Control: readers without peekKind continue working normally for standard & derived codecs.
type PlainRow {.serde.} = object
  id: int
  name: string

block nonKindReaderControl:
  var w = default(PackedWriter)
  let bytes = must(encode(w, PlainRow(id: 9, name: "ok")))
  var r = reader(bytes)
  let got = must(decode(r, PlainRow))
  assert got.id == 9 and got.name == "ok"
