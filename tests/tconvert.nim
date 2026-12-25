import sersir, packed, named, checkcalls, std/assertions

func incOne(x: int): int = x + 1
func decOne(x: int): int = x - 1
proc positive(x: int) {.raises: SerdeFailure.} =
  if x < 1: reject(invalidValue, "expected positive")
type
  Record {.serde(validate(checkRow)).} = object
    count {.fromWire(int, incOne), into(decOne), validate(positive).}: int
    endId: int
  Key {.serde(tryFrom(int, asKey), tryInto(asInt)).} = object
    id: int
  Nested {.serde.} = object
    key: Key

proc checkRow(x: Record) {.raises: SerdeFailure.} =
  if x.count > x.endId: reject(invalidValue, "wrong order")
proc asKey(x: int): Key {.raises: SerdeFailure.} =
  positive(x)
  result = Key(id: x)
proc asInt(x: Key): int {.raises: SerdeFailure.} =
  positive(x.id)
  result = x.id

var r = reader([6'u8, 8])
let row = must(decode(r, Record))
assert row.count == 7
var w: PackedWriter
assert must(encode(w, row)) == @[6'u8, 8]
var b = reader([8'u8, 8])
assert rejected(decode(b, Record)).message == "wrong order"
var bad = reader([0'u8])
assert rejected(decode(bad, Nested)).path == "/key"
var badWriter: PackedWriter
assert rejected(encode(badWriter, Nested(key: Key(id: 0)))).path == "/key"

from conversionowner import FieldRow, Port, Code
# Client names cannot replace the model's operations.
func lift(x: int): Code = Code(99)
proc checkCode(x: Code) = assert false
func lower(x: Code): int = 99
proc keep[T](x: T): T = panic "wrong owner"
proc inRange(x: Port) = assert false
var f = reader([2'u8, 3])
let fields = must(decode(f, FieldRow[int]))
assert int(fields.key) == 3 and fields.tail == 3
var fw: PackedWriter
assert must(encode(fw, fields)) == @[2'u8, 3]
var alt = script(@["a/~", "tail"], @[0, 3])
let refused = rejected(decode(alt, FieldRow[int]))
assert refused.kind == outOfRange and refused.path == "/a~1~0" and refused.message == "reserved"
var invalidField: PackedWriter
assert rejected(encode(invalidField, FieldRow[int](key: Code(1)))).path == "/key"
var pr = reader([4'u8])
let port = must(decode(pr, Port))
var pw: PackedWriter
assert must(encode(pw, port)) == @[4'u8]
var pz = reader([0'u8])
assert rejected(decode(pz, Port)).message == "zero port"
var failPort: PackedWriter
assert rejected(encode(failPort, Port(number: 0))).message == "zero port"

type
  WithDefault {.serde.} = object
    n {.defaultValue: 0, validate(positive).}: int
  Numbers {.serde(transparent).} = object
    n {.tryFrom(int, checked), tryInto(checked), validate(positive).}: int
  Blob {.deserialize.} = object
    bytes {.tryFrom(seq[byte], nonempty), validate(checkSize).}: seq[byte]

proc checked(x: int): int {.raises: SerdeFailure.} =
  if x == 42: reject(invalidValue, "reserved number")
  result = x
proc nonempty(x: sink seq[byte]): seq[byte] {.raises: SerdeFailure.} =
  if x.len == 0: reject(invalidValue, "empty")
  result = x
proc checkSize(x: seq[byte]) {.raises: SerdeFailure.} =
  if x.len > 2: reject(outOfRange, "too long")

var missing = script(@[], @[])
assert rejected(decode(missing, WithDefault)).path == "/n"
var t = reader([42'u8])
assert rejected(decode(t, Numbers)).path == ""
var wt: PackedWriter
assert rejected(encode(wt, Numbers(n: 42))).message == "reserved number"
var bytes = reader([2'u8, 5, 6])
assert must(decode(bytes, Blob)).bytes == @[5'u8, 6]
var empty = reader([0'u8])
assert rejected(decode(empty, Blob)).path == "/bytes"
var large = reader([3'u8, 5, 6, 7])
assert rejected(decode(large, Blob)).message == "too long"

from conversionowner import Generic
var objReader = reader([1'u8])
let obj = must(decode(objReader, Generic[int]))
var objWriter: PackedWriter
assert must(encode(objWriter, obj)) == @[1'u8]

import std/opt
proc required(x: Opt[int]) {.raises: SerdeFailure.} =
  if x.isNone: reject(invalidValue, "absent")
type
  Optional {.serde.} = object
    n {.validate(required).}: Opt[int]
  WithSkip {.deserialize.} = object
    n {.skipDeserializing, defaultValue: 0, validate(positive).}: int
  Base {.serde(validate(nonzero)).} = object of RootObj
    a: int
  Child {.serde.} = object of Base
    b: int
  Variant {.serde.} = object
    case
    of Data: n {.validate(positive).}: int
    of Done: discard
proc nonzero(x: Base) {.raises: SerdeFailure.} = positive(x.a)
var absent = script(@[], @[])
assert rejected(decode(absent, Optional)).path == "/n"
var noneInput = reader([0'u8])
assert rejected(decode(noneInput, Optional)).path == "/n"
var excluded = script(@[], @[])
assert rejected(decode(excluded, WithSkip)).path == "/n"
var inherited = reader([0'u8, 1])
assert rejected(decode(inherited, Child)).message == "expected positive"
var badVariant = reader([0'u8, 0])
assert rejected(decode(badVariant, Variant)).path == "/Data/n"
var inactive = reader([1'u8])
discard must(decode(inactive, Variant))

type Updated {.serde.} = object
  bytes {.fromWire(seq[byte], change), into(change).}: seq[byte]
func change(x: sink seq[byte]): seq[byte] =
  if x.len > 0: x[0] = 4
  result = x
var source = reader([2'u8, 1, 2])
assert must(decode(source, Updated)).bytes == @[4'u8, 2]
var v = Updated(bytes: @[0'u8, 2])
var dest: PackedWriter
assert must(encode(dest, v)) == @[2'u8, 4, 2]
assert v.bytes == @[0'u8, 2]

# A subtype can supply a distinct wire schema for its base.
type
  Item {.serde(fromWire(WireItem, parseItem), into(writeItem)).} = object of RootObj
    a: int
  WireItem {.serde.} = object of Item
    b: int

func parseItem(c: WireItem): Item = Item(a: c.a)
func writeItem(c: Item): WireItem = WireItem(a: c.a, b: 2)
var subtype = reader([1'u8, 2])
let item = must(decode(subtype, Item))
var output: PackedWriter
assert item.a == 1 and must(encode(output, item)) == @[1'u8, 2]

type Wrapped {.serde(transparent).} = object
  n {.fromWire(Opt[Opt[int]], unwrap), into(wrap).}: int
template selfConversion(wire: typedesc[Opt[int]]; model: typedesc[Wrapped]; recurse: untyped): bool = true
func unwrap(x: Opt[Opt[int]]): int = get(get(x, none[int]()), 0)
func wrap(x: int): Opt[Opt[int]] = some(some(x))
var options = reader([1'u8, 1, 7])
let wrapped = must(decode(options, Wrapped))
var projected: PackedWriter
assert wrapped.n == 7 and must(encode(projected, wrapped)) == @[1'u8, 1, 7]
