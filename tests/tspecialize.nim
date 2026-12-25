## Generic arguments are part of the declaration scope, not the client scope.
import checkcalls
import sersir, named, std/assertions

const N = 99
proc report[K: static[int]](model, key: string) {.raises: SerdeFailure.} =
  if K == 4: reject(unknownField, "four")

type
  Box[N: static[int]] {.serde(defaultValue(N), onUnknownKeys(report[N])).} = object
    recordValue: int
    fieldValue {.defaultValue: N.}: int
  ByParam[T] {.serdeOptions(defaultValue).} = object
    n: T
  Unshadowed[Amount: static[int]] {.serde(defaultValue(Amount)).} = object
    n: int

deriveDeserialize(ByParam)
var d = script(@[], @[])
let box = must(decode(d, Box[4]))
assert box.recordValue == 4 and box.fieldValue == 4
assert must(decode(d, Box[8])).recordValue == 8
assert must(decode(d, Unshadowed[7])).n == 7
assert must(decode(d, ByParam[int])).n == 0
var extra = script(@["x"], @[1])
assert rejected(decode(extra, Box[4])).kind == unknownField

# T arrives as a semantic type, not a tuple or array literal. Check both
# field and record options, using nonzero sentinels for failed reads.
func omit[T](v: T): bool = true
type
  FieldDefault[T] {.deserialize.} = object
    n {.defaultValue.}: T
  FieldDefaultOut[T] {.serialize.} = object
    n {.skipSerializeIf(omit[T]).}: T

assert must(decode(d, FieldDefault[(int, int)])).n == (0, 0)
assert must(decode(d, FieldDefault[array[2, int]])).n == [0, 0]
let coords = must(decode(d, FieldDefault[tuple[x: int, y: int]]))
let point = coords.n
assert point.x == 0 and point.y == 0
assert must(decode(d, ByParam[(int, int)])).n == (0, 0)
assert must(decode(d, ByParam[array[2, int]])).n == [0, 0]
var keys: KeyWriter
assert must(encode(keys, FieldDefaultOut[(int, int)](n: (2, 4)))) == @[]

# Static generic parameters specialize cleanly inside defaultWith factories.
type Point = object
  N: int
const origin = Point(N: 4)
func makeOriginN(): int = origin.N
func makeStaticN[K: static[int]](): int = K
func makePointN[K: static[int]](): Point = Point(N: K)

type Labels[N: static int] {.deserialize.} = object
  field {.defaultWith(makeOriginN).}: int
  label {.defaultWith(makeStaticN[N]).}: int
  point {.defaultWith(makePointN[N]), skipDeserializing.}: Point

var blank = script(@[], @[])
try:
  let x = decode(blank, Labels[7])
  assert x.field == 4 and x.label == 7 and x.point.N == 7
except SerdeFailure as failure: panic diagnostic(failure).message
