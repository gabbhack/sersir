## S04 A12 cross-format test: owner-bound factories (19 and 5, never client 99)
## inside Box[T] across JSON, MessagePack, and Postcard.
import checkcalls
import std/assertions
import sersir, sersir_json, sersir_msgpack, sersir_postcard
import s04bridge
from s04other import otherMakeCalls

proc make*(): int = 99

# 1. Empty named records in JSON and MessagePack -> owner 19 and other 5 (never 99).
ownerMakeCalls = 0
otherMakeCalls = 0
let jsonEmpty = must(fromJson("""{"item":{}}""", Box[OwnedPair]))
assert jsonEmpty.item.localVal == 19 and jsonEmpty.item.otherVal == 5 and jsonEmpty.tag == 19
assert ownerMakeCalls == 2 and otherMakeCalls == 1

# Independent MessagePack: {"item": {}} = map(1) "item" map(0)
let mpEmptyWire = @[0x81'u8, 0xa4'u8, byte('i'), byte('t'), byte('e'), byte('m'), 0x80'u8]
let mpEmpty = must(fromMsgPack(mpEmptyWire, Box[OwnedPair]))
assert mpEmpty.item.localVal == 19 and mpEmpty.item.otherVal == 5 and mpEmpty.tag == 19
assert ownerMakeCalls == 4 and otherMakeCalls == 2

# 2. Full independent messages in all three formats (JSON, MessagePack, Postcard).
# Base-first field order: otherVal (from OtherBase) before localVal (from OwnedPair).
let jsonFullWire = """{"item":{"otherVal":5,"localVal":19},"tag":19}"""
let jsonFull = must(fromJson(jsonFullWire, Box[OwnedPair]))
assert jsonFull.item.localVal == 19 and jsonFull.item.otherVal == 5 and jsonFull.tag == 19
assert must(toJson(jsonFull)) == jsonFullWire

# MessagePack full map: {"item":{"otherVal":5,"localVal":19},"tag":19}
let mpFullWire = must(toMsgPack(Box[OwnedPair](item: OwnedPair(otherVal: 5, localVal: 19), tag: 19)))
let mpFull = must(fromMsgPack(mpFullWire, Box[OwnedPair]))
assert mpFull.item.localVal == 19 and mpFull.item.otherVal == 5 and mpFull.tag == 19

# Postcard independent bytes: Box width=2, OwnedPair width=2, zigzag(5)=10=0x0a, zigzag(19)=38=0x26, zigzag(19)=38=0x26
let pcFullWire = @[0x02'u8, 0x02'u8, 0x0a'u8, 0x26'u8, 0x26'u8]
let pcFull = must(fromPostcard(pcFullWire, Box[OwnedPair]))
assert pcFull.item.localVal == 19 and pcFull.item.otherVal == 5 and pcFull.tag == 19
assert must(toPostcard(pcFull)) == pcFullWire
