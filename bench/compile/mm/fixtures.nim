## The same acyclic models on Packed (core), JSON and MessagePack. The inputs
## below are wire oracles, not round trips through the writer under test.
import sersir, sersir_json, sersir_msgpack
from packed import reader, PackedWriter, fromPackedBorrowed

type
  Value {.serde.} = object
    id: int
    ok: bool
  Flat {.serde.} = ref object
    id: int
    ok: bool
  Node {.serde.} = ref object
    id: int
    label: string
    kids: seq[Node]
    ok: bool
  Packet[T, B] {.serde.} = object
    t: T
    b: B

const
  label = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdef0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdef0123456789long-message"
  other = "another label longer than inline storage"
  flatJson = """{"id":7,"ok":true}"""
  flatCore = [7'u8, 1]
  flatMp = [0x82'u8, 0xa2, 105, 100, 7, 0xa2, 111, 107, 0xc3]
  badPath = "/kids/1/ok"

proc jsonTree(flag: string): string =
  result = "{\"id\":7,\"label\":\"" & label & "\",\"kids\":[" &
    "{\"id\":1,\"label\":\"" & label & "\",\"kids\":[],\"ok\":true}," &
    "{\"id\":2,\"label\":\"" & label & "\",\"kids\":[],\"ok\":" & flag & "}],\"ok\":true}"

proc append(data: var seq[byte]; bytes: openArray[byte]) =
  for b in bytes: data.add b

proc ascii(data: var seq[byte]; text: string) =
  for c in text: data.add byte(c)

proc binaryTree(mp, bad: bool): seq[byte] =
  result = @[]
  for id in [7, 1, 2]:
    if mp: result.append [0x84'u8, 0xa2, 105, 100]
    result.add byte(id)
    if mp: result.append [0xa5'u8, 108, 97, 98, 101, 108, 0xd9]
    result.add byte(label.len)
    result.ascii(label)
    if mp: result.append [0xa4'u8, 107, 105, 100, 115]
    result.add byte((if mp: 0x90 else: 0) + (if id == 7: 2 else: 0))
    if id != 7:
      if mp: result.append [0xa2'u8, 111, 107]
      result.add byte(if bad and id == 2: 2 elif mp: 0xc3 else: 1)
  if mp: result.append [0xa2'u8, 111, 107, 0xc3]
  else: result.add 1'u8

proc packet(): seq[byte] =
  result = @[0x82'u8, 0xa1, 116, 0xd9, byte(label.len)]
  result.ascii(label)
  result.append [0xa1'u8, 98, 0xc4, byte(other.len)]
  result.ascii(other)

let
  flat = Flat(id: 7, ok: true)
  tree = Node(id: 7, label: label, ok: true, kids: @[
    Node(id: 1, label: label, ok: true), Node(id: 2, label: label, ok: true)])
  coreWire = binaryTree(false, false)
  mp = binaryTree(true, false)
  json = jsonTree("true")
  coreBad = binaryTree(false, true)
  mpBad = binaryTree(true, true)
  jsonBad = jsonTree("2")
  words = "[\"" & label & "\",\"" & other & "\"]"
  message = packet()
  blob = message.toOpenArray(label.len + 8, message.len - 1)

proc checkFlat(id: int; ok: bool): int =
  if id != 7 or not ok: panic "wrong flat value"
  result = id + ord(ok)

proc checkTree(x: Node): int =
  if x.id != 7 or x.label != label or not x.ok or x.kids.len != 2: panic "wrong tree"
  result = x.id
  for i in 0 ..< 2:
    let leaf = x.kids[i]
    if leaf.id != i + 1 or leaf.label != label or not leaf.ok or leaf.kids.len != 0: panic "wrong leaf"
    result += leaf.id + leaf.label.len

proc checkError(e: SerdeError; kind: ErrorKind; path: string): int =
  if e.kind != kind or e.path != path or e.message.len == 0: panic "wrong failure: " & e.path & ": " & e.message
  result = e.path.len + ord(e.kind)

proc checkWire[T](actual, expected: openArray[T]): int {.untyped.} =
  if actual.len != expected.len or cmpMem(addr actual[0], addr expected[0], actual.len) != 0: panic "wrong bytes"
  result = actual.len + ord(actual[0]) + ord(actual[actual.len - 1])

proc unpack[T](wire: openArray[byte]; t: typedesc[T]): Result[T, SerdeError] {.untyped.} =
  var d = reader(wire)
  result = decode(d, T)

proc pack[T](x: T): Result[seq[byte], SerdeError] {.untyped.} =
  var w = default(PackedWriter)
  result = encode(w, x)

proc coreValue*(): int =
  case unpack(flatCore, Value)
  of Ok(x): result = checkFlat(x.id, x.ok)
  of Err(e): panic e.message

proc coreFlat*(): int =
  case unpack(flatCore, Flat)
  of Ok(x): result = checkFlat(x.id, x.ok)
  of Err(e): panic e.message

proc coreWrite*(): int =
  case pack(flat)
  of Ok(x): result = checkWire(x, flatCore)
  of Err(e): panic e.message

proc coreTree*(): int =
  case unpack(coreWire, Node)
  of Ok(x): result = checkTree(x)
  of Err(e): panic e.message

proc coreEncode*(): int =
  case pack(tree)
  of Ok(x): result = checkWire(x, coreWire)
  of Err(e): panic e.message

proc coreFail*(): int =
  case unpack(coreBad, Node)
  of Ok(v): panic "expected failure"
  of Err(e): result = checkError(e, invalidValue, badPath)

proc jsonValue*(): int =
  case fromJson(flatJson, Value)
  of Ok(x): result = checkFlat(x.id, x.ok)
  of Err(e): panic e.message

proc jsonFlat*(): int =
  case fromJson(flatJson, Flat)
  of Ok(x): result = checkFlat(x.id, x.ok)
  of Err(e): panic e.message

proc jsonWrite*(): int =
  case toJson(flat)
  of Ok(x): result = checkWire(x, flatJson)
  of Err(e): panic e.message

proc jsonNested*(): int =
  case fromJson(json, Node)
  of Ok(x): result = checkTree(x)
  of Err(e): panic e.message

proc jsonEncode*(): int =
  case toJson(tree)
  of Ok(x): result = checkWire(x, json)
  of Err(e): panic e.message

proc jsonFail*(): int =
  case fromJson(jsonBad, Node)
  of Ok(v): panic "expected failure"
  of Err(e): result = checkError(e, wrongType, badPath)

proc mpValue*(): int =
  case fromMsgPack(flatMp, Value)
  of Ok(x): result = checkFlat(x.id, x.ok)
  of Err(e): panic e.message

proc mpFlat*(): int =
  case fromMsgPack(flatMp, Flat)
  of Ok(x): result = checkFlat(x.id, x.ok)
  of Err(e): panic e.message

proc mpWrite*(): int =
  case toMsgPack(flat)
  of Ok(x): result = checkWire(x, flatMp)
  of Err(e): panic e.message

proc mpTree*(): int =
  case fromMsgPack(mp, Node)
  of Ok(x): result = checkTree(x)
  of Err(e): panic e.message

proc mpEncode*(): int =
  case toMsgPack(tree)
  of Ok(x): result = checkWire(x, mp)
  of Err(e): panic e.message

proc mpFail*(): int =
  case fromMsgPack(mpBad, Node)
  of Ok(v): panic "expected failure"
  of Err(e): result = checkError(e, wrongType, badPath)

# Validate the actual ranges, not just an API flag or an allocation count.
proc textAt(x: openArray[char]; expected: string; source: uint; shared: bool): int =
  if x != expected or (cast[uint](addr x[0]) == source) != shared: panic "wrong text storage"
  result = x.len

proc bytesAt(x: openArray[byte]; shared: bool): int =
  if x.len != other.len or (cast[uint](addr x[0]) == cast[uint](addr blob[1])) != shared: panic "wrong byte storage"
  for i, b in x:
    if b != byte(other[i]): panic "wrong payload"
  result = x.len

proc coreOwned*(): int =
  case unpack(blob, seq[byte])
  of Ok(x): result = bytesAt(x, false)
  of Err(e): panic e.message

proc coreBorrowed*(): int =
  case fromPackedBorrowed(blob, ByteSpan)
  of Ok(doc): result = bytesAt(doc[doc.value], true)
  of Err(e): panic e.message

proc mpOwned*(): int =
  case fromMsgPack(message, Packet[string, seq[byte]])
  of Ok(row): result = textAt(row.t, label, cast[uint](addr message[5]), false) + bytesAt(row.b, false)
  of Err(e): panic e.message

proc mpBorrowed*(): int =
  case fromMsgPackBorrowed(message, Packet[TextSpan, ByteSpan])
  of Ok(doc):
    result = textAt(doc[doc.value.t], label, cast[uint](addr message[5]), true) + bytesAt(doc[doc.value.b], true)
  of Err(e): panic e.message

proc checkWords(a, b: openArray[char]; shared: bool): int =
  result = textAt(a, label, cast[uint](readRawData(words, 2)), shared) +
    textAt(b, other, cast[uint](readRawData(words, 5 + label.len)), shared)

proc jsonOwned*(): int =
  case fromJson(words, seq[string])
  of Ok(xs):
    if xs.len != 2: panic "wrong length"
    result = checkWords(xs[0], xs[1], false)
  of Err(e): panic e.message

proc jsonRetained*(): int =
  case fromJsonView(words, seq[TextView])
  of Ok(xs):
    if xs.len != 2 or not xs[0].sharesInput or not xs[1].sharesInput: panic "not retained"
    result = checkWords(xs[0].chars, xs[1].chars, true)
  of Err(e): panic e.message

proc jsonBorrowed*(): int =
  case fromJsonBorrowed(words, seq[TextSpan])
  of Ok(doc):
    if doc.value.len != 2: panic "wrong length"
    result = checkWords(doc[doc.value[0]], doc[doc.value[1]], true)
  of Err(e): panic e.message
