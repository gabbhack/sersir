import std/[assertions, strutils]
import sersir, sersir/plugin/markers, checkcalls
from schemaowners import InputBase, OutputBase, FlatHeader
from named import script
from packed import reader, PackedWriter

# An inherited projection must agree with the base direction. The opt-in on
# FlatHeader allows a nested field to expose its structure.
type
  Input {.deserialize.} = object of InputBase[int]
    count: int
  Output {.serialize.} = object of OutputBase
    count: int
  Envelope {.serde.} = object
    header {.flatten.}: FlatHeader

var input = reader([7'u8, 8])
let value = must(decode(input, Input))
var output: PackedWriter
assert must(encode(output, Output(id: value.id, count: value.count))) == @[7'u8, 8]
var header = reader([9'u8])
let envelope = must(decode(header, Envelope))
assert envelope.header.code == 9
var fields: PackedWriter
assert must(encode(fields, envelope)) == @[9'u8]

# An explicit whole-value codec still owns the subtype's representation.
type
  Base {.serde(via(int)).} = object of RootObj
    n: int
  Projected {.serde(via(int)).} = object of Base
    extra: int

func toWire(v: Base; t: typedesc[int]): int = v.n
func fromWire(v: int; t: typedesc[Base]): Base = Base(n: v)
func toWire(v: Projected; t: typedesc[int]): int = v.n + v.extra
func fromWire(v: int; t: typedesc[Projected]): Projected = Projected(n: v - 1, extra: 1)

var projected = reader([6'u8])
let item = must(decode(projected, Projected))
assert item.n == 5 and item.extra == 1
var custom: PackedWriter
assert must(encode(custom, item)) == @[6'u8]

# Only implicitly restored non-nil refs need an explicit factory.
type
  Node {.serde.} = ref object
    n: int
  Nullable = nil Node
  Defaults {.serde.} = object
    nullable {.skipped.}: Nullable
    hidden {.skipped, defaultWith(makeNode).}: Node
    visible {.defaultWith(makeNode).}: Node
  OnlyWrite {.serialize.} = object
    ignored {.skipped.}: Node

func makeNode(): Node = Node(n: 17)

var empty = script(@[], @[])
let row = must(decode(empty, Defaults))
assert row.nullable == nil and row.hidden.n == 17 and row.visible.n == 17
var writeOnly: PackedWriter
assert must(encode(writeOnly, OnlyWrite(ignored: makeNode()))).len == 0

# Expand ranges into the same selector values used for else completion
# and for the constructor count, including an interior value of the range.
type
  Phase = enum start, busy, pending, done, failed
  Job {.serde.} = object
    case phase: Phase
    of start .. pending: code: int
    else: detail: int
  Always {.serde.} = object
    case flag: bool
    of false .. true: n: int

assert "ctors=5+0" in ssPlanDump((Job, ))
assert "ctors=2+0" in ssPlanDump((Always, ))
for state in ["start", "busy", "pending", "done", "failed"]:
  let key = if state in ["done", "failed"]: "detail" else: "code"
  var d = script(@[key, "phase"], @[8], @[state])
  let job = must(decode(d, Job))
  assert $job.phase == state
  var w = default(PackedWriter)
  let bytes = must(encode(w, job))
  var p = reader(bytes)
  let copy = must(decode(p, Job))
  assert copy.phase == job.phase
  if key == "code": assert copy.code == 8
  else: assert copy.detail == 8
var both = reader([0'u8, 3])
assert must(decode(both, Always)).n == 3
