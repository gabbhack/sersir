## Supplying the element type explicitly must not select array framing.
import sersir, sersir_json, sersir_msgpack, checkcalls, std/assertions

type Items[T] = object
  data: seq[T]

proc serialize*[S: Serializer; T: Serializable[S]](s: var S; x: Items[T]) {.raises: SerdeFailure.} =
  serialize[S, T](s, x.data)

proc deserialize*[D: Deserializer; T: Deserializable[D]](d: var D; t: typedesc[Items[T]]): Items[
    T] {.raises: SerdeFailure.} =
  result = Items[T](data: deserialize[D, T](d, seq[T]))

let bytes = Items[byte](data: @[42'u8])
let binary = @[0xc4'u8, 1, 42]
assert must(toMsgPack(bytes)) == binary
assert must(fromMsgPack(binary, Items[byte])).data == bytes.data
assert must(toMsgPack(Items[byte](data: @[]))) == @[0xc4'u8, 0]
assert must(fromMsgPack([0xc4'u8, 0], Items[byte])).data.len == 0
assert must(toMsgPack([42'u8])) == @[0x91'u8, 42]
assert must(toMsgPack(Items[int](data: @[42]))) == @[0x91'u8, 42]
assert must(toJson(bytes)) == "[42]"
assert must(fromJson("[42]", Items[byte])).data == bytes.data

# Digit is a byte subtype but seq[Digit] is not a binary payload. Decode
# each digit through its own range check, including the failing index.
type Digit = range[0'u8 .. 9'u8]
let digits = @[Digit(4), Digit(9)]
let arrayWire = @[0x92'u8, 4, 9]
assert must(toJson(digits)) == "[4,9]"
assert must(fromJson("[4,9]", seq[Digit])) == digits
assert must(toMsgPack(digits)) == arrayWire
assert must(fromMsgPack(arrayWire, seq[Digit])) == digits
assert must(toMsgPack(Items[Digit](data: digits))) == arrayWire
assert must(fromMsgPack(arrayWire, Items[Digit])).data == digits
let badJson = rejected(fromJson("[10]", seq[Digit]))
assert badJson.kind == outOfRange and badJson.path == "/0"
let badMsg = rejected(fromMsgPack([0x92'u8, 4, 10], seq[Digit]))
assert badMsg.kind == outOfRange and badMsg.path == "/1"

# A nonzero unsigned lower bound also needs a check before narrowing.
type Rank = range[1'u8 .. 9'u8]
let ranks = must(fromJson("[1,9]", seq[Rank]))
assert ranks == @[Rank(1), Rank(9)]
let tooLow = rejected(fromJson("[1,0]", seq[Rank]))
assert tooLow.kind == outOfRange and tooLow.path == "/1"
