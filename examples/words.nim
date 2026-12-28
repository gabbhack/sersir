## A small text format. Each key or string starts with a colon.
import std/[parseutils, strutils]
import sersir/protocol

when SersirProtocolVersion != 4:
  {.error: "This adapter requires Sersir Protocol 4".}

type Words* = object
  tokens: seq[string]
  pos: int

func initWords*(input: string): Words = Words(tokens: input.splitWhitespace())

proc peek(d: Words): string {.raises: SerdeFailure.} =
  if d.pos >= d.tokens.len: reject(invalidSyntax, "unexpected end of input")
  d.tokens[d.pos]

proc take(d: var Words): string {.raises: SerdeFailure.} =
  result = d.peek()
  if result == "}" or result == "]": reject(invalidSyntax, "expected a value")
  inc d.pos

proc readBool*(d: var Words): bool {.raises: SerdeFailure.} =
  case d.take()
  of "true": true
  of "false": false
  else: reject(wrongType, "expected a boolean")

proc readInt*(d: var Words): int64 {.raises: SerdeFailure.} =
  let word = d.take()
  result = 0
  let n = parseBiggestInt(word, result)
  if n == 0: reject(wrongType, "expected an integer")
  if n < 0: reject(outOfRange, "integer overflow")
  if n != word.len: reject(invalidSyntax, "invalid integer")

proc readString*(d: var Words): string {.raises: SerdeFailure.} =
  let word = d.take()
  if word[0] != ':': reject(wrongType, "expected a string")
  word.substr(1)

proc readPresence*(d: var Words): bool {.raises: SerdeFailure.} =
  if d.peek() != "null": return true
  inc d.pos
  false

proc openSeq*(d: var Words): ContainerSize {.raises: SerdeFailure.} =
  if d.take() != "[": reject(wrongType, "expected a list")
  UnknownCount()

proc nextElement*(d: var Words; index: ElementPosition; count: ContainerSize): bool {.raises: SerdeFailure.} =
  d.peek() != "]"

proc closeSeq*(d: var Words) {.raises: SerdeFailure.} =
  if d.peek() != "]": reject(invalidSyntax, "expected ]")
  inc d.pos

func recordMode*(d: Words): NamedLayout = NamedLayout()

proc openRecord*(d: var Words) {.raises: SerdeFailure.} =
  if d.take() != "{": reject(wrongType, "expected a record")

proc nextField*(d: var Words; index: RecordPosition; count: int): NamedField {.raises: SerdeFailure.} =
  if d.peek() == "}": return NameEnd()
  if d.peek()[0] != ':': reject(invalidSyntax, "expected a key")
  ByName(name: d.readString())

proc closeRecord*(d: var Words) {.raises: SerdeFailure.} =
  if d.peek() != "}": reject(invalidSyntax, "expected }")
  inc d.pos

proc finishRead*(d: var Words) {.raises: SerdeFailure.} =
  if d.pos != d.tokens.len: reject(trailingData, "extra input after document")

type WordWriter* = object
  tokens: seq[string]
  pendingSome: bool

proc emit(s: var WordWriter; token: string) =
  s.tokens.add(token)
  s.pendingSome = false

proc writeBool*(s: var WordWriter; x: bool) = s.emit($x)
proc writeInt*(s: var WordWriter; x: int64) = s.emit($x)

proc writeString*(s: var WordWriter; x: string) {.raises: SerdeFailure.} =
  for c in x:
    if c in Whitespace: reject(unsupportedValue, "strings cannot contain whitespace")
  s.emit(":" & x)

proc writePresence*(s: var WordWriter; present: bool) {.raises: SerdeFailure.} =
  if present: s.pendingSome = true
  elif s.pendingSome: reject(unsupportedValue, "some(none) would look like none")
  else: s.emit("null")

proc beginSeq*(s: var WordWriter; count: int) = s.emit("[")
# finishWrite separates every pair of tokens.
proc writeElement*(s: var WordWriter; index: ElementPosition) = discard
proc endSeq*(s: var WordWriter) = s.emit("]")

func recordMode*(s: WordWriter): NamedLayout = NamedLayout()
proc beginRecord*(s: var WordWriter; count: int) = s.emit("{")
proc writeField*(s: var WordWriter; index: RecordPosition; name: string) {.raises: SerdeFailure.} =
  s.writeString(name)

proc endRecord*(s: var WordWriter) = s.emit("}")
proc finishWrite*(s: var WordWriter): string = s.tokens.join(" ")

when isMainModule:
  import std/[assertions, opt, syncio]
  import sersir

  type Room {.serde(denyUnknownFields).} = object
    label: string
    open: Opt[bool]
    seats: seq[uint16]

  try:
    let sample = Room(label: "A3", open: some(true), seats: @[7'u16, 11])
    var writer = WordWriter()
    let text = encode(writer, sample)
    assert text == "{ :label :A3 :open true :seats [ 7 11 ] }"
    var reader = initWords(text)
    let room = decode(reader, Room)
    assert room.label == sample.label and room.open.get(false)
    assert room.seats == sample.seats
    echo text
  except SerdeFailure as failure:
    panic diagnostic(failure).message

  proc expectReadError(input: string; kind: ErrorKind; path: string) =
    try:
      var reader = initWords(input)
      discard decode(reader, Room)
      panic "expected decoding to fail"
    except SerdeFailure as failure:
      let e = diagnostic(failure)
      assert e.kind == kind and e.path == path

  expectReadError("{ :label :A3 :open null :seats [ 7 -1 ] }", outOfRange, "/seats/1")
  expectReadError("{ :label :A3 :open null :seats [ :A ] }", wrongType, "/seats/0")
  expectReadError("{ :label :A3 :open null :seats [", invalidSyntax, "/seats")
  expectReadError("{ :label :A3 :open null :seats [ ] } true", trailingData, "")

  try:
    var writer = WordWriter()
    discard encode(writer, Room(label: "A 3", open: none[bool](), seats: @[]))
    panic "expected whitespace to fail"
  except SerdeFailure as failure:
    let e = diagnostic(failure)
    assert e.kind == unsupportedValue and e.path == "/label"

  try:
    var writer = WordWriter()
    discard encode(writer, some(none[int]()))
    panic "expected an ambiguous null to fail"
  except SerdeFailure as failure:
    assert diagnostic(failure).kind == unsupportedValue
