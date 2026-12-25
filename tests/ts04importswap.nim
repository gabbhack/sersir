## S04 A12/A55 import-order swap control: import owner/bridge BEFORE sersir/named/packed.
from s04other import otherMakeCalls
import s04bridge
import named, packed
import sersir
import std/assertions
import checkcalls

proc make*(): int = 99
type skipPrivate = object
  dummy: int

ownerMakeCalls = 0
otherMakeCalls = 0

var emptyPair = script(@[], @[])
let pair = must(decode(emptyPair, OwnedPair))
assert pair.localVal == 19 and pair.otherVal == 5
assert ownerMakeCalls == 1 and otherMakeCalls == 1

var fullPacked = reader(@[5'u8, 19, 19])
let box = must(decode(fullPacked, Box[OwnedPair]))
assert box.item.localVal == 19 and box.item.otherVal == 5 and box.tag == 19

let d = skipPrivate(dummy: 1)
assert d.dummy == 1
var kw = default(KeyWriter)
assert must(encode(kw, makeSkipPrivateModel(9, 100))) == @["id"]
var r = script(@["id", "hidden"], @[9, 5])
let sp = must(decode(r, SkipPrivateModel))
assert sp.id == 9 and hiddenValue(sp) == 11
