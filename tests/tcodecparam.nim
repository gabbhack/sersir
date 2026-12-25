## Generic codec parameters (`with(C)`) dispatch to the codec's concrete operations
## across modules without letting broader client catch-all overloads intercept them.
import checkcalls
import sersir, packed, std/assertions
from handlers import Offset, Parametric, Pair, GenericOffset

# Broader catch-all overloads in the client must not intercept concrete codecs.
proc serialize[C; S: Serializer](s: var S; v: int; c: typedesc[C]) {.raises: SerdeFailure.} = serialize(s, v + 99)
proc deserialize[C; D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[C]): int {.raises: SerdeFailure.} =
  deserialize(d, int) - 99

type
  Child {.serde.} = object of Parametric[Offset]
    extra: int
  Shift[T] = object
  Specialized[T] {.serde.} = object
    n {.with(Shift[T]).}: int
  Explicit[C] {.serde.} = object
    n {.with(C).}: int

proc serialize[S: Serializer](s: var S; v: int; c: typedesc[Shift[(int, int)]]) {.raises: SerdeFailure.} =
  serialize(s, v + 2)
proc deserialize[D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[Shift[(int,
    int)]]): int {.raises: SerdeFailure.} =
  deserialize(d, int) - 2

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
assert must(encode(writer, sample)) == @wire
var input = reader(wire)
let restored = must(decode(input, Record))
assert restored.param.n == 5 and restored.direct.other == 2
assert restored.child.n == 2 and restored.child.extra == 7
assert restored.specialized.n == 4 and restored.explicit.n == 6

type
  LocalAlias = GenericOffset[(int, int)]
  Scalar = Parametric[GenericOffset[int]]
  Structural = Parametric[LocalAlias]

var scalarWriter, tupleWriter: PackedWriter
assert must(encode(scalarWriter, Scalar(n: 5))) == @[6'u8]
assert must(encode(tupleWriter, Structural(n: 7))) == @[8'u8]
var scalarReader = reader([6'u8])
var tupleReader = reader([8'u8])
assert must(decode(scalarReader, Scalar)).n == 5
assert must(decode(tupleReader, Structural)).n == 7
