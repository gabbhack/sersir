import checkcalls
import std/assertions
import sersir, packed, named

proc filled() = discard
proc present() = discard
proc takeField() = discard
proc filled[T](v: T): T = v
proc emptySlot[T](t: typedesc[T]): bool = true
proc ignoreValue(d: var Named) = assert false
proc openVariant(w: var PackedWriter; name: string; i: int) = assert false

type
  SersirOrigin = object
  Example[T] {.serde.} = object
    ssReader: T
    ssWriter: T
    ssIndex: int
    result: string
  Explicit[ssModel, ssWriter] = object
    ssNif0: ssModel
    ssValue0: ssWriter
  Branch = object
    case
    of Hit: ssObj: int
    of Miss: discard

deriveSerde(Explicit, Branch)
const ssIndex = 42
var ssReader = reader([1'u8, 2, 3, 1, 120])
let row = must(decode(ssReader, Example[int]))
assert row.ssReader == 1 and row.ssWriter == 2 and row.ssIndex == 3 and row.result == "x"
var ssWriter: PackedWriter
assert must(encode(ssWriter, row)) == @[1'u8, 2, 3, 1, 120]
var d = script(@["ssNif0", "other", "ssValue0"], @[4, 5, 6])
let item = must(decode(d, Explicit[int, int]))
assert item.ssNif0 == 4 and item.ssValue0 == 6 and d.skipped == 1
var w: PackedWriter
assert must(encode(w, Hit(ssObj: ssIndex))) == @[0'u8, 42]

# Structural concept candidates in the client cannot opt a model in.
type Data = object
  id: int
proc ssWriteFlag(d: Data): bool = false
proc ssReadFlag(d: Data): bool = false
when Data is Serializable[PackedWriter]: {.error: "spurious serialize registration".}
when Data is Deserializable[PackedReader]: {.error: "spurious deserialize registration".}

# The generated locals must not be in scope for model expressions. Cover
# bare values, nested expressions, specializations and both layout paths.
const
  ssNames = 11
  ssCount = 12
  ssValue0 = 13
  ssText = 14
  ssKey = 15
  ssSlots = 16
  ssHit = 17
  ssNum = 18
  ssKeep0 = 19
func omit[N: static int](v: int): bool = v == N

func makeNamesSlots(): int = ssNames + ssSlots
func makeValueCount(): int = ssValue0 + ssCount
func makeTextKey(): int = ssText + ssKey
func makeHitNum(): int = ssHit + ssNum

type
  Shadows {.deserialize.} = object
    a {.defaultValue: ssIndex.}: int
    b {.defaultWith(makeNamesSlots).}: int
    c {.defaultWith(makeValueCount).}: int
    d {.defaultWith(makeTextKey).}: int
    e {.defaultWith(makeHitNum).}: int
  ShadowsOut {.serialize.} = object
    a {.skipSerializeIf(omit[ssKeep0]).}: int
    b, c, d, e: int

var partial = script(@["b"], @[50])
let restored = must(decode(partial, Shadows))
assert restored.a == 42 and restored.b == 50 and restored.c == 25
assert restored.d == 29 and restored.e == 35
var empty = script(@[], @[])
assert must(decode(empty, Shadows)).b == 27
var keys: KeyWriter
assert must(encode(keys, ShadowsOut(a: 19))) == @["b", "c", "d", "e"]

# Field selectors are model syntax, even if they resemble splicer slots.
type Exported {.serde.} = object
  ssNifCount*, ssNif42*, ssObj*: int
var publicWriter: PackedWriter
let exported = Exported(ssNifCount: 1, ssNif42: 2, ssObj: 3)
assert must(encode(publicWriter, exported)) == @[1'u8, 2, 3]
