## Only the selected direction and codec determine whether an edge forwards.
import checkcalls, std/[assertions, opt]
import sersir except framedPresence
import packed, named

# Neither the old open probe nor a private pragma with the same spelling
# proves progress. This overload even consumes a flag, but only Packed's
# readPresence bears the library pragma.
template consumesPresence(args: varargs[untyped]): bool = false
template framedPresence() {.pragma.}
proc readPresence(d: var Named): bool {.framedPresence, raises: SerdeFailure.} = d.readInt() == 1

type
  Box[T] {.serde(transparent).} = ref object
    value: T
  Link = Opt[Box[Chain]]
  Chain {.serde(transparent).} = ref object
    next: Link
  Tree {.serde(transparent).} = ref object
    children: Box[seq[Tree]]

# Repeating a generic family is not a cycle. Both a presence byte and a
# sequence count consume input before reaching the same specialization.
var scalar = reader([7'u8])
let nested = must(decode(scalar, Box[Box[Box[int]]]))
assert nested.value.value.value == 7
var missing = script(@[], @[0])
assert must(decode(missing, Chain)).next.isNone
var unmarked = script(@[], @[1, 0])
assert rejected(decode(unmarked, Chain)).kind == unsupportedValue
var source = reader([1'u8, 0])
let chain = must(decode(source, Chain))
case chain.next
of Some(child): assert child.value.next.isNone
of None(): panic "missing link"
var sink1: PackedWriter
assert must(encode(sink1, chain)) == @[1'u8, 0]
var short = reader([1'u8])
assert rejected(decode(short, Chain)).kind == invalidSyntax
var treeInput = reader([2'u8, 0, 1, 0])
let tree = must(decode(treeInput, Tree))
var sink2: PackedWriter
assert must(encode(sink2, tree)) == @[2'u8, 0, 1, 0]

# The bases supply fields, not another layer of ref around the wrapper.
type
  Root = ref object of RootObj
  Base = ref object of Root
  Derived {.serde(transparent).} = ref object of Base
    child: Opt[Derived]
var absent = script(@[], @[0])
assert must(decode(absent, Derived)).child.isNone
var present = script(@[], @[1])
assert rejected(decode(present, Derived)).kind == unsupportedValue
var flags = reader([1'u8, 0])
let linked = must(decode(flags, Derived))
case linked.child
of Some(child): assert child.child.isNone
of None(): panic "missing child"
var output: PackedWriter
assert must(encode(output, linked)) == @[1'u8, 0]

type
  Outer {.serde(transparent).} = ref object
    next: Inner
  Inner {.serde(transparent).} = ref object
    back: Outer

# These open overloads take priority over the marked codecs, even though
# deriving Inner would form a cycle. No Inner needs to be constructed.
proc deserialize*[D: Deserializer](d: var D; t: typedesc[Inner]): Inner {.raises: SerdeFailure.} =
  discard deserialize(d, int)
  reject(invalidValue, "custom read")
proc serialize*[S: Serializer](s: var S; x: Inner) {.raises: SerdeFailure.} = serialize(s, 7)
proc write(x: Outer) {.raises: SerdeFailure.} =
  var w = default(PackedWriter)
  discard encode(w, x)
var input = reader([7'u8])
assert rejected(decode(input, Outer)).message == "custom read"

type
  StopCodec = object
  SplitIn {.deserialize(with(StopCodec)).} = ref object
    back: SplitIn
    number: int
  SplitOut {.serialize(transparent).} = ref object
    back {.skipSerializing.}: SplitOut
    number: int
proc deserialize[D: Deserializer](d: var D; t: typedesc[SplitIn]; c: typedesc[
    StopCodec]): SplitIn {.raises: SerdeFailure.} =
  discard deserialize(d, int)
  reject(invalidValue, "hook")
proc write(x: SplitOut) {.raises: SerdeFailure.} =
  var w = default(PackedWriter)
  discard encode(w, x)
var hooked = reader([8'u8])
assert rejected(decode(hooked, SplitIn)).message == "hook"

# Reading Input goes through Output's manual reader. Writing Output goes
# through Input's manual writer. The two edges never form a single chain.
type
  Input[T] {.deserialize(via(Output[T])).} = object
    value: T
  Output[T] {.serialize(via(Input[T])).} = object
    value: T
proc deserialize[D: Deserializer; T: Deserializable[D]](d: var D; t: typedesc[Output[T]]): Output[T] {.
    raises: SerdeFailure.} =
  Output[T](value: deserialize(d, T))
proc serialize[S: Serializer; T: Serializable[S]](s: var S; x: Input[T]) {.raises: SerdeFailure.} =
  serialize(s, x.value)
func fromWire[T](x: Output[T]; t: typedesc[Input[T]]): Input[T] = Input[T](value: x.value)
func toWire[T](x: Output[T]; t: typedesc[Input[T]]): Input[T] = Input[T](value: x.value)

var viaReader = reader([42'u8])
assert must(decode(viaReader, Input[int])).value == 42
var viaWriter: PackedWriter
assert must(encode(viaWriter, Output[int](value: 7))) == @[7'u8]
