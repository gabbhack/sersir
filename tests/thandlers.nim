import std/[result, assertions]
import sersir, named, packed
from handlers import Row, Pair

# Same signatures as the owner's hooks. A type-only import must not select these.
proc writeId[S: Serializer](v: int; s: var S) = assert false
proc readId[D: Deserializer](d: var D): int = 99
func omitted(n: int): bool = false
func init[T](): T = T(99)
func fallback(): int = 99
proc report(name, key: string) = assert false
type Offset = object

# Explicit witnesses must not dispatch to broader client overloads.
proc serialize[C; S: Serializer](c: typedesc[C]; v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v + 99)
proc deserialize[C; D: Deserializer](c: typedesc[C]; d: var D): int {.raises: SerdeFailure.} = deserialize(d, int) - 99

var keys: KeyWriter
assert encode(keys, Row[int](id: 1, other: 2, count: 0, value: 3)).get(@[]) == @["id", "other", "value"]
var d = script(@["id", "other"], @[2, 3])
let row = decode(d, Row[int]).get(default(Row[int]))
assert row.id == 1 and row.other == 2 and row.count == 7 and row.value == 8
var extra = script(@["extra"], @[7])
assert decode(extra, Row[int]).error(default(SerdeError)).kind == unknownField
var w: PackedWriter
assert encode(w, Pair(id: 1, other: 2)).get(@[]) == @[2'u8, 3]
var input = reader([2'u8, 3])
let pair = decode(input, Pair).get(default(Pair))
assert pair.id == 1 and pair.other == 2

type More {.serde.} = object
  v {.defaultValue(int(fallback() + 1)).}: int
var none = script(@[], @[])
assert decode(none, More).get(default(More)).v == 100

from handlers import Quoted
var quotedKeys: KeyWriter
assert encode(quotedKeys, Quoted(id: 1, other: 2, count: 0, value: 3)).get(@[]) == @["id", "other", "value"]
var quotedInput = script(@["id", "other"], @[2, 3])
let quoted = decode(quotedInput, Quoted).get(default(Quoted))
assert quoted.id == 1 and quoted.other == 2 and quoted.count == 7 and quoted.value == 8
var unexpected = script(@["extra"], @[7])
assert decode(unexpected, Quoted).error(default(SerdeError)).kind == unknownField

# Neither client overloads nor its imports are a source of default providers.
from handlers import Defaults, optionValue
proc some(n: int): int = 99
proc high(t: typedesc[int]): int = 99
var empty = script(@[], @[])
let config = decode(empty, Defaults).get(default(Defaults))
assert config.limit == system.high(int) and config.initial == 0
assert config.items.len == 3 and optionValue(config) == 3 and config.value == 9
when declared(opt): {.error: "default expression leaked opt".}

# Both modules are named base.nim and export the same predicate.
from child/base import Child
var parentKeys, childKeys: KeyWriter
assert encode(parentKeys, Child(x: 0, y: 0)).get(@[]) == @["y"]
assert encode(childKeys, Child(x: 1, y: 1)).get(@[]) == @["x"]
when declared(hide): {.error: "inherited hook leaked".}

# Ordinary value codecs remain open, including inside a generated record.
type
  Local = distinct int
  Open {.serde.} = object
    n: Local

proc serialize[S: Serializer](s: var S; n: Local) {.raises: SerdeFailure.} = serialize(s, int(n) + 10)
proc deserialize[D: Deserializer](d: var D; t: typedesc[Local]): Local {.raises: SerdeFailure.} =
  Local(deserialize(d, int) - 10)
var plainWriter: PackedWriter
assert encode(plainWriter, Open(n: Local(2))).get(@[]) == @[12'u8]
var plainReader = reader([12'u8])
assert int(decode(plainReader, Open).get(default(Open)).n) == 2
