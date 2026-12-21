## The concrete witness may be supplied by a client, but both the witness
## and the operations must still belong to the field's declaring module.
import sersir, packed, std/[assertions, result]
from handlers import Offset, Parametric, Pair, GenericOffset

# Exact matches in the client must not intercept either form of deserWith.
proc serialize[S: Serializer](c: typedesc[Offset]; v: int; s: var S) {.raises: SerdeFailure.} = serialize(s, v + 99)
proc deserialize[D: Deserializer](c: typedesc[Offset]; d: var D): int {.raises: SerdeFailure.} = deserialize(d, int) - 99

type
  Child {.serde.} = object of Parametric[Offset]
    extra: int
  Shift[T] = object
  Specialized[T] {.serde.} = object
    n {.deserWith(Shift[T]).}: int
  Explicit[C] = object
    n {.deserWith(C).}: int

proc serialize[S: Serializer](c: typedesc[Shift[(int, int)]]; v: int; s: var S) {.raises: SerdeFailure.} =
  serialize(s, v + 2)
proc deserialize[D: Deserializer](c: typedesc[Shift[(int, int)]]; d: var D): int {.raises: SerdeFailure.} =
  deserialize(d, int) - 2

deriveSerde(Explicit)

type Record {.serde.} = object
  param: Parametric[Offset]
  child: Child
  direct: Pair
  specialized: Specialized[(int, int)]
  explicit: Explicit[Shift[(int, int)]]

let sample = Record(param: Parametric[Offset](n: 5), child: Child(n: 2, extra: 7),
    direct: Pair(id: 1, other: 2),
    specialized: Specialized[(int, int)](n: 4), explicit: Explicit[Shift[(int, int)]](n: 6))
let wire = [6'u8, 3, 7, 2, 3, 6, 8]
var writer: PackedWriter
assert encode(writer, sample).get(@[]) == @wire
var input = reader(wire)
let restored = decode(input, Record).get(default(Record))
assert restored.param.n == 5 and restored.direct.other == 2
assert restored.child.n == 2 and restored.child.extra == 7
assert restored.specialized.n == 4 and restored.explicit.n == 6

# These specializations are emitted here, but the family and both operations
# belong to handlers. Even an exact local overload must not replace them.
proc serialize[S: Serializer](c: typedesc[GenericOffset[int]]; v: int; s: var S) {.raises: SerdeFailure.} =
  serialize(s, v + 99)
proc deserialize[D: Deserializer](c: typedesc[GenericOffset[int]]; d: var D): int {.raises: SerdeFailure.} =
  deserialize(d, int) - 99

type
  LocalAlias = GenericOffset[(int, int)]
  Scalar = Parametric[GenericOffset[int]]
  Structural = Parametric[LocalAlias]

var scalarWriter, tupleWriter: PackedWriter
assert encode(scalarWriter, Scalar(n: 5)).get(@[]) == @[6'u8]
assert encode(tupleWriter, Structural(n: 7)).get(@[]) == @[8'u8]
var scalarReader = reader([6'u8])
var tupleReader = reader([8'u8])
assert decode(scalarReader, Scalar).get(default(Scalar)).n == 5
assert decode(tupleReader, Structural).get(default(Structural)).n == 7
