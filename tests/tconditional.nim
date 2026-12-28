import checkcalls, std/assertions
import sersir, named, packed
from conditionalowner import Header, Row, Wrapper, Shifted

# Different annotations on each specialization. Only the active arm owns keys.
var plain = script(@["reserved"], @[71])
assert must(decode(plain, Header[bool])).secret == 0 and plain.skipped == 1
var old = script(@["pin", "count"], @[42, 3])
let row = must(decode(old, Row[int]))
assert row.header.token == 0 and row.header.count == 3 and old.skipped == 1
var keys: KeyWriter
assert must(encode(keys, row)) == @["count"]
var packedOut: PackedWriter
assert must(encode(packedOut, row)) == @[3'u8]
var packedIn = reader([4'u8])
assert must(decode(packedIn, Row[int])).header.count == 4
var alias = script(@["count", "old"], @[1, 8])
assert must(decode(alias, Row[string])).details.number == 8
var missing = script(@["count"], @[1])
assert must(decode(missing, Row[string])).details.number == 9
var duplicate = script(@["count", "number", "old"], @[1, 2, 3])
assert rejected(decode(duplicate, Row[string])).kind == duplicateField

var input = reader([42'u8])
let wrap = must(decode(input, Wrapper[int]))
assert wrap.value == 42 and wrap.cache == 7
var output: PackedWriter
assert must(encode(output, wrap)) == @[42'u8]

var sInput = reader([41'u8])
let shifted = must(decode(sInput, Shifted[int]))
assert shifted.value == 42 and shifted.cache == 7
var sOutput: PackedWriter
assert must(encode(sOutput, shifted)) == @[41'u8]
