## Exercise both record layouts without a format dependency.
import std/assertions
import sersir, packed, named, mutations, checkcalls

type
  Packet {.serde.} = object
    active: bool
    label: string
    values: seq[int]
  Pair {.deserialize.} = object
    left, right: int8

let valid = @[1'u8, 2, 65, 66, 3, 5, 6, 7]
var original = reader(valid)
let packet = must(decode(original, Packet))
assert packet.active and packet.label == "AB" and packet.values == @[5, 6, 7]
for input in mutations(valid):
  var d = reader(input)
  try:
    let value = decode(d, Packet)
    var w = PackedWriter()
    let encoded = must(encode(w, value))
    assert encoded == input
  except SerdeFailure as failure:
    assert diagnostic(failure).message.len > 0

# Alternate field tags and numbers. Odd prefixes leave the last field without a value.
const names = ["left", "right", "extra", "~/"]
for reversed in [false, true]:
  let events = if reversed: @[1'u8, 9, 0, 7] else: @[0'u8, 7, 1, 9]
  var baseline = script(@[names[events[0]], names[events[2]]], @[int(events[1]), int(events[3])])
  let pair = must(decode(baseline, Pair))
  assert pair.left == 7 and pair.right == 9
  for input in mutations(events):
    var keys: seq[string] = @[]
    var numbers: seq[int] = @[]
    for i in 0 ..< input.len:
      if i mod 2 == 0: keys.add names[int(input[i]) mod names.len]
      else: numbers.add int(input[i])
    var d = script(keys, numbers)
    try:
      let value = decode(d, Pair)
      assert keys.len == numbers.len and keys.len == d.skipped + 2
      for i in 0 ..< keys.len:
        if keys[i] == "left": assert int(value.left) == numbers[i]
        if keys[i] == "right": assert int(value.right) == numbers[i]
    except SerdeFailure as failure:
      assert diagnostic(failure).message.len > 0
