## Exercise both registration paths with overloads in the instantiating module.
import checkcalls
import sersir, named, packed, operationmodel

func system*(x: int): int = 72
func `==`*(x, y: int): bool = true
func `==`*(x, y: string): bool = true
func `<`*(x, y: int): bool = true
func `<=`*(x, y: int): bool = true
func `<`*(x, y: int64): bool = true
func `not`*(x: bool): bool = x
func `>=`*(x, y: int): bool = true
func `and`*(x, y: bool): bool = false
func `or`*(x, y: bool): bool = true
func `&`*(x, y: string): string = "client"
func len*[T](v: T): int = 0
proc inc*(x: var int) = x = x + 2
proc `[]`*[N: static[int]; T](v: array[N, T]; i: int): T = panic "client index"
proc `[]=`*[N: static[int]; T](v: var array[N, T]; i: int; x: T) = panic "client store"
proc default*(t: typedesc[int]): int = 15

# The overloads still work here, including as a private model default.
var counter = 0
inc counter
same(counter, 2)
same(ord(1 == 2), 1)
same(system(0), 72)
proc localDefaultInt(): int = default(int)
type
  Local {.serde.} = object
    a {.defaultWith(localDefaultInt).}: int
  Explicit[T] = object
    a {.defaultWith(localDefaultInt).}: int
deriveSerde(Explicit)
var empty = script(@[], @[])
same(must(decode(empty, Local)).a, 15)
same(must(decode(empty, Explicit[int])).a, 15)

# Adapter extensions and ordinary value codecs are intentionally open.
proc nextMatchedField*(d: var Named; index: RecordPosition; names: openArray[string]; expected: SpellingHint;
    plan: openArray[KeyPlanEntry]; canSkip: bool): MatchedField = lookup(d, index, names, expected, plan, canSkip)
type
  Id = distinct int
  Document {.serde.} = object
    id: Id
proc deserialize*(d: var Named; t: typedesc[Id]): Id {.raises: SerdeFailure.} = Id(d.readInt() + 1)
proc serialize*(w: var PackedWriter; id: Id) {.raises: SerdeFailure.} = w.writeInt(int64(id) + 1)
var ids = script(@["id"], @[40])
let doc = must(decode(ids, Document))
same(int(doc.id), 41)
var idWriter: PackedWriter
same(must(encode(idWriter, doc)), @[42'u8])

var namedInput = script(@["old", "second"], @[22, 33])
let row = must(decode(namedInput, Row))
same(row.x, 22)
same(row.y, 33)
let absent = must(decode(empty, Row))
same(absent.x, 5)
same(absent.y, 9)
var negative = script(@["negative"], @[])
var past = script(@["past"], @[])
var duplicate = script(@["x", "old"], @[1, 2])
failure(rejected(decode(negative, Row)), invalidValue, "")
failure(rejected(decode(past, Row)), invalidValue, "")
failure(rejected(decode(duplicate, Row)), duplicateField, "/old")
var keys, omitted: KeyWriter
same(must(encode(keys, row)), @["x", "y"])
same(must(encode(omitted, RowOut(x: 2, y: 0))), @["x"])

var positional = reader([0'u8, 41, 42])
try:
  let value = decode(positional, Tagged)
  same(value.b, 41)
  same(value.tail, 42)
  var w = PackedWriter()
  same(must(encode(w, value)), @[0'u8, 41, 42])
except SerdeFailure as failure: panic diagnostic(failure).message
var ambiguous = script(@["b", "c"], @[1, 2])
failure(rejected(decode(ambiguous, Shape)), invalidValue, "/c")
var wrong = script(@["unknown"], @[])
failure(rejected(decode(wrong, Sum)), invalidValue, "/unknown")
var tagged = script(@["Two"], @[])
try:
  let value = decode(tagged, Sum)
  case value
  of One(): panic "wrong constructor"
  of Two(): discard
except SerdeFailure as failure: panic diagnostic(failure).message
var invalid = reader([2'u8])
failure(rejected(decode(invalid, Sum)), invalidValue, "")
var wide = reader([1'u8, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16])
same(must(decode(wide, Mixed)).o, 16)
failure(rejected(decode(empty, Mixed)), missingField, "/first")
