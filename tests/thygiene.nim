import std/[assertions, result]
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
let ssIndex = 42
var ssReader = reader([1'u8, 2, 3, 1, 120])
let row = decode(ssReader, Example[int]).get(default(Example[int]))
assert row.ssReader == 1 and row.ssWriter == 2 and row.ssIndex == 3 and row.result == "x"
var ssWriter: PackedWriter
assert encode(ssWriter, row).get(@[]) == @[1'u8, 2, 3, 1, 120]
var d = script(@["ssNif0", "other", "ssValue0"], @[4, 5, 6])
let item = decode(d, Explicit[int, int]).get(default(Explicit[int, int]))
assert item.ssNif0 == 4 and item.ssValue0 == 6 and d.skipped == 1
var w: PackedWriter
assert encode(w, Hit(ssObj: ssIndex)).get(@[]) == @[0'u8, 42]

# Structural concept candidates in the client cannot opt a model in.
type Data = object
  id: int
proc ssWriteFlag(d: Data): bool = false
proc ssReadFlag(d: Data): bool = false
when Data is Serializable[PackedWriter]: {.error: "spurious serialize registration".}
when Data is Deserializable[PackedReader]: {.error: "spurious deserialize registration".}
