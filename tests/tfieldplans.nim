## Validate the optional capabilities independently of a wire format.
import checkcalls, std/assertions
import sersir, sersir/keys, named
from models import User

var
  planned {.threadvar.}: int
  emitted {.threadvar.}: int
  perfect {.threadvar.}: int
  fallback {.threadvar.}: int

proc nextMatchedField*(d: var Named; index: RecordPosition; names: openArray[string]; expected: SpellingHint;
    plan: openArray[KeyPlanEntry]; canSkip: bool): MatchedField {.raises: SerdeFailure.} =
  inc planned
  for i, name in names:
    let match = matchKey(name, names, plan)
    assert match.found and int(match.id) == i
  if names.len == 16 or names.len == 5:
    # Without even seeds Wide grows to 32 slots and User falls back.
    assert plan.len == 17, "expected 16 slots for " & $names.len & " fields"
    inc perfect
  elif names.len == 9:
    assert plan.len == 1
    inc fallback
  case d.nextField(index, names.len)
  of NameEnd(): return MatchEnd()
  of ByName(key):
    if key == "" and names[0] == "": assert not expected.found
    if key == "wire": assert expected.found and names[int(expected.id)] == key
    if key == "extra": assert expected.found and names[int(expected.id)] == "extra"
    if key == "past": return MatchHit(spelling: SpellingId(names.len))
    if key == "negative": return MatchHit(spelling: SpellingId(-4))
    if key == "illegal": return MatchSkipped()
    if key == "expected":
      assert int(index) == 0 and expected.found and names[int(expected.id)] == "id"
      return MatchHit(spelling: expected.id)
    let match = matchKey(key, names, plan)
    if match.found: return MatchHit(spelling: match.id)
    if canSkip:
      atPath(key): d.skipValue()
      return MatchSkipped()
    result = MatchUnknown(name: key)

template writeStaticField*(w: var KeyWriter; index: RecordPosition; key: static[string]) {.untyped.} =
  const spelling = key
  inc emitted
  w.writeField(index, spelling)

func zero(x: int): bool = x == 0

type
  Row {.deserialize.} = object
    id {.aliases("old/~").}: int
    extra {.defaultValue: 0.}: int
  RowOut {.serialize.} = object
    id: int
    extra {.skipSerializeIf(zero).}: int
  Conditional {.serialize.} = object
    first {.skipSerializeIf(zero).}: int
    required: int
  External {.serde.} = object
    case
    of First: id: int
    of Empty: discard
  Internal {.serialize(tag("type")).} = object
    case
    of Second: id: int
    of Omitted: extra {.skipSerializeIf(zero).}: int
  Adjacent {.serde(tag("type"), content("data")).} = object
    case
    of Third: id: int
    of Done: discard
  Strict {.serde(denyUnknownFields).} = object
    id: int
  Wide {.serde(defaultValue).} = object
    f00, f01, f02, f03, f04, f05, f06, f07, f08, f09, f10, f11, f12, f13, f14, f15: int
  Colliding {.serde(defaultValue).} = object
    fa00, fb00, fc00, fd00, fe00, ff00, fg00, fh00, fi00: int

var input = script(@["expected", "", "iD", "extra"], @[11, 12, 13, 14])
let row = must(decode(input, Row))
assert row.id == 11 and row.extra == 14 and input.skipped == 2 and planned == 5

# KeyWriter checks each runtime ordinal and the announced width of every frame.
template checkKeys(value, expected: untyped) {.untyped.} =
  block:
    var output = KeyWriter()
    emitted = 0
    let keys = must(encode(output, value))
    assert keys == expected and emitted == keys.len

checkKeys(RowOut(id: 1), @["id"])
checkKeys(Conditional(required: 2), @["required"])
checkKeys(Conditional(first: 1, required: 2), @["first", "required"])
checkKeys(First(id: 1), @["First", "id"])
checkKeys(Second(id: 2), @["type", "id"])
checkKeys(Omitted(extra: 0), @["type"])
checkKeys(Third(id: 3), @["type", "data", "id"])

var duplicate = script(@["id", "old/~"], @[1])
assert rejected(decode(duplicate, Row)).path == "/old~1~0"
var missingValue = script(@["not/~id"], @[])
assert rejected(decode(missingValue, Row)).path == "/not~1~0id"
var strict = script(@["other"], @[])
assert rejected(decode(strict, Strict)).path == "/other" and strict.skipped == 0
for key in ["past", "negative", "illegal"]:
  var invalid = script(@[key], @[])
  assert rejected(decode(invalid, Strict)).kind == invalidValue
var many = script(@["f15", "f25", "f01"], @[15, 25, 1])
assert must(decode(many, Wide)).f15 == 15 and many.skipped == 1 and perfect == 4
var collision = script(@["fh00", "fx00", "fa00"], @[1, 2, 3])
assert must(decode(collision, Colliding)).fa00 == 3 and collision.skipped == 1 and fallback == 4
var emptyUser = script(@[], @[])
assert rejected(decode(emptyUser, User)).kind == missingField and perfect == 5

type HintKeys {.deserialize.} = object
  first {.renamed("").}: int
  second {.renameDeserialize("wire").}: int
var hints = script(@["", "wire"], @[11, 12])
let hintRow = must(decode(hints, HintKeys))
assert hintRow.first == 11 and hintRow.second == 12
assert canHint("id_1.A-z")
assert not canHint("") and not canHint("a/b") and not canHint("é")
