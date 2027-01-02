## Inspect the plugin's plan using the same lookup path as a named adapter.
import checkcalls, named, sersir, sersir/keys, std/assertions

var checked {.threadvar.}: int

proc nextMatchedField*(d: var Named; index: RecordPosition; names: openArray[string]; expected: SpellingHint;
    plan: openArray[KeyPlanEntry]; canSkip: bool): MatchedField {.raises: SerdeFailure.} =
  if int(index) == 0:
    inc checked
    if names[0] == "fa00":
      assert plan.len == 1
    else:
      assert plan.len > 1
      if names[0].len != names[1].len: assert int(plan[0]) == 0
      else: assert (int(plan[0]) and 1) == 1
    for i, name in names:
      let hit = matchKey(name, names, plan)
      assert hit.found and int(hit.id) == i
    assert not matchKey("fx00", names, plan).found
    assert not matchKey("mix_value", names, plan).found
  case d.nextField(index, names.len)
  of NameEnd(): result = MatchEnd()
  of ByName(key): result = matchField(key, names, plan)

type
  Bounds {.deserialize.} = object
    min_value, max_value: int
  Items {.deserialize.} = object
    item_a_id, item_b_id: int
  Names {.deserialize.} = object
    first_name, front_name: int
  Middle {.deserialize.} = object
    abcdXefgh, abcdYefgh: int
  Lengths {.deserialize.} = object
    a, bb: int
  OddSeed {.deserialize.} = object
    age, add: int
  Collision {.deserialize.} = object
    fa00, fb00: int

template checkPair(T, first, second: untyped) =
  block:
    var input = script(@[second, first], @[2, 1])
    discard must(decode(input, T))

checkPair(Bounds, "min_value", "max_value")
checkPair(Items, "item_a_id", "item_b_id")
checkPair(Names, "first_name", "front_name")
checkPair(Middle, "abcdXefgh", "abcdYefgh")
checkPair(Lengths, "a", "bb")
checkPair(OddSeed, "age", "add") # Seed 1 collides; both 2 and 3 would fit.
checkPair(Collision, "fa00", "fb00")
assert checked == 7
