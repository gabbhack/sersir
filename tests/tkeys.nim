## Canonical key priority, additive aliases, exact spelling matching,
## nested-frame independence, and directional key asymmetry (S06: A13, A14, A15, A105).
import checkcalls
import std/[assertions, strutils]
import sersir, named
import sersir/plugin/markers

# A13: renameAll(SnakeCase) + aliases("id") -> canonical "user_id" and alias "id"
# map to the same slot; raw original field name "userId" is NOT implicitly added!
type
  StrictUser {.serde(renameAll(SnakeCase), denyUnknownFields).} = object
    userId {.aliases("id", "id", "user_id").}: int

const strictDump = ssPlanDump((StrictUser, ), "semantic")
assert "canonical=user_id" in strictDump
assert "inputs=[user_id,id]" in strictDump
assert "userId" notin strictDump.split("inputs=[")[1].split("]")[0]

proc testA13() =
  # Canonical key accepted and written.
  var d1 = script(@["user_id"], @[7])
  let u1 = must(decode(d1, StrictUser))
  assert u1.userId == 7
  var w1 = KeyWriter()
  assert must(encode(w1, u1)) == @["user_id"]

  # Alias key maps to the same slot.
  var d2 = script(@["id"], @[9])
  assert must(decode(d2, StrictUser)).userId == 9

  # Original Nim identifier "userId" is NOT implicitly accepted in strict mode.
  var dRaw = script(@["userId"], @[11])
  let eRaw = rejected(decode(dRaw, StrictUser))
  assert eRaw.kind == unknownField and eRaw.path == "/userId"

  # Exact string matching (no Nim style-insensitive normalization).
  for bad in ["user__id", "User_Id", "ID", "i_d"]:
    var dBad = script(@[bad], @[1])
    let eBad = rejected(decode(dBad, StrictUser))
    assert eBad.kind == unknownField and eBad.path == "/" & bad

  # Missing required key reports canonical "user_id".
  var dEmpty = script(@[], @[])
  let eMiss = rejected(decode(dEmpty, StrictUser))
  assert eMiss.kind == missingField and eMiss.path == "/user_id"

# A14: renamed("user_id") + aliases("id", "old/a~") is allowed;
# canonical is "user_id", missing key -> missingField /user_id,
# duplicate via alias reports the second actual spelling.
type
  RenamedUser {.serde(renameAll(KebabCase), denyUnknownFields).} = object
    userId {.renamed("user_id"), aliases("id", "old/a~").}: int

const renamedDump = ssPlanDump((RenamedUser, ), "semantic")
assert "output=user_id" in renamedDump
assert "canonical=user_id" in renamedDump
assert "inputs=[user_id,id,old/a~]" in renamedDump

proc testA14() =
  var w = KeyWriter()
  assert must(encode(w, RenamedUser(userId: 5))) == @["user_id"]

  var d1 = script(@["id"], @[12])
  assert must(decode(d1, RenamedUser)).userId == 12

  var d2 = script(@["old/a~"], @[13])
  assert must(decode(d2, RenamedUser)).userId == 13

  # Neither raw "userId" nor overridden renameAll "user-id" is accepted.
  for bad in ["userId", "user-id"]:
    var dBad = script(@[bad], @[1])
    let eBad = rejected(decode(dBad, RenamedUser))
    assert eBad.kind == unknownField and eBad.path == "/" & bad

  # Missing key reports canonical /user_id.
  var dMiss = script(@[], @[])
  let eMiss = rejected(decode(dMiss, RenamedUser))
  assert eMiss.kind == missingField and eMiss.path == "/user_id"

  # Duplicate "id" then "old/a~" reports /old~1a~0 before reading second value.
  var dDup = script(@["id", "old/a~"], @[1])
  let eDup = rejected(decode(dDup, RenamedUser))
  assert eDup.kind == duplicateField and eDup.path == "/old~1a~0"

# Nested frames have independent key spaces.
type
  Inner {.serde.} = object
    id: int
  Outer {.serde.} = object
    id: int
    inner: Inner

proc testNestedIndependence() =
  var w = KeyWriter()
  assert must(encode(w, Outer(id: 1, inner: Inner(id: 2)))) == @["id", "inner", "id"]

# A105: separate directional projections allow asymmetric key swaps
# while preserving per-direction uniqueness and exact keys.
type
  SwapOut {.serialize.} = object
    a {.renameSerialize("b").}: int
    b {.renameSerialize("a").}: int
  SwapIn {.deserialize.} = object
    a {.renameDeserialize("b").}: int
    b {.renameDeserialize("a").}: int
  ReshapeIn {.deserialize.} = object
    first {.renameDeserialize("x"), aliases("a").}: int
    second {.renameDeserialize("y").}: int

proc testA105() =
  var w = KeyWriter()
  assert must(encode(w, SwapOut(a: 10, b: 20))) == @["b", "a"]

  var d = script(@["b", "a"], @[10, 20])
  let s = must(decode(d, SwapIn))
  assert s.a == 10 and s.b == 20

  var d2 = script(@["a", "y"], @[3, 4])
  let r = must(decode(d2, ReshapeIn))
  assert r.first == 3 and r.second == 4

testA13()
testA14()
testNestedIndependence()
testA105()
