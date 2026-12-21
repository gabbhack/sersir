import std/[assertions, result, opt]
import sersir
from packed import PackedWriter, reader
from sumtypes import Envelope

type
  Box[D, S] {.serde.} = object
    left: D
    right: S
  Base[A: SomeSignedInt; B] {.serde(renameAll(SnakeCase), skipPrivate).} = object of RootObj
    baseId*: A
    names*: seq[B]
    secret: string
  Middle[T] {.serde.} = object of Base[int, T]
    active {.defaultValue: true.}: bool
  Child[T] {.serde.} = object of Middle[T]
    value {.aliases("v").}: T
  Message[T, E] {.serde.} = object
    id: int
    case
    of Stop: discard
    of Received: msg: T
    of Failure:
      code: int
      reason: E
    time: int
  Tree[T] {.serde.} = ref object
    case
    of Leaf: item: T
    of Branch: first, second: Tree[T]
  Kind = enum idle, busy, done
  Job[T] {.serde.} = object
    case kind {.renamed("state").}: Kind
    of idle: discard
    of busy, done: payload: T
  Event {.serde.} = object
    case kind {.untagged.}: Kind
    of busy: data: string
    of done: length: int
    else: discard
  Narrow[N: static[int]; T] {.serde.} = object
    x {.defaultValue: 3.}: T
  Visible {.serde, inheritable.} = object
    base: int
  Identified {.serde.} = object of Visible
    more: bool
  User {.serde.} = ref object of RootObj
    name: string
  Editor[T] {.serde.} = ref object of User
    x: T
  Many {.serde.} = object
    case a: bool
    of true: x: int
    else: y: string
    case b: bool
    of false: z: int
    else: discard
  Nested {.serde.} = object
    case outer: bool
    of true:
      case inner: bool
      of true: lo: int
      else: hi: string
    else: plain: int
let child = Child[string](baseId: 7, names: @["A"], value: "x", active: true, secret: "hidden")
let error = Message[string, bool].Failure(id: 1, code: 2, reason: true, time: 3)
var w = default(PackedWriter)
let bytes = encode(w, error).get(@[])
assert bytes == @[2'u8, 1, 2, 1, 3]
var d = reader(bytes)
let unpacked = decode(d, Message[string, bool])
assert unpacked.isOk
case unpacked.get(default(Message[string, bool]))
of Failure(code, reason): assert code == 2 and reason
else: assert false
var bad = reader(@[3'u8])
assert decode(bad, Message[string, bool]).error(default(SerdeError)).kind == invalidValue
var short = reader(@[1'u8, 2, 5, 65])
assert decode(short, Message[string, bool]).error(default(SerdeError)).path == "/Received/msg"

# Positional case objects put active selectors before the record payload.
# For `Many` the second flag precedes the string from the first branch.
var writer = default(PackedWriter)
let multi = Many(a: false, y: "a", b: false, z: 7)
let multiBytes = encode(writer, multi).get(@[])
assert multiBytes == @[0'u8, 0, 1, 97, 7]
var packedReader = reader(multiBytes)
let restored = decode(packedReader, Many)
assert restored.isOk
assert restored.get(default(Many)).y == "a" and restored.get(default(Many)).z == 7
var selected = reader(@[1'u8, 0, 1, 120])
let inner = decode(selected, Nested)
assert inner.isOk and inner.get(default(Nested)).hi == "x"
var unselected = reader(@[0'u8, 17])
assert decode(unselected, Nested).get(default(Nested)).plain == 17
var job = reader(@[4'u8, 100, 111, 110, 101, 2])
assert decode(job, Job[int]).get(default(Job[int])).kind == done
var inferred = reader(@[1'u8])
assert decode(inferred, Event).error(default(SerdeError)).kind == unsupportedValue

# Parent order and generic substitution must agree on both adapters.
var childWriter = default(PackedWriter)
let childBytes = encode(childWriter, child).get(@[])
assert childBytes == @[7'u8, 1, 1, 65, 1, 1, 120]
var childReader = reader(childBytes)
let fromBytes = decode(childReader, Child[string])
assert fromBytes.isOk and fromBytes.get(default(Child[string])).value == "x"

# Bind constructors in the module that defines them, not the client.
let envelope = [2'u8, 41]
var cross = reader(envelope)
case decode(cross, Envelope[int])
of Ok(value):
  var output = default(PackedWriter)
  assert encode(output, value).get(@[]) == @[2'u8, 41]
of Err(problem): assert false, problem.message
let tree = Tree[int].Branch(first: Tree[int].Leaf(item: 2), second: Tree[int].Leaf(item: 3))
var treeWriter = default(PackedWriter)
let treeWire = encode(treeWriter, tree).get(@[])
assert treeWire == @[1'u8, 0, 2, 0, 3]
var treeReader = reader(treeWire)
case decode(treeReader, Tree[int])
of Ok(copy):
  var output = default(PackedWriter)
  assert encode(output, copy).get(@[]) == treeWire
of Err(problem): assert false, problem.message
