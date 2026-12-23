## Validate the optional capabilities independently of a wire format.
import checkcalls, std/assertions
import sersir, sersir/keys, named

var
  planned {.threadvar.}: int
  emitted {.threadvar.}: int
  perfect {.threadvar.}: int
  fallback {.threadvar.}: int

proc nextPlannedField*(d: var Named; index: int; names: openArray[string]; expected: int; plan: openArray[int];
    canSkip: bool; unknown: var string): int {.raises: SerdeFailure.} =
  inc planned
  for i, name in names:
    assert plannedIndex(name, names, plan) == i
  if names.len == 16:
    assert plan.len > 1
    inc perfect
  elif names.len == 9:
    assert plan.len == 1
    inc fallback
  case d.nextField(index, names.len)
  of NoField(): return PlanEnd
  of ByName(key):
    if key == "extra": assert expected >= 0 and names[expected] == "extra"
    if key == "past": return names.len
    if key == "negative": return -4
    if key == "illegal": return PlanSkipped
    if key == "expected":
      assert index == 0 and expected >= 0 and names[expected] == "id"
      return expected
    result = plannedIndex(key, names, plan)
    if result >= 0: return
    if canSkip:
      atPath(key): d.skipValue()
      return PlanSkipped
    unknown = key
    result = PlanUnknown
  else: panic "unexpected ordinal"

proc writeStaticField*(w: var KeyWriter; index: int; key: static[string]) {.raises: SerdeFailure.} =
  inc emitted
  w.writeField(index, key)

func zero(x: int): bool = x == 0

type
  Row {.serde.} = object
    id {.aliases("old/~").}: int
    extra {.skipSerializeIf(zero), defaultValue: 0.}: int
  Strict {.serde(denyUnknownFields).} = object
    id: int
  Wide {.serde(defaultValue).} = object
    f00, f01, f02, f03, f04, f05, f06, f07, f08, f09, f10, f11, f12, f13, f14, f15: int
  Colliding {.serde(defaultValue).} = object
    fa00, fb00, fc00, fd00, fe00, ff00, fg00, fh00, fi00: int

var input = script(@["expected", "", "iD", "extra"], @[11, 12, 13, 14])
let row = must(decode(input, Row))
assert row.id == 11 and row.extra == 14 and input.skipped == 2 and planned == 5
var output: KeyWriter
assert must(encode(output, Row(id: 1))) == @["id"] and emitted == 1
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
