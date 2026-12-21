import std/[assertions, result, tables]
import sersir, sersir/maps
from named import script

type Simple {.denyUnknownFields.} = object
  id: int
deriveSerde(Simple)
var extra = script(@["a/b~c"], @[1])
let err = decode(extra, Simple).error(default(SerdeError))
assert err.kind == unknownField and err.path == "/a~1b~0c"
var missing = script(@[], @[])
assert decode(missing, Simple).error(default(SerdeError)).path == "/id"

type Entry {.serde(renameAll(SnakeCase)).} = object
  aValue {.aliases("old", SnakeCase).}: int
  enabled {.defaultValue: 3.}: int8
  hidden {.skipped.}: int
var good = script(@["future", "old", "hidden"], @[2, 4, 8])
let v = decode(good, Entry).get(default(Entry))
assert v.aValue == 4 and v.enabled == 3 and v.hidden == 0 and good.skipped == 2
var twice = script(@["a_value", "old"], @[1, 2])
let duplicate = decode(twice, Entry).error(default(SerdeError))
assert duplicate.kind == duplicateField and duplicate.path == "/old"
var mapReader = script(@["a", "b"], @[4, 2])
let map = decode(mapReader, Table[string, int]).get(initTable[string, int]())
assert map.len == 2 and map.getOrDefault("b") == 2
var dup = script(@["a", "a"], @[1, 2])
assert decode(dup, Table[string, int]).error(default(SerdeError)).kind == duplicateField

# Wide schemas: slots above index 63 must stay independent.
type Wide = object
  f0, f1, f2, f3, f4, f5, f6, f7, f8, f9: int
  f10, f11, f12, f13, f14, f15, f16, f17, f18, f19: int
  f20, f21, f22, f23, f24, f25, f26, f27, f28, f29: int
  f30, f31, f32, f33, f34, f35, f36, f37, f38, f39: int
  f40, f41, f42, f43, f44, f45, f46, f47, f48, f49: int
  f50, f51, f52, f53, f54, f55, f56, f57, f58, f59: int
  f60, f61, f62, f63, f64: int
deriveSerde(Wide)
var names: seq[string] = @[]
var values: seq[int] = @[]
for i in 0 .. 64:
  names.add "f" & $i
  values.add i
var all = script(names, values)
let wide = decode(all, Wide).get(default(Wide))
assert wide.f63 == 63 and wide.f64 == 64
for name in ["f0", "f63", "f64"]:
  var repeat = script(@[name, name], @[1, 2])
  assert decode(repeat, Wide).error(default(SerdeError)).kind == duplicateField

# Test the optional schema dispatch without depending on an external format.
import sersir/keys
const sorted = ["", "a", "aaa", "aba", "λ", "я"]
for i in 0 ..< sorted.len:
  case matchField(sorted[i], sorted)
  of ByIndex(ix): assert ix == i
  else: assert false
case matchField("not in table", sorted)
of ByName(key): assert key == "not in table"
else: assert false

# A named-only format must never coerce a numeric key to a string.
var notNumeric = script(@["1"], @[4])
assert decode(notNumeric, Table[int, int]).error(default(SerdeError)).kind == unsupportedValue

# Registration is not a wire policy. Explicit exclusions are known even in strict mode.
type
  Strict {.serde(renameAll(SnakeCase), denyUnknownFields).} = object
    userId: int
    ignored {.skipDeserializing.}: int
  Open {.serdeOptions(renameAll(SnakeCase)).} = object
    userId: int
deriveDeserialize(Open)
var withExtra = script(@["new", "user_id"], @[3, 5])
assert decode(withExtra, Open).get(default(Open)).userId == 5
assert withExtra.skipped == 1
var denied = script(@["new", "user_id"], @[3, 5])
assert decode(denied, Strict).error(default(SerdeError)).kind == unknownField
assert denied.skipped == 0
var excluded = script(@["ignored", "user_id"], @[3, 5])
assert decode(excluded, Strict).get(default(Strict)).userId == 5
assert excluded.skipped == 1

# Excluded fields have independent presence, shared across their spellings.
type Redacted {.serde(denyUnknownFields).} = object
  id {.skipDeserializing, aliases("old"), defaultValue: 9.}: int
  rest {.skipped.}: int
var separate = script(@["old", "rest"], @[1, 2])
let defaults = decode(separate, Redacted).get(default(Redacted))
assert defaults.id == 9 and defaults.rest == 0 and separate.skipped == 2
for name in ["id", "old"]:
  var repeated = script(@["id", name], @[1, 2])
  let err = decode(repeated, Redacted).error(default(SerdeError))
  assert err.kind == duplicateField and err.path == "/" & name and repeated.skipped == 1
