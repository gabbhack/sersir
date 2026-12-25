import checkcalls
import std/[assertions, opt]
import sersir
from named import script
from packed import reader, fromPackedBorrowed

type PlusOne = object
proc deserialize[D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[PlusOne]): int {.raises: SerdeFailure.} =
  int(d.readInt()) + 1

type Columns[T] {.deserialize.} = object
  i0 {.aliases("old").}: T
  u0: uint8
  i1: T
  u1: uint8
  separate {.with(PlusOne).}: int
  i2: T
  u2: uint8
  i3: T
  u3: uint8
  i4: T
  u4 {.renamed("a/b~").}: uint8
  i5: T
  u5: uint8
  i6: T
  u6: uint8
  i7 {.defaultValue: 91.}: T
  u7: uint8
  extra {.defaultValue.}: Opt[int]

const keys = ["old", "u0", "i1", "u1", "separate", "i2", "u2", "i3", "u3", "i4", "a/b~", "i5", "u5", "i6", "u6", "u7"]
const nums = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
var good = script(@keys, @nums)
try:
  let c = decode(good, Columns[int])
  assert c.i0 == 1 and c.i3 == 8 and c.i6 == 14 and c.i7 == 91
  assert c.u0 == 2 and c.u4 == 11 and c.u7 == 16 and c.separate == 6 and not c.extra.isSome
except SerdeFailure as failure: panic diagnostic(failure).message
var missing = script(@keys[0..9], @nums[0..9])
let problem = rejected(decode(missing, Columns[int]))
assert problem.kind == missingField and problem.path == "/a~1b~0"
var duplicate = script(@["i0", "old"], @[1, 2])
let repeated = rejected(decode(duplicate, Columns[int]))
assert repeated.kind == duplicateField and repeated.path == "/old"
var overflow = script(@["u7"], @[256])
let tooLarge = rejected(decode(overflow, Columns[int]))
assert tooLarge.kind == outOfRange and tooLarge.path == "/u7"
var ordinal = reader([1'u8, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 1, 42])
try:
  let c = decode(ordinal, Columns[int])
  assert c.i7 == 16 and c.u7 == 17 and c.extra.get(0) == 42
except SerdeFailure as failure: panic diagnostic(failure).message

type Owned[T] {.serde.} = object
  a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p: T
var data: seq[byte] = @[]
for i in 1 .. 16:
  data.add 1'u8
  data.add byte(i)
var input = reader(data)
try:
  let c = decode(input, Owned[seq[byte]])
  assert c.a == @[1'u8] and c.p == @[16'u8]
except SerdeFailure as failure: panic diagnostic(failure).message
try:
  let doc = fromPackedBorrowed(data, Owned[ByteSpan])
  assert doc[doc.value.a][0] == 1 and doc[doc.value.p][0] == 16
except SerdeFailure as failure: panic diagnostic(failure).message
