## Cross-adapter S24 KindReader integration test:
## One manual D: KindReader Recipient codec runs across JSON (buffer & 1-byte stream)
## and MessagePack with independent wire vectors.
import checkcalls
import std/[assertions, streams]
import sersir
import sersir_json, sersir_json/io
import sersir_msgpack

type
  Recipient = object
    case
    of ChatNumber: number: int64
    of Channel: username: string

  Notice {.serde.} = object
    chat_id: Recipient
    text: string

proc serialize*[S: Serializer](s: var S; x: Recipient) {.raises: SerdeFailure.} =
  case x
  of ChatNumber(n): serialize(s, n)
  of Channel(name): serialize(s, name)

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

type
  OneByteStream = ref object of StreamObj
    bytes: string
    pos: int

proc readOneByte(s: Stream; buffer: var string; part: Slice[int]): int {.nimcall, raises, tags: [ReadIOEffect].} =
  let src: nil OneByteStream = OneByteStream(s)
  if src == nil: raise IOError
  if src.pos >= src.bytes.len: return 0
  buffer[part.a] = src.bytes[src.pos]
  inc src.pos
  result = 1

proc oneByte(text: string): OneByteStream =
  OneByteStream(bytes: text, readDataStrImpl: readOneByte)

proc checkChat(r: Recipient; expected: int64) =
  case r
  of ChatNumber(n): assert n == expected
  else: assert false

proc checkChannel(r: Recipient; expected: string) =
  case r
  of Channel(name): assert name == expected
  else: assert false

# Independent JSON vectors (buffer, view, borrowed, 1-byte stream)
let jsonNum = """{"chat_id": -1009876543210, "text": "hi"}"""
let jsonStr = """{"chat_id": "@news", "text": "ok"}"""

let jnBuf = must(fromJson(jsonNum, Notice))
checkChat(jnBuf.chat_id, -1009876543210'i64)
assert jnBuf.text == "hi"
assert must(toJson(jnBuf)) == """{"chat_id":-1009876543210,"text":"hi"}"""

let jnStream = must(readJson(oneByte(jsonNum), Notice))
checkChat(jnStream.chat_id, -1009876543210'i64)
assert jnStream.text == "hi"

let jsView = must(fromJsonView(jsonStr, Notice))
checkChannel(jsView.chat_id, "@news")
assert jsView.text == "ok"

let jsStream = must(readJson(oneByte(jsonStr), Notice))
checkChannel(jsStream.chat_id, "@news")
assert jsStream.text == "ok"

# Rejections on JSON
for bad in ["""{"chat_id":true,"text":"x"}""", """{"chat_id":{},"text":"x"}""", """{"chat_id":[],"text":"x"}""",
    """{"chat_id":null,"text":"x"}""", """{"chat_id":1.5,"text":"x"}"""]:
  let e1 = rejected(fromJson(bad, Notice))
  let e2 = rejected(readJson(oneByte(bad), Notice))
  assert e1.kind == wrongType and e1.path == "/chat_id"
  assert e2.kind == wrongType and e2.path == "/chat_id"

# Independent MessagePack vectors:
# {"chat_id": -1009876543210, "text": "hi"}
# -1009876543210 in int64 big-endian = 0xff ff ff 14 de aa d9 16
let mpNum = @[
  0x82'u8,
  0xa7, byte('c'), byte('h'), byte('a'), byte('t'), byte('_'), byte('i'), byte('d'),
  0xd3, 0xff, 0xff, 0xff, 0x14, 0xde, 0xaa, 0xd9, 0x16,
  0xa4, byte('t'), byte('e'), byte('x'), byte('t'),
  0xa2, byte('h'), byte('i')
]
let mn = must(fromMsgPack(mpNum, Notice))
checkChat(mn.chat_id, -1009876543210'i64)
assert mn.text == "hi"
assert must(toMsgPack(mn)) == mpNum

# {"chat_id": "@news", "text": "ok"}
let mpStr = @[
  0x82'u8,
  0xa7, byte('c'), byte('h'), byte('a'), byte('t'), byte('_'), byte('i'), byte('d'),
  0xa5, byte('@'), byte('n'), byte('e'), byte('w'), byte('s'),
  0xa4, byte('t'), byte('e'), byte('x'), byte('t'),
  0xa2, byte('o'), byte('k')
]
let ms = must(fromMsgPack(mpStr, Notice))
checkChannel(ms.chat_id, "@news")
assert ms.text == "ok"
assert must(toMsgPack(ms)) == mpStr

# Rejections on MessagePack: true, map, bin, ext -> wrongType /chat_id; 0xc1 -> invalidSyntax /chat_id
let mpBadBool = @[0x82'u8, 0xa7, byte('c'), byte('h'), byte('a'), byte('t'), byte('_'), byte('i'), byte('d'), 0xc3,
  0xa4, byte('t'), byte('e'), byte('x'), byte('t'), 0xa1, byte('x')]
let mpBadMap = @[0x82'u8, 0xa7, byte('c'), byte('h'), byte('a'), byte('t'), byte('_'), byte('i'), byte('d'), 0x80,
  0xa4, byte('t'), byte('e'), byte('x'), byte('t'), 0xa1, byte('x')]
let mpBadBin = @[0x82'u8, 0xa7, byte('c'), byte('h'), byte('a'), byte('t'), byte('_'), byte('i'), byte('d'), 0xc4, 1, 9,
  0xa4, byte('t'), byte('e'), byte('x'), byte('t'), 0xa1, byte('x')]
let mpBadExt = @[0x82'u8, 0xa7, byte('c'), byte('h'), byte('a'), byte('t'), byte('_'), byte('i'), byte('d'), 0xd4, 7, 1,
  0xa4, byte('t'), byte('e'), byte('x'), byte('t'), 0xa1, byte('x')]
let mpBadReserved = @[0x82'u8, 0xa7, byte('c'), byte('h'), byte('a'), byte('t'), byte('_'), byte('i'), byte('d'), 0xc1,
  0xa4, byte('t'), byte('e'), byte('x'), byte('t'), 0xa1, byte('x')]

for wire in [mpBadBool, mpBadMap, mpBadBin, mpBadExt]:
  let e = rejected(fromMsgPack(wire, Notice))
  assert e.kind == wrongType and e.path == "/chat_id"
let er = rejected(fromMsgPack(mpBadReserved, Notice))
assert er.kind == invalidSyntax and er.path == "/chat_id"
