## The same acyclic models on Packed (core), JSON and MessagePack. The inputs
## below are wire oracles, not round trips through the writer under test.
import sersir, sersir_json, sersir_msgpack
from packed import reader, PackedWriter, fromPackedBorrowed

# The same checks and bytes in all three arms. Value isolates flatten;
# Flat adds a transparent ID; the recursive model composes both at depth.
when defined(sersirLayouts):
  when SersirProtocolVersion >= 4:
    type
      Box[T] {.serde(transparent).} = object
        inner: T
      Key[T] {.flattenable.} = object
        id: T
      Value {.serde.} = object
        key {.flatten.}: Key[int]
        ok: bool
      Flat {.serde.} = ref object
        key {.flatten.}: Key[Box[int]]
        ok: bool
      Head {.flattenable.} = object
        key {.flatten.}: Key[int]
        label: Box[string]
      Node {.serde.} = ref object
        head {.flatten.}: Head
        kids: seq[Node]
        ok: bool
      Pair[T, B] {.flattenable.} = object
        t: Box[T]
        b: B
      Packet[T, B] {.serde.} = object
        pair {.flatten.}: Pair[T, B]
  else:
    type
      Box[T] {.serde(transparent).} = object
        inner: T
      Key[T] = object
        id: T
      Value {.serde.} = object
        key {.flatten.}: Key[int]
        ok: bool
      Flat {.serde.} = ref object
        key {.flatten.}: Key[Box[int]]
        ok: bool
      Head = object
        key {.flatten.}: Key[int]
        label: Box[string]
      Node {.serde.} = ref object
        head {.flatten.}: Head
        kids: seq[Node]
        ok: bool
      Pair[T, B] = object
        t: Box[T]
        b: B
      Packet[T, B] {.serde.} = object
        pair {.flatten.}: Pair[T, B]
  template id(x: Value): int = x.key.id
  template id(x: Flat): int = x.key.id.inner
  template id(x: Node): int = x.head.key.id
  template textOf(x: Node): untyped = x.head.label.inner
  template t[T, B](x: Packet[T, B]): untyped = x.pair.t.inner
  template b[T, B](x: Packet[T, B]): untyped = x.pair.b
  let flat = Flat(key: Key[Box[int]](id: Box[int](inner: 7)), ok: true)
  proc node(n: int; text: string; children: sink seq[Node]): Node =
    let h = Head(key: Key[int](id: n), label: Box[string](inner: text))
    result = Node(head: h, kids: children, ok: true)
else:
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
  template textOf(x: Node): untyped = x.label
  let flat = Flat(id: 7, ok: true)
  proc node(n: int; text: string; children: sink seq[Node]): Node =
    result = Node(id: n, label: text, ok: true, kids: children)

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
  tree = node(7, label, @[node(1, label, @[]), node(2, label, @[])])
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
  if x.id != 7 or textOf(x) != label or not x.ok or x.kids.len != 2: panic "wrong tree"
  result = x.id
  for i in 0 ..< 2:
    let leaf = x.kids[i]
    if leaf.id != i + 1 or textOf(leaf) != label or not leaf.ok or leaf.kids.len != 0: panic "wrong leaf"
    result += leaf.id + textOf(leaf).len

proc checkError(e: SerdeError; kind: ErrorKind; path: string): int =
  if e.kind != kind or e.path != path or e.message.len == 0: panic "wrong failure: " & e.path & ": " & e.message
  result = e.path.len + ord(e.kind)

proc checkWire[T](actual, expected: openArray[T]): int {.untyped.} =
  if actual.len != expected.len or cmpMem(addr actual[0], addr expected[0], actual.len) != 0: panic "wrong bytes"
  result = actual.len + ord(actual[0]) + ord(actual[actual.len - 1])

# Only the invocation differs between revisions. Keep the same oracles in
# the timed loop, including address checks and the failure diagnostic.
when SersirProtocolVersion == 1:
  proc unpack[T](wire: openArray[byte]; t: typedesc[T]): Result[T, SerdeError] {.untyped.} =
    var d = reader(wire)
    result = decode(d, T)

  proc pack[T](x: T): Result[seq[byte], SerdeError] {.untyped.} =
    var w = default(PackedWriter)
    result = encode(w, x)

  template checked(name, call, body: untyped) {.untyped.} =
    case call
    of Ok(v):
      template name: untyped = v
      body
    of Err(e): panic e.message

  template rejected(call, kind: untyped): int {.untyped.} =
    case call
    of Ok(v): panic "expected failure"
    of Err(e): checkError(e, kind, badPath)
else:
  proc unpack[T](wire: openArray[byte]; t: typedesc[T]): T {.untyped, raises: SerdeFailure.} =
    var d = reader(wire)
    result = decode(d, T)

  proc pack[T](x: T): seq[byte] {.untyped, raises: SerdeFailure.} =
    var w = default(PackedWriter)
    result = encode(w, x)

  template checked(name, call, body: untyped) {.untyped.} =
    try:
      let name = call
      body
    except SerdeFailure as e: panic diagnostic(e).message

  template rejected(call, kind: untyped): int {.untyped.} =
    try:
      discard call
      panic "expected failure"
    except SerdeFailure as e: checkError(diagnostic(e), kind, badPath)

proc coreValue*(): int =
  checked(x, unpack(flatCore, Value)): result = checkFlat(x.id, x.ok)

proc coreFlat*(): int =
  checked(x, unpack(flatCore, Flat)): result = checkFlat(x.id, x.ok)

proc coreWrite*(): int =
  checked(x, pack(flat)): result = checkWire(x, flatCore)

proc coreTree*(): int =
  checked(x, unpack(coreWire, Node)): result = checkTree(x)

proc coreEncode*(): int =
  checked(x, pack(tree)): result = checkWire(x, coreWire)

proc coreFail*(): int =
  result = rejected(unpack(coreBad, Node), invalidValue)

proc jsonValue*(): int =
  checked(x, fromJson(flatJson, Value)): result = checkFlat(x.id, x.ok)

proc jsonFlat*(): int =
  checked(x, fromJson(flatJson, Flat)): result = checkFlat(x.id, x.ok)

proc jsonWrite*(): int =
  checked(x, toJson(flat)): result = checkWire(x, flatJson)

proc jsonNested*(): int =
  checked(x, fromJson(json, Node)): result = checkTree(x)

proc jsonEncode*(): int =
  checked(x, toJson(tree)): result = checkWire(x, json)

proc jsonFail*(): int =
  result = rejected(fromJson(jsonBad, Node), wrongType)

proc mpValue*(): int =
  checked(x, fromMsgPack(flatMp, Value)): result = checkFlat(x.id, x.ok)

proc mpFlat*(): int =
  checked(x, fromMsgPack(flatMp, Flat)): result = checkFlat(x.id, x.ok)

proc mpWrite*(): int =
  checked(x, toMsgPack(flat)): result = checkWire(x, flatMp)

proc mpTree*(): int =
  checked(x, fromMsgPack(mp, Node)): result = checkTree(x)

proc mpEncode*(): int =
  checked(x, toMsgPack(tree)): result = checkWire(x, mp)

proc mpFail*(): int =
  result = rejected(fromMsgPack(mpBad, Node), wrongType)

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
  checked(x, unpack(blob, seq[byte])): result = bytesAt(x, false)

proc coreBorrowed*(): int =
  checked(doc, fromPackedBorrowed(blob, ByteSpan)): result = bytesAt(doc[doc.value], true)

proc mpOwned*(): int =
  checked(row, fromMsgPack(message, Packet[string, seq[byte]])):
    result = textAt(row.t, label, cast[uint](addr message[5]), false) + bytesAt(row.b, false)

proc mpBorrowed*(): int =
  checked(doc, fromMsgPackBorrowed(message, Packet[TextSpan, ByteSpan])):
    result = textAt(doc[doc.value.t], label, cast[uint](addr message[5]), true) + bytesAt(doc[doc.value.b], true)

proc checkWords(a, b: openArray[char]; shared: bool): int =
  result = textAt(a, label, cast[uint](readRawData(words, 2)), shared) +
    textAt(b, other, cast[uint](readRawData(words, 5 + label.len)), shared)

proc jsonOwned*(): int =
  checked(xs, fromJson(words, seq[string])):
    if xs.len != 2: panic "wrong length"
    result = checkWords(xs[0], xs[1], false)

proc jsonRetained*(): int =
  checked(xs, fromJsonView(words, seq[TextView])):
    if xs.len != 2 or not xs[0].sharesInput or not xs[1].sharesInput: panic "not retained"
    result = checkWords(xs[0].chars, xs[1].chars, true)

proc jsonBorrowed*(): int =
  checked(doc, fromJsonBorrowed(words, seq[TextSpan])):
    if doc.value.len != 2: panic "wrong length"
    result = checkWords(doc[doc.value[0]], doc[doc.value[1]], true)
