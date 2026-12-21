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
