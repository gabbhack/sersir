## Second client importing OwnedBox directly (A54 control: two clients, direct + re-export, reverse order).
import std/assertions
import sersir, packed
import checkcalls
from privacyowner import OwnedBox, makeOwnedBox, tagValue

# Reverse specialization order compared to townerprivacy (bool -> seq[int] -> int).
var rBool = reader(@[1'u8])
let b = must(decode(rBool, OwnedBox[bool]))
assert b.item and tagValue(b) == 7

var rSeq = reader(@[1'u8, 33])
let xs = must(decode(rSeq, seq[OwnedBox[int]]))
assert xs.len == 1 and xs[0].item == 33 and tagValue(xs[0]) == 7

var wInt = default(PackedWriter)
assert must(encode(wInt, makeOwnedBox(44))) == @[44'u8]
