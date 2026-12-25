import checkcalls
import std/[assertions, opt]
import sersir
from packed import PackedWriter, reader
from named import KeyWriter, script
from settings import Role

# A07: unique enum with explicit string reprs, implicit names, and a custom `$`.
# Default enum mapping must use declared members only; custom `$` must not affect it.
type
  Mode = enum
    fast = "turbo"
    slow
    camelCase
  ModeAlias = Mode

func `$`*(m: Mode): string =
  case m
  of fast: "CUSTOM_FAST"
  of slow: "CUSTOM_SLOW"
  of camelCase: "camel_case"

# Confirm the custom `$` is actually active in normal Nim code.
assert $fast == "CUSTOM_FAST" and $slow == "CUSTOM_SLOW" and $camelCase == "camel_case"

# Root without derive: independent write check (packed string framing: len + bytes).
proc encodeText(s: string): seq[byte] =
  result = @[byte(s.len)]
  for ch in s: result.add byte(ch)

proc addText(dest: var seq[byte]; s: string) =
  dest.add byte(s.len)
  for ch in s: dest.add byte(ch)

var wFast = default(PackedWriter)
assert must(encode(wFast, fast)) == encodeText("turbo")
var wSlow = default(PackedWriter)
assert must(encode(wSlow, slow)) == encodeText("slow")
var wCamel = default(PackedWriter)
assert must(encode(wCamel, camelCase)) == encodeText("camelCase")

# Root without derive: independent read check (exact byte-for-byte match only).
var rFast = reader(encodeText("turbo"))
assert must(decode(rFast, Mode)) == fast
var rSlow = reader(encodeText("slow"))
assert must(decode(rSlow, ModeAlias)) == slow
var rCamel = reader(encodeText("camelCase"))
assert must(decode(rCamel, Mode)) == camelCase

# Reject custom `$` output, replaced identifier, case/style variants, and ordinal text.
for bad in ["CUSTOM_FAST", "CUSTOM_SLOW", "fast", "TURBO", "Slow", "camel_case", "camelcase", "0", ""]:
  var rBad = reader(encodeText(bad))
  let err = rejected(decode(rBad, Mode))
  assert err.kind == invalidValue and err.path == ""

# Field, collection, and explicit case selector with custom `$` enum.
type
  ModeRecord {.serde.} = object
    primary: Mode
    items: seq[Mode]
    extra: Opt[Mode]
    case active: Mode
    of fast: speed: int
    of slow: delay: int
    of camelCase: tag: string

  NamedMode {.serde.} = object
    primary: Mode
    case active: Mode
    of fast: speed: int
    of slow: delay: int
    of camelCase: tag: string

var nIn = script(
  @["primary", "active", "speed"],
  @[99],
  @["slow", "turbo"]
)
let namedRec = must(decode(nIn, NamedMode))
assert namedRec.primary == slow and namedRec.active == fast and namedRec.speed == 99

# Also test packed full ModeRecord (including seq[Mode], Opt[Mode], and selector).
var recWriter = default(PackedWriter)
let recVal = ModeRecord(
  primary: camelCase,
  items: @[fast, slow],
  extra: some(fast),
  active: fast,
  speed: 77
)
let recBytes = must(encode(recWriter, recVal))
# Positional layout emits selectors before regular and payload fields.
var expected: seq[byte] = @[]
expected.addText "turbo"
expected.addText "camelCase"
expected.add 2'u8
expected.addText "turbo"
expected.addText "slow"
expected.add 1'u8
expected.addText "turbo"
expected.add 77'u8
assert recBytes == expected

var recReader = reader(expected)
let decodedRec = must(decode(recReader, ModeRecord))
assert decodedRec.primary == camelCase
assert decodedRec.items == @[fast, slow]
case decodedRec.extra
of Some(v): assert v == fast
of None(): assert false
assert decodedRec.active == fast and decodedRec.speed == 77

# Holey enum with explicit ordinals, explicit & implicit reprs, and custom `$`.
type
  HttpStatus = enum
    ok = (200, "ok")
    notFound = (404, "not_found")
    teapot = 418

func `$`*(h: HttpStatus): string = "HTTP_" & $ord(h)
assert $ok == "HTTP_200" and $teapot == "HTTP_418"

var wh1 = default(PackedWriter)
assert must(encode(wh1, ok)) == encodeText("ok")
var wh2 = default(PackedWriter)
assert must(encode(wh2, notFound)) == encodeText("not_found")
var wh3 = default(PackedWriter)
assert must(encode(wh3, teapot)) == encodeText("teapot")

var rh1 = reader(encodeText("ok"))
assert must(decode(rh1, HttpStatus)) == ok
var rh2 = reader(encodeText("not_found"))
assert must(decode(rh2, HttpStatus)) == notFound
var rh3 = reader(encodeText("teapot"))
assert must(decode(rh3, HttpStatus)) == teapot
var rhBad = reader(encodeText("HTTP_200"))
assert rejected(decode(rhBad, HttpStatus)).kind == invalidValue
var rhOrd = reader(encodeText("200"))
assert rejected(decode(rhOrd, HttpStatus)).kind == invalidValue

# Large enum (> 8 members) exercises binary-search path in plannedIndex.
type
  Month = enum
    m01 = "jan", m02 = "feb", m03 = "mar", m04 = "apr",
    m05 = "may", m06 = "jun", m07 = "jul", m08 = "aug",
    m09 = "sep", m10 = "oct", m11 = "nov", m12 = "dec"

func `$`*(m: Month): string = "MONTH"
var wm = default(PackedWriter)
assert must(encode(wm, m10)) == encodeText("oct")
var rm = reader(encodeText("dec"))
assert must(decode(rm, Month)) == m12
var rmFirst = reader(encodeText("apr"))
assert must(decode(rmFirst, Month)) == m04
var rmBad = reader(encodeText("OCT"))
assert rejected(decode(rmBad, Month)).kind == invalidValue

# Cross-module enum works even without importing enum members into scope.
var roleIn = reader(encodeText("admin"))
let role = must(decode(roleIn, Role))
var roleOut = default(PackedWriter)
assert must(encode(roleOut, role)) == encodeText("admin")

# Manual enum codec is NOT blocked even for an enum with duplicate string reprs.
type
  DupManual = enum
    firstItem = "item"
    secondItem = "item"

proc serialize*[S: Serializer](s: var S; x: DupManual) {.raises: SerdeFailure.} =
  case x
  of firstItem: serialize(s, "manual_first")
  of secondItem: serialize(s, "manual_second")

proc deserialize*[D: Deserializer](d: var D; t: typedesc[DupManual]): DupManual {.raises: SerdeFailure.} =
  let text = deserialize(d, string)
  if text == "manual_first": return firstItem
  if text == "manual_second": return secondItem
  reject(invalidValue, "unknown manual enum")

type
  ManualHolder {.serde.} = object
    item: DupManual
    case which: DupManual
    of firstItem: a: int
    of secondItem: b: int

var dmIn = reader(encodeText("manual_second"))
assert must(decode(dmIn, DupManual)) == secondItem
var dmOut = default(PackedWriter)
assert must(encode(dmOut, firstItem)) == encodeText("manual_first")

var mhBytes: seq[byte] = @[]
mhBytes.addText "manual_second"
mhBytes.addText "manual_first"
mhBytes.add 55'u8
var mhIn = reader(mhBytes)
let mh = must(decode(mhIn, ManualHolder))
assert mh.item == firstItem and mh.which == secondItem and mh.b == 55

# Native sum tags keep their own contract, separate from enum default mapping.
type
  NativeEvent {.serde(renameAll(SnakeCase)).} = object
    case
    of UserJoined: id: int
    of UserLeft: discard

var sumOut = default(KeyWriter)
assert must(encode(sumOut, NativeEvent.UserJoined(id: 5))) == @["user_joined", "id"]
