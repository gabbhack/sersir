## A small text format. Each key or string starts with a colon.
import std/[parseutils, strutils]
import sersir/protocol

when SersirProtocolVersion != 4:
  {.error: "This reader requires Sersir Protocol 4".}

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

when isMainModule:
  import std/[assertions, opt, syncio]
  import sersir

  type Room {.deserialize(denyUnknownFields).} = object
    label: string
    open: Opt[bool]
    seats: seq[uint16]

  try:
    var reader = initWords("{ :label :A3 :open true :seats [ 7 11 ] }")
    let room = decode(reader, Room)
    assert room.label == "A3" and room.open.get(false)
    assert room.seats == @[7'u16, 11]
    echo room.label, " has ", room.seats.len, " free seats"
  except SerdeFailure as failure:
    panic diagnostic(failure).message

  proc expectError(input: string; kind: ErrorKind; path: string) =
    try:
      var reader = initWords(input)
      discard decode(reader, Room)
      panic "expected decoding to fail"
    except SerdeFailure as failure:
      let e = diagnostic(failure)
      assert e.kind == kind and e.path == path

  expectError("{ :label :A3 :open null :seats [ 7 -1 ] }", outOfRange, "/seats/1")
  expectError("{ :label :A3 :open null :seats [ :A ] }", wrongType, "/seats/0")
  expectError("{ :label :A3 :open null :seats [", invalidSyntax, "/seats")
  expectError("{ :label :A3 :open null :seats [ ] } true", trailingData, "")
