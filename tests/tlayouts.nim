import checkcalls, std/[assertions, opt]
import sersir, packed, named

type
  Box[T] {.serde(transparent).} = object
    value: T
  Header = object of RootObj
    id: Box[int]
  Stamp {.transparent.} = object of Header
    cache {.skipped, defaultValue: 9.}: int
  SplitIn {.deserialize(transparent).} = ref object
    send {.skipDeserializing, defaultValue: 2.}: int
    receive: int
  SplitOut {.serialize(transparent).} = ref object
    send: int
    receive {.skipSerializing.}: int
  InOnly {.deserialize(transparent).} = object
    ignored {.skipDeserializing.}: int
    value: int
  OutOnly {.serialize(transparent).} = object
    ignored {.skipSerializing.}: int
    value: int
  Empty = object
  Pair {.serdeOptions(renameAll(SnakeCase), denyUnknownFields).} = object
    leftId: Stamp
    rightId {.aliases("r", SnakeCase).}: int
  Inner[T] = object
    pair {.flatten.}: T
    next: int
  Flat[T] = object
    first: int
    empty {.flatten.}: Empty
    inner {.flatten.}: Inner[T]
    last: int
  Alias = Pair

deriveSerde(Stamp, Flat)

template roundtrip(model, bytes: untyped) {.untyped.} =
  block:
    var d = reader(bytes)
    let x = must(decode(d, model))
    var w = default(PackedWriter)
    assert must(encode(w, x)) == @bytes

roundtrip(Box[Box[Opt[int]]], [1'u8, 8])
roundtrip(Box[Opt[int]], [0'u8])
roundtrip(Flat[Alias], [1'u8, 2, 3, 4, 5])
roundtrip(Box[Flat[Pair]], [1'u8, 2, 3, 4, 5])
var scalar = reader([7'u8])
let s = must(decode(scalar, SplitIn))
assert s.send == 2 and s.receive == 7
var out1, out2: PackedWriter
assert must(encode(out1, SplitOut(send: s.send, receive: s.receive))) == @[2'u8]
assert must(encode(out2, OutOnly(value: 4))) == @[4'u8]
var in1 = reader([4'u8])
assert must(decode(in1, InOnly)).value == 4
var top = reader([])
let e = rejected(decode(top, Box[int]))
assert e.kind == invalidSyntax and e.path == ""
var short = reader([1'u8])
assert rejected(decode(short, Box[Flat[Pair]])).path == "/left_id"
var overflow: PackedWriter
let bad = Flat[Pair](first: 1, inner: Inner[Pair](pair: Pair(leftId: Stamp(id: Box[int](value: 300)))))
assert rejected(encode(overflow, bad)).path == "/left_id"

# Only the outer policy can consume unknown keys. No intermediate wrappers,
# even when there are no leaves or a child explicitly rejects unknowns.
var d = script(@["extra", "r", "next", "last", "left_id", "first"], @[6, 3, 4, 5, 2, 1])
let v = must(decode(d, Box[Flat[Pair]]))
assert d.skipped == 1 and v.value.inner.pair.leftId.cache == 9
assert v.value.inner.pair.leftId.id.value == 2 and v.value.inner.pair.rightId == 3
var keys: KeyWriter
assert must(encode(keys, v)) == @["first", "left_id", "right_id", "next", "last"]

type
  Choices {.serde.} = object
    case kind: bool
    of true: selected {.flatten.}: Pair
    else: other: int
  Sum {.serde.} = object
    case
    of Yes: selected {.flatten.}: Pair
    of No: other: int
  SparseIn = object
    opt {.omitNone.}: Opt[int]
    hidden {.skipDeserializing, defaultValue: 8.}: int
  OuterIn {.deserialize.} = object
    sparse {.flatten.}: SparseIn
  SparseOut = object
    opt: Opt[int]
    hidden {.skipSerializeIf(isEight).}: int
  OuterOut {.serialize.} = object
    sparse {.flatten.}: SparseOut
  Wide {.serde.} = object
    first: int
    part {.flatten.}: Many
    last: int
  Many = object
    a, b, c, d, e, f, g, h, i, j, k, l, m, n: int

func isEight(x: int): bool = x == 8

roundtrip(Box[Choices], [1'u8, 7, 8])
roundtrip(Choices, [0'u8, 5])
roundtrip(Sum, [0'u8, 7, 8])
roundtrip(Box[Sum], [1'u8, 5])
roundtrip(Wide, [0'u8, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15])
var noneLeft = script(@[], @[])
let defaults = must(decode(noneLeft, OuterIn))
assert defaults.sparse.opt.isNone and defaults.sparse.hidden == 8
var positional = reader([0'u8])
assert rejected(decode(positional, OuterIn)).kind == unsupportedValue
var writer: PackedWriter
assert rejected(encode(writer, OuterOut(sparse: SparseOut(opt: defaults.sparse.opt,
                                                          hidden: defaults.sparse.hidden)))).kind == unsupportedValue

# The projected field is a value even though its base is a ref object.
type
  Base[T] = ref object of RootObj
    x {.aliases("old").}: T
  Derived = object of Base[int]
    y: int
  Row = object
    data {.flatten.}: Derived

deriveSerde(Row)
var baseInput = script(@["y", "old"], @[2, 1])
let row = must(decode(baseInput, Row))
assert row.data.x == 1 and row.data.y == 2
var baseKeys: KeyWriter
assert must(encode(baseKeys, row)) == @["x", "y"]
roundtrip(Row, [1'u8, 2])
