import checkcalls
import std/assertions
import sersir
from packed import PackedWriter, reader

type Pair = tuple[id: uint16, label: string]
let pair: Pair = (id: 42'u16, label: "a")
let a = [1'u32, 2'u32]
var w = default(PackedWriter)
let packedPair = must(encode(w, pair))
assert packedPair == @[2'u8, 42, 1, 97]
var d = reader(packedPair)
assert must(decode(d, Pair)) == pair
var wa = default(PackedWriter)
let xs = must(encode(wa, a))
assert xs == @[2'u8, 1, 2]
var da = reader(xs)
assert must(decode(da, array[2, uint32])) == a
let one = [1'u8, 5]
var short = reader(one)
assert rejected(decode(short, Pair)).path == "/1"
let three = [3'u8, 5, 6, 7]
var extra = reader(three)
assert rejected(decode(extra, array[2, int])).path == "/2"
var noFloat = default(PackedWriter)
assert rejected(encode(noFloat, 1.5)).kind == unsupportedValue
var big = default(PackedWriter)
assert rejected(encode(big, high(uint64))).kind == outOfRange

import std/tables
import sersir/[series, maps]
var noMap = default(PackedWriter)
assert rejected(encode(noMap, initTable[string, int]())).kind == unsupportedValue

proc next(n: var int): int {.raises: SerdeFailure.} =
  inc n
  result = n
proc total(n: var int; i: sink int) {.raises: SerdeFailure.} = n += i
proc checkSeries() {.raises: SerdeFailure.} =
  var n = 0
  var s = default(PackedWriter)
  s.writeSeries(4, n, next)
  let bytes = s.finishWrite()
  assert bytes == @[4'u8, 1, 2, 3, 4]
  var r = reader(bytes)
  n = 0
  assert r.readSeries(int, n, total) == 4
  assert n == 10
  r.finishRead()
try: checkSeries()
except SerdeFailure as problem: assert false, problem.msg
