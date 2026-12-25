## S25 integration test: EXACT §03/§16/§27 TargetMessage, Recipient (KindReader),
## MessageId, EditMessageText, EditMessageCaption across JSON (buffer & stream)
## and MessagePack — verifying A91, A92, A93, A94, A95 and vectors T13–T24!
import std/[assertions, streams]
import sersir, sersir_json, sersir_json/io, sersir_msgpack, checkcalls

type
  MessageId* = distinct int32

  Recipient* = object
    case
    of ChatNumber: number*: int64
    of Channel: username*: string

  TargetMessage* {.serde(flattenable, untagged, renameAll(SnakeCase)).} = object
    case
    of Common:
      chatId*: Recipient
      messageId*: MessageId
    of Inline:
      inlineMessageId*: string

  EditMessageText* {.serde.} = object
    target* {.flatten.}: TargetMessage
    text*: string

  # A92: Second parent with different naming style (CamelCase vs TargetMessage's SnakeCase!)
  EditMessageCaption* {.serde(renameAll(CamelCase)).} = object
    target* {.flatten.}: TargetMessage
    captionText* {.renamed("caption").}: string

proc serialize*[S: Serializer](s: var S; id: MessageId) {.raises: SerdeFailure.} =
  serialize(s, int32(id))

proc deserialize*[D: Deserializer](d: var D; t: typedesc[MessageId]): MessageId {.raises: SerdeFailure.} =
  MessageId(deserialize(d, int32))

proc serialize*[S: Serializer](s: var S; r: Recipient) {.raises: SerdeFailure.} =
  case r
  of ChatNumber(n): serialize(s, n)
  of Channel(u): serialize(s, u)

proc deserialize*[D: KindReader](d: var D; t: typedesc[Recipient]): Recipient {.raises: SerdeFailure.} =
  case d.peekKind()
  of vkNumber: result = Recipient.ChatNumber(number: deserialize(d, int64))
  of vkString: result = Recipient.Channel(username: deserialize(d, string))
  else: reject(wrongType, "expected numeric chat_id or string channel username")

func atChat*(id: int64; mid: MessageId): TargetMessage =
  TargetMessage.Common(chatId: Recipient.ChatNumber(number: id), messageId: mid)

func atChat*(username: string; mid: MessageId): TargetMessage =
  TargetMessage.Common(chatId: Recipient.Channel(username: username), messageId: mid)

func atInline*(id: string): TargetMessage =
  TargetMessage.Inline(inlineMessageId: id)

func editText*(t: TargetMessage; text: string): EditMessageText =
  EditMessageText(target: t, text: text)

func editCaption*(t: TargetMessage; caption: string): EditMessageCaption =
  EditMessageCaption(target: t, captionText: caption)

# T13: Common(-1009876543210, 351), text before/between/after target keys (JSON buf, JSON stream, MP)
block:
  for input in [
    """{"chat_id":-1009876543210,"text":"Hi","message_id":351}""",
    """{"text":"Hi","chat_id":-1009876543210,"message_id":351}""",
    """{"message_id":351,"chat_id":-1009876543210,"text":"Hi"}"""
  ]:
    for m in [must(fromJson(input, EditMessageText)),
              must(readJson(newStringStream(input), EditMessageText))]:
      assert m.text == "Hi"
      case m.target
      of Common(chat, mid):
        assert int32(mid) == 351
        case chat
        of ChatNumber(n): assert n == -1009876543210'i64
        of Channel(): assert false
      of Inline(): assert false
  let built = atChat(-1009876543210'i64, MessageId(351)).editText("Hi")
  let j = must(toJson(built))
  assert j == """{"chat_id":-1009876543210,"message_id":351,"text":"Hi"}"""
  let mp = must(toMsgPack(built))
  let fromMp = must(fromMsgPack(mp, EditMessageText))
  assert must(toJson(fromMp)) == j

# T14: Inline("ABC"), text before and after
block:
  for input in [
    """{"text":"Hello","inline_message_id":"ABC"}""",
    """{"inline_message_id":"ABC","text":"Hello"}"""
  ]:
    let m = must(fromJson(input, EditMessageText))
    assert m.text == "Hello"
    case m.target
    of Inline(id): assert id == "ABC"
    of Common(): assert false
  let built = atInline("ABC").editText("Hello")
  let j = must(toJson(built))
  assert j == """{"inline_message_id":"ABC","text":"Hello"}"""
  let mp = must(toMsgPack(built))
  assert must(toJson(must(fromMsgPack(mp, EditMessageText)))) == j

# T15 & T16 (A92): EditMessageCaption reusing the SAME TargetMessage (string "@news" + Inline)
block:
  let t15 = """{"chat_id":"@news","message_id":42,"caption":"Wow"}"""
  for m in [must(fromJson(t15, EditMessageCaption)),
            must(readJson(newStringStream(t15), EditMessageCaption))]:
    assert m.captionText == "Wow"
    case m.target
    of Common(chat, mid):
      assert int32(mid) == 42
      case chat
      of Channel(u): assert u == "@news"
      of ChatNumber(): assert false
    of Inline(): assert false
  let built15 = atChat("@news", MessageId(42)).editCaption("Wow")
  assert must(toJson(built15)) == t15
  assert must(toJson(must(fromMsgPack(must(toMsgPack(built15)), EditMessageCaption)))) == t15

  let t16 = """{"inline_message_id":"ABC","caption":"Test"}"""
  let m16 = must(fromJson(t16, EditMessageCaption))
  assert m16.captionText == "Test"
  case m16.target
  of Inline(id): assert id == "ABC"
  of Common(): assert false
  let built16 = atInline("ABC").editCaption("Test")
  assert must(toJson(built16)) == t16
  assert must(toJson(must(fromMsgPack(must(toMsgPack(built16)), EditMessageCaption)))) == t16

# T23: "123" stays Channel("123"), NEVER coerced to number
block:
  let t23 = """{"message_id":5,"chat_id":"123","text":"A"}"""
  let m = must(fromJson(t23, EditMessageText))
  case m.target
  of Common(chat, mid):
    assert int32(mid) == 5
    case chat
    of Channel(u): assert u == "123"
    of ChatNumber(): assert false
  of Inline(): assert false

# T17–T22, T24 (A93): Exact error kinds and flat paths (NO /target!) on JSON buf, stream, & MP
block:
  # T17: missingField /chat_id
  let e17 = rejected(fromJson("""{"text":"A","message_id":5}""", EditMessageText))
  assert e17.kind == missingField and e17.path == "/chat_id"
  let e17s = rejected(readJson(newStringStream("""{"text":"A","message_id":5}"""), EditMessageText))
  assert e17s.kind == missingField and e17s.path == "/chat_id"

  # T18: wrongType /chat_id
  let e18 = rejected(fromJson("""{"chat_id":true,"message_id":5,"text":"A"}""", EditMessageText))
  assert e18.kind == wrongType and e18.path == "/chat_id"

  # T19: mixed variants -> invalidValue /inline_message_id (and reverse -> /chat_id)
  let e19 = rejected(fromJson("""{"text":"A","chat_id":7,"inline_message_id":"x"}""", EditMessageText))
  assert e19.kind == invalidValue and e19.path == "/inline_message_id"
  let e19rev = rejected(fromJson("""{"text":"A","inline_message_id":"x","chat_id":7}""", EditMessageText))
  assert e19rev.kind == invalidValue and e19rev.path == "/chat_id"

  # T20: duplicateField /message_id
  let e20 = rejected(fromJson("""{"text":"A","chat_id":7,"message_id":3,"message_id":4}""", EditMessageText))
  assert e20.kind == duplicateField and e20.path == "/message_id"

  # T21: no discriminator -> invalidValue at root "" (NOT /target)
  let e21 = rejected(fromJson("""{"text":"A"}""", EditMessageText))
  assert e21.kind == invalidValue and e21.path == ""

  # T22: missingField /text
  let e22 = rejected(fromJson("""{"inline_message_id":"x"}""", EditMessageText))
  assert e22.kind == missingField and e22.path == "/text"

  # T24: missingField /message_id
  let e24 = rejected(fromJson("""{"chat_id":7,"text":"A"}""", EditMessageText))
  assert e24.kind == missingField and e24.path == "/message_id"

  # Independent MessagePack mixed-variant error: {"chat_id":7,"inline_message_id":"x","text":"A"}
  let mpMixed = [
    0x83'u8,
    0xa7, byte('c'), byte('h'), byte('a'), byte('t'), byte('_'), byte('i'), byte('d'), 7,
    0xb1, byte('i'), byte('n'), byte('l'), byte('i'), byte('n'), byte('e'), byte('_'),
          byte('m'), byte('e'), byte('s'), byte('s'), byte('a'), byte('g'), byte('e'), byte('_'),
          byte('i'), byte('d'), 0xa1, byte('x'),
    0xa4, byte('t'), byte('e'), byte('x'), byte('t'), 0xa1, byte('A')
  ]
  let eMp = rejected(fromMsgPack(mpMixed, EditMessageText))
  assert eMp.kind == invalidValue and eMp.path == "/inline_message_id"
