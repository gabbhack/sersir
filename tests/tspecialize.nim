## Generic arguments are part of the declaration scope, not the client scope.
import sersir, named, std/[assertions, result]

const N = 99
proc report[K: static[int]](model, key: string) {.raises: SerdeFailure.} =
  if K == 4: reject(unknownField, "four")

type
  Box[N: static[int]] {.serde(defaultValue(N), onUnknownKeys(report[N])).} = object
    recordValue: int
    fieldValue {.defaultValue: N.}: int
  ByParam[T] {.serdeOptions(defaultValue(default(T))).} = object
    n: T
  Unshadowed[Amount: static[int]] {.serde(defaultValue(Amount)).} = object
    n: int

deriveDeserialize(ByParam)
var d = script(@[], @[])
let box = decode(d, Box[4]).get(default(Box[4]))
assert box.recordValue == 4 and box.fieldValue == 4
assert decode(d, Box[8]).get(default(Box[8])).recordValue == 8
assert decode(d, Unshadowed[7]).get(default(Unshadowed[7])).n == 7
assert decode(d, ByParam[int]).get(ByParam[int](n: 9)).n == 0
var extra = script(@["x"], @[1])
assert decode(extra, Box[4]).error(default(SerdeError)).kind == unknownField

# T arrives as a semantic type, not a tuple or array literal. Check both
# field and record options, using nonzero sentinels for failed reads.
func omit[T](v: T): bool = true
type FieldDefault[T] {.serde.} = object
  n {.defaultValue: default(T), skipSerializeIf(omit[T]).}: T

assert decode(d, FieldDefault[(int, int)]).get(FieldDefault[(int, int)](n: (1, 2))).n == (0, 0)
assert decode(d, FieldDefault[array[2, int]]).get(FieldDefault[array[2, int]](n: [1, 2])).n == [0, 0]
let coords = decode(d, FieldDefault[tuple[x: int, y: int]])
assert coords.isOk
let point = coords.get(default(FieldDefault[tuple[x: int, y: int]])).n
assert point.x == 0 and point.y == 0
assert decode(d, ByParam[(int, int)]).get(ByParam[(int, int)](n: (1, 2))).n == (0, 0)
assert decode(d, ByParam[array[2, int]]).get(ByParam[array[2, int]](n: [1, 2])).n == [0, 0]
var keys: KeyWriter
assert encode(keys, FieldDefault[(int, int)](n: (2, 4))).get(@["bad"]) == @[]

# A type parameter can have the spelling of a label, not its meaning.
type Point = object
  N: int
let origin = Point(N: 4)
func namedArg(N: int): int = N

type Labels[N: static int] {.deserialize.} = object
  field {.defaultValue: origin.N.}: int
  label {.defaultValue: namedArg(N = N).}: int
  point {.defaultValue: Point(N: N), skipDeserializing.}: Point

var blank = script(@[], @[])
case decode(blank, Labels[7])
of Ok(x): assert x.field == 4 and x.label == 7 and x.point.N == 7
of Err(e): assert false, e.message
