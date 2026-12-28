## Selective `from owner import Event` must resolve both direct and re-exported
## `with(C)` and `via(W)` types and respect owner-site binding / ADL (#4).
import std/assertions
import sersir, sersir/maps, packed, named, checkcalls
from s23selowner import SelectiveEvent, WholeDirectVia, WholeReexpVia, WholeReexpWith, SelectiveBox,
    makeSelectiveEvent, makeSelectiveBox, resetSelectiveCounters, checkSelectiveEvent, checkSelectiveBoxInt,
    selectiveCounts, Qualified, Optional, NamedCount

# Competing client shadow types and catch-all overloads must NEVER hijack owner bindings.
type
  UnixSeconds* = object
  IsoText* = object
  DirectCodec* = object
  ReexpCodec* = object
  GenericOffset*[T] = object
  DirectWire* {.serde.} = object
    wrong*: int
  ReexpWire* {.serde.} = object
    wrong*: int

proc serialize*[S: Serializer; T](s: var S; x: T; c: typedesc[UnixSeconds]) {.raises: SerdeFailure.} =
  reject(invalidValue, "client shadow UnixSeconds serialize hijacked")
proc deserialize*[D: Deserializer; T](d: var D; t: typedesc[T]; c: typedesc[UnixSeconds]): T {.raises: SerdeFailure.} =
  reject(invalidValue, "client shadow UnixSeconds deserialize hijacked")
proc serialize*[S: Serializer; T](s: var S; x: T; c: typedesc[IsoText]) {.raises: SerdeFailure.} =
  reject(invalidValue, "client shadow IsoText serialize hijacked")
proc deserialize*[D: Deserializer; T](d: var D; t: typedesc[T]; c: typedesc[IsoText]): T {.raises: SerdeFailure.} =
  reject(invalidValue, "client shadow IsoText deserialize hijacked")
proc serialize*[S: Serializer; T](s: var S; x: T; c: typedesc[DirectCodec]) {.raises: SerdeFailure.} =
  reject(invalidValue, "client shadow DirectCodec serialize hijacked")
proc deserialize*[D: Deserializer; T](d: var D; t: typedesc[T]; c: typedesc[DirectCodec]): T {.raises: SerdeFailure.} =
  reject(invalidValue, "client shadow DirectCodec deserialize hijacked")
proc serialize*[S: Serializer; T](s: var S; x: T; c: typedesc[ReexpCodec]) {.raises: SerdeFailure.} =
  reject(invalidValue, "client shadow ReexpCodec serialize hijacked")
proc deserialize*[D: Deserializer; T](d: var D; t: typedesc[T]; c: typedesc[ReexpCodec]): T {.raises: SerdeFailure.} =
  reject(invalidValue, "client shadow ReexpCodec deserialize hijacked")
func toWire*(x: int; w: typedesc[DirectWire]): DirectWire =
  assert false
  DirectWire(wrong: -1)
func fromWire*(x: DirectWire; t: typedesc[int]): int =
  assert false
  -1
func toWire*(x: int; w: typedesc[ReexpWire]): ReexpWire =
  assert false
  ReexpWire(wrong: -1)
func fromWire*(x: ReexpWire; t: typedesc[int]): int =
  assert false
  -1

resetSelectiveCounters()

var w1 = PackedWriter()
let b1 = must(encode(w1, makeSelectiveEvent()))
var r1 = reader(b1)
let e1 = must(decode(r1, SelectiveEvent))
assert checkSelectiveEvent(e1)

var w2 = PackedWriter()
let b2 = must(encode(w2, WholeDirectVia(n: 5)))
var r2 = reader(b2)
assert must(decode(r2, WholeDirectVia)).n == 5

var w3 = PackedWriter()
let b3 = must(encode(w3, WholeReexpVia(n: 6)))
var r3 = reader(b3)
assert must(decode(r3, WholeReexpVia)).n == 6

var w4 = PackedWriter()
let b4 = must(encode(w4, WholeReexpWith(n: 7)))
var r4 = reader(b4)
assert must(decode(r4, WholeReexpWith)).n == 7

var w5 = PackedWriter()
let b5 = must(encode(w5, makeSelectiveBox(99)))
var r5 = reader(b5)
assert checkSelectiveBoxInt(must(decode(r5, SelectiveBox[int])))

let counts = selectiveCounts()
assert counts == (2, 2, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 1, 1)

var w6: PackedWriter
let b6 = must(encode(w6, Qualified[int](tag: 1, wire: 2, wires: 3, generic: 4)))
assert b6 == @[101'u8, 12, 1, 23, 5]
var r6 = reader(b6)
let q = must(decode(r6, Qualified[int]))
assert q.tag == 1 and q.wire == 2 and q.wires == 3 and q.generic == 4

# The model exports Table. Opt is available to the binder automatically.
var optReader = reader([1'u8, 39])
assert must(decode(optReader, Optional)).n == 39
var mapReader = script(@["n"], @[17])
assert must(decode(mapReader, NamedCount)).n == 17
