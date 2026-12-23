## The generated key tables used to supply valid but wrong arguments.
import sersir, named, std/assertions

const
  ssNames = ["owner"]
  ssSlots = [42]
  ssReader = 9
  ssType = 12
  ssAdapter = 30
  ssNif12 = 4
  ssWriter = 2

func take(v: array[1, int]): int = v[0]
func take(v: array[1, string]): int =
  if v[0] == "owner": 42 else: 0

type
  BySlot {.deserialize.} = object
    n {.defaultValue: take(ssSlots).}: int
  ByKey = object
    n {.defaultValue: take(ssNames).}: int
  Parameters {.deserialize.} = object
    n {.defaultValue: ssReader.}: int
    m {.defaultValue: ssType + ssAdapter + ssNif12 + ssWriter.}: int

deriveDeserialize(ByKey)
var r = script(@[], @[])
try:
  let x = decode(r, BySlot)
  assert x.n == 42
except SerdeFailure as failure: panic diagnostic(failure).message
try:
  let x = decode(r, ByKey)
  assert x.n == 42
except SerdeFailure as failure: panic diagnostic(failure).message
try:
  let x = decode(r, Parameters)
  assert x.n == 9 and x.m == 48
except SerdeFailure as failure: panic diagnostic(failure).message
