## Same policy, model and failing field over a slice, a stream and binary input.
import sersir, sersir_json, sersir_json/io, sersir_msgpack, checkcalls
import std/[assertions, streams, strutils]

type Msg[T] {.serde.} = object
  x: T
let json = """{"x":"é","z":[0,1]}"""
let mp = [0x82'u8, 0xa1, 120, 0xa2, 0xc3, 0xa9, 0xa1, 122, 0x92, 0, 1]
let enough = DecodeLimits(maxDepth: 2, maxItems: 2, maxTotalItems: 4, maxStringBytes: 2)
let owned = must(fromJson(json, Msg[string], enough))
assert must(fromMsgPack(mp, Msg[string], enough)).x == owned.x
assert must(readJson(newStringStream(json), Msg[string], enough)).x == owned.x
template limited(call: untyped; pointer: string) {.untyped.} =
  block:
    let e = rejected(call)
    assert e.kind == outOfRange and e.path == pointer

let short = DecodeLimits(maxStringBytes: 1)
limited(fromJsonBorrowed(json, Msg[TextSpan], short), "/x")
limited(fromMsgPackBorrowed(mp, Msg[TextSpan], short), "/x")
limited(readJson(newStringStream(json), Msg[string], short), "/x")
for policy in [DecodeLimits(maxDepth: 1), DecodeLimits(maxTotalItems: 3)]:
  limited(fromJson(json, Msg[string], policy), "/z")
  limited(readJson(newStringStream(json), Msg[string], policy), "/z")
  limited(fromMsgPack(mp, Msg[string], policy), "/z")

# The root object counts as one level. The remaining levels are skipped arrays.
let depth = DecodeLimits(maxDepth: 128)
for n in [127, 128]:
  let nested = """{"x":1,"z":""" & repeat("[", n) & "0" & repeat("]", n) & "}"
  var wire = @[0x82'u8, 0xa1, 120, 1, 0xa1, 122]
  for i in 0 ..< n: wire.add 0x91'u8
  wire.add 0'u8
  if n == 127:
    assert must(fromJson(nested, Msg[int], depth)).x == 1
    assert must(fromMsgPack(wire, Msg[int], depth)).x == 1
  else:
    limited(fromJson(nested, Msg[int], depth), "/z")
    limited(fromMsgPack(wire, Msg[int], depth), "/z")

# Hold every other budget constant while crossing a single inclusive limit.
const bounds = UntrustedDecodeLimits
var items = newSeq[int](bounds.maxItems)
assert must(fromJson(must(toJson(items)), seq[int], bounds)).len == items.len
assert must(fromMsgPack(must(toMsgPack(items)), seq[int], bounds)).len == items.len
items.add 1
limited(fromJson(must(toJson(items)), seq[int], bounds), "")
limited(fromMsgPack(must(toMsgPack(items)), seq[int], bounds), "")

# Four outer items plus four rows of 4,095 integers fill the total budget.
var rows: seq[seq[int]] = @[]
for i in 0 ..< 4: rows.add newSeq[int](bounds.maxTotalItems div 4 - 1)
assert must(fromJson(must(toJson(rows)), seq[seq[int]], bounds)).len == 4
assert must(fromMsgPack(must(toMsgPack(rows)), seq[seq[int]], bounds)).len == 4
rows[3].add 1
limited(fromJson(must(toJson(rows)), seq[seq[int]], bounds), "/3")
limited(fromMsgPack(must(toMsgPack(rows)), seq[seq[int]], bounds), "/3")

var text = repeat("é", bounds.maxStringBytes div 2)
assert must(fromJson(must(toJson(text)), string, bounds)) == text
assert must(fromMsgPack(must(toMsgPack(text)), string, bounds)) == text
text.add 'a'
limited(fromJson(must(toJson(text)), string, bounds), "")
limited(fromMsgPack(must(toMsgPack(text)), string, bounds), "")

var data = newSeq[byte](bounds.maxBinaryBytes)
assert must(fromMsgPack(must(toMsgPack(data)), seq[byte], bounds)).len == data.len
data.add 0'u8
limited(fromMsgPack(must(toMsgPack(data)), seq[byte], bounds), "")

let padded = "1" & repeat(" ", bounds.maxInputBytes - 1)
assert must(fromJson(padded, int, bounds)) == 1
assert must(readJson(newStringStream(padded), int, bounds)) == 1
limited(fromJson(padded & " ", int, bounds), "")
limited(readJson(newStringStream(padded & " "), int, bounds), "")
