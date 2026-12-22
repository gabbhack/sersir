## Exercise both registration paths with overloads in the instantiating module.
import sersir, named, packed, operationmodel, std/result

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
type
  Local {.serde.} = object
    a {.defaultValue.}: int
  Explicit[T] = object
    a {.defaultValue.}: int
deriveSerde(Explicit)
var empty = script(@[], @[])
same(decode(empty, Local).get(Local(a: 0)).a, 15)
same(decode(empty, Explicit[int]).get(Explicit[int](a: 0)).a, 15)

# Adapter extensions and ordinary value codecs are intentionally open.
proc nextKnownField*(d: var Named; index: int; names: openArray[string]): FieldKey = lookup(d, index, names)
type
  Id = distinct int
  Document {.serde.} = object
    id: Id
proc deserialize*(d: var Named; t: typedesc[Id]): Id {.raises: SerdeFailure.} = Id(d.readInt() + 1)
proc serialize*(w: var PackedWriter; id: Id) {.raises: SerdeFailure.} = w.writeInt(int64(id) + 1)
var ids = script(@["id"], @[40])
let doc = decode(ids, Document).get(Document(id: Id(0)))
same(int(doc.id), 41)
var idWriter: PackedWriter
same(encode(idWriter, doc).get(@[]), @[42'u8])

var namedInput = script(@["old", "second"], @[22, 33])
let row = decode(namedInput, Row).get(Row())
same(row.x, 22)
same(row.y, 33)
let absent = decode(empty, Row).get(Row())
same(absent.x, 5)
same(absent.y, 9)
var negative = script(@["negative"], @[])
var past = script(@["past"], @[])
var duplicate = script(@["x", "old"], @[1, 2])
failure(decode(negative, Row), invalidValue, "")
failure(decode(past, Row), invalidValue, "")
failure(decode(duplicate, Row), duplicateField, "/old")
var keys, omitted: KeyWriter
same(encode(keys, row).get(@[]), @["x", "y"])
same(encode(omitted, Row(x: 2, y: 0)).get(@[]), @["x"])

var positional = reader([0'u8, 41, 42])
case decode(positional, Tagged)
of Ok(value):
  same(value.b, 41)
  same(value.tail, 42)
  var w = PackedWriter()
  same(encode(w, value).get(@[]), @[0'u8, 41, 42])
of Err(e): panic e.message
var ambiguous = script(@["b", "c"], @[1, 2])
failure(decode(ambiguous, Shape), invalidValue, "")
var wrong = script(@["unknown"], @[])
failure(decode(wrong, Sum), invalidValue, "/unknown")
var tagged = script(@["Two"], @[])
case decode(tagged, Sum)
of Ok(value):
  case value
  of One(): panic "wrong constructor"
  of Two(): discard
of Err(e): panic e.message
var invalid = reader([2'u8])
failure(decode(invalid, Sum), invalidValue, "")
var wide = reader([1'u8, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16])
same(decode(wide, Mixed).get(Mixed()).o, 16)
failure(decode(empty, Mixed), missingField, "/first")
