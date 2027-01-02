## Import `sersir/conformance` in adapter tests, not in the adapter itself.
## Supply `write(value)` and `read(input, T)` wrappers for complete messages.
## Use a fresh cursor each time. Failures must propagate as `SerdeFailure`.
## Keep independent reference bytes; never generate them with the writer
## under test. These checks also run with `-d:noAssertions`.
##
## Use the following baseline record in declaration order. Test each
## direction separately and opt in only to profiles the format supports.
##
## | Field | Type | Value |
## |---|---|---|
## | `ok` | `bool` | `true` |
## | `text` | `string` | ASCII A followed by LF |
## | `items` | `seq[Opt[int]]` | present 7, absent, present 11 |
## | `empty` | `seq[int]` | empty |
{.feature: "staticContracts".}
import std/[assertions, opt, tables]
import sersir, sersir/[maps, keys]
export sersir, maps
from sersir/fields import MatchedFields, Skippable

# Do not hide checks behind `assert`: even -d:noAssertions must run the suite.
proc fail(test, message: string) {.noreturn.} =
  raiseAssert("sersir/" & test & ": " & message)

template useWrite(fn, x: untyped): untyped = fn(x)

template success(test, call: untyped): untyped =
  try:
    call
  except SerdeFailure as failure:
    let e = diagnostic(failure)
    fail(test, $e.kind & " at '" & e.path & "': " & e.message)

template same(test, call, expected: untyped) =
  if success(test, call) != expected: fail(test, "unexpected value")

template failure(test, call, expected: untyped; location = ""; exactPath = true) =
  try:
    discard call
    fail(test, "expected " & $expected & ", got success")
  except SerdeFailure as failure:
    let e = diagnostic(failure)
    if e.kind != expected: fail(test, "expected " & $expected & ", got " & $e.kind & ": " & e.message)
    if exactPath and e.path != location: fail(test, "expected path '" & location & "', got '" & e.path & "'")
    if e.message.len == 0: fail(test, "empty diagnostic")

type
  Sample {.serde.} = object
    ok {.included.}: bool
    text {.included.}: string
    items {.included.}: seq[Opt[int]]
    empty {.included.}: seq[int]
  Refusal = object
    marker: bool = false
  Framing = object

func sampleValue(): Sample =
  Sample(ok: true, text: "A\n", items: @[some(7), none[int](), some(11)], empty: @[])

proc serialize*[S: Serializer](s: var S; x: Refusal) {.raises: SerdeFailure.} =
  reject(invalidValue, "deliberate write failure")

template checkWriter*(write, expected: untyped) =
  ## Check one independent reference encoding and a nested write failure.
  block:
    same("writer/sample", useWrite(write, sampleValue()), expected)
    failure("writer/failure", useWrite(write, @[Refusal()]), invalidValue, "/0")

# Check framing directly. Inverse codecs alone could agree on the wrong counts,
# skip a child together or silently treat an invalid negative count as unknown.
proc framingField[D: Deserializer](d: var D; index: int) {.raises: SerdeFailure.} =
  const expected = [7, 0, 11]
  case index
  of 0:
    if not d.readBool(): reject(invalidValue, "expected true")
  of 1:
    if d.readString() != "A\n": reject(invalidValue, "incorrect text")
  else:
    let size = if index == 2: expected.len else: 0
    let n = d.openSeq()
    case n
    of UnknownCount(): discard
    of ExactCount(actual):
      if actual != size: reject(invalidValue, "incorrect element count")
    for i in 0 ..< size:
      if not d.nextElement(ElementPosition(i), n): reject(invalidValue, "early end of sequence")
      let x = deserialize(d, Opt[int])
      if expected[i] == 0:
        if x.isSome: reject(invalidValue, "expected absent value")
      elif x.get(0) != expected[i]: reject(invalidValue, "incorrect present value")
    if d.nextElement(ElementPosition(size), n): reject(invalidValue, "extra element")
    d.closeSeq()

proc deserialize*[D: NamedDeserializer](d: var D; t: typedesc[Framing]): Framing {.raises: SerdeFailure.} =
  const names = ["ok", "text", "items", "empty"]
  d.openRecord()
  for index, name in names:
    case d.nextField(RecordPosition(index), 4)
    of NameEnd(): reject(missingField, name)
    of ByName(k):
      if k != name: reject(invalidValue, "expected field " & name)
    framingField(d, index)
  case d.nextField(RecordPosition(4), 4)
  of NameEnd(): d.closeRecord()
  of ByName(k): reject(invalidValue, "extra field " & k)
  result = Framing()

proc deserialize*[D: PositionalDeserializer](d: var D; t: typedesc[Framing]): Framing {.raises: SerdeFailure.} =
  d.openRecord()
  for index in 0 ..< 4:
    case d.nextField(RecordPosition(index), 4)
    of IndexEnd(): reject(missingField, "missing positional field")
    of ByIndex(i):
      if int(i) != index: reject(invalidValue, "incorrect field index")
    framingField(d, index)
  case d.nextField(RecordPosition(4), 4)
  of IndexEnd(): d.closeRecord()
  of ByIndex(i): reject(invalidValue, "extra field")
  result = Framing()

template checkReader*(read, sample, truncated, trailing, overflow: untyped) =
  ## Check the baseline framing and three independent inputs.
  ## Supply an unfinished integer sequence, a true value with trailing data, and
  ## `[[1, 128]]` decoded as `seq[seq[int8]]` (overflow at `/0/1`).
  block:
    discard success("reader/sample", read(sample, Framing))
    failure("reader/truncated", read(truncated, seq[int]), invalidSyntax, "", false)
    failure("reader/trailing", read(trailing, bool), trailingData)
    failure("reader/overflow", read(overflow, seq[seq[int8]]), outOfRange, "/0/1")

template roundTrip(write, read, test, x, T: untyped) =
  block:
    let expected = x
    let wire = success(test, useWrite(write, expected))
    same(test, read(wire, T), expected)

template checkRoundTrips*(write, read: untyped) =
  ## Supplement reference fixtures with values common to all adapters.
  roundTrip(write, read, "roundtrip/false", false, bool)
  roundTrip(write, read, "roundtrip/uint", 127'u16, uint16)
  roundTrip(write, read, "roundtrip/text", "λ\0\"\\", string)
  roundTrip(write, read, "roundtrip/bytes", @[0'u8, 128, 255], seq[byte])
  roundTrip(write, read, "roundtrip/nested", @[@[7, 11], @[], @[3]], seq[seq[int]])
  roundTrip(write, read, "roundtrip/tuple", (true, "", 42), (bool, string, int))

# Opt-in profiles. Keep write and read checks independent wherever possible.
type
  Marked {.serde.} = object
    a {.included.}: int
  Pair {.serde(denyUnknownFields).} = object
    a {.included.}: int
    b {.included.}: int
  Lookup = object
  LookupSkip = object
  AfterSkip = object
  MapProbe = object
  KindNull = object
  KindBool = object
  KindNumber = object
  KindString = object
  KindArray = object
  KindObject = object
  KindBytes = object
  KindExtension = object
  KindEof = object
  KindSkip = object
  KindRecipient = object
    case
    of ChatNumber: number: int64
    of Channel: username: string

template checkNamedReader*(read, reordered, duplicate, missing, unknown: untyped) =
  ## Supply `{b:2, a:1}`, `{a:1, a:2}`, `{a:1}` and `{"a/~":1}` in order.
  ## Check the strict unknown-key path `/a~1~0` as well as duplicates and omissions.
  block:
    let pair: Pair = success("names/order", read(reordered, Pair))
    if pair.a != 1 or pair.b != 2: fail("names/order", "matched by position instead of name")
    failure("names/duplicate", read(duplicate, Pair), duplicateField, "/a")
    failure("names/missing", read(missing, Pair), missingField, "/b")
    failure("names/unknown", read(unknown, Pair), unknownField, "/a~1~0")

proc deserialize*[D: MatchedFields](d: var D; t: typedesc[Lookup]): Lookup {.raises: SerdeFailure.} =
  # The first incoming key is the second spelling. Neither numbering is the
  # model's field ordinal. The second key is absent from the lookup table and
  # must not be skipped when `canSkip` is false.
  const names = ["a", "b", "z"]
  d.openRecord()
  case d.nextMatchedField(RecordPosition(0), names, spellingHint(0), EmptyPlan, false)
  of MatchHit(i):
    if checkedSpelling(i, names.len) != 1 or d.readInt() != 2: reject(invalidValue, "expected spelling 1: 2")
  else: reject(invalidValue, "expected spelling index")
  case d.nextMatchedField(RecordPosition(1), names, spellingHint(2), EmptyPlan, false)
  of MatchUnknown(key):
    if key != "a/~" or d.readInt() != 1: reject(invalidValue, "lost unknown key or value")
  of MatchSkipped(): reject(invalidValue, "skipped when canSkip was false")
  else: reject(invalidValue, "expected unknown spelling")
  case d.nextMatchedField(RecordPosition(2), names, spellingHint(-1), EmptyPlan, false)
  of MatchEnd(): d.closeRecord()
  else: reject(invalidValue, "extra field after lookup")
  result = Lookup()

proc deserialize*[D: MatchedFields and Skippable](d: var D; t: typedesc[
    LookupSkip]): LookupSkip {.raises: SerdeFailure.} =
  # Verify early skip consumes exactly one unknown value and leaves the next field intact.
  const names = ["a"]
  d.openRecord()
  case d.nextMatchedField(RecordPosition(0), names, spellingHint(0), EmptyPlan, true)
  of MatchSkipped(): discard
  of MatchUnknown(key):
    if key != "extra": reject(invalidValue, "expected extra")
    d.skipValue()
  else: reject(invalidValue, "expected unknown or skipped field")
  case d.nextMatchedField(RecordPosition(1), names, spellingHint(0), EmptyPlan, true)
  of MatchHit(i):
    if checkedSpelling(i, names.len) != 0 or d.readInt() != 1: reject(invalidValue, "lost field after early skip")
  else: reject(invalidValue, "expected a: 1 after early skip")
  case d.nextMatchedField(RecordPosition(2), names, spellingHint(-1), EmptyPlan, true)
  of MatchEnd(): d.closeRecord()
  else: reject(invalidValue, "extra field after early skip")
  result = LookupSkip()

template checkFieldLookup*(read, input: untyped) =
  ## For the optional `nextMatchedField` fast path only. Read `{b: 2, "a/~": 1}`.
  discard success("names/lookup", read(input, Lookup))

template checkFieldSkip*(read, nested: untyped) =
  ## Check `nextMatchedField` with `canSkip = true` on `{extra: <nested>, a: 1}`.
  discard success("names/lookupSkip", read(nested, LookupSkip))

proc deserialize*[D: NamedDeserializer and Skippable](d: var D; t: typedesc[
    AfterSkip]): AfterSkip {.raises: SerdeFailure.} =
  d.openRecord()
  # The width is the number of known fields, not the incoming field count.
  case d.nextField(RecordPosition(0), 1)
  of ByName(key):
    if key != "extra": reject(invalidValue, "expected extra")
    d.skipValue()
  of NameEnd(): reject(invalidValue, "expected a named field")
  case d.nextField(RecordPosition(1), 1)
  of ByName(key):
    if key != "a" or d.readInt() != 1: reject(invalidValue, "expected a: 1 after skip")
  of NameEnd(): reject(invalidValue, "lost field after skip")
  case d.nextField(RecordPosition(2), 1)
  of NameEnd(): d.closeRecord()
  of ByName(key): reject(invalidValue, "extra field after skip: " & key)
  result = AfterSkip()

template checkSkip*(read, nested: untyped) =
  ## Check that both manual and marked decoders skip one unknown child.
  ## Supply `{extra: <nested child>, a:1}`. The following field must be intact.
  discard success("names/skip", read(nested, AfterSkip))
  block:
    let marked: Marked = success("names/marked", read(nested, Marked))
    if marked.a != 1: fail("names/skip", "lost field after unknown child")

template checkMapWriter*(write, expected: untyped) =
  ## Compare the native map containing only integer key `5` and value `[1, 2]`.
  block:
    var tab = initTable[int, seq[int]]()
    tab[5] = @[1, 2]
    same("map/write", useWrite(write, tab), expected)

proc deserialize*[D: MapDeserializer](d: var D; t: typedesc[MapProbe]): MapProbe {.raises: SerdeFailure.} =
  let n = d.openMap()
  case n
  of UnknownCount(): discard
  of ExactCount(actual):
    if actual != 1: reject(invalidValue, "expected one map pair")
  if not d.nextKey(PairPosition(0), n) or d.readInt() != 5: reject(invalidValue, "expected key 5")
  d.nextValue(PairPosition(0))
  if deserialize(d, seq[int]) != @[1, 2]: reject(invalidValue, "incorrect map value")
  if d.nextKey(PairPosition(1), n): reject(invalidValue, "extra key")
  d.closeMap()
  result = MapProbe()

template checkMapReader*(read, one, duplicate: untyped) =
  ## Check native map framing and duplicate keys.
  ## Supply the pair `5` to `[1, 2]`, then two pairs with key `5` and empty
  ## sequence values. The duplicate must fail at `/1/key`.
  block:
    discard success("map/framing", read(one, MapProbe))
    failure("map/duplicate", read(duplicate, Table[int, seq[int]]), duplicateField, "/1/key")

template checkBytesWriter*(write, expected: untyped) =
  ## Compare the reference encoding of bytes `00 80 ff`.
  same("bytes/write", useWrite(write, @[0'u8, 128, 255]), expected)

template checkBytesReader*(read, input: untyped) =
  ## Read bytes `00 80 ff` from an independent fixture.
  same("bytes/read", read(input, seq[byte]), @[0'u8, 128, 255])

template checkNumbers*(write, read: untyped) =
  ## Opt in only for full-width signed, unsigned and floating-point formats.
  roundTrip(write, read, "numbers/int64", low(int64), int64)
  roundTrip(write, read, "numbers/int64Max", high(int64), int64)
  roundTrip(write, read, "numbers/uint64", high(uint64), uint64)
  roundTrip(write, read, "numbers/float32", 1.25'f32, float32)
  roundTrip(write, read, "numbers/float64", -2.5'f64, float64)
  block:
    let aboveInt64 = uint64(high(int64)) + 1
    let wire = success("numbers/aboveInt64", useWrite(write, aboveInt64))
    same("numbers/aboveInt64", read(wire, uint64), aboveInt64)
    failure("numbers/aboveInt64", read(wire, int64), outOfRange)
    let negative = success("numbers/negative", useWrite(write, -1))
    failure("numbers/negative", read(negative, uint8), outOfRange)
    let large = success("numbers/large", useWrite(write, high(uint64)))
    failure("numbers/large", read(large, int64), outOfRange)
    let below = success("numbers/int8", useWrite(write, -129))
    failure("numbers/int8", read(below, int8), outOfRange)
    let above = success("numbers/uint8", useWrite(write, 256))
    failure("numbers/uint8", read(above, uint8), outOfRange)

template checkLimits*(read, nested, text: untyped) =
  ## Check inclusive decode budgets and rejection of negative settings.
  ## Supply `read(input, T, limits)` and reference encodings of `[[1, 2]]`
  ## and `"é"`. The text fixture's length must count wire bytes.
  block:
    let exact = DecodeLimits(maxDepth: 2, maxItems: 2, maxTotalItems: 3)
    same("limits/nested", read(nested, seq[seq[int]], exact), @[@[1, 2]])
    let bytes = DecodeLimits(maxStringBytes: 2, maxInputBytes: text.len)
    same("limits/text", read(text, string, bytes), "é")
    for invalid in [DecodeLimits(maxDepth: -1), DecodeLimits(maxItems: -1),
        DecodeLimits(maxTotalItems: -1), DecodeLimits(maxStringBytes: -1),
        DecodeLimits(maxBinaryBytes: -1), DecodeLimits(maxInputBytes: -1)]:
      failure("limits/negative", read(text, string, invalid), invalidValue)
    # Length-prefixed and streaming readers can detect excess at different paths.
    failure("limits/depth", read(nested, seq[seq[int]], DecodeLimits(maxDepth: 1)), outOfRange, "", false)
    failure("limits/items", read(nested, seq[seq[int]], DecodeLimits(maxItems: 1)), outOfRange, "", false)
    failure("limits/total", read(nested, seq[seq[int]], DecodeLimits(maxTotalItems: 2)), outOfRange, "", false)
    failure("limits/string", read(text, string, DecodeLimits(maxStringBytes: 1)), outOfRange)
    failure("limits/input", read(text, string, DecodeLimits(maxInputBytes: text.len - 1)), outOfRange)

proc peekTwice[D: KindReader](d: var D; expected: ValueKind) {.raises: SerdeFailure.} =
  let first = d.peekKind()
  let second = d.peekKind()
  if first != second: reject(invalidValue, "non-idempotent peekKind")
  if first != expected: reject(wrongType, "unexpected peekKind")

proc deserialize*[D: KindReader](d: var D; t: typedesc[KindNull]): KindNull {.raises: SerdeFailure.} =
  d.peekTwice(vkNull)
  if d.readPresence(): reject(invalidValue, "expected null after vkNull")
  result = KindNull()

proc deserialize*[D: KindReader](d: var D; t: typedesc[KindBool]): KindBool {.raises: SerdeFailure.} =
  d.peekTwice(vkBool)
  if not d.readBool(): reject(invalidValue, "expected true after vkBool")
  result = KindBool()

proc deserialize*[D: KindReader](d: var D; t: typedesc[KindNumber]): KindNumber {.raises: SerdeFailure.} =
  d.peekTwice(vkNumber)
  if d.readInt() != 42: reject(invalidValue, "expected 42 after vkNumber")
  result = KindNumber()

proc deserialize*[D: KindReader](d: var D; t: typedesc[KindString]): KindString {.raises: SerdeFailure.} =
  d.peekTwice(vkString)
  if d.readString() != "hi": reject(invalidValue, "expected hi after vkString")
  result = KindString()

proc deserialize*[D: KindReader](d: var D; t: typedesc[KindArray]): KindArray {.raises: SerdeFailure.} =
  d.peekTwice(vkArray)
  let n = d.openSeq()
  if not d.nextElement(ElementPosition(0), n): reject(invalidValue, "expected element 0")
  d.peekTwice(vkNumber)
  if d.readInt() != 1: reject(invalidValue, "expected 1 inside array")
  if d.nextElement(ElementPosition(1), n): reject(invalidValue, "extra array element")
  d.closeSeq()
  result = KindArray()

proc deserialize*[D: KindReader and NamedDeserializer](d: var D; t: typedesc[KindObject]):
    KindObject {.raises: SerdeFailure.} =
  d.peekTwice(vkObject)
  d.openRecord()
  case d.nextField(RecordPosition(0), 1)
  of ByName(k):
    if k != "a": reject(invalidValue, "expected field a")
    d.peekTwice(vkString)
    if d.readString() != "x": reject(invalidValue, "expected x inside object")
  of NameEnd(): reject(missingField, "a")
  case d.nextField(RecordPosition(1), 1)
  of NameEnd(): d.closeRecord()
  of ByName(k): reject(invalidValue, "extra field " & k)
  result = KindObject()

proc deserialize*[D: KindReader](d: var D; t: typedesc[KindBytes]): KindBytes {.raises: SerdeFailure.} =
  d.peekTwice(vkBytes)
  if deserialize(d, seq[byte]) != @[0'u8, 128, 255]: reject(invalidValue, "expected bytes after vkBytes")
  result = KindBytes()

proc deserialize*[D: KindReader and Skippable](d: var D; t: typedesc[KindExtension]):
    KindExtension {.raises: SerdeFailure.} =
  d.peekTwice(vkExtension)
  d.skipValue()
  result = KindExtension()

proc deserialize*[D: KindReader](d: var D; t: typedesc[KindEof]): KindEof {.raises: SerdeFailure.} =
  discard d.peekKind()
  result = KindEof()

proc deserialize*[D: KindReader and Skippable](d: var D; t: typedesc[KindSkip]):
    KindSkip {.raises: SerdeFailure.} =
  d.peekTwice(vkArray)
  d.skipValue()
  result = KindSkip()

proc deserialize*[D: KindReader](d: var D; t: typedesc[KindRecipient]): KindRecipient {.raises: SerdeFailure.} =
  let first = d.peekKind()
  let second = d.peekKind()
  if first != second: reject(invalidValue, "non-idempotent peekKind")
  case first
  of vkNumber:
    result = KindRecipient.ChatNumber(number: deserialize(d, int64))
  of vkString:
    result = KindRecipient.Channel(username: deserialize(d, string))
  else:
    reject(wrongType, "expected chat ID or username")

func isChatNumber(r: KindRecipient; expected: int64): bool =
  case r
  of ChatNumber(n): result = n == expected
  else: result = false

func isChannel(r: KindRecipient; expected: string): bool =
  case r
  of Channel(name): result = name == expected
  else: result = false

template checkKindReader*(read, nullWire, boolWire, numberWire, stringWire,
    arrayWire, objectWire, eofWire: untyped) =
  ## Check optional `KindReader` lookahead (`peekKind`) idempotence, core kinds,
  ## manual `D: KindReader` dispatch and EOF rejection.
  ## Supply `null`, `true`, `42`, `"hi"`, `[1]`, `{"a":"x"}` and empty input.
  block:
    discard success("kind/null", read(nullWire, KindNull))
    discard success("kind/bool", read(boolWire, KindBool))
    discard success("kind/number", read(numberWire, KindNumber))
    discard success("kind/string", read(stringWire, KindString))
    discard success("kind/array", read(arrayWire, KindArray))
    discard success("kind/object", read(objectWire, KindObject))
    if not isChatNumber(success("kind/recipientNumber", read(numberWire, KindRecipient)), 42):
      fail("kind/recipientNumber", "unexpected recipient number")
    if not isChannel(success("kind/recipientString", read(stringWire, KindRecipient)), "hi"):
      fail("kind/recipientString", "unexpected recipient channel")
    failure("kind/recipientBool", read(boolWire, KindRecipient), wrongType)
    failure("kind/recipientObject", read(objectWire, KindRecipient), wrongType)
    failure("kind/eof", read(eofWire, KindEof), invalidSyntax)

template checkKindSkip*(read, arrayWire: untyped) =
  ## Check `skipValue` immediately after double `peekKind` on `[1]`.
  discard success("kind/skip", read(arrayWire, KindSkip))

template checkKindBytes*(read, input: untyped) =
  ## Check `vkBytes` lookahead on native binary `00 80 ff`.
  discard success("kind/bytes", read(input, KindBytes))

template checkKindExtension*(read, input: untyped) =
  ## Check `vkExtension` lookahead and skip on a native extension value.
  discard success("kind/extension", read(input, KindExtension))
