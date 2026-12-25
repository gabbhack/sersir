import checkcalls
import std/[assertions, opt]
import sersir
from packed import reader, PackedWriter
from named import script

# A tag-only constructor with runtime discriminators would invoke this even
# on a successful decode. Sersir must initialize exactly the selected fields.
proc default(t: typedesc[int8]): int8 =
  panic "unexpected default on a supplied field"
  0

type Flags {.serde.} = object
  case a: bool
  of true: x: int8
  else: discard
  case b: bool
  of true: y: uint8
  else: discard
  case c: bool
  of true: z: int
  else: discard
  case d: bool
  of true: m: int
  else: discard
  case e: bool
  of true: n: int
  else: discard
  case f: bool
  of true: p: int
  else: discard
  case g: bool
  of true: q: int
  else: discard
  case h: bool
  of true: r: int
  else: discard

# Every combination, with distinct payloads following the dense tag prefix.
for mask in 0 ..< 256:
  var wire: seq[byte] = @[]
  for i in 0 ..< 8: wire.add byte((mask shr i) and 1)
  for i in 0 ..< 8:
    if wire[i] != 0: wire.add byte(100 + i)
  var d = reader(wire)
  try:
    let row = decode(d, Flags)
    var w = default(PackedWriter)
    assert must(encode(w, row)) == wire
  except SerdeFailure as failure: panic diagnostic(failure).message

type FlagCodec = object
proc deserialize[D: Deserializer](d: var D; t: typedesc[bool]; c: typedesc[FlagCodec]): bool {.raises: SerdeFailure.} =
  d.readInt() != 0
proc unused(): int =
  panic "inactive fallback evaluated"
  0

type Multiple[T] {.deserialize.} = object
  case a {.with(FlagCodec).}: bool
  of true: x {.renamed("a/b~").}: T
  else: y {.aliases("old/~"), defaultWith(unused).}: int
  case b {.with(FlagCodec).}: bool
  of true: opt {.omitNone.}: Opt[T]
  else: discard
  case c {.untagged.}: bool
  of true: data: int
  else: other: int
  required: int

var good = script(@["data", "a/b~", "required", "b", "a"], @[4, 17, 3, 1, 1])
try:
  let row = decode(good, Multiple[int])
  assert row.a and row.b and row.c and row.data == 4 and row.x == 17
  assert not row.opt.isSome and row.required == 3
except SerdeFailure as failure: panic diagnostic(failure).message

proc expect(keys: sink seq[string]; nums: sink seq[int]; kind: ErrorKind; path: string) =
  var d = script(keys, nums)
  let err = rejected(decode(d, Multiple[int]))
  assert err.kind == kind and err.path == path

expect(@["a", "y"], @[1, 2], missingField, "/b")
expect(@["a", "b", "other", "y"], @[1, 0, 3, 2], invalidValue, "/y")
expect(@["a", "b", "other", "old/~"], @[1, 0, 3, 2], invalidValue, "/old~1~0")
expect(@["a", "b", "other"], @[1, 0, 3], missingField, "/a~1b~0")
expect(@["a", "b", "data", "other"], @[1, 0, 1, 2], invalidValue, "/other")
expect(@["a", "b"], @[1, 0], invalidValue, "")

type Payload[T] {.serde.} = object
  case a: bool
  of true: primary: T
  else: discard
  case b: bool
  of true: label: string
  else: discard
  case c: bool
  of true: backup: T
  else: discard

let message = [1'u8, 0, 1, 2, 1, 2, 1, 3]
var input = reader(message)
try:
  let v = decode(input, Payload[seq[byte]])
  assert v.primary == @[1'u8, 2] and v.backup == @[3'u8]
except SerdeFailure as failure: panic diagnostic(failure).message

type Job {.deserialize.} = object
  case active {.with(FlagCodec).}: bool
  of false: discard
  of true: payload {.aliases("old/~").}: int

var inactive = script(@["old/~", "active"], @[3, 0])
let bad = rejected(decode(inactive, Job))
assert bad.kind == invalidValue and bad.path == "/old~1~0"
