import checkcalls
import std/[assertions, opt]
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
let bytes = must(encode(w, error))
assert bytes == @[2'u8, 1, 2, 1, 3]
var d = reader(bytes)
let unpacked = must(decode(d, Message[string, bool]))
case unpacked
of Failure(code, reason): assert code == 2 and reason
else: assert false
var bad = reader(@[3'u8])
assert rejected(decode(bad, Message[string, bool])).kind == invalidValue
var short = reader(@[1'u8, 2, 5, 65])
assert rejected(decode(short, Message[string, bool])).path == "/Received/msg"

# Positional case objects put active selectors before the record payload.
# For `Many` the second flag precedes the string from the first branch.
var writer = default(PackedWriter)
let multi = Many(a: false, y: "a", b: false, z: 7)
let multiBytes = must(encode(writer, multi))
assert multiBytes == @[0'u8, 0, 1, 97, 7]
var packedReader = reader(multiBytes)
let restored = must(decode(packedReader, Many))
assert restored.y == "a" and restored.z == 7
var selected = reader(@[1'u8, 0, 1, 120])
let inner = must(decode(selected, Nested))
assert inner.hi == "x"
var unselected = reader(@[0'u8, 17])
assert must(decode(unselected, Nested)).plain == 17
var job = reader(@[4'u8, 100, 111, 110, 101, 2])
assert must(decode(job, Job[int])).kind == done
var inferred = reader(@[1'u8])
assert rejected(decode(inferred, Event)).kind == unsupportedValue

# Parent order and generic substitution must agree on both adapters.
var childWriter = default(PackedWriter)
let childBytes = must(encode(childWriter, child))
assert childBytes == @[7'u8, 1, 1, 65, 1, 1, 120]
var childReader = reader(childBytes)
let fromBytes = must(decode(childReader, Child[string]))
assert fromBytes.value == "x"

# Bind constructors in the module that defines them, not the client.
let envelope = [2'u8, 41]
var cross = reader(envelope)
try:
  let value = decode(cross, Envelope[int])
  var output = default(PackedWriter)
  assert must(encode(output, value)) == @[2'u8, 41]
except SerdeFailure as failure: panic diagnostic(failure).message
let tree = Tree[int].Branch(first: Tree[int].Leaf(item: 2), second: Tree[int].Leaf(item: 3))
var treeWriter = default(PackedWriter)
let treeWire = must(encode(treeWriter, tree))
assert treeWire == @[1'u8, 0, 2, 0, 3]
var treeReader = reader(treeWire)
try:
  let copy = decode(treeReader, Tree[int])
  var output = default(PackedWriter)
  assert must(encode(output, copy)) == treeWire
except SerdeFailure as failure: panic diagnostic(failure).message
